import AppKit
import SwiftUI
import XCTest
@testable import NovelWriter

/// 50 万字压力测试：启动、切章、打字、滚动、全书搜索、字数统计、保存。
/// 结果写进 PERF_REPORT（CI 贴到 PR 和 Actions 摘要），并对明显卡顿设了宽松的上限。
@MainActor
final class PerformanceTests: XCTestCase {
    /// 200 章 × 2500 字 = 50 万字，另把第一章做成 10 万字的超长章（导入的整本稿子常见）
    static let chapters = 200
    static let perChapter = 2500
    static let bigChapter = 100_000

    private static var made: TestBook.Made?
    private var book: TestBook.Made { Self.made! }

    override func setUp() async throws {
        if Self.made == nil {
            let t = try Perf.ms {
                Self.made = try TestBook.make(chapters: Self.chapters, charsPerChapter: Self.perChapter,
                                              volumes: 10, bigChapterChars: Self.bigChapter)
            }
            Perf.report("测试书", "\(Self.chapters) 章 / 10 卷 / \(Self.made!.totalChars) 字（第一章 \(Self.bigChapter) 字），生成用 \(Int(t)) ms")
        }
    }

    // MARK: 打开

    func test1_OpenBook() throws {
        // 第一次打开（没有字数缓存，要逐章数字）
        try? FileManager.default.removeItem(at: book.folder.appendingPathComponent("stats.json"))
        var store: BookStore?
        let cold = Perf.ms { store = BookStore(folder: book.folder, defaultTitle: "测试大书") }
        XCTAssertEqual(store?.stats.total, book.totalChars)
        store?.drainIO()
        // 平时打开（有缓存）
        let warm = Perf.ms { store = BookStore(folder: book.folder, defaultTitle: "测试大书") }
        Perf.report("打开书：首次（逐章统计字数）", ms: cold)
        Perf.report("打开书：平时", ms: warm)
        XCTAssertLessThan(warm, 500)
        XCTAssertLessThan(cold, 3000)
    }

    // MARK: 切章

