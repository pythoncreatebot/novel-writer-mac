import XCTest
@testable import NovelWriter

/// 导入提速后的等价性：自写的切行和系统 enumerateLines 结果一样；标题判断的首字预筛不漏
final class ImportSpeedupTests: XCTestCase {
    private func systemLines(_ s: String) -> [String] {
        var out: [String] = []
        s.enumerateLines { line, _ in out.append(line) }
        return out
    }

    func testSplitLinesMatchesEnumerateLines() {
        let pieces = ["a", "中", "第一章", "\n", "\r", "\r\n", "\n\r", "\u{2028}", "\u{2029}", "\u{85}",
                      " ", "\u{3000}", "#", "😀", "e\u{301}", "\u{000B}", "\u{000C}", ""]
        var rng = TestBook.LCG(state: 42)
        var cases = ["", "\n", "\r\n", "a", "a\n", "a\r\nb", "\n\n", "a\r", "\r\r\n"]
        for _ in 0..<3000 {
            var s = ""
            for _ in 0..<(rng.next() % 12) { s += pieces[rng.next() % pieces.count] }
            cases.append(s)
        }
        for s in cases {
            XCTAssertEqual(Importer.splitLines(s), systemLines(s), "输入：\(s.debugDescription)")
            // 从 NSString 桥接来的也一样
            let bridged = NSString(string: s) as String
            XCTAssertEqual(Importer.splitLines(bridged), systemLines(bridged))
        }
    }

    /// 首字预筛只是跳过正则：对所有能被正则认出的行，首字都必须在预筛集合里
    func testFirstCharPrefilterIsExact() {
        let samples = ["第一章 风起", "第12章", "正文 第一章", "正文第三回", "序章", "楔子", "引子", "引言 开始", "前言",
                       "尾声", "后记", "终章", "完结感言", "番外 一", "外传", "间章", "Chapter 1", "CHAPTER 12",
                       "第一卷 少年", "卷三", "第二部", "第五册 终"]
        for s in samples {
            let ns = s as NSString
            let r = NSRange(location: 0, length: ns.length)
            if Importer.chapterRegex.firstMatch(in: s, range: r) != nil {
                XCTAssertTrue(Importer.chapterFirstChars.contains(s.unicodeScalars.first!), s)
                XCTAssertTrue(Importer.isChapterTitle(s) || Importer.isVolumeTitle(s), s)
            }
            if Importer.volumeRegex.firstMatch(in: s, range: r) != nil {
                XCTAssertTrue(Importer.volumeFirstChars.contains(s.unicodeScalars.first!), s)
            }
        }
        XCTAssertFalse(Importer.isChapterTitle("他说第一章写完了。"))
        XCTAssertTrue(Importer.isChapterTitle("第一章"))
        XCTAssertTrue(Importer.isVolumeTitle("第一卷"))
    }
}
