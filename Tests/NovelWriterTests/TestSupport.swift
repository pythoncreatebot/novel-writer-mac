import AppKit
import XCTest
@testable import NovelWriter

/// 生成测试用书稿：确定性的中文“正文”，段落长短不一，带对话和标点。
enum TestBook {
    private static let sentences: [String] = [
        "林远站在城墙上，望着远处翻涌的云海，心里说不出是什么滋味。",
        "“你真的要走？”苏晚的声音很轻，像是怕惊动了檐下的燕子。",
        "风从北边吹过来，带着一股潮湿的土腥味，看样子夜里要下雨。",
        "他没有回答，只是把那枚旧铜钱攥得更紧了些，指节都有些发白。",
        "三年前的那个雪夜，师父把这枚铜钱交到他手里，说日后自有用处。",
        "街角的茶馆里，说书先生正讲到要紧处，醒木一拍，满堂喝彩。",
        "她低头看了看手里的信，信封上的火漆已经裂开，字迹却还清楚。",
        "“这件事，你最好别再插手。”老者放下茶盏，目光沉沉地看着他。",
        "远处传来几声犬吠，随即又安静下来，只剩下更夫的梆子声。",
        "他忽然想起一件事，转身就往客栈的方向跑去，连斗笠都顾不上拿。",
        "月光照在青石板上，泛着一层冷冷的白，像是铺了一地的霜。",
        "没有人知道，那天晚上在后山究竟发生了什么。",
        "掌柜的拨着算盘，头也不抬地说：“客官，小店今日客满了。”",
        "刀光一闪，烛火应声而灭，屋里顿时一片漆黑。",
        "等到天亮的时候，雨已经停了，院子里的海棠落了满地。",
        "他把剑横在膝上，用一块旧布慢慢地擦着，一遍又一遍。",
    ]

    /// 确定性伪随机，保证每次生成的书一样
    struct LCG {
        var state: UInt64
        mutating func next() -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Int((state >> 33) & 0x7fffffff)
        }
    }

    /// 生成约 chars 个字（不含空白）的一章正文：每段 2~7 句，段首两个全角空格
    static func chapterText(chars: Int, seed: UInt64) -> String {
        var rng = LCG(state: seed &+ 1)
        var out = ""
        out.reserveCapacity(chars * 4)
        var n = 0
        while n < chars {
            var para = "\u{3000}\u{3000}"
            for _ in 0..<(2 + rng.next() % 6) {
                let s = sentences[rng.next() % sentences.count]
                para += s
                n += s.count
            }
            out += para + "\n"
        }
        return out
    }

    struct Made {
        let folder: URL
        let chapterIDs: [UUID]
        let totalChars: Int
    }

    /// 直接在磁盘上建一本书（不经过 BookStore，模拟已有的大书）
    static func make(chapters: Int, charsPerChapter: Int, volumes: Int = 1, bigChapterChars: Int? = nil,
                     writeStats: Bool = false) throws -> Made {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NovelWriterTests-\(UUID().uuidString)", isDirectory: true)
        let chDir = folder.appendingPathComponent("chapters", isDirectory: true)
        try FileManager.default.createDirectory(at: chDir, withIntermediateDirectories: true)
        var vols: [Volume] = []
        var ids: [UUID] = []
        var total = 0
        var counts: [UUID: Int] = [:]
        let perVol = max(1, chapters / volumes)
        var idx = 0
        for v in 0..<volumes {
            var vol = Volume(title: "第" + ChineseNumber.from(v + 1) + "卷")
            let n = v == volumes - 1 ? chapters - idx : perVol
            for _ in 0..<n {
                let ch = ChapterMeta(title: "第" + ChineseNumber.from(idx + 1) + "章")
                let size = (idx == 0 && bigChapterChars != nil) ? bigChapterChars! : charsPerChapter
                let text = chapterText(chars: size, seed: UInt64(idx))
                try Data(text.utf8).write(to: chDir.appendingPathComponent(ch.id.uuidString + ".txt"))
                let c = WordCounter.count(text)
                counts[ch.id] = c
                total += c
                vol.chapters.append(ch)
                ids.append(ch.id)
                idx += 1
            }
            vols.append(vol)
        }
        let manifest = BookManifest(title: "测试大书", volumes: vols)
        try JSONEncoder.app.encode(manifest).write(to: folder.appendingPathComponent("book.json"))
        if writeStats {
            try JSONEncoder.app.encode(BookStats(chapterCounts: counts, daily: [:]))
                .write(to: folder.appendingPathComponent("stats.json"))
        }
        return Made(folder: folder, chapterIDs: ids, totalChars: total)
    }
}

