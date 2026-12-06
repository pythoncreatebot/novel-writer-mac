import Foundation

/// 在后台识别全书人物，结果给设定库的“正文里识别出的人物”用。
/// 设定库第一次显示时开始；之后每次自动保存、改章节结构、全书替换后，停笔几秒再增量更新
/// （只重扫改过的章节）。识别在后台低优先级队列里做，不碰主线程，打字不受影响。
@MainActor
final class PeopleScanner: ObservableObject {
    @Published private(set) var candidates: [PersonCandidate] = []
    @Published private(set) var scanning = false
    /// 至少识别完一次
    @Published private(set) var ready = false
    /// 让设定库切到“人物”列表（自检、菜单用）
    @Published var revealToken = 0

    private weak var store: BookStore?
    private let index = PeopleIndex()
    private let queue = DispatchQueue(label: "PeopleScanner", qos: .utility)
    private(set) var active = false
    private var debounce: Task<Void, Never>?
    private var firstRequestAt: Date?
    private var running = false
    private var rerun = false

    func attach(_ store: BookStore) { self.store = store }

    func activate() {
        guard !active else { return }
        active = true
        refresh()
    }

    /// 停笔 delay 秒后更新；一直在写的话至多 20 秒更新一次
    func schedule(after delay: Double = 3) {
        guard active else { return }
        let now = Date()
        if firstRequestAt == nil { firstRequestAt = now }
        let wait = min(delay, max(0.2, 20 - now.timeIntervalSince(firstRequestAt ?? now)))
        debounce?.cancel()
        debounce = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    func refresh() {
        guard active, let store else { return }
        debounce?.cancel()
        firstRequestAt = nil
        if running { rerun = true; return }
        running = true
        scanning = true
        let files = store.allChapters.map { (id: $0.id, title: $0.title, url: store.chapterURL($0.id)) }
        let io = store.io
        let cache = store.textCache
        let index = self.index
        queue.async { [weak self] in
            io.sync {} // 等排队的写盘做完，读到的是最新内容
            let list: [PeopleIndex.Chapter] = files.map { f in
                (id: f.id, title: f.title, stamp: PeopleIndex.stamp(f.url),
                 load: {
                    if let cached = cache.get(f.id, url: f.url) { return cached }
                    let s = String(decoding: (try? Data(contentsOf: f.url)) ?? Data(), as: UTF8.self)
                    cache.set(f.id, text: s, stamp: FileStamp.of(f.url))
                    return s
                })
            }
            let result = index.update(list)
            Task { @MainActor in self?.finish(result) }
        }
    }

    private func finish(_ result: [PersonCandidate]) {
        running = false
        scanning = false
        ready = true
        if candidates != result { candidates = result }
        if rerun {
            rerun = false
            refresh()
        }
    }

    /// 等当前这轮识别做完（测试、自检用）
    func waitUntilIdle(timeout: Double = 10) async {
        let end = Date().addingTimeInterval(timeout)
        while running && Date() < end {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    /// 去掉已忽略的、设定库里已有的（名字或别名包含它，或它包含某个两字以上的已有名字）
    nonisolated static func pending(_ candidates: [PersonCandidate], codex: [CodexEntry], ignored: [String]) -> [PersonCandidate] {
        let ignoredSet = Set(ignored)
        let known = codex.flatMap { CodexMentions.names(of: $0) }
        return candidates.filter { c in
            !ignoredSet.contains(c.name)
                && !known.contains { k in k.contains(c.name) || (k.count >= 2 && c.name.contains(k)) }
        }
    }
}
