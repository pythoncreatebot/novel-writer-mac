import AppKit
import Darwin
import Foundation
import SwiftUI

struct FileStamp: Equatable, Sendable {
    var mtimeNs: Int64, size: Int64
    static func of(_ url: URL) -> FileStamp? { ofPath(url.path) }
    static func ofPath(_ path: String) -> FileStamp? {
        var st = stat(); guard stat(path, &st) == 0 else { return nil }
        return FileStamp(mtimeNs: Int64(st.st_mtimespec.tv_sec) &* 1_000_000_000 &+ Int64(st.st_mtimespec.tv_nsec), size: Int64(st.st_size))
    }
}

/// 线程安全内存章节缓存：单锁批量读取 + 零 URL 分配 + 外部改盘精确校验
final class ChapterTextCache: @unchecked Sendable {
    private struct Entry { var text: String; var stamp: FileStamp? }
    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:], pending: [UUID: Int] = [:]

    func get(_ id: UUID, url: URL) -> String? { get(id, path: url.path) }
    func get(_ id: UUID, path: String) -> String? {
        lock.lock(); let e = entries[id], p = pending[id] ?? 0; lock.unlock()
        guard let e else { return nil }
        return (p > 0 || (e.stamp != nil && FileStamp.ofPath(path) == e.stamp)) ? e.text : nil
    }
    func getUnchecked(_ id: UUID) -> String? { lock.lock(); defer { lock.unlock() }; return entries[id]?.text }

    func batchGet(_ ids: [UUID], verifyDisk: Bool, paths: [String]) -> [String?] {
        var raw = [(String, FileStamp?, Bool)?](repeating: nil, count: ids.count)
        lock.lock()
        for i in 0..<ids.count { if let e = entries[ids[i]] { raw[i] = (e.text, e.stamp, (pending[ids[i]] ?? 0) > 0) } }
        lock.unlock()
        if !verifyDisk { return raw.map { $0?.0 } }
        let out = LockedArray<String?>(repeating: nil, count: ids.count)
        DispatchQueue.concurrentPerform(iterations: ids.count) { i in
            if let (t, st, pend) = raw[i], pend || (st != nil && FileStamp.ofPath(paths[i]) == st) { out.storage[i] = t }
        }
        return out.storage
    }

    func beginWrite(_ id: UUID, text: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        let g = (pending[id] ?? 0) + 1; pending[id] = g; entries[id] = Entry(text: text, stamp: entries[id]?.stamp); return g
    }
    func finishWrite(_ id: UUID, stamp: FileStamp?) {
        lock.lock(); defer { lock.unlock() }
        let p = (pending[id] ?? 1) - 1
        if p <= 0 { pending[id] = nil; if var e = entries[id] { e.stamp = stamp; entries[id] = e } } else { pending[id] = p }
    }
    func set(_ id: UUID, text: String, stamp: FileStamp?) {
        lock.lock(); defer { lock.unlock() }
        if (pending[id] ?? 0) == 0 { entries[id] = Entry(text: text, stamp: stamp) }
    }
    func remove(_ id: UUID) { lock.lock(); defer { lock.unlock() }; entries[id] = nil; pending[id] = nil }

    func externalChange(_ id: UUID, url: URL) -> String? {
        lock.lock(); let e = entries[id], p = pending[id] ?? 0; lock.unlock()
        guard p == 0, let e, let old = e.stamp, let cur = FileStamp.of(url), cur != old, let d = try? Data(contentsOf: url) else { return nil }
        let disk = String(decoding: d, as: UTF8.self); return disk == e.text ? nil : disk
    }
}

final class LockedArray<T>: @unchecked Sendable {
    var storage: [T]
    init(repeating value: T, count: Int) { storage = Array(repeating: value, count: count) }
}

@MainActor
final class BookStore: ObservableObject {
    let folder: URL
    @Published var manifest: BookManifest { didSet { rebuildIndex(); if !suppressPeopleSchedule { people.schedule() } } }
    @Published var selectedChapterID: UUID?
    @Published var referenceChapterID: UUID?
    @Published var trash: [TrashItem] = []
    @Published var reloadToken = 0 { didSet { people.schedule() } }
    @Published var renamingID: UUID?
    struct ExternalConflict: Identifiable, Equatable { var id: UUID { chapterID }; let chapterID: UUID; let chapterTitle: String; let diskText: String }
    @Published var externalConflict: ExternalConflict?

    let notes: NotesStore, stats: StatsStore, people = PeopleScanner(), textCache = ChapterTextCache()
    var flushHandler: (() -> Void)?, pendingSelection: NSRange?
    private var chapterLoc: [UUID: (vi: Int, ci: Int)] = [:], chapterOrderMap: [UUID: Int] = [:], flatCache: [ChapterMeta] = [], bufferedIDs: [UUID] = []
    private var suppressPeopleSchedule = false, stateSaveTask: Task<Void, Never>?, manifestSaveTask: Task<Void, Never>?, lastSnapshotAt: [UUID: Date] = [:]
    private(set) var bookState = BookState()
    private let fm = FileManager.default, chaptersPathPrefix: String
    nonisolated let io = DispatchQueue(label: "BookStore.io", qos: .userInitiated)

    var chaptersDir: URL { folder.appendingPathComponent("chapters", isDirectory: true) }
    var historyDir: URL { folder.appendingPathComponent("history", isDirectory: true) }
    var trashDir: URL { folder.appendingPathComponent("trash", isDirectory: true) }
    private var manifestURL: URL { folder.appendingPathComponent("book.json") }
    private var trashIndexURL: URL { trashDir.appendingPathComponent("trash.json") }
    private var stateURL: URL { folder.appendingPathComponent("state.json") }
    private var lastChapterKey: String { "lastChapter:" + folder.path }

    init(folder: URL, defaultTitle: String) {
        self.folder = folder; self.chaptersPathPrefix = folder.appendingPathComponent("chapters").path + "/"
        for d in ["chapters", "history", "trash"] { try? FileManager.default.createDirectory(at: folder.appendingPathComponent(d), withIntermediateDirectories: true) }
        manifest = JSONIO.load(BookManifest.self, from: folder.appendingPathComponent("book.json"))
            ?? BookManifest(title: defaultTitle, volumes: [Volume(title: "第一卷", chapters: [ChapterMeta(title: "第一章")])])
        notes = NotesStore(url: folder.appendingPathComponent("notes.json"))
        stats = StatsStore(url: folder.appendingPathComponent("stats.json"))
        loadState(); rebuildIndex()
        trash = JSONIO.load([TrashItem].self, from: folder.appendingPathComponent("trash/trash.json")) ?? []
        saveManifest()

        var missing: [UUID] = []
        for ch in flatCache {
            let p = chaptersPathPrefix + ch.id.uuidString + ".txt"
            if !fm.fileExists(atPath: p) { try? Data().write(to: URL(fileURLWithPath: p)) }
            if stats.counts[ch.id] == nil { missing.append(ch.id) }
        }
        if !missing.isEmpty {
            let paths = missing.map { chaptersPathPrefix + $0.uuidString + ".txt" }, box = LockedArray<Int>(repeating: 0, count: missing.count), cache = textCache
            DispatchQueue.concurrentPerform(iterations: missing.count) { i in
                if let d = try? Data(contentsOf: URL(fileURLWithPath: paths[i])) {
                    var s = String(decoding: d, as: UTF8.self); s.makeContiguousUTF8()
                    box.storage[i] = WordCounter.count(s); cache.set(missing[i], text: s, stamp: FileStamp.ofPath(paths[i]))
                }
            }
            for (i, id) in missing.enumerated() { stats.setCount(id, box.storage[i], countTowardToday: false) }
            stats.persist()
        }
        stats.recalcTotal(validIDs: Set(flatCache.map(\.id))); people.attach(self)
        selectedChapterID = UserDefaults.standard.string(forKey: lastChapterKey).flatMap(UUID.init(uuidString:)).flatMap { chapterLoc[$0] != nil ? $0 : nil } ?? flatCache.first?.id
    }

