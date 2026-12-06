import AppKit
import XCTest
@testable import NovelWriter

/// 代码里没写出来、但功能依赖的不变量。有限域上的用穷举证明，其余用随机测试找反例。
/// 每条的编号对应 docs/INVARIANTS.md。
@MainActor
final class InvariantTests: XCTestCase {

    // MARK: I1 字数口径

    /// 穷举证明：全部 1,112,064 个 Unicode 标量上，查表 isSpace 与 Foundation 的 whitespacesAndNewlines 一致
    func testWhitespaceTableMatchesFoundationExhaustive() {
        let ws = CharacterSet.whitespacesAndNewlines
        var bad: [String] = []
        for v in UInt32(0)...0x10FFFF {
            guard let s = Unicode.Scalar(v) else { continue }
            if WordCounter.isSpace(v) != ws.contains(s) {
                bad.append("U+\(String(v, radix: 16, uppercase: true))（查表认为\(WordCounter.isSpace(v) ? "是" : "不是")空白）")
            }
        }
        XCTAssertEqual(bad, [], "字数查表与系统空白字符集不一致")
    }

    func testWordCountStringAndNSStringAgreeAndAreAdditive() {
        Prop.forAll("字数：String 和 NSString 两种数法一致；任意 UTF-16 位置切开（哪怕切在表情中间），两段之和等于整体") { r, size in
            let s = Gen.text(&r, lines: size, maxLen: size * 20, exotic: 0.2)
            let ns = s as NSString
            let whole = WordCounter.count(s)
            if let d = diff(WordCounter.count(ns), whole, "NSString 数法") { return d }
            let k = r.int(0...ns.length)
            let a = WordCounter.count(ns, range: NSRange(location: 0, length: k))
            let b = WordCounter.count(ns, range: NSRange(location: k, length: ns.length - k))
            return diff(a + b, whole, "在 \(k)/\(ns.length) 处切开后两段之和")
        }
    }

    // MARK: I2 中文数字

    /// 穷举证明 0…1,000,000，随机覆盖到万亿
    func testChineseNumberRoundTrip() {
        var bad: [String] = []
        for n in 0...1_000_000 where ChineseNumber.parse(ChineseNumber.from(n)) != n {
            bad.append("\(n)→\(ChineseNumber.from(n))")
            if bad.count > 5 { break }
        }
        XCTAssertEqual(bad, [], "中文数字写出去读不回来")
        Prop.forAll("中文数字往返（到万亿）") { r, _ in
            let n = r.int(0...9_999_999_999_999)
            return diff(ChineseNumber.parse(ChineseNumber.from(n)), n, "\(n) 写成「\(ChineseNumber.from(n))」")
        }
    }

    // MARK: I3 导出再导入 = 原书（TXT、网文 TXT、DOCX、每章一个 TXT）

    func testPlainTextExportImportRoundTrip() {
        Prop.forAll("纯文本 TXT 导出再导入：卷、章、段落、作者原样回来") { r, size in
            let b = Ref.book(&r, size, volumeTitles: r.chance(0.6))
            let lines = Importer.textLines(Exporter.plainText(b))
            let back = Importer.split(lines, title: b.title)
            if let d = Ref.firstDifference(back.volumes, Ref.expected(b)) { return d }
            return diff(Importer.findAuthor(lines), b.author, "作者")
        }
    }

    func testWebTextExportImportRoundTrip() {
        Prop.forAll("网文 TXT（段间空行或不空行）导出再导入：卷、章、段落原样回来（#15）") { r, size in
            let b = Ref.book(&r, size, volumeTitles: r.chance(0.6))
            let blank = r.chance(0.5)
            var out = ""
            for part in b.parts {
                if b.includeVolumeTitles { out += part.title + "\n\n\n" }
                for ch in part.chapters { out += Exporter.webChapter(ch, blankLine: blank) + "\n\n" }
            }
            let back = Importer.split(Importer.textLines(out), title: b.title)
            return Ref.firstDifference(back.volumes, Ref.expected(b))
        }
    }

    func testDocxExportImportRoundTrip() throws {
        try Prop.forAll("DOCX 导出再导入：卷、章、段落原样回来（#1 #5）", iterations: 100) { r, size in
            let b = Ref.book(&r, size, volumeTitles: r.chance(0.6))
            let back = Importer.split(try Importer.docxLines(Exporter.docx(b)), title: b.title)
            return Ref.firstDifference(back.volumes, Ref.expected(b))
        }
    }

    func testChapterFilesExportImportRoundTrip() throws {
        try Prop.forAll("每章一个 TXT 导出后整个文件夹导入：章、段落原样回来（#7 #9）", iterations: 30) { r, size in
            var b = Ref.book(&r, size, volumeTitles: false)
            b.parts = [ExportBook.Part(title: "第一卷", chapters: b.parts.flatMap(\.chapters))]
            let base = TempBook.folder()
            defer { try? FileManager.default.removeItem(at: base) }
            let dir = try Exporter.chapterFiles(b, to: base.appendingPathComponent(b.title))
            let back = try Importer.loadFolder(dir)
            return Ref.firstDifference(back.volumes, Ref.expected(b))
        }
    }

    func testFolderImportUsesNaturalOrder() throws {
        try Prop.forAll("导入文件夹：按文件名里的数字自然排序（2 在 10 前面）（#7）", iterations: 25) { r, size in
            let dir = TempBook.folder()
            defer { try? FileManager.default.removeItem(at: dir) }
            let k = r.int(2...(size + 2))
            for i in r.shuffled(Array(1...k)) {
                try Data("内容\(i)".utf8).write(to: dir.appendingPathComponent("\(i).txt"))
            }
            let back = try Importer.loadFolder(dir)
            return diff(back.volumes.flatMap { $0.chapters.map(\.title) }, (1...k).map(String.init), "章节顺序")
        }
    }

