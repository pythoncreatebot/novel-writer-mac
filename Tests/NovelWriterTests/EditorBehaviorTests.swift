import AppKit
import XCTest
@testable import NovelWriter

/// 编辑器体验：切章回到原位、重开应用回到原位
@MainActor
final class EditorBehaviorTests: XCTestCase {
    func testChapterPositionIsRestored() throws {
        let made = try TestBook.make(chapters: 3, charsPerChapter: 6000, writeStats: true)
        defer { try? FileManager.default.removeItem(at: made.folder) }
        let store = BookStore(folder: made.folder, defaultTitle: "位置测试")
        let h = EditorHarness(store: store)
        h.load(made.chapterIDs[0])
        let tv = h.textView

        // 在第一章中间写东西：光标放在 3000 字处，窗口滚到 2500 字附近
        tv.scroll(toTopChar: 2500)
        let d1 = (tv.topVisibleChar(), h.scroll.contentView.bounds.minY)
        do {
            let lm = tv.layoutManager!, tc = tv.textContainer!
            var pairs: [String] = []
            for c in [500, 1500, 2500, 3500] {
                let g = lm.glyphIndexForCharacter(at: c)
                let r = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
                let back = lm.characterIndexForGlyph(at: lm.glyphIndex(for: NSPoint(x: r.midX, y: r.midY), in: tc))
                pairs.append("\(c)→y\(Int(r.minY))→\(back)")
            }
            let vr = tv.visibleRect
            var shifted = vr; shifted.origin.y -= tv.textContainerOrigin.y
            let gr = lm.glyphRange(forBoundingRect: shifted, in: tc)
            Perf.report("诊断·坐标", pairs.joined(separator: " ") + " origin=\(tv.textContainerOrigin) vr=\(vr) clip=\(h.scroll.contentView.bounds) rangeTop=\(lm.characterIndexForGlyph(at: gr.location)) inset=\(tv.textContainerInset)")
        }
        tv.setSelectedRange(NSRange(location: 3000, length: 0))
        let d2 = (tv.topVisibleChar(), h.scroll.contentView.bounds.minY)
        h.render()
        let top = tv.topVisibleChar()
        Perf.report("诊断·回原位", "滚到2500后 \(d1)；选中后 \(d2)；绘制后 \(top) \(h.scroll.contentView.bounds.minY)")
        XCTAssertGreaterThan(top, 2000)

        h.load(made.chapterIDs[1])
        XCTAssertEqual(tv.selectedRange().location, 0, "新打开的章从开头开始")
        h.load(made.chapterIDs[0])
        XCTAssertEqual(tv.selectedRange(), NSRange(location: 3000, length: 0), "切回来光标没回原位")
        XCTAssertTrue(caretVisible(h), "切回来光标不在可视区")
        XCTAssertLessThan(abs(tv.topVisibleChar() - top), 600,
                          "切回来滚动位置偏差太大：top=\(top) now=\(tv.topVisibleChar()) y=\(h.scroll.contentView.bounds.minY) h=\(tv.frame.height)")
        h.close()

        // 重开应用（新的 BookStore）也能回到原位
        let store2 = BookStore(folder: made.folder, defaultTitle: "位置测试")
        let h2 = EditorHarness(store: store2)
        defer { h2.close() }
        h2.load(made.chapterIDs[0])
        XCTAssertEqual(h2.textView.selectedRange(), NSRange(location: 3000, length: 0))
    }

    /// 10 万字的长章，回到接近末尾的位置要多久
    func testRestorePositionInLongChapterIsFast() throws {
        let made = try TestBook.make(chapters: 2, charsPerChapter: 2000, bigChapterChars: 100_000, writeStats: true)
        defer { try? FileManager.default.removeItem(at: made.folder) }
        let store = BookStore(folder: made.folder, defaultTitle: "位置测试")
        let h = EditorHarness(store: store)
        defer { h.close() }
        h.load(made.chapterIDs[0])
        let tv = h.textView
        let target = tv.textStorage!.length - 3000
        tv.scroll(toTopChar: target)
        tv.setSelectedRange(NSRange(location: target + 200, length: 0))
        h.render()
        let top = tv.topVisibleChar()
        h.load(made.chapterIDs[1])
        let t = Perf.ms { h.load(made.chapterIDs[0]) }
        Perf.report("切回 10 万字章并回到末尾附近的位置", ms: t)
        XCTAssertTrue(caretVisible(h))
        XCTAssertLessThan(abs(tv.topVisibleChar() - top), 600)
        XCTAssertLessThan(t, 500)
    }

    private func caretVisible(_ h: EditorHarness) -> Bool {
        let tv = h.textView
        guard let lm = tv.layoutManager else { return false }
        let loc = min(tv.selectedRange().location, max(0, tv.textStorage!.length - 1))
        var r = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: loc), effectiveRange: nil)
        r.origin.y += tv.textContainerOrigin.y
        return tv.visibleRect.intersects(r)
    }
}