    private func rebuildIndex() {
        var loc = [UUID: (Int, Int)](minimumCapacity: flatCache.count), order = [UUID: Int](minimumCapacity: flatCache.count)
        var flat: [ChapterMeta] = [], buf: [UUID] = []; flat.reserveCapacity(flatCache.count)
        for (vi, v) in manifest.volumes.enumerated() {
            for (ci, ch) in v.chapters.enumerated() {
                loc[ch.id] = (vi, ci); order[ch.id] = flat.count; flat.append(ch)
                if ch.status == .buffered { buf.append(ch.id) }
            }
        }
        chapterLoc = loc; chapterOrderMap = order; flatCache = flat; bufferedIDs = buf
    }

    // MARK: O(1) 查询与正文缓存

    var allChapters: [ChapterMeta] { flatCache }
    func chapter(_ id: UUID) -> ChapterMeta? { guard let p = chapterLoc[id] else { return nil }; return manifest.volumes[p.vi].chapters[p.ci] }
    func volumeIndex(containing id: UUID) -> Int? { chapterLoc[id]?.vi }
    func chapterOrder(_ id: UUID) -> Int? { chapterOrderMap[id] }
    func chapterPath(_ id: UUID) -> String { chaptersPathPrefix + id.uuidString + ".txt" }
    func chapterURL(_ id: UUID) -> URL { URL(fileURLWithPath: chapterPath(id)) }
    var bufferedSummary: (chapters: Int, words: Int) { bufferedIDs.isEmpty ? (0, 0) : (bufferedIDs.count, bufferedIDs.reduce(0) { $0 + (stats.counts[$1] ?? 0) }) }

    func readChapter(_ id: UUID) -> String {
        let path = chapterPath(id)
        if let c = textCache.get(id, path: path) { return c }
        let (t, st): (String, FileStamp?) = io.sync {
            var s = (try? Data(contentsOf: URL(fileURLWithPath: path))).map { String(decoding: $0, as: UTF8.self) } ?? ""
            s.makeContiguousUTF8(); return (s, FileStamp.ofPath(path))
        }
        textCache.set(id, text: t, stamp: st); return t
    }

    func chapterTextsArray(_ chapters: [ChapterMeta], verifyDisk: Bool = false) -> [String] {
        flushHandler?(); let n = chapters.count; guard n > 0 else { return [] }
        let ids = chapters.map(\.id), cached = textCache.batchGet(ids, verifyDisk: verifyDisk, paths: verifyDisk ? ids.map { chapterPath($0) } : [])
        let misses = (0..<n).filter { cached[$0] == nil }
        if misses.isEmpty { return cached.map { $0! } }
        let prefix = chaptersPathPrefix, cache = textCache, loaded = LockedArray<String>(repeating: "", count: misses.count)
        io.sync {
            DispatchQueue.concurrentPerform(iterations: misses.count) { k in
                let i = misses[k], path = prefix + ids[i].uuidString + ".txt"
                var s = (try? Data(contentsOf: URL(fileURLWithPath: path))).map { String(decoding: $0, as: UTF8.self) } ?? ""
                s.makeContiguousUTF8(); loaded.storage[k] = s; cache.set(ids[i], text: s, stamp: FileStamp.ofPath(path))
            }
        }
        var out = cached.map { $0 ?? "" }; for (k, i) in misses.enumerated() { out[i] = loaded.storage[k] }; return out
    }

    func allChapterTexts(verifyDisk: Bool = true) -> [UUID: String] {
        let chs = flatCache, arr = chapterTextsArray(chs, verifyDisk: verifyDisk)
        var out = [UUID: String](minimumCapacity: chs.count); for i in 0..<chs.count { out[chs[i].id] = arr[i] }; return out
    }

    func drainIO() { if manifestSaveTask != nil { saveManifest() }; persistStateNow(); io.sync {} }

    func writeChapterDirect(_ id: UUID, _ text: String) {
        let url = chapterURL(id); var s = text; s.makeContiguousUTF8(); _ = textCache.beginWrite(id, text: s)
        io.sync { try? Data(s.utf8).write(to: url, options: .atomic); textCache.finishWrite(id, stamp: FileStamp.of(url)) }
    }

    func writeChapter(_ id: UUID, _ text: String, count: Int? = nil) {
        let url = chapterURL(id), stats = self.stats, cache = textCache
        var s = text; s.makeContiguousUTF8(); _ = cache.beginWrite(id, text: s)
        io.async {
            do {
                try Data(s.utf8).write(to: url, options: .atomic); cache.finishWrite(id, stamp: FileStamp.of(url))
                Task { @MainActor in stats.lastSaved = Date(); stats.saveError = nil }
            } catch {
                cache.finishWrite(id, stamp: FileStamp.of(url))
                let msg = "保存失败：\(error.localizedDescription)"; Task { @MainActor in stats.saveError = msg }
            }
        }
        stats.setCount(id, count ?? WordCounter.count(s), countTowardToday: true); stats.persist(on: io); people.schedule()
        if let last = lastSnapshotAt[id], Date().timeIntervalSince(last) < 600 { return }
        snapshot(id, s)
    }

    func checkExternalChange(_ id: UUID) {
        guard externalConflict == nil, let disk = textCache.externalChange(id, url: chapterURL(id)) else { return }
        externalConflict = ExternalConflict(chapterID: id, chapterTitle: chapter(id)?.title ?? "", diskText: disk)
    }

    func resolveExternalConflict(useDisk: Bool) {
        guard let c = externalConflict else { return }; externalConflict = nil
        let local = textCache.getUnchecked(c.chapterID) ?? ""
        if useDisk {
            snapshot(c.chapterID, local); var d = c.diskText; d.makeContiguousUTF8()
            textCache.set(c.chapterID, text: d, stamp: FileStamp.of(chapterURL(c.chapterID)))
            stats.setCount(c.chapterID, WordCounter.count(d), countTowardToday: false); stats.persist(on: io); reloadToken += 1
        } else { snapshot(c.chapterID, c.diskText); writeChapterDirect(c.chapterID, local) }
    }