/// 一个屏幕外窗口里的编辑器，配置与应用里完全相同
@MainActor
final class EditorHarness {
    let store: BookStore
    let coordinator: EditorView.Coordinator
    let window: NSWindow
    let scroll: NSScrollView
    var textView: NovelTextView { coordinator.textView! }

    static let format = EditorFormat(fontFamily: "Songti SC", fontSize: 18, lineHeight: 1.8, paragraphSpacing: 10,
                                     indentChars: 2, theme: .paper, columnWidth: 760)

    init(store: BookStore, size: NSSize = NSSize(width: 1000, height: 600)) {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        app.activate(ignoringOtherApps: true)
        self.store = store
        coordinator = EditorView.Coordinator(store: store)
        scroll = EditorView.makeScrollView(delegate: coordinator)
        coordinator.textView = scroll.documentView as? NovelTextView
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        scroll.frame = window.contentView!.bounds
        store.flushHandler = { [weak coordinator, weak store] in coordinator?.flush(); store?.drainIO() }
        coordinator.apply(format: Self.format, typewriter: false)
        // 整个窗口放在屏幕可见区里：CI 虚拟机屏幕小，窗口出界时 AppKit 的可视区计算会被裁掉一截
        if let vf = NSScreen.main?.visibleFrame { window.setFrameTopLeftPoint(NSPoint(x: vf.minX, y: vf.maxY)) }
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        window.makeFirstResponder(textView)
    }

    func load(_ id: UUID) {
        coordinator.flush(snapshot: true)
        store.selectedChapterID = id
        coordinator.load(id)
        // load 里异步派发的“定位光标、滚动”在应用里紧接着执行，这里同步执行，计入切章耗时
        coordinator.finishLoad()
        render()
    }

    /// 像屏幕刷新一样：排好可见区域并真正画出来
    func render() {
        let tv = textView
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            lm.ensureLayout(forBoundingRect: tv.visibleRect, in: tc)
        }
        window.displayIfNeeded()
        scroll.display()
    }

    /// 让主线程跑一会儿，处理异步派发的任务（自动保存、字数统计等）
    func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func close() {
        coordinator.flush(snapshot: true)
        store.drainIO()
        window.close()
    }
}

/// 计时与报告
enum Perf {
    static func ms(_ block: () throws -> Void) rethrows -> Double {
        let t0 = DispatchTime.now().uptimeNanoseconds
        try block()
        return Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000
    }

    struct Stats {
        let samples: [Double]
        var avg: Double { samples.reduce(0, +) / Double(Swift.max(1, samples.count)) }
        func pct(_ p: Double) -> Double {
            guard !samples.isEmpty else { return 0 }
            let s = samples.sorted()
            return s[min(s.count - 1, Int(Double(s.count - 1) * p))]
        }
        var max: Double { samples.max() ?? 0 }
        var summary: String { String(format: "平均 %.2f ms · p95 %.2f ms · 最慢 %.2f ms（%d 次）", avg, pct(0.95), max, samples.count) }
    }

    /// 结果追加到报告文件（CI 会把它贴进 PR 和 Actions 摘要）
    static func report(_ name: String, _ value: String) {
        let line = "| \(name) | \(value) |\n"
        print("PERF " + line, terminator: "")
        let path = ProcessInfo.processInfo.environment["PERF_REPORT"] ?? (NSTemporaryDirectory() + "perf-report.md")
        if let h = FileHandle(forWritingAtPath: path) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: URL(fileURLWithPath: path))
        }
    }

    static func report(_ name: String, ms value: Double) {
        report(name, String(format: "%.1f ms", value))
    }
}
