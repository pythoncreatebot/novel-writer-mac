import AppKit
import XCTest
@testable import NovelWriter

/// 中文输入法：拼音组字（标记文本）期间，自动保存、字数统计、界面刷新都不能打断输入，
/// 拼音字母也不能被当成正文存进文件或算进字数。
@MainActor
final class InputMethodTests: XCTestCase {
    private var made: TestBook.Made!
    private var store: BookStore!
    private var h: EditorHarness!

    override func setUp() async throws {
        made = try TestBook.make(chapters: 3, charsPerChapter: 800, writeStats: true)
        store = BookStore(folder: made.folder, defaultTitle: "输入法测试")
        h = EditorHarness(store: store)
        h.load(made.chapterIDs[0])
    }

    override func tearDown() async throws {
        h.close()
        try? FileManager.default.removeItem(at: made.folder)
    }

    private var tv: NovelTextView { h.textView }
    private func onDisk(_ i: Int) -> String {
        store.drainIO()
        return (try? String(contentsOf: store.chapterURL(made.chapterIDs[i]), encoding: .utf8)) ?? ""
    }
    private func caretToEnd() {
        tv.setSelectedRange(NSRange(location: tv.textStorage!.length, length: 0))
    }
    private func mark(_ s: String) {
        tv.setMarkedText(s, selectedRange: NSRange(location: (s as NSString).length, length: 0),
                         replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    private func commit(_ s: String) {
        tv.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// 组字中自动保存、字数统计、失去焦点、界面刷新依次发生：拼音还在、没被提交、没被写盘、不算字数。
    /// 直接调用定时器到点时执行的代码，结果不受测试机窗口焦点影响。
    func testComposingSurvivesAutosaveAndCount() throws {
        caretToEnd()
        commit("甲")                       // 先有一处未保存的改动
        let base = h.coordinator.committedCount()
        mark("nihao")
        let marked = tv.markedRange()
        XCTAssertTrue(tv.hasMarkedText())

        h.coordinator.flush()              // 自动保存到点
        h.coordinator.updateCount()        // 字数统计到点
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: NSApp)
        h.coordinator.apply(format: EditorHarness.format, typewriter: false)   // SwiftUI 刷新
        h.coordinator.apply(format: EditorHarness.format, typewriter: true)    // 打开打字机滚动
        XCTAssertTrue(tv.hasMarkedText(), "自动保存/统计打断了输入法")
        XCTAssertEqual(tv.markedRange(), marked)
        XCTAssertEqual(store.stats.currentChapter, base, "拼音字母被算进了字数")
        XCTAssertFalse(onDisk(0).contains("nihao"), "拼音被写进了文件")
        XCTAssertFalse(onDisk(0).hasSuffix("甲"), "组字中不该写盘")

        // 上屏后正常保存、计数
        commit("你好")
        XCTAssertFalse(tv.hasMarkedText())
        h.coordinator.flush()
        h.coordinator.updateCount()
        XCTAssertTrue(onDisk(0).hasSuffix("甲你好"))
        XCTAssertEqual(store.stats.currentChapter, base + 2)
        XCTAssertEqual(store.stats.currentChapter, WordCounter.count(onDisk(0)))
    }

    /// 真实计时器：一个字母一个字母打拼音，中间让自动保存、字数统计按时触发。
    /// 测试机上窗口拿不到键盘焦点时 AppKit 自己会提交组字，这种情况跳过。
    func testLetterByLetterComposingWithRealTimers() throws {
        caretToEnd()
        mark("x")
        h.spin(0.1)
        let canHoldMarkedText = tv.hasMarkedText()
        if canHoldMarkedText { tv.unmarkText() }
        tv.textStorage!.replaceCharacters(in: NSRange(location: tv.textStorage!.length - (canHoldMarkedText ? 1 : 1), length: 1), with: "")
        try XCTSkipUnless(canHoldMarkedText, "测试机上窗口没有键盘焦点，跑主循环时系统会自己提交组字")
        caretToEnd()
        let py = "zhongwenshurufa"
        for k in 1...py.count {
            mark(String(py.prefix(k)))
            h.spin(0.12)
            XCTAssertTrue(tv.hasMarkedText(), "第 \(k) 个字母后组字被打断")
            XCTAssertEqual(tv.markedRange().length, k)
        }
        h.spin(1.2)
        XCTAssertTrue(tv.hasMarkedText())
        XCTAssertFalse(onDisk(0).contains("zhong"))
        commit("中文输入法")
        h.spin(1.2)
        XCTAssertTrue(onDisk(0).hasSuffix("中文输入法"))
    }

    /// 组字中切章：只存已上屏的正文，拼音不进文件
    func testSwitchChapterWhileComposing() throws {
        caretToEnd()
        commit("乙")
        mark("hao")
        h.load(made.chapterIDs[1])
        let saved = onDisk(0)
        XCTAssertTrue(saved.hasSuffix("乙"))
        XCTAssertFalse(saved.contains("hao"))
    }

    /// 组字中在别的章节做全书替换，不该重载正在写的这章
    func testReplaceElsewhereDoesNotReloadCurrent() throws {
        caretToEnd()
        mark("ce")
        let token = store.reloadToken
        let n = store.replaceAll("铜钱", with: "铜板", regex: false, onlyChapter: made.chapterIDs[2])
        if n > 0 { XCTAssertEqual(store.reloadToken, token, "替换别的章节却重载了当前章") }
        XCTAssertTrue(tv.hasMarkedText())
        // 当前章被替换时才重载
        commit("测")
        let m = store.replaceAll("测", with: "侧", regex: false, onlyChapter: made.chapterIDs[0])
        XCTAssertEqual(m, 1)
        XCTAssertEqual(store.reloadToken, token + 1)
    }

    /// 自动保存后撤销栈还在
    func testUndoSurvivesAutosave() throws {
        caretToEnd()
        commit("丙")
        h.spin(1.2)
        XCTAssertTrue(onDisk(0).hasSuffix("丙"))
        XCTAssertEqual(tv.undoManager?.canUndo, true)
    }
}

final class WordCounterTests: XCTestCase {
    /// 新算法和 CharacterSet.whitespacesAndNewlines 口径完全一致
    func testMatchesCharacterSet() {
        let pool: [Character] = ["中", "文", "，", "。", "a", "Z", "1", " ", "\t", "\n", "\r", "\u{3000}", "\u{A0}",
                                 "\u{2003}", "\u{2028}", "\u{85}", "😀", "𠀀", "é", "\u{200B}", "\u{FEFF}", "—", "…"]
        var rng = TestBook.LCG(state: 42)
        for _ in 0..<200 {
            var s = ""
            for _ in 0..<(rng.next() % 300) { s.append(pool[rng.next() % pool.count]) }
            let expected = s.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
            XCTAssertEqual(WordCounter.count(s), expected, s)
            XCTAssertEqual(WordCounter.count(s as NSString), expected, s)
        }
        // 全部 BMP 字符逐个比对
        for v in 0..<0x10000 {
            guard let u = Unicode.Scalar(v) else { continue }
            XCTAssertEqual(WordCounter.isSpace(UInt32(v)), CharacterSet.whitespacesAndNewlines.contains(u), String(format: "U+%04X", v))
        }
    }

    func testRangeCount() {
        let ns = "一二 三\n四五" as NSString
        XCTAssertEqual(WordCounter.count(ns, range: NSRange(location: 1, length: 4)), 2)
    }
}