    func rememberSelection() { if let id = selectedChapterID { UserDefaults.standard.set(id.uuidString, forKey: lastChapterKey) } }

    // MARK: 界面持久化状态（state.json）与历史快照

    struct ChapterPosition: Equatable { var selection: NSRange; var topChar: Int }
    private func loadState() {
        if let s = JSONIO.load(BookState.self, from: stateURL) { bookState = s; return }
        var pos: [UUID: BookState.Pos] = [:]
        for (k, v) in (UserDefaults.standard.dictionary(forKey: "positions:" + folder.path) as? [String: [Int]] ?? [:]) where v.count == 3 {
            if let id = UUID(uuidString: k) { pos[id] = .init(location: v[0], length: v[1], topChar: v[2]) }
        }
        bookState = BookState(positions: pos)
    }
    private func persistState(sync: Bool) {
        stateSaveTask?.cancel(); guard let d = try? JSONEncoder.app.encode(bookState) else { return }
        let u = stateURL; if sync { io.sync { try? d.write(to: u, options: .atomic) } } else { io.async { try? d.write(to: u, options: .atomic) } }
    }
    private func scheduleStateSave() {
        stateSaveTask?.cancel()
        stateSaveTask = Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: 500_000_000); if !Task.isCancelled { self?.persistState(sync: false) } }
    }
    func persistStateNow() { persistState(sync: true) }

    func position(_ id: UUID) -> ChapterPosition? { bookState.positions[id].map { ChapterPosition(selection: NSRange(location: $0.location, length: $0.length), topChar: $0.topChar) } }
    func setPosition(_ pos: ChapterPosition, for id: UUID) {
        let p = BookState.Pos(location: pos.selection.location, length: pos.selection.length, topChar: pos.topChar)
        guard bookState.positions[id] != p else { return }
        bookState.positions[id] = p
        if bookState.positions.count > chapterLoc.count { bookState.positions = bookState.positions.filter { chapterLoc[$0.key] != nil } }
        persistStateNow()
    }
    var collapsedVolumes: Set<UUID> {
        get { Set(bookState.collapsedVolumes) }
        set { let s = newValue.sorted { $0.uuidString < $1.uuidString }; if bookState.collapsedVolumes != s { bookState.collapsedVolumes = s; persistStateNow() } }
    }
    var graphPositions: [UUID: GraphPoint] { bookState.graphPositions ?? [:] }
    func setGraphPosition(_ pt: GraphPoint, for id: UUID) {
        guard pt.x.isFinite && pt.y.isFinite else { return }
        var m = bookState.graphPositions ?? [:]; m[id] = pt; bookState.graphPositions = m; scheduleStateSave()
    }
    func setGraphPositions(_ map: [UUID: GraphPoint]) {
        let v = map.filter { $0.value.x.isFinite && $0.value.y.isFinite }; bookState.graphPositions = v.isEmpty ? nil : v; persistStateNow()
    }
    func pruneGraphPositions(validIDs: Set<UUID>) {
        guard let m = bookState.graphPositions else { return }
        let kept = m.filter { validIDs.contains($0.key) }; if kept.count != m.count { bookState.graphPositions = kept.isEmpty ? nil : kept; scheduleStateSave() }
    }

    struct Snapshot: Identifiable, Hashable { var id: URL { url }; let url: URL; let date: Date }
    func snapshotKey(_ cid: UUID, _ snap: Snapshot) -> String { cid.uuidString + "/" + snap.url.lastPathComponent }
    func snapshotLabel(_ snap: Snapshot, for cid: UUID) -> String? { bookState.pinnedSnapshots[snapshotKey(cid, snap)] }
    func pinSnapshot(_ snap: Snapshot, for cid: UUID, label: String) {
        let c = label.trimmingCharacters(in: .whitespacesAndNewlines)
        bookState.pinnedSnapshots[snapshotKey(cid, snap)] = c.isEmpty ? "里程碑" : c; persistState(sync: false); objectWillChange.send()
    }
    func unpinSnapshot(_ snap: Snapshot, for cid: UUID) { bookState.pinnedSnapshots[snapshotKey(cid, snap)] = nil; persistState(sync: false); objectWillChange.send() }
    func snapshots(_ id: UUID) -> [Snapshot] { io.sync { Self.listSnapshots(historyDir.appendingPathComponent(id.uuidString)) } }

    nonisolated private static func listSnapshots(_ dir: URL) -> [Snapshot] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).compactMap { name in
            let url = dir.appendingPathComponent(name)
            guard url.pathExtension == "txt", let ms = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            return Snapshot(url: url, date: Date(timeIntervalSince1970: ms / 1000))
        }.sorted { $0.date > $1.date }
    }

    nonisolated static func snapshotsToKeep(_ snaps: [Snapshot], pinnedNames: Set<String>, now: Date = Date(), cap: Int = 100) -> Set<URL> {
        var keep = Set<URL>(), unpinned: [Snapshot] = []
        for s in snaps.sorted(by: { $0.date > $1.date }) { if pinnedNames.contains(s.url.lastPathComponent) { keep.insert(s.url) } else { unpinned.append(s) } }
        let cal = Calendar(identifier: .iso8601); var seenD = Set<String>(), seenW = Set<String>(), kept = 0
        for s in unpinned {
            guard kept < cap else { break }
            let age = now.timeIntervalSince(s.date)
            if age <= 7 * 86400 { keep.insert(s.url); kept += 1 }
            else if age <= 30 * 86400 {
                let c = cal.dateComponents([.year, .month, .day], from: s.date)
                if seenD.insert("\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)").inserted { keep.insert(s.url); kept += 1 }
            } else {
                let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: s.date)
                if seenW.insert("\(c.yearForWeekOfYear ?? 0)-W\(c.weekOfYear ?? 0)").inserted { keep.insert(s.url); kept += 1 }
            }
        }
        return keep
    }

    nonisolated private static func writeSnapshotFile(_ text: String, in dir: URL, stamp: Int) -> (Snapshot, [Snapshot])? {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var existing = listSnapshots(dir)
        let bytes = Data(text.utf8)
        if let latest = existing.first, (try? Data(contentsOf: latest.url)) == bytes { return (latest, existing) }
        if text.isEmpty && existing.isEmpty { return nil }
        var ms = stamp
        if let latest = existing.first, let last = Int(latest.url.deletingPathExtension().lastPathComponent), last >= ms { ms = last + 1 }
        let url = dir.appendingPathComponent("\(ms).txt"); try? bytes.write(to: url, options: .atomic)
        let created = Snapshot(url: url, date: Date(timeIntervalSince1970: Double(ms) / 1000))
        existing.insert(created, at: 0); return (created, existing)
    }

    func snapshot(_ id: UUID, _ text: String) {
        lastSnapshotAt[id] = Date()
        let dir = historyDir.appendingPathComponent(id.uuidString), stamp = Int(Date().timeIntervalSince1970 * 1000), prefix = id.uuidString + "/"
        let pinned = Set(bookState.pinnedSnapshots.keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil })
        io.async {
            guard let (_, existing) = Self.writeSnapshotFile(text, in: dir, stamp: stamp) else { return }
            let keep = Self.snapshotsToKeep(existing, pinnedNames: pinned, now: Date())
            for old in existing where !keep.contains(old.url) { try? FileManager.default.removeItem(at: old.url) }
        }
    }

    @discardableResult func createMilestone(_ id: UUID, label: String) -> Snapshot? {
        flushHandler?(); let text = readChapter(id), dir = historyDir.appendingPathComponent(id.uuidString), stamp = Int(Date().timeIntervalSince1970 * 1000)
        let created: Snapshot = io.sync { Self.writeSnapshotFile(text, in: dir, stamp: stamp)?.0 ?? Snapshot(url: dir.appendingPathComponent("\(stamp).txt"), date: Date()) }
        pinSnapshot(created, for: id, label: label); return created
    }

    func restore(_ snap: Snapshot, to id: UUID) {
        flushHandler?(); snapshot(id, readChapter(id))
        let text: String = io.sync { (try? String(contentsOf: snap.url, encoding: .utf8)) ?? "" }
        writeChapterDirect(id, text); stats.setCount(id, WordCounter.count(text), countTowardToday: false); stats.persist(); reloadToken += 1
    }

    // MARK: 结构操作、拆分合并与编号

    func saveManifest() { manifestSaveTask?.cancel(); manifestSaveTask = nil; JSONIO.save(manifest, to: manifestURL) }
    private func scheduleManifestSave() {
        manifestSaveTask?.cancel()
        manifestSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.manifestSaveTask = nil
            if let d = try? JSONEncoder.app.encode(self.manifest) { let u = self.manifestURL; self.io.async { try? d.write(to: u, options: .atomic) } }
        }
    }
    func nextChapterTitle() -> String { "第" + ChineseNumber.from(flatCache.count + 1) + "章" }

    @discardableResult func addChapter(inVolume volumeID: UUID? = nil) -> UUID {
        let ch = ChapterMeta(title: nextChapterTitle())
        writeChapterDirect(ch.id, ""); stats.setCount(ch.id, 0, countTowardToday: false)
        var m = manifest
        if let vid = volumeID, let vi = m.volumes.firstIndex(where: { $0.id == vid }) { m.volumes[vi].chapters.append(ch) }
        else if let cur = selectedChapterID, let p = chapterLoc[cur] { m.volumes[p.vi].chapters.insert(ch, at: p.ci + 1) }
        else if m.volumes.isEmpty { m.volumes.append(Volume(title: "第一卷", chapters: [ch])) }
        else { m.volumes[m.volumes.count - 1].chapters.append(ch) }
        manifest = m
        let sug = suggestedTitle(for: ch.id); if sug != ch.title, let p = chapterLoc[ch.id] { manifest.volumes[p.vi].chapters[p.ci].title = sug }
        saveManifest(); selectedChapterID = ch.id; renamingID = ch.id; return ch.id
    }

    func addVolume() {
        let v = Volume(title: "第" + ChineseNumber.from(manifest.volumes.count + 1) + "卷")
        manifest.volumes.append(v); saveManifest(); addChapter(inVolume: v.id); renamingID = v.id
    }
    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        if let p = chapterLoc[id] { manifest.volumes[p.vi].chapters[p.ci].title = t; saveManifest() }
        else if let vi = manifest.volumes.firstIndex(where: { $0.id == id }) { manifest.volumes[vi].title = t; saveManifest() }
    }
    func setStatus(_ id: UUID, _ status: ChapterStatus) {
        guard let p = chapterLoc[id] else { return }
        suppressPeopleSchedule = true; manifest.volumes[p.vi].chapters[p.ci].status = status; suppressPeopleSchedule = false; saveManifest()
    }
    func setChapterMeta(_ id: UUID, storyTime: String?, storyPlace: String?, pov: String?) {
        guard let p = chapterLoc[id] else { return }
        func norm(_ s: String?) -> String? { s.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }
        suppressPeopleSchedule = true
        manifest.volumes[p.vi].chapters[p.ci].storyTime = norm(storyTime)
        manifest.volumes[p.vi].chapters[p.ci].storyPlace = norm(storyPlace)
        manifest.volumes[p.vi].chapters[p.ci].pov = norm(pov)
        suppressPeopleSchedule = false; scheduleManifestSave()
    }
    func moveChapter(_ id: UUID, toVolume volumeID: UUID) {
        guard let p = chapterLoc[id], let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }), p.vi != to else { return }
        var m = manifest; m.volumes[to].chapters.append(m.volumes[p.vi].chapters.remove(at: p.ci)); manifest = m; saveManifest()
    }
    func insertChapter(_ id: UUID, intoVolume volumeID: UUID, at index: Int) {
        guard let p = chapterLoc[id], let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }) else { return }
        var m = manifest; let ch = m.volumes[p.vi].chapters.remove(at: p.ci)
        let idx = max(0, min((p.vi == to && p.ci < index) ? index - 1 : index, m.volumes[to].chapters.count))
        m.volumes[to].chapters.insert(ch, at: idx); manifest = m; saveManifest()
    }
    func moveVolume(_ id: UUID, by offset: Int) {
        guard let i = manifest.volumes.firstIndex(where: { $0.id == id }), manifest.volumes.indices.contains(i + offset) else { return }
        manifest.volumes.swapAt(i, i + offset); saveManifest()
    }

    func mergeWithNext(_ id: UUID) {
        flushHandler?(); guard let p = chapterLoc[id], p.ci + 1 < manifest.volumes[p.vi].chapters.count else { return }
        let next = manifest.volumes[p.vi].chapters[p.ci + 1], a = readChapter(id), b = readChapter(next.id)
        snapshot(id, a); snapshot(next.id, b)
        let merged = [a, next.title, b].filter { !$0.isEmpty }.joined(separator: "\n")
        writeChapterDirect(id, merged); stats.setCount(id, WordCounter.count(merged), countTowardToday: false)
        if notes.data.synopses[next.id] != nil, notes.data.synopses[id] == nil { notes.data.synopses[id] = notes.data.synopses[next.id]; notes.scheduleSave() }
        deleteChapter(next.id); selectedChapterID = id; reloadToken += 1
    }

    @discardableResult func splitChapter(_ id: UUID, at rawLoc: Int) -> UUID? {
        flushHandler?(); let text = readChapter(id) as NSString; var loc = rawLoc
        if loc > 0, loc < text.length { let r = text.rangeOfComposedCharacterSequence(at: loc); if r.location != loc { loc = r.location > 0 ? r.location : NSMaxRange(r) } }
        guard loc > 0, loc < text.length, let p = chapterLoc[id] else { return nil }
        snapshot(id, text as String)
        let head = (text.substring(to: loc) as String).trimmingCharacters(in: .newlines)
        var tail = (text.substring(from: loc) as String).trimmingCharacters(in: .newlines), title = "新章节"
        let firstLine = tail.components(separatedBy: "\n").first ?? ""
        if Importer.isChapterTitle(Importer.clean(firstLine)) { title = Importer.clean(firstLine); tail = String(tail.dropFirst(firstLine.count)).trimmingCharacters(in: .newlines) }
        let ch = ChapterMeta(title: title)
        writeChapterDirect(id, head); writeChapterDirect(ch.id, tail)
        stats.setCount(id, WordCounter.count(head), countTowardToday: false); stats.setCount(ch.id, WordCounter.count(tail), countTowardToday: false); stats.persist()
        manifest.volumes[p.vi].chapters.insert(ch, at: p.ci + 1)
        if title == "新章节" { manifest.volumes[p.vi].chapters[p.ci + 1].title = suggestedTitle(for: ch.id) }
        saveManifest(); reloadToken += 1; selectedChapterID = ch.id; renamingID = ch.id; return ch.id
    }

    struct RenumberChange: Identifiable { var id: UUID; var old: String; var new: String }
    enum NumberStyle { case chinese, arabic, fullWidth }
    nonisolated private static let numberedTitle = try! NSRegularExpression(pattern: "^第([0-9０-９零〇一二两三四五六七八九十百千万]+)章(.*)$")

    nonisolated static func chapterNumber(_ title: String) -> (Int, NumberStyle)? {
        let ns = title as NSString
        guard let m = numberedTitle.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let num = ns.substring(with: m.range(at: 1))
        if num.allSatisfy({ $0.isASCII && $0.isNumber }) { return Int(num).map { ($0, .arabic) } }
        if num.unicodeScalars.allSatisfy({ (0xFF10...0xFF19).contains($0.value) }) {
            return Int(String(num.unicodeScalars.map { Character(UnicodeScalar($0.value - 0xFEE0)!) })).map { ($0, .fullWidth) }
        }
        return ChineseNumber.parse(num).map { ($0, .chinese) }
    }
    static func format(_ n: Int, _ style: NumberStyle) -> String {
        switch style {
        case .arabic: String(n)
        case .fullWidth: String(String(n).unicodeScalars.map { Character(UnicodeScalar($0.value + 0xFEE0)!) })
        case .chinese: ChineseNumber.from(n)
        }
    }
    func renumberPreview() -> [RenumberChange] {
        var n = 0
        return flatCache.compactMap { ch in
            let ns = ch.title as NSString
            guard let m = Self.numberedTitle.firstMatch(in: ch.title, range: NSRange(location: 0, length: ns.length)) else { return nil }
            n += 1; let title = "第" + Self.format(n, Self.chapterNumber(ch.title)?.1 ?? .chinese) + "章" + ns.substring(with: m.range(at: 2))
            return title == ch.title ? nil : RenumberChange(id: ch.id, old: ch.title, new: title)
        }
    }
    func suggestedTitle(for id: UUID) -> String {
        guard let i = chapterOrderMap[id] else { return "第" + ChineseNumber.from(flatCache.count) + "章" }
        for prev in flatCache[..<i].reversed() { if let r = Self.chapterNumber(prev.title) { return "第" + Self.format(r.0 + 1, r.1) + "章" } }
        return "第一章"
    }
    func applyRenumber(_ changes: [RenumberChange]) {
        guard !changes.isEmpty else { return }
        var m = manifest; for c in changes { if let p = chapterLoc[c.id] { m.volumes[p.vi].chapters[p.ci].title = c.new } }
        manifest = m; saveManifest()
    }

    // MARK: 回收站

    private func trashChapters(_ chapters: [ChapterMeta], volume: Volume) {
        drainIO(); let now = Date()
        for ch in chapters {
            textCache.remove(ch.id)
            try? fm.moveItem(at: chapterURL(ch.id), to: trashDir.appendingPathComponent(ch.id.uuidString + ".txt"))
            trash.insert(TrashItem(chapter: ch, volumeID: volume.id, volumeTitle: volume.title, deletedAt: now, synopsis: notes.data.synopses[ch.id] ?? ""), at: 0)
            stats.remove(ch.id)
        }
        stats.recalcTotal(validIDs: Set(chapterLoc.keys)); stats.persist(); saveManifest(); JSONIO.save(trash, to: trashIndexURL)
    }

    func deleteChapter(_ id: UUID) {
        flushHandler?(); guard let p = chapterLoc[id] else { return }
        let vol = manifest.volumes[p.vi], ch = vol.chapters[p.ci]
        if referenceChapterID == id { referenceChapterID = nil }
        if selectedChapterID == id {
            let i = chapterOrderMap[id] ?? 0
            selectedChapterID = flatCache.indices.contains(i + 1) ? flatCache[i + 1].id : (i > 0 ? flatCache[i - 1].id : nil)
        }
        manifest.volumes[p.vi].chapters.remove(at: p.ci); trashChapters([ch], volume: vol)
    }

    func deleteVolume(_ id: UUID) {
        flushHandler?(); guard let vi = manifest.volumes.firstIndex(where: { $0.id == id }) else { return }
        let vol = manifest.volumes[vi], ids = Set(vol.chapters.map(\.id))
        if let r = referenceChapterID, ids.contains(r) { referenceChapterID = nil }
        if let s = selectedChapterID, ids.contains(s) { selectedChapterID = flatCache.first { !ids.contains($0.id) }?.id }
        manifest.volumes.remove(at: vi); trashChapters(vol.chapters, volume: vol)
    }

    func restoreFromTrash(_ item: TrashItem) {
        try? fm.moveItem(at: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"), to: chapterURL(item.chapter.id))
        textCache.remove(item.chapter.id)
        if let vi = manifest.volumes.firstIndex(where: { $0.id == item.volumeID }) { manifest.volumes[vi].chapters.append(item.chapter) }
        else { manifest.volumes.append(Volume(id: item.volumeID, title: item.volumeTitle, chapters: [item.chapter])) }
        trash.removeAll { $0.id == item.id }
        stats.setCount(item.chapter.id, WordCounter.count(readChapter(item.chapter.id)), countTowardToday: false)
        stats.recalcTotal(validIDs: Set(chapterLoc.keys)); stats.persist(); saveManifest(); JSONIO.save(trash, to: trashIndexURL)
        selectedChapterID = item.chapter.id
    }

    func purge(_ item: TrashItem) {
        drainIO(); textCache.remove(item.chapter.id)
        try? fm.removeItem(at: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"))
        try? fm.removeItem(at: historyDir.appendingPathComponent(item.chapter.id.uuidString))
        let prefix = item.chapter.id.uuidString + "/"
        bookState.pinnedSnapshots = bookState.pinnedSnapshots.filter { !$0.key.hasPrefix(prefix) }
        scheduleStateSave(); trash.removeAll { $0.id == item.id }; JSONIO.save(trash, to: trashIndexURL)
    }
    func emptyTrash() { for item in trash { purge(item) } }
    func trashText(_ item: TrashItem) -> String { (try? String(contentsOf: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"), encoding: .utf8)) ?? "" }

    // MARK: 极速全书搜索与并发替换

    enum SearchHitKind: Hashable, Sendable {
        case body, title, synopsis, outline, volumeOutline(UUID), codex(UUID)
        var badge: String? { switch self { case .body: nil; case .title: "章名"; case .synopsis: "梗概"; case .outline: "总纲"; case .volumeOutline: "卷纲"; case .codex: "设定" } }
    }
    struct SearchScope: Equatable { var body = true, titles = false, notes = false, codex = false; var volumeID: UUID? = nil; var onlyChapter: UUID? = nil }
    struct SearchHit: Identifiable, Hashable, Sendable {
        let id = UUID()
        let chapterID: UUID, chapterTitle: String, range: NSRange, context: String
        var kind: SearchHitKind = .body
    }

    nonisolated private static func utf16Length(_ base: UnsafePointer<UInt8>, from start: Int, to end: Int) -> Int {
        var u16 = 0, i = start
        while i < end { let b = base[i]; u16 += b < 0xF0 ? 1 : 2; i += b < 0x80 ? 1 : (b < 0xE0 ? 2 : (b < 0xF0 ? 3 : 4)) }
        return u16
    }

    nonisolated private static func utf8Context(_ base: UnsafePointer<UInt8>, count: Int, hitStart: Int, hitLen: Int) -> String {
        var lo = hitStart, steps = 0
        while lo > 0 && steps < 18 { lo -= 1; while lo > 0 && (base[lo] & 0xC0) == 0x80 { lo -= 1 }; steps += 1 }
        var hi = min(count, hitStart + hitLen); steps = 0
        while hi < count && steps < 18 { let b = base[hi]; hi += b < 0x80 ? 1 : (b < 0xE0 ? 2 : (b < 0xF0 ? 3 : 4)); steps += 1 }
        var bytes = [UInt8](UnsafeBufferPointer(start: base + lo, count: min(hi, count) - lo))
        for k in 0..<bytes.count where bytes[k] == 0x0A { bytes[k] = 0x20 }
        return String(decoding: bytes, as: UTF8.self)
    }

    func search(_ query: String, regex: Bool, limit: Int = 2000, scope: SearchScope = SearchScope()) -> [SearchHit] {
        flushHandler?(); guard !query.isEmpty else { return [] }
        let re = regex ? Self.makeRegex(query, regex: true) : nil; if regex && re == nil { return [] }
        let targets = scope.onlyChapter.map { chapter($0).map { [$0] } ?? [] }
            ?? scope.volumeID.flatMap { vid in manifest.volumes.first { $0.id == vid }?.chapters } ?? flatCache

        var out: [SearchHit] = []
        if scope.body, !targets.isEmpty {
            let texts = chapterTextsArray(targets, verifyDisk: false), perChapter = LockedArray<[SearchHit]>(repeating: [], count: targets.count), perCap = max(limit, 1)
            let caseInv = !regex && query.unicodeScalars.allSatisfy { $0.properties.lowercaseMapping == $0.properties.uppercaseMapping && $0.properties.lowercaseMapping == String($0) }
            let needle = caseInv ? Array(query.utf8) : [], needleU16 = query.utf16.count

            DispatchQueue.concurrentPerform(iterations: targets.count) { i in
                let ch = targets[i], text = texts[i]; guard !text.isEmpty else { return }
                var local: [SearchHit] = []
                if caseInv, !needle.isEmpty, text.utf8.withContiguousStorageIfAvailable({ hay -> Bool in
                    guard let hb = hay.baseAddress, hay.count >= needle.count else { return true }
                    needle.withUnsafeBytes { np in
                        guard let nb = np.baseAddress else { return }
                        var off = 0, u16 = 0
                        while off + np.count <= hay.count, let found = memmem(hb + off, hay.count - off, nb, np.count) {
                            let hit = UnsafePointer(found.assumingMemoryBound(to: UInt8.self)) - hb
                            u16 += Self.utf16Length(hb, from: off, to: hit)
                            local.append(SearchHit(chapterID: ch.id, chapterTitle: ch.title, range: NSRange(location: u16, length: needleU16),
                                                   context: Self.utf8Context(hb, count: hay.count, hitStart: hit, hitLen: np.count), kind: .body))
                            if local.count >= perCap { break }
                            u16 += needleU16; off = hit + np.count
                        }
                    }
                    return true
                }) == true {
                    if !local.isEmpty { perChapter.storage[i] = local }; return
                }
                let ns = text as NSString, len = ns.length
                if let re {
                    for m in re.matches(in: text, range: NSRange(location: 0, length: len)) {
                        local.append(Self.makeHit(ch.id, ch.title, ns, m.range, .body)); if local.count >= perCap { break }
                    }
                } else {
                    var pos = 0
                    while pos < len {
                        let r = ns.range(of: query, options: [.caseInsensitive, .literal], range: NSRange(location: pos, length: len - pos))
                        if r.location == NSNotFound { break }
                        local.append(Self.makeHit(ch.id, ch.title, ns, r, .body)); if local.count >= perCap { break }
                        pos = NSMaxRange(r)
                    }
                }
                if !local.isEmpty { perChapter.storage[i] = local }
            }
            for chunk in perChapter.storage where !chunk.isEmpty {
                let rem = limit - out.count; if rem <= 0 { break }; out.append(contentsOf: chunk.prefix(rem))
            }
        }
        let dummy = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        func scanSingle(_ text: String, _ id: UUID, _ title: String, _ kind: SearchHitKind) {
            guard out.count < limit, !text.isEmpty else { return }
            let ns = text as NSString
            let r = re?.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))?.range
                ?? { let x = ns.range(of: query, options: [.caseInsensitive, .literal]); return x.location == NSNotFound ? nil : x }()
            if let r { out.append(kind == .title ? SearchHit(chapterID: id, chapterTitle: title, range: r, context: title, kind: kind) : Self.makeHit(id, title, ns, r, kind)) }
        }
        if scope.titles { for ch in targets { scanSingle(ch.title, ch.id, ch.title, .title) } }
        if scope.notes {
            if scope.onlyChapter == nil && scope.volumeID == nil { scanSingle(notes.data.outline, dummy, "全书大纲", .outline) }
            for v in manifest.volumes where scope.onlyChapter == nil && (scope.volumeID == nil || scope.volumeID == v.id) {
                scanSingle(notes.data.volumeOutlines?[v.id] ?? "", dummy, "卷纲 · \(v.title)", .volumeOutline(v.id))
            }
            for ch in targets { scanSingle(notes.data.synopses[ch.id] ?? "", ch.id, ch.title, .synopsis) }
        }
        if scope.codex && scope.onlyChapter == nil {
            for e in notes.data.codex { scanSingle([e.name, e.aliases ?? "", e.detail, (e.tags ?? []).joined(separator: " ")].joined(separator: " "), dummy, "设定 · \(e.name)", .codex(e.id)) }
        }
        return out
    }

    nonisolated private static func makeHit(_ id: UUID, _ title: String, _ ns: NSString, _ r: NSRange, _ kind: SearchHitKind) -> SearchHit {
        let s = max(0, r.location - 18), e = min(ns.length, r.location + r.length + 18)
        return SearchHit(chapterID: id, chapterTitle: title, range: r, context: ns.substring(with: NSRange(location: s, length: e - s)).replacingOccurrences(of: "\n", with: " "), kind: kind)
    }

    @discardableResult func replaceHit(_ hit: SearchHit, query: String, with replacement: String, regex: Bool) -> Bool {
        guard hit.kind == .body, !query.isEmpty, chapterLoc[hit.chapterID] != nil else { return false }
        flushHandler?(); let text = readChapter(hit.chapterID), ns = text as NSString
        guard hit.range.location >= 0, NSMaxRange(hit.range) <= ns.length else { return false }
        let matched = ns.substring(with: hit.range), newSlice: String
        if regex {
            guard let re = Self.makeRegex(query, regex: true),
                  let m = re.firstMatch(in: matched, range: NSRange(location: 0, length: (matched as NSString).length)),
                  m.range.length == (matched as NSString).length else { return false }
            newSlice = re.replacementString(for: m, in: matched, offset: 0, template: replacement)
        } else {
            guard matched.caseInsensitiveCompare(query) == .orderedSame else { return false }; newSlice = replacement
        }
        snapshot(hit.chapterID, text)
        let updated = ns.replacingCharacters(in: hit.range, with: newSlice)
        writeChapterDirect(hit.chapterID, updated); stats.setCount(hit.chapterID, WordCounter.count(updated), countTowardToday: false); stats.persist(on: io)
        if hit.chapterID == selectedChapterID { reloadToken += 1 }
        return true
    }

    func replaceAll(_ query: String, with replacement: String, regex: Bool, onlyChapter: UUID? = nil, onlyVolume: UUID? = nil) -> Int {
        flushHandler?(); guard !query.isEmpty, let re = Self.makeRegex(query, regex: regex) else { return 0 }
        let template = regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        let targets = onlyChapter.map { chapter($0).map { [$0] } ?? [] }
            ?? onlyVolume.flatMap { vid in manifest.volumes.first { $0.id == vid }?.chapters } ?? flatCache
        let texts = chapterTextsArray(targets, verifyDisk: false)
        let updates = LockedArray<(String, String, Int, Int)?>(repeating: nil, count: targets.count)
        DispatchQueue.concurrentPerform(iterations: targets.count) { i in
            let text = texts[i], r = NSRange(location: 0, length: (text as NSString).length), n = re.numberOfMatches(in: text, range: r)
            guard n > 0 else { return }
            var newText = re.stringByReplacingMatches(in: text, range: r, withTemplate: template); newText.makeContiguousUTF8()
            updates.storage[i] = (text, newText, n, WordCounter.count(newText))
        }
        var total = 0, touchedCurrent = false
        for i in 0..<targets.count {
            guard let (old, newText, n, words) = updates.storage[i] else { continue }
            let ch = targets[i], url = chapterURL(ch.id), cache = textCache
            snapshot(ch.id, old); _ = cache.beginWrite(ch.id, text: newText)
            io.async { try? Data(newText.utf8).write(to: url, options: .atomic); cache.finishWrite(ch.id, stamp: FileStamp.of(url)) }
            stats.setCount(ch.id, words, countTowardToday: false); total += n; if ch.id == selectedChapterID { touchedCurrent = true }
        }
        if total > 0 { stats.persist() }; if touchedCurrent { reloadToken += 1 }; return total
    }

    struct EntityRenameReport: Equatable { var bodyHits = 0, noteHits = 0, codexHits = 0, relationHits = 0; var total: Int { bodyHits + noteHits + codexHits + relationHits } }

    /// 全书联动改名（正文 + 设定库名称/别名/描述/[[互链]] + 总纲/卷纲/章梗概 + 关系备注，正文改动自动留快照）
    @discardableResult
    func renameEntity(from rawOld: String, to rawNew: String, dryRun: Bool = false) -> EntityRenameReport {
        let old = rawOld.trimmingCharacters(in: .whitespacesAndNewlines), new = rawNew.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !old.isEmpty, !new.isEmpty, old != new else { return EntityRenameReport() }
        flushHandler?()
        var rep = EntityRenameReport()
        if dryRun {
            rep.bodyHits = search(old, regex: false, limit: 100_000, scope: SearchScope(body: true)).count
        } else {
            rep.bodyHits = replaceAll(old, with: new, regex: false)
        }
        func countAndSwap(_ s: String) -> (String, Int) {
            guard !s.isEmpty else { return (s, 0) }
            var out = "", count = 0, cur = s.startIndex
            while let r = s.range(of: old, options: .literal, range: cur..<s.endIndex) {
                out += s[cur..<r.lowerBound]; out += new; count += 1; cur = r.upperBound
            }
            if count == 0 { return (s, 0) }
            out += s[cur..<s.endIndex]; return (out, count)
        }
        var d = notes.data
        let (o2, on) = countAndSwap(d.outline); if on > 0 { rep.noteHits += on; d.outline = o2 }
        if var vo = d.volumeOutlines {
            for (k, v) in vo { let (nv, n) = countAndSwap(v); if n > 0 { rep.noteHits += n; vo[k] = nv } }
            d.volumeOutlines = vo
        }
        for (k, v) in d.synopses { let (nv, n) = countAndSwap(v); if n > 0 { rep.noteHits += n; d.synopses[k] = nv } }
        for i in d.codex.indices {
            let (nm, n1) = countAndSwap(d.codex[i].name); if n1 > 0 { rep.codexHits += n1; d.codex[i].name = nm }
            if let a = d.codex[i].aliases { let (na, n2) = countAndSwap(a); if n2 > 0 { rep.codexHits += n2; d.codex[i].aliases = na } }
            let (dt, n3) = countAndSwap(d.codex[i].detail); if n3 > 0 { rep.codexHits += n3; d.codex[i].detail = dt }
            if var evs = d.codex[i].events {
                for j in evs.indices { let (en, n4) = countAndSwap(evs[j].note); if n4 > 0 { rep.codexHits += n4; evs[j].note = en } }
                d.codex[i].events = evs
            }
        }
        if var rels = d.relations {
            for i in rels.indices {
                if let nt = rels[i].note { let (nn, n) = countAndSwap(nt); if n > 0 { rep.relationHits += n; rels[i].note = nn } }
            }
            d.relations = rels
        }
        if !dryRun && (rep.noteHits + rep.codexHits + rep.relationHits > 0) {
            notes.data = d; notes.saveNow()
        }
        return rep
    }

    static func makeRegex(_ query: String, regex: Bool) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: regex ? query : NSRegularExpression.escapedPattern(for: query), options: [.caseInsensitive])
    }

    func jump(to hit: SearchHit) {
        switch hit.kind {
        case .body, .title, .synopsis:
            pendingSelection = hit.kind == .body ? hit.range : nil
            if selectedChapterID == hit.chapterID { reloadToken += 1 } else { selectedChapterID = hit.chapterID }
        case .codex(let eid):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); notes.revealEntryID = eid
        case .outline, .volumeOutline:
            UserDefaults.standard.set(1, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector)
        }
    }
}

