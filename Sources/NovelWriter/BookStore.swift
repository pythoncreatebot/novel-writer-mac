import Foundation
import SwiftUI

/// 书稿文件夹结构：
///   book.json            卷章结构
///   chapters/<id>.txt    每章正文（纯文本，一段一行）
///   notes.json           大纲、章节梗概、设定库
///   stats.json           字数缓存、每日字数
///   history/<id>/*.txt   章节历史版本
///   trash/               回收站
@MainActor
final class BookStore: ObservableObject {
    let folder: URL
    @Published var manifest: BookManifest { didSet { people.schedule() } }
    @Published var selectedChapterID: UUID?
    @Published var trash: [TrashItem] = []
    /// 磁盘上的章节内容被外部改动（替换、恢复历史）后加一，编辑器据此重载
    @Published var reloadToken = 0 { didSet { people.schedule() } }
    @Published var renamingID: UUID?

    let notes: NotesStore
    let stats: StatsStore
    /// 后台识别正文里的人物（设定库显示后才开始）
    let people = PeopleScanner()

    /// 编辑器注册：把未保存的内容立即写盘
    var flushHandler: (() -> Void)?
    /// 跳转后要选中的范围（搜索结果）
    var pendingSelection: NSRange?

    private var lastSnapshotAt: [UUID: Date] = [:]
    private let fm = FileManager.default
    /// 磁盘读写串行队列：自动保存、历史版本都在这里做，不占主线程。
    /// 读文件前先排在已提交的写入之后，保证读到的是最新内容。
    nonisolated let io = DispatchQueue(label: "BookStore.io", qos: .userInitiated)

    var chaptersDir: URL { folder.appendingPathComponent("chapters", isDirectory: true) }
    var historyDir: URL { folder.appendingPathComponent("history", isDirectory: true) }
    var trashDir: URL { folder.appendingPathComponent("trash", isDirectory: true) }
    private var manifestURL: URL { folder.appendingPathComponent("book.json") }
    private var trashIndexURL: URL { trashDir.appendingPathComponent("trash.json") }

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

