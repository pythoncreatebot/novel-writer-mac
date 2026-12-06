import Darwin
import Foundation
import SwiftUI

/// 文件修改戳（毫秒 mtime + 字节数），用 POSIX stat 读取，单次 ~2μs，用于缓存校验与外部修改检测
struct FileStamp: Equatable, Sendable {
    var mtimeNs: Int64
    var size: Int64

    static func of(_ url: URL) -> FileStamp? {
        var st = stat()
        guard stat(url.path, &st) == 0 else { return nil }
        let ns = Int64(st.st_mtimespec.tv_sec) &* 1_000_000_000 &+ Int64(st.st_mtimespec.tv_nsec)
        return FileStamp(mtimeNs: ns, size: Int64(st.st_size))
    }
}

/// 线程安全内存章节缓存：把 1000+ 章的重复读盘（搜索/体检/出场统计/导出/切章）变成纯内存 O(1) 读取。
/// 不变量：pending[id] > 0 时内存为最新（后台写盘尚未落盘）；pending[id] == 0 时通过 FileStamp 校验磁盘是否被外部修改。
final class ChapterTextCache: @unchecked Sendable {
    private struct Entry {
        var text: String
        var stamp: FileStamp?
    }
    private let lock = NSLock()
    private var entries: [UUID: Entry] = [:]
    private var pending: [UUID: Int] = [:]

    func get(_ id: UUID, url: URL) -> String? {
        lock.lock()
        let e = entries[id]
        let p = pending[id] ?? 0
        lock.unlock()
        guard let e else { return nil }
        if p > 0 { return e.text }
        if let s = e.stamp, FileStamp.of(url) == s { return e.text }
        return nil
    }

    func getUnchecked(_ id: UUID) -> String? {
        lock.lock(); defer { lock.unlock() }
        return entries[id]?.text
    }

    func beginWrite(_ id: UUID, text: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        let gen = (pending[id] ?? 0) + 1
        pending[id] = gen
        entries[id] = Entry(text: text, stamp: entries[id]?.stamp)
        return gen
    }

    func finishWrite(_ id: UUID, stamp: FileStamp?) {
        lock.lock(); defer { lock.unlock() }
        let p = (pending[id] ?? 1) - 1
        if p <= 0 {
            pending[id] = nil
            if var e = entries[id] { e.stamp = stamp; entries[id] = e }
        } else {
            pending[id] = p
        }
    }

    func set(_ id: UUID, text: String, stamp: FileStamp?) {
        lock.lock(); defer { lock.unlock() }
        if (pending[id] ?? 0) == 0 { entries[id] = Entry(text: text, stamp: stamp) }
    }

    func remove(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        entries[id] = nil
        pending[id] = nil
    }

    /// 检测文件是否在磁盘上被外部进程修改（仅当无本应用挂起写盘时触发）
    func externalChange(_ id: UUID, url: URL) -> String? {
        lock.lock()
        let e = entries[id]
        let p = pending[id] ?? 0
        lock.unlock()
        guard p == 0, let e, let oldStamp = e.stamp, let curStamp = FileStamp.of(url), curStamp != oldStamp else {
            return nil
        }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let diskText = String(decoding: data, as: UTF8.self)
        return diskText == e.text ? nil : diskText
    }
}

/// 并发写入容器（消除 Swift 6 Sendable 警告）
final class LockedArray<T>: @unchecked Sendable {
    var storage: [T]
    init(repeating value: T, count: Int) { storage = Array(repeating: value, count: count) }
}

/// 书稿文件夹结构：
///   book.json            卷章结构、章节状态与时间线元数据
///   chapters/<id>.txt    每章正文（纯文本，一段一行）
///   notes.json           总纲、卷纲、章节梗概、设定库、自定义敏感词
///   stats.json           字数缓存、每日字数与写作时长
///   state.json           阅读位置、卷折叠状态、锁定里程碑快照
///   history/<id>/*.txt   章节历史版本（时间梯度保留 + 锁定永不删）
///   trash/               回收站
@MainActor
final class BookStore: ObservableObject {
    let folder: URL
    @Published var manifest: BookManifest {
        didSet {
            rebuildIndex()
            people.schedule()
        }
    }
    @Published var selectedChapterID: UUID?
    /// 参考章节（双栏分屏只读对照）
    @Published var referenceChapterID: UUID?
    @Published var trash: [TrashItem] = []
    /// 磁盘上的章节内容被外部改动（替换、恢复历史）后加一，编辑器据此重载
    @Published var reloadToken = 0 { didSet { people.schedule() } }
    @Published var renamingID: UUID?
    /// 外部修改冲突提醒（多设备云盘同步保护）
    struct ExternalConflict: Identifiable, Equatable {
        var id: UUID { chapterID }
        let chapterID: UUID
        let chapterTitle: String
        let diskText: String
    }
    @Published var externalConflict: ExternalConflict?

    let notes: NotesStore
    let stats: StatsStore
    /// 后台识别正文里的人物（设定库显示后才开始）
    let people = PeopleScanner()
    let textCache = ChapterTextCache()

    /// 编辑器注册：把未保存的内容立即写盘
    var flushHandler: (() -> Void)?
    /// 跳转后要选中的范围（搜索结果）
    var pendingSelection: NSRange?

    /// O(1) 章节定位索引与全局顺序索引
    private var chapterLoc: [UUID: (vi: Int, ci: Int)] = [:]
    private var chapterOrderMap: [UUID: Int] = [:]
    private var flatCache: [ChapterMeta] = []

    /// 界面持久化状态（阅读位置、卷折叠、锁定快照），存于 state.json
    private(set) var bookState: BookState = BookState()
    private var stateSaveTask: Task<Void, Never>?

    private var lastSnapshotAt: [UUID: Date] = [:]
    private let fm = FileManager.default
    nonisolated let io = DispatchQueue(label: "BookStore.io", qos: .userInitiated)

    var chaptersDir: URL { folder.appendingPathComponent("chapters", isDirectory: true) }
    var historyDir: URL { folder.appendingPathComponent("history", isDirectory: true) }
    var trashDir: URL { folder.appendingPathComponent("trash", isDirectory: true) }
    private var manifestURL: URL { folder.appendingPathComponent("book.json") }
    private var trashIndexURL: URL { trashDir.appendingPathComponent("trash.json") }
    private var stateURL: URL { folder.appendingPathComponent("state.json") }