@MainActor
final class NotesStore: ObservableObject {
    @Published var data: BookNotes
    @Published var revealEntryID: UUID?
    private let url: URL; private var saveTask: Task<Void, Never>?

    init(url: URL) { self.url = url; data = JSONIO.load(BookNotes.self, from: url) ?? BookNotes() }
    func scheduleSave() { saveTask?.cancel(); saveTask = Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: 600_000_000); if !Task.isCancelled { self?.saveNow() } } }
    func saveNow() { saveTask?.cancel(); JSONIO.save(data, to: url) }
    func synopsisBinding(_ id: UUID) -> Binding<String> { Binding(get: { self.data.synopses[id] ?? "" }, set: { self.data.synopses[id] = $0.isEmpty ? nil : $0; self.scheduleSave() }) }
    func volumeOutlineBinding(_ vid: UUID) -> Binding<String> {
        Binding(get: { self.data.volumeOutlines?[vid] ?? "" }, set: { var d = self.data.volumeOutlines ?? [:]; d[vid] = $0.isEmpty ? nil : $0; self.data.volumeOutlines = d.isEmpty ? nil : d; self.scheduleSave() })
    }
    func findEntry(named raw: String) -> CodexEntry? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !q.isEmpty else { return nil }
        return data.codex.first { CodexMentions.names(of: $0).contains { $0.caseInsensitiveCompare(q) == .orderedSame } }
    }
    @discardableResult func addRelation(from: UUID, to: UUID, label: String, tone: RelationTone = .neutral, directed: Bool = true, chapterID: UUID? = nil, note: String? = nil) -> CodexRelation? {
        let ids = Set(data.codex.map(\.id)); guard from != to, ids.contains(from), ids.contains(to) else { return nil }
        let cl = label.trimmingCharacters(in: .whitespacesAndNewlines), cn = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel = CodexRelation(fromID: from, toID: to, label: cl.isEmpty ? "关联" : cl, tone: tone, directed: directed, chapterID: chapterID, note: (cn?.isEmpty == false) ? cn : nil)
        var arr = data.relations ?? []; arr.append(rel); data.relations = arr; scheduleSave(); return rel
    }
    func updateRelation(_ rel: CodexRelation) {
        let ids = Set(data.codex.map(\.id))
        guard rel.fromID != rel.toID, ids.contains(rel.fromID), ids.contains(rel.toID), var arr = data.relations, let i = arr.firstIndex(where: { $0.id == rel.id }) else { return }
        arr[i] = rel; data.relations = arr; scheduleSave()
    }
    func removeRelation(_ id: UUID) { guard var arr = data.relations else { return }; arr.removeAll { $0.id == id }; data.relations = arr.isEmpty ? nil : arr; scheduleSave() }
    func relations(for eid: UUID) -> [CodexRelation] { (data.relations ?? []).filter { $0.fromID == eid || $0.toID == eid } }
    func deleteCodexEntry(_ id: UUID) {
        data.codex.removeAll { $0.id == id }
        if var arr = data.relations { arr.removeAll { $0.fromID == id || $0.toID == id }; data.relations = arr.isEmpty ? nil : arr }
        scheduleSave()
    }

    // MARK: 灵感碎片箱（Scratchpad）

    var scraps: [StoryScrap] { (data.scraps ?? []).sorted { $0.pinned != $1.pinned ? $0.pinned : $0.createdAt > $1.createdAt } }
    @discardableResult func addScrap(title: String = "", body: String) -> StoryScrap? {
        let b = body.trimmingCharacters(in: .whitespacesAndNewlines); guard !b.isEmpty else { return nil }
        let s = StoryScrap(title: title.trimmingCharacters(in: .whitespacesAndNewlines), body: b)
        var arr = data.scraps ?? []; arr.insert(s, at: 0); data.scraps = arr; scheduleSave(); return s
    }
    func updateScrap(_ scrap: StoryScrap) {
        guard var arr = data.scraps, let i = arr.firstIndex(where: { $0.id == scrap.id }) else { return }
        arr[i] = scrap; data.scraps = arr; scheduleSave()
    }
    func deleteScrap(_ id: UUID) {
        guard var arr = data.scraps else { return }
        arr.removeAll { $0.id == id }; data.scraps = arr.isEmpty ? nil : arr; scheduleSave()
    }
}