        if let data = try? Data(contentsOf: folder.appendingPathComponent("trash/trash.json")),
           let t = try? JSONDecoder.app.decode([TrashItem].self, from: data) {
            trash = t
        }
        saveManifest()
        // 确保每章都有文件、有字数缓存；没缓存的章节多核并行数字（第一次打开大书时）
        var missing: [UUID] = []
        for ch in allChapters {
            let url = chapterURL(ch.id)
            if !fm.fileExists(atPath: url.path) { try? Data().write(to: url) }
            if stats.counts[ch.id] == nil { missing.append(ch.id) }
        }
        if !missing.isEmpty {
            let urls = missing.map { chapterURL($0) }
            let results = UnsafeMutableBufferPointer<Int>.allocate(capacity: urls.count)
            results.initialize(repeating: 0)
            DispatchQueue.concurrentPerform(iterations: urls.count) { i in
                if let d = try? Data(contentsOf: urls[i]) { results[i] = WordCounter.count(String(decoding: d, as: UTF8.self)) }
            }
            for (i, id) in missing.enumerated() { stats.setCount(id, results[i], countTowardToday: false) }
            results.deallocate()
            stats.persist()
        }
        stats.recalcTotal(validIDs: Set(allChapters.map(\.id)))
        people.attach(self)
        selectedChapterID = UserDefaults.standard.string(forKey: lastChapterKey).flatMap(UUID.init(uuidString:))
            .flatMap { id in allChapters.contains { $0.id == id } ? id : nil } ?? allChapters.first?.id
    }

    private var lastChapterKey: String { "lastChapter:" + folder.path }

    // MARK: 查询

    var allChapters: [ChapterMeta] { manifest.volumes.flatMap(\.chapters) }

    func chapter(_ id: UUID) -> ChapterMeta? { allChapters.first { $0.id == id } }

    func volumeIndex(containing chapterID: UUID) -> Int? {
        manifest.volumes.firstIndex { $0.chapters.contains { $0.id == chapterID } }
    }

    func chapterURL(_ id: UUID) -> URL { chaptersDir.appendingPathComponent(id.uuidString + ".txt") }

    // MARK: 正文读写

    func readChapter(_ id: UUID) -> String {
        let url = chapterURL(id)
        // 等排队中的写入完成再读
        let data = io.sync { try? Data(contentsOf: url) }
        guard let data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// 等所有排队的磁盘写入完成（退出、备份前调用）
    func drainIO() { io.sync {} }

    /// 自动保存：主线程只更新字数，写盘放到后台串行队列，打字不卡。
    /// count 由调用方给出时不再重新数字。
    func writeChapter(_ id: UUID, _ text: String, count: Int? = nil) {
        let url = chapterURL(id)
        let stats = self.stats
        io.async {
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                Task { @MainActor in
                    stats.lastSaved = Date()
                    stats.saveError = nil
                }
            } catch {
                NSLog("保存失败: \(error)")
                let message = "保存失败：\(error.localizedDescription)"
                Task { @MainActor in stats.saveError = message }
            }
        }
        stats.setCount(id, count ?? WordCounter.count(text), countTowardToday: true)
        stats.persist(on: io)
        people.schedule()
        // 持续写作时每 10 分钟留一个版本
        if let last = lastSnapshotAt[id], Date().timeIntervalSince(last) < 600 { return }
        snapshot(id, text)
    }

    func rememberSelection() {
        if let id = selectedChapterID { UserDefaults.standard.set(id.uuidString, forKey: lastChapterKey) }
    }

    // MARK: 每章的阅读位置（切回来、重开应用时回到上次的光标和滚动位置）

    struct ChapterPosition: Equatable {
        var selection: NSRange
        /// 窗口顶端第一个字的位置
        var topChar: Int
    }

    private var positionsKey: String { "positions:" + folder.path }
    private lazy var positions: [UUID: ChapterPosition] = {
        let raw = UserDefaults.standard.dictionary(forKey: positionsKey) as? [String: [Int]] ?? [:]
        var out: [UUID: ChapterPosition] = [:]
        for (k, v) in raw where v.count == 3 {
            if let id = UUID(uuidString: k) { out[id] = ChapterPosition(selection: NSRange(location: v[0], length: v[1]), topChar: v[2]) }
        }
        return out
    }()

    func position(_ id: UUID) -> ChapterPosition? { positions[id] }

    func setPosition(_ pos: ChapterPosition, for id: UUID) {
        guard positions[id] != pos else { return }
        positions[id] = pos
        let valid = Set(allChapters.map(\.id))
        var raw: [String: [Int]] = [:]
        for (k, v) in positions where valid.contains(k) {
            raw[k.uuidString] = [v.selection.location, v.selection.length, v.topChar]
        }
        UserDefaults.standard.set(raw, forKey: positionsKey)
    }

    // MARK: 历史版本

    struct Snapshot: Identifiable, Hashable {
        var id: URL { url }
        let url: URL
        let date: Date
    }

    func snapshots(_ id: UUID) -> [Snapshot] {
        let dir = historyDir.appendingPathComponent(id.uuidString)
        return io.sync { Self.listSnapshots(dir) }
    }

    nonisolated private static func listSnapshots(_ dir: URL) -> [Snapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> Snapshot? in
            guard url.pathExtension == "txt", let ms = Double(url.deletingPathExtension().lastPathComponent) else { return nil }
            return Snapshot(url: url, date: Date(timeIntervalSince1970: ms / 1000))
        }.sorted { $0.date > $1.date }
    }

    /// 内容与最近一个版本不同才保存（在后台队列里比较和写入）
    func snapshot(_ id: UUID, _ text: String) {
        lastSnapshotAt[id] = Date()
        let dir = historyDir.appendingPathComponent(id.uuidString)
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        io.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let existing = Self.listSnapshots(dir)
            if let latest = existing.first, let old = try? Data(contentsOf: latest.url), old == Data(text.utf8) { return }
            if text.isEmpty && existing.isEmpty { return }
            // 同一毫秒内的两次快照不互相覆盖
            var ms = stamp
            if let latest = existing.first, let last = Int(latest.url.deletingPathExtension().lastPathComponent), last >= ms { ms = last + 1 }
            try? Data(text.utf8).write(to: dir.appendingPathComponent("\(ms).txt"), options: .atomic)
            // 保留最近 100 个版本
            for old in existing.dropFirst(99) { try? fm.removeItem(at: old.url) }
        }
    }

    func restore(_ snap: Snapshot, to id: UUID) {
        flushHandler?()
        snapshot(id, readChapter(id))
        let url = chapterURL(id)
        let text: String = io.sync {
            let t = (try? String(contentsOf: snap.url, encoding: .utf8)) ?? ""
            try? Data(t.utf8).write(to: url, options: .atomic)
            return t
        }
        stats.setCount(id, WordCounter.count(text), countTowardToday: false)
        stats.persist()
        reloadToken += 1
    }

    // MARK: 结构操作

    func saveManifest() {
        guard let data = try? JSONEncoder.app.encode(manifest) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    func nextChapterTitle() -> String { "第" + ChineseNumber.from(allChapters.count + 1) + "章" }

    @discardableResult
    func addChapter(inVolume volumeID: UUID? = nil) -> UUID {
        let ch = ChapterMeta(title: nextChapterTitle())
        try? Data().write(to: chapterURL(ch.id))
        stats.setCount(ch.id, 0, countTowardToday: false)
        if let vid = volumeID, let vi = manifest.volumes.firstIndex(where: { $0.id == vid }) {
            manifest.volumes[vi].chapters.append(ch)
        } else if let cur = selectedChapterID, let vi = volumeIndex(containing: cur),
                  let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == cur }) {
            manifest.volumes[vi].chapters.insert(ch, at: ci + 1)
        } else if manifest.volumes.isEmpty {
            manifest.volumes.append(Volume(title: "第一卷", chapters: [ch]))
        } else {
            manifest.volumes[manifest.volumes.count - 1].chapters.append(ch)
        }
        let suggested = suggestedTitle(for: ch.id)
        if suggested != ch.title, let vi = volumeIndex(containing: ch.id),
           let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == ch.id }) {
            manifest.volumes[vi].chapters[ci].title = suggested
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
        for vi in manifest.volumes.indices {
            if manifest.volumes[vi].id == id { manifest.volumes[vi].title = t; saveManifest(); return }
            if let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == id }) {
                manifest.volumes[vi].chapters[ci].title = t
                saveManifest()
                return
            }
        }
    }

    func moveChapters(inVolume volumeID: UUID, from: IndexSet, to: Int) {
        guard let vi = manifest.volumes.firstIndex(where: { $0.id == volumeID }) else { return }
        manifest.volumes[vi].chapters.move(fromOffsets: from, toOffset: to)
        saveManifest()
    }

    func moveChapter(_ id: UUID, toVolume volumeID: UUID) {
        guard let from = volumeIndex(containing: id),
              let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }), from != to,
              let ci = manifest.volumes[from].chapters.firstIndex(where: { $0.id == id }) else { return }
        let ch = manifest.volumes[from].chapters.remove(at: ci)
        manifest.volumes[to].chapters.append(ch)
        saveManifest()
    }

    /// 拖动到另一卷的指定位置
    func insertChapter(_ id: UUID, intoVolume volumeID: UUID, at index: Int) {
        guard let from = volumeIndex(containing: id),
              let ci = manifest.volumes[from].chapters.firstIndex(where: { $0.id == id }) else { return }
        let ch = manifest.volumes[from].chapters.remove(at: ci)
        guard let to = manifest.volumes.firstIndex(where: { $0.id == volumeID }) else {
            manifest.volumes[from].chapters.insert(ch, at: ci); return
        }
        var idx = index
        if from == to && ci < index { idx -= 1 }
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
        guard let vi = volumeIndex(containing: id),
              let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == id }) else { return }
        let vol = manifest.volumes[vi]
        let ch = vol.chapters[ci]
        let wasSelected = selectedChapterID == id
        if wasSelected {
            let flat = allChapters
            let idx = flat.firstIndex { $0.id == id } ?? 0
            selectedChapterID = flat.indices.contains(idx + 1) ? flat[idx + 1].id : (idx > 0 ? flat[idx - 1].id : nil)
        }
        manifest.volumes[vi].chapters.remove(at: ci)
        drainIO()
        try? fm.moveItem(at: chapterURL(id), to: trashDir.appendingPathComponent(id.uuidString + ".txt"))
        trash.insert(TrashItem(chapter: ch, volumeID: vol.id, volumeTitle: vol.title, deletedAt: Date(),
                               synopsis: notes.data.synopses[id] ?? ""), at: 0)
        stats.remove(id)
        stats.recalcTotal(validIDs: Set(allChapters.map(\.id)))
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
        if let vi = manifest.volumes.firstIndex(where: { $0.id == item.volumeID }) {
            manifest.volumes[vi].chapters.append(item.chapter)
        } else {
            manifest.volumes.append(Volume(id: item.volumeID, title: item.volumeTitle, chapters: [item.chapter]))
        }
        trash.removeAll { $0.id == item.id }
        stats.setCount(item.chapter.id, WordCounter.count(readChapter(item.chapter.id)), countTowardToday: false)
        stats.recalcTotal(validIDs: Set(allChapters.map(\.id)))
        stats.persist()
        saveManifest()
        saveTrash()
        selectedChapterID = item.chapter.id
    }

    func purge(_ item: TrashItem) {
        drainIO()
        try? fm.removeItem(at: trashDir.appendingPathComponent(item.chapter.id.uuidString + ".txt"))
        try? fm.removeItem(at: historyDir.appendingPathComponent(item.chapter.id.uuidString))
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

    // MARK: 全书搜索替换

    struct SearchHit: Identifiable, Hashable {
        let id = UUID()
        let chapterID: UUID
        let chapterTitle: String
        let range: NSRange
        let context: String
    }

    func search(_ query: String, regex: Bool, limit: Int = 2000) -> [SearchHit] {
        flushHandler?()
        guard !query.isEmpty, let re = Self.makeRegex(query, regex: regex) else { return [] }
        var hits: [SearchHit] = []
        for ch in allChapters {
            let text = readChapter(ch.id) as NSString
            for m in re.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
                let start = max(0, m.range.location - 18)
                let end = min(text.length, m.range.location + m.range.length + 18)
                let ctx = text.substring(with: NSRange(location: start, length: end - start))
                    .replacingOccurrences(of: "\n", with: " ")
                hits.append(SearchHit(chapterID: ch.id, chapterTitle: ch.title, range: m.range, context: ctx))
                if hits.count >= limit { return hits }
            }
        }
        return hits
    }

    /// 全书替换，返回替换次数。替换前给每个受影响的章节留历史版本。
    func replaceAll(_ query: String, with replacement: String, regex: Bool, onlyChapter: UUID? = nil) -> Int {
        flushHandler?()
        guard !query.isEmpty, let re = Self.makeRegex(query, regex: regex) else { return 0 }
        let template = regex ? replacement : NSRegularExpression.escapedTemplate(for: replacement)
        var total = 0
        var touchedCurrent = false
        let targets = allChapters.filter { onlyChapter == nil || onlyChapter == $0.id }
        // 一次读完所有章节（排在已提交的写入之后），写盘和留历史版本都排进后台队列：
        // 以前每章读、写都要等磁盘，界面要卡到最后一章写完
        let urls = targets.map { chapterURL($0.id) }
        let texts: [String] = io.sync {
            urls.map { url in (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        }
        for (ch, text) in zip(targets, texts) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            let n = re.numberOfMatches(in: text, range: range)
            guard n > 0 else { continue }
            snapshot(ch.id, text)
            let newText = re.stringByReplacingMatches(in: text, range: range, withTemplate: template)
            let url = chapterURL(ch.id)
            // 之后的读取都会排在这次写入之后，读到的一定是替换后的内容
            io.async { try? Data(newText.utf8).write(to: url, options: .atomic) }
            stats.setCount(ch.id, WordCounter.count(newText), countTowardToday: false)
            total += n
            if ch.id == selectedChapterID { touchedCurrent = true }
        }
        stats.persist()
        // 只有当前章节被改了才重载编辑器，别的章节被替换时不打断正在写的这章（保留撤销和滚动位置）
        if touchedCurrent { reloadToken += 1 }
        return total
    }

    static func makeRegex(_ query: String, regex: Bool) -> NSRegularExpression? {
        let pattern = regex ? query : NSRegularExpression.escapedPattern(for: query)
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    func jump(to hit: SearchHit) {
        pendingSelection = hit.range
        if selectedChapterID == hit.chapterID {
            reloadToken += 1
        } else {
            selectedChapterID = hit.chapterID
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
}

// MARK: - 字数统计

@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var total = 0
    @Published private(set) var today = 0
    /// 编辑器里当前章节的实时字数
    @Published var currentChapter = 0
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

    func persist() {
        let s = BookStats(chapterCounts: counts, daily: daily, dailySeconds: dailySeconds)
        guard let d = try? JSONEncoder.app.encode(s) else { return }
        try? d.write(to: url, options: .atomic)
    }

    /// 自动保存用：主线程只做编码（很小），写盘放到后台队列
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