    init(folder: URL, defaultTitle: String) {
        self.folder = folder
        let fm = FileManager.default
        try? fm.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: folder.appendingPathComponent("history"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: folder.appendingPathComponent("trash"), withIntermediateDirectories: true)

        let murl = folder.appendingPathComponent("book.json")
        if let data = try? Data(contentsOf: murl), let m = try? JSONDecoder.app.decode(BookManifest.self, from: data) {
            manifest = m
        } else {
            let first = ChapterMeta(title: "第一章")
            manifest = BookManifest(title: defaultTitle, volumes: [Volume(title: "第一卷", chapters: [first])])
        }
        notes = NotesStore(url: folder.appendingPathComponent("notes.json"))
        stats = StatsStore(url: folder.appendingPathComponent("stats.json"))
        loadState()
        rebuildIndex()

        if let data = try? Data(contentsOf: folder.appendingPathComponent("trash/trash.json")),
           let t = try? JSONDecoder.app.decode([TrashItem].self, from: data) {
            trash = t
        }
        saveManifest()

        // 确保每章都有文件、有字数缓存；没缓存的章节多核并行数字并顺手预热内存缓存
        var missing: [UUID] = []
        for ch in flatCache {
            let url = chapterURL(ch.id)
            if !fm.fileExists(atPath: url.path) { try? Data().write(to: url) }
            if stats.counts[ch.id] == nil { missing.append(ch.id) }
        }
        if !missing.isEmpty {
            let urls = missing.map { chapterURL($0) }
            let box = LockedArray<Int>(repeating: 0, count: urls.count)
            let cache = self.textCache
            let ids = missing
            DispatchQueue.concurrentPerform(iterations: urls.count) { i in
                if let d = try? Data(contentsOf: urls[i]) {
                    let s = String(decoding: d, as: UTF8.self)
                    box.storage[i] = WordCounter.count(s)
                    cache.set(ids[i], text: s, stamp: FileStamp.of(urls[i]))
                }
            }
            for (i, id) in missing.enumerated() { stats.setCount(id, box.storage[i], countTowardToday: false) }
            stats.persist()
        }
        stats.recalcTotal(validIDs: Set(flatCache.map(\.id)))
        people.attach(self)
        selectedChapterID = UserDefaults.standard.string(forKey: lastChapterKey).flatMap(UUID.init(uuidString:))
            .flatMap { id in chapterLoc[id] != nil ? id : nil } ?? flatCache.first?.id
    }

    private var lastChapterKey: String { "lastChapter:" + folder.path }

    private func rebuildIndex() {
        var loc: [UUID: (Int, Int)] = [:]
        var order: [UUID: Int] = [:]
        var flat: [ChapterMeta] = []
        var idx = 0
        for (vi, v) in manifest.volumes.enumerated() {
            for (ci, ch) in v.chapters.enumerated() {
                loc[ch.id] = (vi, ci)
                order[ch.id] = idx
                flat.append(ch)
                idx += 1
            }
        }
        chapterLoc = loc
        chapterOrderMap = order
        flatCache = flat
    }

    // MARK: O(1) 查询

    var allChapters: [ChapterMeta] { flatCache }

    func chapter(_ id: UUID) -> ChapterMeta? {
        guard let p = chapterLoc[id], manifest.volumes.indices.contains(p.vi),
              manifest.volumes[p.vi].chapters.indices.contains(p.ci) else { return nil }
        return manifest.volumes[p.vi].chapters[p.ci]
    }

    func volumeIndex(containing chapterID: UUID) -> Int? { chapterLoc[chapterID]?.vi }

    /// 章节在全书中的 0-based 序号（O(1)）
    func chapterOrder(_ id: UUID) -> Int? { chapterOrderMap[id] }

    func chapterURL(_ id: UUID) -> URL { chaptersDir.appendingPathComponent(id.uuidString + ".txt") }

    /// 存稿统计（标记为“存稿”的章数和总字数）
    var bufferedSummary: (chapters: Int, words: Int) {
        var c = 0, w = 0
        for ch in flatCache where ch.status == .buffered {
            c += 1
            w += stats.counts[ch.id] ?? 0
        }
        return (c, w)
    }

    // MARK: 正文读写与内存缓存

    func readChapter(_ id: UUID) -> String {
        let url = chapterURL(id)
        if let cached = textCache.get(id, url: url) { return cached }
        let (text, stamp): (String, FileStamp?) = io.sync {
            let s = (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            return (s, FileStamp.of(url))
        }
        textCache.set(id, text: text, stamp: stamp)
        return text
    }

    /// 并发加载全书所有章节正文（缓存校验与冷读全部多核并行，300 万字热缓存仅需 ~2ms）
    func allChapterTexts() -> [UUID: String] {
        flushHandler?()
        let chapters = flatCache
        let n = chapters.count
        guard n > 0 else { return [:] }
        let ids = chapters.map(\.id)
        let urls = ids.map { chapterURL($0) }
        let box = LockedArray<String>(repeating: "", count: n)
        let cache = self.textCache
        let needIO = LockedArray<Bool>(repeating: false, count: n)
        DispatchQueue.concurrentPerform(iterations: n) { i in
            if let cached = cache.get(ids[i], url: urls[i]) {
                box.storage[i] = cached
            } else {
                needIO.storage[i] = true
            }
        }
        let misses = (0..<n).filter { needIO.storage[$0] }
        if !misses.isEmpty {
            io.sync {
                DispatchQueue.concurrentPerform(iterations: misses.count) { k in
                    let i = misses[k]
                    let s = (try? Data(contentsOf: urls[i])).map { String(decoding: $0, as: UTF8.self) } ?? ""
                    let st = FileStamp.of(urls[i])
                    box.storage[i] = s
                    cache.set(ids[i], text: s, stamp: st)
                }
            }
        }
        var out = [UUID: String](minimumCapacity: n)
        for i in 0..<n { out[ids[i]] = box.storage[i] }
        return out
    }

    /// 等所有排队的磁盘写入完成（退出、备份前调用）
    func drainIO() {
        persistStateNow()
        io.sync {}
    }

    /// 同步写一章正文（供拆分、合并、排版整理、导入等结构操作调用，保持缓存与磁盘严格一致）
    func writeChapterDirect(_ id: UUID, _ text: String) {
        let url = chapterURL(id)
        _ = textCache.beginWrite(id, text: text)
        io.sync {
            try? Data(text.utf8).write(to: url, options: .atomic)
            textCache.finishWrite(id, stamp: FileStamp.of(url))
        }
    }

    /// 自动保存：主线程更新缓存与字数，写盘放到后台串行队列，打字零阻塞。
    func writeChapter(_ id: UUID, _ text: String, count: Int? = nil) {
        let url = chapterURL(id)
        let stats = self.stats
        let cache = self.textCache
        _ = cache.beginWrite(id, text: text)
        io.async {
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                cache.finishWrite(id, stamp: FileStamp.of(url))
                Task { @MainActor in
                    stats.lastSaved = Date()
                    stats.saveError = nil
                }
            } catch {
                cache.finishWrite(id, stamp: FileStamp.of(url))
                NSLog("保存失败: \(error)")
                let message = "保存失败：\(error.localizedDescription)"
                Task { @MainActor in stats.saveError = message }
            }
        }
        stats.setCount(id, count ?? WordCounter.count(text), countTowardToday: true)
        stats.persist(on: io)
        people.schedule()
        if let last = lastSnapshotAt[id], Date().timeIntervalSince(last) < 600 { return }
        snapshot(id, text)
    }