    func test2_SwitchChapters() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        let h = EditorHarness(store: store)
        defer { h.close() }
        var samples: [Double] = []
        // 跳着切 60 次，覆盖不同卷
        for i in 0..<60 {
            let id = book.chapterIDs[(i * 37 + 1) % book.chapterIDs.count]
            samples.append(Perf.ms { h.load(id) })
        }
        let s = Perf.Stats(samples: samples)
        Perf.report("切章（2500 字的章，含排版和绘制）", s.summary)
        let big = Perf.ms { h.load(book.chapterIDs[0]) }
        Perf.report("切到 10 万字的超长章", ms: big)
        XCTAssertLessThan(s.pct(0.95), 150)
        XCTAssertLessThan(big, 1500)
    }

    // MARK: 打字

    private func typingRun(_ h: EditorHarness, label: String) -> Perf.Stats {
        let tv = h.textView
        let len = tv.textStorage!.length
        tv.setSelectedRange(NSRange(location: len / 2, length: 0))
        tv.scrollRangeToVisible(tv.selectedRange())
        h.render()
        var samples: [Double] = []
        let chars = Array("他抬起头看了一眼窗外的天色，雨好像又下起来了。")
        for i in 0..<300 {
            let c = String(chars[i % chars.count])
            samples.append(Perf.ms {
                tv.insertText(c, replacementRange: tv.selectedRange())
                h.render()
            })
            // 每 50 个字停一下，让自动保存、字数统计跑起来（和真实打字一样）
            if i % 50 == 49 { h.spin(0.3) }
        }
        let s = Perf.Stats(samples: samples)
        Perf.report("打字·\(label)（每键：插入+排版+绘制）", s.summary)
        return s
    }

    func test3_Typing() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        let h = EditorHarness(store: store)
        defer { h.close() }
        h.load(book.chapterIDs[5])
        let normal = typingRun(h, label: "普通章")
        h.load(book.chapterIDs[0])
        let big = typingRun(h, label: "10 万字章")
        XCTAssertLessThan(normal.pct(0.95), 16.7, "普通章打字超过一帧")
        XCTAssertLessThan(big.pct(0.95), 33, "超长章打字明显卡顿")
    }

    /// 拼音组字：每个字母都是一次 setMarkedText，最后上屏
    func test4_TypingWithInputMethod() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        let h = EditorHarness(store: store)
        defer { h.close() }
        h.load(book.chapterIDs[0])
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: tv.textStorage!.length / 2, length: 0))
        tv.scrollRangeToVisible(tv.selectedRange())
        h.render()
        var samples: [Double] = []
        let words: [(String, String)] = [("tianse", "天色"), ("yuye", "雨夜"), ("kezhan", "客栈"), ("jianke", "剑客")]
        for i in 0..<60 {
            let (py, hz) = words[i % words.count]
            let start = tv.selectedRange().location
            for k in 1...py.count {
                let marked = String(py.prefix(k))
                samples.append(Perf.ms {
                    tv.setMarkedText(marked, selectedRange: NSRange(location: k, length: 0),
                                     replacementRange: NSRange(location: NSNotFound, length: 0))
                    h.render()
                })
            }
            samples.append(Perf.ms {
                tv.insertText(hz, replacementRange: NSRange(location: NSNotFound, length: 0))
                h.render()
            })
            XCTAssertEqual(tv.selectedRange().location, start + 2)
            if i % 10 == 9 { h.spin(0.3) }
        }
        let s = Perf.Stats(samples: samples)
        Perf.report("拼音输入·10 万字章（每次按键）", s.summary)
        XCTAssertLessThan(s.pct(0.95), 33)
    }

    // MARK: 滚动

    func test5_Scrolling() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        let h = EditorHarness(store: store)
        defer { h.close() }
        h.load(book.chapterIDs[0])
        let tv = h.textView
        let clip = h.scroll.contentView
        let page = clip.bounds.height * 0.9
        var samples: [Double] = []
        var y: CGFloat = 0
        for _ in 0..<200 {
            y += page
            samples.append(Perf.ms {
                clip.scroll(to: NSPoint(x: 0, y: y))
                h.scroll.reflectScrolledClipView(clip)
                h.render()
            })
        }
        let s = Perf.Stats(samples: samples)
        Perf.report("滚动·10 万字章（每翻一屏）", s.summary)
        let toEnd = Perf.ms {
            let end = NSRange(location: tv.textStorage!.length, length: 0)
            tv.setSelectedRange(end)
            tv.scrollRangeToVisible(end)
            h.render()
        }
        Perf.report("10 万字章跳到末尾", ms: toEnd)
        let toTop = Perf.ms {
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            tv.scrollRangeToVisible(NSRange(location: 0, length: 0))
            h.render()
        }
        Perf.report("10 万字章跳回开头", ms: toTop)
        XCTAssertLessThan(s.pct(0.95), 33)
        XCTAssertLessThan(toEnd, 1000)
    }

    // MARK: 搜索

    func test6_Search() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        var hits: [BookStore.SearchHit] = []
        let rare = Perf.ms { hits = store.search("醒木一拍", regex: false) }
        Perf.report("全书搜索·词（\(hits.count) 处）", ms: rare)
        let none = Perf.ms { hits = store.search("不存在的词语", regex: false) }
        Perf.report("全书搜索·无结果（扫完全书）", ms: none)
        XCTAssertEqual(hits.count, 0)
        let many = Perf.ms { hits = store.search("的", regex: false) }
        Perf.report("全书搜索·高频字（上限 \(hits.count) 处）", ms: many)
        let re = Perf.ms { hits = store.search("“[^”]{0,12}”", regex: true) }
        Perf.report("全书搜索·正则（\(hits.count) 处）", ms: re)
        XCTAssertLessThan(none, 2000)
    }

    // MARK: 字数、保存

    func test7_CountAndSave() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        let big = store.readChapter(book.chapterIDs[0])
        let all = book.chapterIDs.map { store.readChapter($0) }.joined()
        var n = 0
        let fast = Perf.ms { n = WordCounter.count(all) }
        var m = 0
        let legacy = Perf.ms {
            for s in all.unicodeScalars where !CharacterSet.whitespacesAndNewlines.contains(s) { m += 1 }
        }
        XCTAssertEqual(n, m)
        Perf.report("全书数字数（新算法 / 旧算法）", String(format: "%.1f ms / %.1f ms", fast, legacy))
        let ns = NSMutableString(string: big)
        let nsT = Perf.ms { _ = WordCounter.count(ns) }
        Perf.report("10 万字章数字数（编辑器里，不复制正文）", ms: nsT)

        var samples: [Double] = []
        for i in 0..<20 {
            samples.append(Perf.ms { store.writeChapter(book.chapterIDs[0], big + String(i)) })
        }
        let drain = Perf.ms { store.drainIO() }
        Perf.report("自动保存·10 万字章（主线程占用）", Perf.Stats(samples: samples).summary)
        Perf.report("自动保存·后台写盘剩余", ms: drain)
        XCTAssertEqual(store.readChapter(book.chapterIDs[0]), big + "19")
        XCTAssertLessThan(Perf.Stats(samples: samples).pct(0.95), 30)
    }

    // MARK: 界面（SwiftUI 左侧章节列表 + 右侧资料栏）

    /// 把一个 SwiftUI 视图放进窗口，测切章时它的刷新耗时
    private func measureSwitch<V: View>(_ label: String, store: BookStore, _ view: V, width: CGFloat) -> Perf.Stats {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 860), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() {
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        settle()
        var samples: [Double] = []
        for i in 0..<40 {
            let id = book.chapterIDs[(i * 7 + 3) % book.chapterIDs.count]
            samples.append(Perf.ms {
                store.selectedChapterID = id
                settle()
            })
        }
        let s = Perf.Stats(samples: samples)
        Perf.report(label, s.summary)
        return s
    }

    /// 切章时左侧 200 章的列表和右侧资料栏要跟着刷新，这部分 SwiftUI 的开销
    func test8_SidebarAndInspectorOnSwitch() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "测试大书")
        _ = measureSwitch("切章时界面刷新·章节列表（200 章）", store: store,
                          SidebarView(store: store).frame(width: 240), width: 240)
        _ = measureSwitch("切章时界面刷新·资料栏", store: store,
                          InspectorView(store: store, notes: store.notes).frame(width: 300), width: 300)
        let both = measureSwitch("切章时界面刷新（章节列表 200 章 + 资料栏）", store: store, HStack(spacing: 0) {
            SidebarView(store: store).frame(width: 240)
            InspectorView(store: store, notes: store.notes).frame(width: 300)
        }, width: 540)
        XCTAssertLessThan(both.avg, 200)
    }

    /// 整个主窗口（工具栏、左侧列表、编辑器、资料栏、状态栏）切章的耗时，
    /// 并在连续切章时用系统的 sample 工具抓一份调用栈，找出真正的热点
    func test9_FullWindowSwitch() throws {
        let app = AppModel()
        app.open(book.folder)
        let store = app.store
        let host = NSHostingView(rootView: RootView(app: app).frame(width: 1360, height: 860))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 860),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        func settle() {
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
        }
        for _ in 0..<5 { settle() }
        var samples: [Double] = []
        for i in 0..<40 {
            let id = book.chapterIDs[(i * 7 + 3) % book.chapterIDs.count]
            samples.append(Perf.ms {
                store.selectedChapterID = id
                settle()
            })
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        Perf.report("切章·整个主窗口（列表+编辑器+资料栏+工具栏）", Perf.Stats(samples: samples).summary)

        // 抓调用栈：后台起 sample，主线程连续切章 3 秒
        guard let dir = ProcessInfo.processInfo.environment["PERF_REPORT"].map({ URL(fileURLWithPath: $0).deletingLastPathComponent() }) else { return }
        let out = dir.appendingPathComponent("profile-switch.txt")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "3", "1", "-mayDie", "-file", out.path]
        try? p.run()
        let end = Date().addingTimeInterval(3.5)
        var i = 0
        while Date() < end {
            store.selectedChapterID = book.chapterIDs[(i * 13 + 5) % book.chapterIDs.count]
            settle()
            i += 1
        }
        p.waitUntilExit()
        Perf.report("调用栈采样", "\(i) 次切章，见 profile-switch.txt")
    }
}