@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var total = 0
    @Published private(set) var today = 0
    @Published var currentChapter = 0
    @Published var selectedWords = 0
    @Published private(set) var todaySeconds: Double = 0
    @Published var lastSaved: Date?
    @Published var saveError: String?
    private(set) var counts: [UUID: Int]
    private var daily: [String: Int], dailySeconds: [String: Double], lastEditAt: Date?
    private let url: URL

    init(url: URL) {
        self.url = url; let s = JSONIO.load(BookStats.self, from: url) ?? BookStats()
        counts = s.chapterCounts; daily = s.daily; dailySeconds = s.dailySeconds ?? [:]
        total = counts.values.reduce(0, +); today = daily[DayKey.string()] ?? 0; todaySeconds = dailySeconds[DayKey.string()] ?? 0
    }
    func setCount(_ id: UUID, _ n: Int, countTowardToday: Bool) {
        let old = counts[id] ?? 0; counts[id] = n
        if countTowardToday && n != old {
            let k = DayKey.string(), now = Date(); daily[k, default: 0] += n - old; today = daily[k] ?? 0
            if let last = lastEditAt, now.timeIntervalSince(last) < 120 { dailySeconds[k, default: 0] += now.timeIntervalSince(last) }
            lastEditAt = now; todaySeconds = dailySeconds[k] ?? 0
        }
        total += n - old
    }
    func remove(_ id: UUID) { counts[id] = nil }
    func recalcTotal(validIDs: Set<UUID>) { counts = counts.filter { validIDs.contains($0.key) }; total = counts.values.reduce(0, +); today = daily[DayKey.string()] ?? 0 }
    func recentDays(_ n: Int) -> [(String, Int)] { (0..<n).reversed().map { let k = DayKey.string(Calendar.current.date(byAdding: .day, value: -$0, to: Date()) ?? Date()); return (k, daily[k] ?? 0) } }
    func streakDays(asOf now: Date = Date()) -> Int { Self.computeStreak(daily: daily, asOf: now) }
    nonisolated static func computeStreak(daily: [String: Int], asOf now: Date = Date()) -> Int {
        let cal = Calendar.current; var off = (daily[DayKey.string(now)] ?? 0) > 0 ? 0 : 1, streak = 0
        while let d = cal.date(byAdding: .day, value: -off, to: now), (daily[DayKey.string(d)] ?? 0) > 0 { streak += 1; off += 1 }
        return streak
    }
    func persist() { JSONIO.save(BookStats(chapterCounts: counts, daily: daily, dailySeconds: dailySeconds), to: url) }
    func persist(on queue: DispatchQueue) {
        if let d = try? JSONEncoder.app.encode(BookStats(chapterCounts: counts, daily: daily, dailySeconds: dailySeconds)) { let u = url; queue.async { try? d.write(to: u, options: .atomic) } }
    }
}
