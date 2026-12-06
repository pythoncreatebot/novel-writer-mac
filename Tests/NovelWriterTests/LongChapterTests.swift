import AppKit
import SwiftUI
import XCTest
@testable import NovelWriter

/// 超长单章（15 万字）和大书上的编辑体验：撤销/重做、全选、打字机滚动、粘贴、全书替换、内存
@MainActor
final class LongChapterTests: XCTestCase {
    private static var made: TestBook.Made?
    private var book: TestBook.Made { Self.made! }

    override func setUp() async throws {
        if Self.made == nil {
            Self.made = try TestBook.make(chapters: 200, charsPerChapter: 2500, volumes: 10, bigChapterChars: 150_000)
        }
    }

    private func harness() -> EditorHarness {
        let store = BookStore(folder: book.folder, defaultTitle: "长章测试")
        let h = EditorHarness(store: store)
        h.load(book.chapterIDs[0])
        return h
    }

    func testUndoRedoInLongChapter() throws {
        let h = harness()
        defer { h.close() }
        let tv = h.textView
        tv.setSelectedRange(NSRange(location: tv.textStorage!.length / 2, length: 0))
        tv.scrollRangeToVisible(tv.selectedRange())
        h.render()
        let original = tv.textStorage!.length
        // 每个字单独成一步撤销（键盘输入时系统按事件分组，这里手动分组模拟）
        let um = tv.undoManager!
        um.groupsByEvent = false
        for c in "他推开门走了出去，外面的雨已经停了。" {
            um.beginUndoGrouping()
            tv.insertText(String(c), replacementRange: tv.selectedRange())
            tv.breakUndoCoalescing()
            um.endUndoGrouping()
        }
        defer { um.groupsByEvent = true }
        h.render()
        var undo: [Double] = []
        while tv.undoManager?.canUndo == true {
            undo.append(Perf.ms { tv.undoManager?.undo(); h.render() })
        }
        XCTAssertEqual(tv.textStorage!.length, original)
        var redo: [Double] = []
        while tv.undoManager?.canRedo == true {
            redo.append(Perf.ms { tv.undoManager?.redo(); h.render() })
        }
        Perf.report("15 万字章·撤销（每步）", Perf.Stats(samples: undo).summary)
        Perf.report("15 万字章·重做（每步）", Perf.Stats(samples: redo).summary)
        XCTAssertLessThan(Perf.Stats(samples: undo).pct(0.95), 33)
    }

    func testSelectAllCopyAndPasteInLongChapter() throws {
        let h = harness()
        defer { h.close() }
        let tv = h.textView
        let sel = Perf.ms { tv.selectAll(nil); h.render() }
        Perf.report("15 万字章·全选", ms: sel)
        NSPasteboard.general.clearContents()
        let copy = Perf.ms { tv.copy(nil) }
        Perf.report("15 万字章·复制全文", ms: copy)
        tv.setSelectedRange(NSRange(location: 1000, length: 0))
        let paste = Perf.ms { tv.paste(nil); h.render() }
        Perf.report("15 万字章·粘贴 15 万字", ms: paste)
        XCTAssertGreaterThan(tv.textStorage!.length, 300_000)
        let undo = Perf.ms { tv.undoManager?.undo(); h.render() }
        Perf.report("撤销这次大粘贴", ms: undo)
        XCTAssertLessThan(sel, 500)
        XCTAssertLessThan(paste, 2000)
    }

    func testTypewriterModeInLongChapter() throws {
        let h = harness()
        defer { h.close() }
        let tv = h.textView
        h.coordinator.apply(format: EditorHarness.format, typewriter: true)
        tv.setSelectedRange(NSRange(location: tv.textStorage!.length / 2, length: 0))
        h.render()
        var samples: [Double] = []
        let chars = Array("夜深了，客栈里只剩下一盏油灯还亮着。")
        for i in 0..<200 {
            samples.append(Perf.ms {
                tv.insertText(String(chars[i % chars.count]), replacementRange: tv.selectedRange())
                h.render()
            })
        }
        let s = Perf.Stats(samples: samples)
        Perf.report("打字机滚动·15 万字章打字（每键）", s.summary)
        // 方向键上下移动（每次都要把光标行滚到中间）
        var moves: [Double] = []
        for _ in 0..<60 { moves.append(Perf.ms { tv.moveDown(nil); h.render() }) }
        for _ in 0..<60 { moves.append(Perf.ms { tv.moveUp(nil); h.render() }) }
        Perf.report("打字机滚动·上下移动光标（每次）", Perf.Stats(samples: moves).summary)
        XCTAssertLessThan(s.pct(0.95), 33)
    }