    /// 新发现：TXT 里以 # 开头的段落（微博话题“#xx#”、井号列表）被当成 Markdown 标题，开头的 # 被吃掉
    func testHashParagraphInTxtIsKept() {
        Prop.forAll("TXT 里以 # 开头、# 后不跟空格的段落原样保留") { r, _ in
            let p = String(repeating: "#", count: r.int(1...2)) + Gen.string(&r, from: Gen.han, len: 1...6) + r.pick(["#", ""]) + Gen.bodyParagraph(&r)
            let text = "第一章 风起\n" + Gen.bodyParagraph(&r) + "\n" + p + "\n第二章 雨落\n正文"
            let back = Importer.split(Importer.textLines(text), title: "书")
            let body = back.volumes.first?.chapters.first?.text.components(separatedBy: "\n").last
            return diff(body, p, "第一章最后一段")
        }
        // Markdown 标题照常识别
        let md = Importer.split(Importer.textLines("# 第一卷\n## 第一章\n正文"), title: "书")
        XCTAssertEqual(md.volumes.first?.title, "第一卷")
        XCTAssertEqual(md.volumes.first?.chapters.first?.title, "第一章")
    }

    // MARK: I4 编码识别

    func testEncodingDetectionRoundTrip() {
        let gb = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        Prop.forAll("编码识别：UTF-8（含/不含 BOM）、UTF-16（含/不含 BOM）、GB18030 编出的中文（≥30 字）都能原样解回（#1）") { r, size in
            var s = ""
            for _ in 0..<(30 + size * 5) { s.append(r.chance(0.8) ? r.pick(Gen.han) : r.pick(Gen.punct + Array("ab1 \n"))) }
            let encs: [(String, Data?)] = [
                ("UTF-8", s.data(using: .utf8)),
                ("UTF-8 BOM", Data([0xEF, 0xBB, 0xBF]) + Data(s.utf8)),
                ("UTF-16LE BOM", s.data(using: .utf16LittleEndian).map { Data([0xFF, 0xFE]) + $0 }),
                ("UTF-16BE BOM", s.data(using: .utf16BigEndian).map { Data([0xFE, 0xFF]) + $0 }),
                ("UTF-16LE", s.data(using: .utf16LittleEndian)),
                ("UTF-16BE", s.data(using: .utf16BigEndian)),
                ("GB18030", s.data(using: gb)),
            ]
            for (name, data) in encs {
                guard let data else { return "\(name) 编不出来" }
                if let d = diff(Importer.decodeText(data), s, name) { return d }
            }
            return nil
        }
    }

    // MARK: I5 导出的 XML 对任意文字都合法

    func testExportedXMLIsWellFormedForAnyText() {
        Prop.forAll("DOCX/EPUB 里每个 XML 文件，对任意章名、正文（含控制字符、非字符、表情）都是合法 XML（#1 #5）", iterations: 60) { r, size in
            var parts: [ExportBook.Part] = []
            for _ in 0..<r.int(1...2) {
                var chs: [ExportBook.Chapter] = []
                for _ in 0..<r.int(1...max(1, size / 4)) {
                    var ps: [String] = []
                    for _ in 0..<r.int(0...3) { ps.append(Gen.line(&r, maxLen: 20, exotic: 0.2)) }
                    chs.append(.init(title: Gen.line(&r, maxLen: 10, exotic: 0.2), paragraphs: ps))
                }
                parts.append(.init(title: Gen.line(&r, maxLen: 8, exotic: 0.2), chapters: chs))
            }
            let b = ExportBook(title: Gen.line(&r, maxLen: 8, exotic: 0.2), parts: parts, includeVolumeTitles: r.chance(0.5),
                               author: Gen.line(&r, maxLen: 4, exotic: 0.2))
            for (kind, data) in [("DOCX", Exporter.docx(b)), ("EPUB", Exporter.epub(b))] {
                guard let zip = try? ZipReader(data) else { return "\(kind) 不是有效的 zip" }
                for name in zip.entries.keys.sorted() where [".xml", ".xhtml", ".opf", ".ncx"].contains(where: { name.hasSuffix($0) }) {
                    guard let x = try? zip.read(name) else { return "\(kind) 读不出 \(name)" }
                    let p = XMLParser(data: x)
                    if !p.parse() {
                        return "\(kind) 的 \(name) 不是合法 XML（\(p.parserError?.localizedDescription ?? "")）；章名 \(parts.flatMap { $0.chapters.map(\.title) }.map { $0.unicodeScalars.map { String($0.value, radix: 16) } })"
                    }
                }
            }
            return nil
        }
    }

    func testZipWriterReaderRoundTrip() {
        Prop.forAll("ZIP：写进去的每个文件原样读回；CRC32 与标准值一致") { r, size in
            var zip = ZipWriter()
            var files: [String: Data] = [:]
            for i in 0..<r.int(0...size) {
                let name = "d\(i % 3)/\(Gen.string(&r, from: Gen.han + Array("abc"), len: 1...5))\(i).txt"
                let data = Data(Gen.text(&r, lines: 4, maxLen: 30).utf8)
                files[name] = data
                zip.add(name, data)
            }
            guard let z = try? ZipReader(zip.finish()) else { return "读不出自己写的 zip" }
            if let d = diff(Set(z.entries.keys), Set(files.keys), "文件名") { return d }
            for (k, v) in files where (try? z.read(k)) != v { return "\(k) 内容不同" }
            return diff(ZipWriter.crc32(Data("123456789".utf8)), 0xCBF4_3926, "CRC32 标准测试向量")
        }
    }
}