    /// 检查当前章节是否在磁盘上被外部进程修改（多设备云盘同步保护）
    func checkExternalChange(_ id: UUID) {
        guard externalConflict == nil else { return }
        if let diskText = textCache.externalChange(id, url: chapterURL(id)) {
            externalConflict = ExternalConflict(chapterID: id, chapterTitle: chapter(id)?.title ?? "", diskText: diskText)
        }
    }

    /// 解决外部冲突：useDisk = true 重新加载磁盘版（本地缓存进历史）；false 保留本地并把磁盘版存入历史
    func resolveExternalConflict(useDisk: Bool) {
        guard let c = externalConflict else { return }
        externalConflict = nil
        let local = textCache.getUnchecked(c.chapterID) ?? ""
        if useDisk {
            snapshot(c.chapterID, local)
            textCache.set(c.chapterID, text: c.diskText, stamp: FileStamp.of(chapterURL(c.chapterID)))
            stats.setCount(c.chapterID, WordCounter.count(c.diskText), countTowardToday: false)
            stats.persist(on: io)
            reloadToken += 1
        } else {
            snapshot(c.chapterID, c.diskText)
            writeChapterDirect(c.chapterID, local)
        }
    }

    func rememberSelection() {
        if let id = selectedChapterID { UserDefaults.standard.set(id.uuidString, forKey: lastChapterKey) }
    }

    // MARK: 界面持久化状态（state.json：阅读位置、卷折叠、锁定里程碑）

    struct ChapterPosition: Equatable {
        var selection: NSRange
        var topChar: Int
    }

    private var legacyPositionsKey: String { "positions:" + folder.path }

    private func loadState() {
        if let d = try? Data(contentsOf: stateURL), let s = try? JSONDecoder.app.decode(BookState.self, from: d) {
            bookState = s
            return
        }
        // 兼容旧版：从 UserDefaults 迁移阅读位置
        let raw = UserDefaults.standard.dictionary(forKey: legacyPositionsKey) as? [String: [Int]] ?? [:]
        var pos: [UUID: BookState.Pos] = [:]
        for (k, v) in raw where v.count == 3 {
            if let id = UUID(uuidString: k) { pos[id] = .init(location: v[0], length: v[1], topChar: v[2]) }
        }
        bookState = BookState(positions: pos)
    }