    func testReplaceAllInBigBook() throws {
        let store = BookStore(folder: book.folder, defaultTitle: "长章测试")
        var n = 0
        let t = Perf.ms { n = store.replaceAll("铜钱", with: "铜板", regex: false) }
        Perf.report("全书替换（\(n) 处，含每章留历史版本）", ms: t)
        let drain = Perf.ms { store.drainIO() }
        Perf.report("全书替换·后台写盘和留版本剩余", ms: drain)
        let back = Perf.ms { _ = store.replaceAll("铜板", with: "铜钱", regex: false) }
        Perf.report("全书替换回来", ms: back)
        store.drainIO()
        XCTAssertGreaterThan(n, 0)
        XCTAssertLessThan(t, 3000)
    }

    func testMemoryOfLongChapter() throws {
        func residentMB() -> Double {
            var info = mach_task_basic_info()
            var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
            let kr = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
                }
            }
            return kr == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : 0
        }
        let before = residentMB()
        let h = harness()
        defer { h.close() }
        let tv = h.textView
        // 从头滚到尾，让整章都排版一遍
        let clip = h.scroll.contentView
        var y: CGFloat = 0
        while y < tv.frame.height {
            y += clip.bounds.height
            clip.scroll(to: NSPoint(x: 0, y: y)); h.scroll.reflectScrolledClipView(clip); h.render()
        }
        let after = residentMB()
        Perf.report("内存·打开并滚完 15 万字章", String(format: "%.0f MB → %.0f MB（+%.0f MB）", before, after, after - before))
    }

    /// 冷启动：建 AppModel、打开 60 万字的书、把主窗口画出来
    func testStartupWithBigBook() throws {
        UserDefaults.standard.set(book.folder.path, forKey: "currentBookPath")
        var app: AppModel?
        let model = Perf.ms { app = AppModel() }
        // 拆开看：第一次取宋体（字体加载）
        let font = Perf.ms { _ = EditorHarness.format.attributes }
        Perf.report("启动·第一次加载正文字体", ms: font)
        var window: NSWindow?
        var parts: [String] = []
        let ui = Perf.ms {
            var t0 = DispatchTime.now().uptimeNanoseconds
            func lap(_ name: String) {
                let t = DispatchTime.now().uptimeNanoseconds
                parts.append("\(name) \(Int(Double(t - t0) / 1_000_000)) ms"); t0 = t
            }
            let host = NSHostingView(rootView: RootView(app: app!).frame(width: 1360, height: 860))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 860),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            lap("建视图")
            w.contentView = host
            w.orderFrontRegardless()
            lap("放进窗口")
            RunLoop.main.run(until: Date())
            lap("主循环")
            host.layoutSubtreeIfNeeded()
            lap("布局")
            w.displayIfNeeded()
            lap("绘制")
            window = w
        }
        Perf.report("启动·主窗口分段", parts.joined(separator: "，"))
        // 再开一次（框架已热）
        let again = Perf.ms {
            let host = NSHostingView(rootView: RootView(app: app!).frame(width: 1360, height: 860))
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 860),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.contentView = host
            w.orderFrontRegardless()
            RunLoop.main.run(until: Date())
            host.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            w.close()
        }
        Perf.report("启动·第二次开主窗口（框架已加载）", ms: again)
        // 反复开主窗口时抓调用栈，看首屏时间花在哪
        if let dir = ProcessInfo.processInfo.environment["PERF_REPORT"].map({ URL(fileURLWithPath: $0).deletingLastPathComponent() }) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "4", "1", "-mayDie",
                           "-file", dir.appendingPathComponent("profile-startup.txt").path]
            try? p.run()
            while p.isRunning {
                let host = NSHostingView(rootView: RootView(app: app!).frame(width: 1360, height: 860))
                let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1360, height: 860),
                                 styleMask: [.titled, .resizable], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = host
                w.orderFrontRegardless()
                RunLoop.main.run(until: Date())
                w.displayIfNeeded()
                w.close()
            }
        }
        window?.close()
        Perf.report("启动·读书稿（AppModel）", ms: model)
        Perf.report("启动·主窗口第一次画出来", ms: ui)
        XCTAssertLessThan(model + ui, 3000)
    }
}