    private func scheduleStateSave() {
        stateSaveTask?.cancel()
        stateSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.persistStateAsync()
        }
    }

    private func persistStateAsync() {
        stateSaveTask?.cancel()
        guard let d = try? JSONEncoder.app.encode(bookState) else { return }
        let u = stateURL
        io.async { try? d.write(to: u, options: .atomic) }
    }

    func persistStateNow() {
        stateSaveTask?.cancel()
        guard let d = try? JSONEncoder.app.encode(bookState) else { return }
        let u = stateURL
        io.sync { try? d.write(to: u, options: .atomic) }
    }

    func position(_ id: UUID) -> ChapterPosition? {
        bookState.positions[id].map { ChapterPosition(selection: NSRange(location: $0.location, length: $0.length), topChar: $0.topChar) }
    }

    func setPosition(_ pos: ChapterPosition, for id: UUID) {
        let p = BookState.Pos(location: pos.selection.location, length: pos.selection.length, topChar: pos.topChar)
        guard bookState.positions[id] != p else { return }
        bookState.positions[id] = p
        let valid = Set(chapterLoc.keys)
        if bookState.positions.count > valid.count {
            bookState.positions = bookState.positions.filter { valid.contains($0.key) }
        }
        persistStateNow()
    }

    var collapsedVolumes: Set<UUID> {
        get { Set(bookState.collapsedVolumes) }
        set {
            let sorted = newValue.sorted { $0.uuidString < $1.uuidString }
            guard bookState.collapsedVolumes != sorted else { return }
            bookState.collapsedVolumes = sorted
            persistStateNow()
        }
    }

    // MARK: 关系图节点位置持久化

    var graphPositions: [UUID: GraphPoint] { bookState.graphPositions ?? [:] }

    func setGraphPosition(_ pt: GraphPoint, for id: UUID) {
        guard pt.x.isFinite && pt.y.isFinite else { return }
        var map = bookState.graphPositions ?? [:]
        map[id] = pt
        bookState.graphPositions = map
        scheduleStateSave()
    }

    func setGraphPositions(_ map: [UUID: GraphPoint]) {
        let valid = map.filter { $0.value.x.isFinite && $0.value.y.isFinite }
        bookState.graphPositions = valid.isEmpty ? nil : valid
        persistStateNow()
    }

    func pruneGraphPositions(validIDs: Set<UUID>) {
        guard let map = bookState.graphPositions else { return }
        let kept = map.filter { validIDs.contains($0.key) }
        if kept.count != map.count {
            bookState.graphPositions = kept.isEmpty ? nil : kept
            scheduleStateSave()
        }
    }

    // MARK: 历史版本（时间梯度清理 + 锁定里程碑永不淘汰）

    struct Snapshot: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let date: Date
    }

    func snapshotKey(_ chapterID: UUID, _ snap: Snapshot) -> String {
        chapterID.uuidString + "/" + snap.url.lastPathComponent
    }

    func snapshotLabel(_ snap: Snapshot, for chapterID: UUID) -> String? {
        bookState.pinnedSnapshots[snapshotKey(chapterID, snap)]
    }

    func pinSnapshot(_ snap: Snapshot, for chapterID: UUID, label: String) {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        bookState.pinnedSnapshots[snapshotKey(chapterID, snap)] = clean.isEmpty ? "里程碑" : clean
        persistStateAsync()
        objectWillChange.send()
    }

    func unpinSnapshot(_ snap: Snapshot, for chapterID: UUID) {
        bookState.pinnedSnapshots[snapshotKey(chapterID, snap)] = nil
        persistStateAsync()
        objectWillChange.send()
    }

    func snapshots(_ id: UUID) -> [Snapshot] {
        let dir = historyDir.appendingPathComponent(id.uuidString)
        return io.sync { Self.listSnapshots(dir) }
    }

    nonisolated private static func listSnapshots(_ dir: URL) -> [Snapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return files.compactMap { name -> Snapshot? in
            let url = dir.appendingPathComponent(name)
            guard url.pathExtension == "txt", let ms = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            return Snapshot(url: url, date: Date(timeIntervalSince1970: ms / 1000))
        }.sorted { $0.date > $1.date }
    }

    /// 历史版本分层保留规则（纯函数，便于属性测试验证不变量）：
    /// - 锁定里程碑全部保留；
    /// - 未锁定：7 天内全留；7–30 天每天留最新 1 份；30 天以上每周留最新 1 份；未锁定总数最多 100 份。
    nonisolated static func snapshotsToKeep(_ snaps: [Snapshot], pinnedNames: Set<String>, now: Date = Date(), cap: Int = 100) -> Set<URL> {
        let ordered = snaps.sorted { $0.date > $1.date }
        var keep = Set<URL>()
        var unpinned: [Snapshot] = []
        for s in ordered {
            if pinnedNames.contains(s.url.lastPathComponent) {
                keep.insert(s.url)
            } else {
                unpinned.append(s)
            }
        }
        let cal = Calendar(identifier: .iso8601)
        let sevenDays: TimeInterval = 7 * 86400
        let thirtyDays: TimeInterval = 30 * 86400
        var seenDays = Set<String>()
        var seenWeeks = Set<String>()
        var keptUnpinned = 0
        for s in unpinned {
            guard keptUnpinned < cap else { break }
            let age = now.timeIntervalSince(s.date)
            if age <= sevenDays {
                keep.insert(s.url); keptUnpinned += 1
            } else if age <= thirtyDays {
                let comps = cal.dateComponents([.year, .month, .day], from: s.date)
                let k = "\(comps.year ?? 0)-\(comps.month ?? 0)-\(comps.day ?? 0)"
                if seenDays.insert(k).inserted { keep.insert(s.url); keptUnpinned += 1 }
            } else {
                let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: s.date)
                let k = "\(comps.yearForWeekOfYear ?? 0)-W\(comps.weekOfYear ?? 0)"
                if seenWeeks.insert(k).inserted { keep.insert(s.url); keptUnpinned += 1 }
            }
        }
        return keep
    }

    /// 内容与最近一个版本不同才保存；按分层策略清理旧版本，绝不删锁定里程碑
    func snapshot(_ id: UUID, _ text: String) {
        lastSnapshotAt[id] = Date()
        let dir = historyDir.appendingPathComponent(id.uuidString)
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let prefix = id.uuidString + "/"
        let pinned = Set(bookState.pinnedSnapshots.keys.compactMap { $0.hasPrefix(prefix) ? String($0.dropFirst(prefix.count)) : nil })
        io.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var existing = Self.listSnapshots(dir)
            if let latest = existing.first, let old = try? Data(contentsOf: latest.url), old == Data(text.utf8) { return }
            if text.isEmpty && existing.isEmpty { return }
            var ms = stamp
            if let latest = existing.first, let last = Int(latest.url.deletingPathExtension().lastPathComponent), last >= ms { ms = last + 1 }
            let newURL = dir.appendingPathComponent("\(ms).txt")
            try? Data(text.utf8).write(to: newURL, options: .atomic)
            existing.insert(Snapshot(url: newURL, date: Date(timeIntervalSince1970: Double(ms) / 1000)), at: 0)
            let keep = Self.snapshotsToKeep(existing, pinnedNames: pinned, now: Date())
            for old in existing where !keep.contains(old.url) { try? fm.removeItem(at: old.url) }
        }
    }

    /// 手动创建带备注的锁定里程碑快照
    @discardableResult
    func createMilestone(_ id: UUID, label: String) -> Snapshot? {
        flushHandler?()
        let text = readChapter(id)
        let dir = historyDir.appendingPathComponent(id.uuidString)
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let created: Snapshot = io.sync {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let existing = Self.listSnapshots(dir)
            if let latest = existing.first, let old = try? Data(contentsOf: latest.url), old == Data(text.utf8) {
                return latest
            }
            var ms = stamp
            if let latest = existing.first, let last = Int(latest.url.deletingPathExtension().lastPathComponent), last >= ms { ms = last + 1 }
            let newURL = dir.appendingPathComponent("\(ms).txt")
            try? Data(text.utf8).write(to: newURL, options: .atomic)
            return Snapshot(url: newURL, date: Date(timeIntervalSince1970: Double(ms) / 1000))
        }
        pinSnapshot(created, for: id, label: label)
        return created
    }

    func restore(_ snap: Snapshot, to id: UUID) {
        flushHandler?()
        snapshot(id, readChapter(id))
        let text: String = io.sync { (try? String(contentsOf: snap.url, encoding: .utf8)) ?? "" }
        writeChapterDirect(id, text)
        stats.setCount(id, WordCounter.count(text), countTowardToday: false)
        stats.persist()
        reloadToken += 1
    }

    // MARK: 结构操作

    func saveManifest() {
        guard let data = try? JSONEncoder.app.encode(manifest) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    func nextChapterTitle() -> String { "第" + ChineseNumber.from(flatCache.count + 1) + "章" }

    @discardableResult
    func addChapter(inVolume volumeID: UUID? = nil) -> UUID {
        let ch = ChapterMeta(title: nextChapterTitle())
        writeChapterDirect(ch.id, "")
        stats.setCount(ch.id, 0, countTowardToday: false)
        if let vid = volumeID, let vi = manifest.volumes.firstIndex(where: { $0.id == vid }) {
            manifest.volumes[vi].chapters.append(ch)
        } else if let cur = selectedChapterID, let p = chapterLoc[cur] {
            manifest.volumes[p.vi].chapters.insert(ch, at: p.ci + 1)
        } else if manifest.volumes.isEmpty {
            manifest.volumes.append(Volume(title: "第一卷", chapters: [ch]))
        } else {
            manifest.volumes[manifest.volumes.count - 1].chapters.append(ch)
        }
        let suggested = suggestedTitle(for: ch.id)
        if suggested != ch.title, let p = chapterLoc[ch.id] {
            manifest.volumes[p.vi].chapters[p.ci].title = suggested
        }
        saveManifest()
        selectedChapterID = ch.id
        renamingID = ch.id
        return ch.id
    }

    func addVolume() {
        let v = Volume(title: "第" + ChineseNumber.from(manifest.volumes.count + 1) + "卷")
        manifest.volumes.append(v)
        saveManifest()
        addChapter(inVolume: v.id)
        renamingID = v.id
    }

    func rename(_ id: UUID, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let p = chapterLoc[id] {
            manifest.volumes[p.vi].chapters[p.ci].title = t
            saveManifest()
            return
        }
        if let vi = manifest.volumes.firstIndex(where: { $0.id == id }) {
            manifest.volumes[vi].title = t
            saveManifest()
        }
    }

    func setStatus(_ id: UUID, _ status: ChapterStatus) {
        guard let p = chapterLoc[id] else { return }
        manifest.volumes[p.vi].chapters[p.ci].status = status
        saveManifest()
    }

    func setChapterMeta(_ id: UUID, storyTime: String?, storyPlace: String?, pov: String?) {
        guard let p = chapterLoc[id] else { return }
        func norm(_ s: String?) -> String? {
            guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return s
        }
        manifest.volumes[p.vi].chapters[p.ci].storyTime = norm(storyTime)
        manifest.volumes[p.vi].chapters[p.ci].storyPlace = norm(storyPlace)
        manifest.volumes[p.vi].chapters[p.ci].pov = norm(pov)
        saveManifest()
    }

    func moveChapter(_ id: UUID, toVolume volumeID: UUID) {
        guard let p = chapterLoc[id],
              let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }), p.vi != to else { return }
        let ch = manifest.volumes[p.vi].chapters.remove(at: p.ci)
        manifest.volumes[to].chapters.append(ch)
        saveManifest()
    }

    /// 拖动到另一卷的指定位置
    func insertChapter(_ id: UUID, intoVolume volumeID: UUID, at index: Int) {
        guard let p = chapterLoc[id] else { return }
        let ch = manifest.volumes[p.vi].chapters.remove(at: p.ci)
        guard let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }) else {
            manifest.volumes[p.vi].chapters.insert(ch, at: p.ci); return
        }
        var idx = index
        if p.vi == to && p.ci < index { idx -= 1 }
        idx = max(0, min(idx, manifest.volumes[to].chapters.count))
        manifest.volumes[to].chapters.insert(ch, at: idx)
        saveManifest()
    }

    func moveVolume(_ id: UUID, by offset: Int) {
        guard let i = manifest.volumes.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard j >= 0, j < manifest.volumes.count else { return }
        manifest.volumes.swapAt(i, j)
        saveManifest()
    }

    // MARK: 回收站

    func deleteChapter(_ id: UUID) {
        flushHandler?()
        guard let p = chapterLoc[id] else { return }
        let vol = manifest.volumes[p.vi]
        let ch = vol.chapters[p.ci]
        let wasSelected = selectedChapterID == id
        if referenceChapterID == id { referenceChapterID = nil }
        if wasSelected {
            let idx = chapterOrderMap[id] ?? 0
            selectedChapterID = flatCache.indices.contains(idx + 1) ? flatCache[idx + 1].id : (idx > 0 ? flatCache[idx - 1].id : nil)
        }
        manifest.volumes[p.vi].chapters.remove(at: p.ci)
        drainIO()
        textCache.remove(id)
        try? fm.moveItem(at: chapterURL(id), to: trashDir.appendingPathComponent(id.uuidString + ".txt"))
        trash.insert(TrashItem(chapter: ch, volumeID: vol.id, volumeTitle: vol.title, deletedAt: Date(),
                               synopsis: notes.data.synopses[id] ?? ""), at: 0)
        stats.remove(id)
        stats.recalcTotal(validIDs: Set(chapterLoc.keys))
        stats.persist()
        saveManifest()
        saveTrash()
    }

    func deleteVolume(_ id: UUID) {
        guard let vi = manifest.volumes.firstIndex(where: { $0.id == id }) else { return }
        for ch in manifest.volumes[vi].chapters { deleteChapter(ch.id) }
        if let vi = manifest.volumes.firstIndex(where: { $0.id == id }) { manifest.volumes.remove(at: vi) }
        saveManifest()
    }

    func restoreFromTrash(_ item: TrashItem) {
        let src = trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt")
        try? fm.moveItem(at: src, to: chapterURL(item.chapter.id))
        textCache.remove(item.chapter.id)
        if let vi = manifest.volumes.firstIndex(where: { $0.id == item.volumeID }) {
            manifest.volumes[vi].chapters.append(item.chapter)
        } else {
            manifest.volumes.append(Volume(id: item.volumeID, title: item.volumeTitle, chapters: [item.chapter]))
        }
        trash.removeAll { $0.id == item.id }
        stats.setCount(item.chapter.id, WordCounter.count(readChapter(item.chapter.id)), countTowardToday: false)
        stats.recalcTotal(validIDs: Set(chapterLoc.keys))
        stats.persist()
        saveManifest()
        saveTrash()
        selectedChapterID = item.chapter.id
    }

    func purge(_ item: TrashItem) {
        drainIO()
        textCache.remove(item.chapter.id)
        try? fm.removeItem(at: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"))
        try? fm.removeItem(at: historyDir.appendingPathComponent(item.chapter.id.uuidString))
        let prefix = item.chapter.id.uuidString + "/"
        bookState.pinnedSnapshots = bookState.pinnedSnapshots.filter { !$0.key.hasPrefix(prefix) }
        scheduleStateSave()
        trash.removeAll { $0.id == item.id }
        saveTrash()
    }

    func emptyTrash() { for item in trash { purge(item) } }

    func trashText(_ item: TrashItem) -> String {
        (try? String(contentsOf: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"), encoding: .utf8)) ?? ""
    }

    private func saveTrash() {
        guard let data = try? JSONEncoder.app.encode(trash) else { return }
        try? data.write(to: trashIndexURL, options: .atomic)
    }

    // MARK: 极速全书搜索与替换（多核并发 + 内存缓存 + 非正则零正则开销 + 逐条/多范围）

    enum SearchHitKind: Hashable, Sendable {
        case body
        case title
        case synopsis
        case outline
        case volumeOutline(UUID)
        case codex(UUID)

        var badge: String? {
            switch self {
            case .body: return nil
            case .title: return "章名"
            case .synopsis: return "梗概"
            case .outline: return "总纲"
            case .volumeOutline: return "卷纲"
            case .codex: return "设定"
            }
        }
    }

    struct SearchScope: Equatable {
        var body = true
        var titles = false
        var notes = false
        var codex = false
        var volumeID: UUID? = nil
        var onlyChapter: UUID? = nil
    }

    struct SearchHit: Identifiable, Hashable, Sendable {
        let id = UUID()
        let chapterID: UUID
        let chapterTitle: String
        let range: NSRange
        let context: String
        var kind: SearchHitKind = .body
    }

    func search(_ query: String, regex: Bool, limit: Int = 2000, scope: SearchScope = SearchScope()) -> [SearchHit] {
        flushHandler?()
        guard !query.isEmpty else { return [] }
        let re = regex ? Self.makeRegex(query, regex: true) : nil
        if regex && re == nil { return [] }

        let targetChapters: [ChapterMeta]
        if let only = scope.onlyChapter {
            targetChapters = chapter(only).map { [$0] } ?? []
        } else if let vid = scope.volumeID, let vol = manifest.volumes.first(where: { $0.id == vid }) {
            targetChapters = vol.chapters
        } else {
            targetChapters = flatCache
        }

        var out: [SearchHit] = []

        if scope.body, !targetChapters.isEmpty {
            let texts = allChapterTexts()
            let chTexts = targetChapters.map { texts[$0.id] ?? "" }
            let perChapter = LockedArray<[SearchHit]>(repeating: [], count: targetChapters.count)
            let q = query
            let perCap = max(limit, 1)
            // 中文/无大小写差异的字面搜索：用 C memmem 在 UTF-8 字节上先做 O(N) 极速过滤，无命中章零 NSString 桥接！
            let caseInvariant = !regex && q.unicodeScalars.allSatisfy { s in
                let lo = s.properties.lowercaseMapping
                let up = s.properties.uppercaseMapping
                return lo == up && lo == String(s)
            }
            let needleBytes = caseInvariant ? Array(q.utf8) : []

            DispatchQueue.concurrentPerform(iterations: targetChapters.count) { i in
                let ch = targetChapters[i]
                let text = chTexts[i]
                guard !text.isEmpty else { return }
                if caseInvariant, !needleBytes.isEmpty {
                    let hasHit: Bool = text.utf8.withContiguousStorageIfAvailable { hay in
                        guard hay.count >= needleBytes.count else { return false }
                        return needleBytes.withUnsafeBytes { np in
                            memmem(hay.baseAddress, hay.count, np.baseAddress, np.count) != nil
                        }
                    } ?? true
                    if !hasHit { return }
                }
                let ns = text as NSString
                let len = ns.length
                var local: [SearchHit] = []
                if let re {
                    for m in re.matches(in: text, range: NSRange(location: 0, length: len)) {
                        local.append(Self.makeHit(ch.id, ch.title, ns, m.range, .body))
                        if local.count >= perCap { break }
                    }
                } else {
                    var pos = 0
                    while pos < len {
                        let r = ns.range(of: q, options: [.caseInsensitive, .literal], range: NSRange(location: pos, length: len - pos))
                        if r.location == NSNotFound { break }
                        local.append(Self.makeHit(ch.id, ch.title, ns, r, .body))
                        if local.count >= perCap { break }
                        pos = NSMaxRange(r)
                    }
                }
                if !local.isEmpty { perChapter.storage[i] = local }
            }
            for chunk in perChapter.storage where !chunk.isEmpty {
                let remain = limit - out.count
                if remain <= 0 { break }
                out.append(contentsOf: chunk.prefix(remain))
            }
        }

        if scope.titles && out.count < limit {
            for ch in targetChapters {
                let ns = ch.title as NSString
                if let r = Self.firstMatchRange(in: ch.title, ns: ns, query: query, regex: re) {
                    out.append(SearchHit(chapterID: ch.id, chapterTitle: ch.title, range: r, context: ch.title, kind: .title))
                    if out.count >= limit { break }
                }
            }
        }

        if scope.notes && out.count < limit {
            let dummyID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
            if scope.onlyChapter == nil && scope.volumeID == nil, !notes.data.outline.isEmpty {
                let ns = notes.data.outline as NSString
                if let r = Self.firstMatchRange(in: notes.data.outline, ns: ns, query: query, regex: re) {
                    out.append(Self.makeHit(dummyID, "全书大纲", ns, r, .outline))
                }
            }
            for v in manifest.volumes where scope.onlyChapter == nil && (scope.volumeID == nil || scope.volumeID == v.id) {
                guard let vo = notes.data.volumeOutlines?[v.id], !vo.isEmpty else { continue }
                let ns = vo as NSString
                if let r = Self.firstMatchRange(in: vo, ns: ns, query: query, regex: re) {
                    out.append(Self.makeHit(dummyID, "卷纲 · \(v.title)", ns, r, .volumeOutline(v.id)))
                    if out.count >= limit { break }
                }
            }
            for ch in targetChapters where out.count < limit {
                guard let syn = notes.data.synopses[ch.id], !syn.isEmpty else { continue }
                let ns = syn as NSString
                if let r = Self.firstMatchRange(in: syn, ns: ns, query: query, regex: re) {
                    out.append(Self.makeHit(ch.id, ch.title, ns, r, .synopsis))
                }
            }
        }

        if scope.codex && scope.onlyChapter == nil && out.count < limit {
            let dummyID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
            for e in notes.data.codex {
                let joined = [e.name, e.aliases ?? "", e.detail, (e.tags ?? []).joined(separator: " ")].joined(separator: " ")
                let ns = joined as NSString
                if let r = Self.firstMatchRange(in: joined, ns: ns, query: query, regex: re) {
                    out.append(Self.makeHit(dummyID, "设定 · \(e.name)", ns, r, .codex(e.id)))
                    if out.count >= limit { break }
                }
            }
        }

        return out
    }

    nonisolated private static func firstMatchRange(in text: String, ns: NSString, query: String, regex: NSRegularExpression?) -> NSRange? {
        if let regex {
            return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))?.range
        }
        let r = ns.range(of: query, options: [.caseInsensitive, .literal])
        return r.location == NSNotFound ? nil : r
    }

    nonisolated private static func makeHit(_ id: UUID, _ title: String, _ ns: NSString, _ r: NSRange, _ kind: SearchHitKind) -> SearchHit {
        let start = max(0, r.location - 18)
        let end = min(ns.length, r.location + r.length + 18)
        let ctx = ns.substring(with: NSRange(location: start, length: end - start)).replacingOccurrences(of: "\n", with: " ")
        return SearchHit(chapterID: id, chapterTitle: title, range: r, context: ctx, kind: kind)
    }

    /// 替换单条正文命中（替换前自动留历史版本）
    @discardableResult
    func replaceHit(_ hit: SearchHit, query: String, with replacement: String, regex: Bool) -> Bool {
        guard hit.kind == .body, !query.isEmpty, chapterLoc[hit.chapterID] != nil else { return false }
        flushHandler?()
        let text = readChapter(hit.chapterID)
        let ns = text as NSString
        guard hit.range.location >= 0, NSMaxRange(hit.range) <= ns.length else { return false }
        let matched = ns.substring(with: hit.range)
        let newSlice: String
        if regex {
            guard let re = Self.makeRegex(query, regex: true),
                  let m = re.firstMatch(in: matched, range: NSRange(location: 0, length: (matched as NSString).length)),
                  m.range.length == (matched as NSString).length else { return false }
            newSlice = re.replacementString(for: m, in: matched, offset: 0, template: replacement)
        } else {
            guard matched.caseInsensitiveCompare(query) == .orderedSame else { return false }
            newSlice = replacement
        }
        snapshot(hit.chapterID, text)
        let updated = ns.replacingCharacters(in: hit.range, with: newSlice)
        writeChapterDirect(hit.chapterID, updated)
        stats.setCount(hit.chapterID, WordCounter.count(updated), countTowardToday: false)
        stats.persist(on: io)
        if hit.chapterID == selectedChapterID { reloadToken += 1 }
        return true
    }

    /// 全书/指定卷/单章替换，返回替换次数。替换前给每个受影响的章节留历史版本。
    func replaceAll(_ query: String, with replacement: String, regex: Bool,
                    onlyChapter: UUID? = nil, onlyVolume: UUID? = nil) -> Int {
        flushHandler?()
        guard !query.isEmpty, let re = Self.makeRegex(query, regex: regex) else { return 0 }
        let template = regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        let targets: [ChapterMeta]
        if let onlyChapter {
            targets = chapter(onlyChapter).map { [$0] } ?? []
        } else if let onlyVolume, let v = manifest.volumes.first(where: { $0.id == onlyVolume }) {
            targets = v.chapters
        } else {
            targets = flatCache
        }
        let textsMap = allChapterTexts()
        var total = 0
        var touchedCurrent = false
        for ch in targets {
            let text = textsMap[ch.id] ?? ""
            let range = NSRange(location: 0, length: (text as NSString).length)
            let n = re.numberOfMatches(in: text, range: range)
            guard n > 0 else { continue }
            snapshot(ch.id, text)
            let newText = re.stringByReplacingMatches(in: text, range: range, withTemplate: template)
            let url = chapterURL(ch.id)
            let cache = self.textCache
            _ = cache.beginWrite(ch.id, text: newText)
            io.async {
                try? Data(newText.utf8).write(to: url, options: .atomic)
                cache.finishWrite(ch.id, stamp: FileStamp.of(url))
            }
            stats.setCount(ch.id, WordCounter.count(newText), countTowardToday: false)
            total += n
            if ch.id == selectedChapterID { touchedCurrent = true }
        }
        stats.persist()
        if touchedCurrent { reloadToken += 1 }
        return total
    }

    static func makeRegex(_ query: String, regex: Bool) -> NSRegularExpression? {
        let pattern = regex ? query : NSRegularExpression.escapedPattern(for: query)
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    func jump(to hit: SearchHit) {
        switch hit.kind {
        case .body, .title, .synopsis:
            pendingSelection = hit.kind == .body ? hit.range : nil
            if selectedChapterID == hit.chapterID {
                reloadToken += 1
            } else {
                selectedChapterID = hit.chapterID
            }
        case .codex(let entryID):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
            UserDefaults.standard.set(true, forKey: Pref.showInspector)
            notes.revealEntryID = entryID
        case .outline, .volumeOutline:
            UserDefaults.standard.set(1, forKey: Pref.inspectorTab)
            UserDefaults.standard.set(true, forKey: Pref.showInspector)
        }
    }
}

// MARK: - 设定库 / 大纲

@MainActor
final class NotesStore: ObservableObject {
    @Published var data: BookNotes
    /// 让资料栏打开某个设定条目（设为条目 id，资料栏处理后清空）
    @Published var revealEntryID: UUID?
    private let url: URL
    private var saveTask: Task<Void, Never>?

    init(url: URL) {
        self.url = url
        if let d = try? Data(contentsOf: url), let n = try? JSONDecoder.app.decode(BookNotes.self, from: d) {
            data = n
        } else {
            data = BookNotes()
        }
    }

    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        saveTask?.cancel()
        guard let d = try? JSONEncoder.app.encode(data) else { return }
        try? d.write(to: url, options: .atomic)
    }

    func synopsisBinding(_ id: UUID) -> Binding<String> {
        Binding(get: { self.data.synopses[id] ?? "" },
                set: { self.data.synopses[id] = $0.isEmpty ? nil : $0; self.scheduleSave() })
    }

    func volumeOutlineBinding(_ volumeID: UUID) -> Binding<String> {
        Binding(get: { self.data.volumeOutlines?[volumeID] ?? "" },
                set: {
                    var dict = self.data.volumeOutlines ?? [:]
                    dict[volumeID] = $0.isEmpty ? nil : $0
                    self.data.volumeOutlines = dict.isEmpty ? nil : dict
                    self.scheduleSave()
                })
    }

    /// 根据名字或别名查找设定条目（供正文右键“查设定”和 [[互链]] 使用）
    func findEntry(named raw: String) -> CodexEntry? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return nil }
        return data.codex.first { e in CodexMentions.names(of: e).contains { $0.caseInsensitiveCompare(q) == .orderedSame } }
    }

    // MARK: 关系图谱增删（强制不变量：无自环、无悬空边）

    @discardableResult
    func addRelation(from: UUID, to: UUID, label: String, tone: RelationTone = .neutral,
                     directed: Bool = true, chapterID: UUID? = nil, note: String? = nil) -> CodexRelation? {
        guard from != to else { return nil }
        let ids = Set(data.codex.map(\.id))
        guard ids.contains(from), ids.contains(to) else { return nil }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rel = CodexRelation(fromID: from, toID: to,
                                label: cleanLabel.isEmpty ? "关联" : cleanLabel,
                                tone: tone, directed: directed, chapterID: chapterID,
                                note: (cleanNote?.isEmpty == false) ? cleanNote : nil)
        var arr = data.relations ?? []
        arr.append(rel)
        data.relations = arr
        scheduleSave()
        return rel
    }

    func updateRelation(_ rel: CodexRelation) {
        guard rel.fromID != rel.toID, var arr = data.relations,
              let i = arr.firstIndex(where: { $0.id == rel.id }) else { return }
        let ids = Set(data.codex.map(\.id))
        guard ids.contains(rel.fromID), ids.contains(rel.toID) else { return }
        arr[i] = rel
        data.relations = arr
        scheduleSave()
    }

    func removeRelation(_ id: UUID) {
        guard var arr = data.relations else { return }
        arr.removeAll { $0.id == id }
        data.relations = arr.isEmpty ? nil : arr
        scheduleSave()
    }

    func relations(for entryID: UUID) -> [CodexRelation] {
        (data.relations ?? []).filter { $0.fromID == entryID || $0.toID == entryID }
    }

    /// 删除设定条目并级联清理所有指向它的关系边（消除悬空边）
    func deleteCodexEntry(_ id: UUID) {
        data.codex.removeAll { $0.id == id }
        if var arr = data.relations {
            arr.removeAll { $0.fromID == id || $0.toID == id }
            data.relations = arr.isEmpty ? nil : arr
        }
        scheduleSave()
    }
}

// MARK: - 字数统计

@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var total = 0
    @Published private(set) var today = 0
    /// 编辑器里当前章节的实时字数
    @Published var currentChapter = 0
    /// 编辑器当前选中文字的字数（无选中时为 0）
    @Published var selectedWords = 0
    /// 今日写作时长（秒）
    @Published private(set) var todaySeconds: Double = 0
    /// 最近一次成功写盘的时间；写盘失败时 saveError 不为空
    @Published var lastSaved: Date?
    @Published var saveError: String?

    private(set) var counts: [UUID: Int]
    private var daily: [String: Int]
    private var dailySeconds: [String: Double]
    private var lastEditAt: Date?
    private let url: URL

    init(url: URL) {
        self.url = url
        let s = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.app.decode(BookStats.self, from: $0) } ?? BookStats()
        counts = s.chapterCounts
        daily = s.daily
        dailySeconds = s.dailySeconds ?? [:]
        total = counts.values.reduce(0, +)
        today = daily[DayKey.string()] ?? 0
        todaySeconds = dailySeconds[DayKey.string()] ?? 0
    }

    func setCount(_ id: UUID, _ n: Int, countTowardToday: Bool) {
        let old = counts[id] ?? 0
        counts[id] = n
        if countTowardToday && n != old {
            let key = DayKey.string()
            daily[key, default: 0] += n - old
            today = daily[key] ?? 0
            let now = Date()
            if let last = lastEditAt, now.timeIntervalSince(last) < 120 {
                dailySeconds[key, default: 0] += now.timeIntervalSince(last)
            }
            lastEditAt = now
            todaySeconds = dailySeconds[key] ?? 0
        }
        total += n - old
    }

    func remove(_ id: UUID) { counts[id] = nil }

    func recalcTotal(validIDs: Set<UUID>) {
        counts = counts.filter { validIDs.contains($0.key) }
        total = counts.values.reduce(0, +)
        today = daily[DayKey.string()] ?? 0
    }

    /// 最近 n 天（含今天），旧到新
    func recentDays(_ n: Int) -> [(String, Int)] {
        (0..<n).reversed().map { offset in
            let d = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) ?? Date()
            let k = DayKey.string(d)
            return (k, daily[k] ?? 0)
        }
    }

    /// 连续写作天数（今天有写从今天算起；今天还没写但昨天有写，从昨天算起）
    func streakDays(asOf now: Date = Date()) -> Int {
        Self.computeStreak(daily: daily, asOf: now)
    }

    nonisolated static func computeStreak(daily: [String: Int], asOf now: Date = Date()) -> Int {
        let cal = Calendar.current
        var offset = (daily[DayKey.string(now)] ?? 0) > 0 ? 0 : 1
        var streak = 0
        while true {
            guard let d = cal.date(byAdding: .day, value: -offset, to: now) else { break }
            if (daily[DayKey.string(d)] ?? 0) > 0 { streak += 1; offset += 1 } else { break }
        }
        return streak
    }

    func persist() {
        let s = BookStats(chapterCounts: counts, daily: daily, dailySeconds: dailySeconds)
        guard let d = try? JSONEncoder.app.encode(s) else { return }
        try? d.write(to: url, options: .atomic)
    }

    func persist(on queue: DispatchQueue) {
        let s = BookStats(chapterCounts: counts, daily: daily, dailySeconds: dailySeconds)
        guard let d = try? JSONEncoder.app.encode(s) else { return }
        let url = self.url
        queue.async { try? d.write(to: url, options: .atomic) }
    }
}

extension JSONEncoder {
    static var app: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var app: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
