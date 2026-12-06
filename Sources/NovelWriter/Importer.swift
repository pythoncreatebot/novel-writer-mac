import AppKit
import Compression
import Foundation

/// 导入结果：按卷章组织的纯文本（正文一段一行）
struct ImportedBook: Equatable {
    struct Chapter: Equatable {
        var title: String
        var text: String
    }
    struct Volume: Equatable {
        var title: String
        var chapters: [Chapter]
    }
    var title: String
    var volumes: [Volume]
    /// 从“作者：xxx”行识别出的作者
    var author: String = ""

    var chapterCount: Int { volumes.reduce(0) { $0 + $1.chapters.count } }
    var wordCount: Int { volumes.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + WordCounter.count($1.text) } } }
}

enum ImportError: LocalizedError {
    case unsupported(String)
    case unreadable
    case badDocx(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .unsupported(let ext): return "不支持 .\(ext) 文件，请选择 TXT、Word（.docx/.doc）、RTF 或 ODT。Pages 文稿请先导出为 Word。"
        case .unreadable: return "读不出文件内容，可能不是文本文件。"
        case .badDocx(let why): return "Word 文件解析失败：\(why)"
        case .empty: return "文件里没有正文。"
        }
    }
}

/// 一行文字，以及它在原文档里是否是标题样式（DOCX 的“标题 1/2”）
struct SourceLine: Equatable {
    var text: String
    var headingLevel: Int? = nil
}

enum Importer {
    static let supportedExtensions = ["txt", "text", "md", "markdown", "docx", "doc", "rtf", "odt", "html", "htm"]

    /// 读文件并自动分卷分章
    static func load(_ url: URL) throws -> ImportedBook {
        if isDirectory(url) { return try loadFolder(url) }
        let title = url.deletingPathExtension().lastPathComponent
        let lines = try readLines(url)
        var book = split(lines, title: cleanBookTitle(title))
        book.author = findAuthor(lines)
        return try nonEmpty(book)
    }

    /// 选了多个文件：一个文件一章（文件里本身有多章就照常分章），按文件名自然顺序
    static func load(_ urls: [URL]) throws -> ImportedBook {
        if urls.count == 1 { return try load(urls[0]) }
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var chapters: [ImportedBook.Chapter] = []
        var volumes: [ImportedBook.Volume] = []
        for u in sorted {
            if isDirectory(u) {
                let sub = try loadFolder(u)
                volumes += sub.volumes
            } else {
                chapters += try chaptersFromFile(u)
            }
        }
        if !chapters.isEmpty { volumes.insert(ImportedBook.Volume(title: "第一卷", chapters: chapters), at: 0) }
        let title = sorted.first.map { $0.deletingLastPathComponent().lastPathComponent } ?? "导入的书"
        return try nonEmpty(ImportedBook(title: title, volumes: volumes))
    }

    /// 一个文件夹：里面的文件各成一章；子文件夹各成一卷
    static func loadFolder(_ dir: URL) throws -> ImportedBook {
        let fm = FileManager.default
        let items = (try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]))
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var volumes: [ImportedBook.Volume] = []
        var loose: [ImportedBook.Chapter] = []
        for u in items {
            if isDirectory(u) {
                let files = ((try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
                    .filter { supportedExtensions.contains($0.pathExtension.lowercased()) }
                    .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                let chs = files.flatMap { (try? chaptersFromFile($0)) ?? [] }
                if !chs.isEmpty { volumes.append(.init(title: u.lastPathComponent, chapters: chs)) }
            } else if supportedExtensions.contains(u.pathExtension.lowercased()) {
                loose += (try? chaptersFromFile(u)) ?? []
            }
        }
        if !loose.isEmpty { volumes.insert(.init(title: volumes.isEmpty ? "第一卷" : "正文", chapters: loose), at: 0) }
        return try nonEmpty(ImportedBook(title: cleanBookTitle(dir.lastPathComponent), volumes: volumes))
    }

    private static func nonEmpty(_ book: ImportedBook) throws -> ImportedBook {
        guard book.chapterCount > 0, book.wordCount > 0 else { throw ImportError.empty }
        return book
    }

    /// 一个文件 → 章节：文件里有两个以上章名就按章名分；否则整篇一章，章名取首行（像章名时）或文件名
    static func chaptersFromFile(_ url: URL) throws -> [ImportedBook.Chapter] {
        let lines = try readLines(url).map { SourceLine(text: clean($0.text), headingLevel: $0.headingLevel) }
        let titled = lines.filter { isChapterTitle($0.text) }.count
        if titled >= 2 {
            return split(lines, title: url.deletingPathExtension().lastPathComponent).volumes.flatMap(\.chapters)
        }
        var body = lines.map(\.text).filter { !$0.isEmpty }
        var title = chapterTitle(fromFileName: url.deletingPathExtension().lastPathComponent)
        if let first = body.first, isChapterTitle(first) || (lines.first(where: { !$0.text.isEmpty })?.headingLevel != nil && first.count <= 40) {
            title = first
            body.removeFirst()
        }
        return [ImportedBook.Chapter(title: title, text: body.joined(separator: "\n"))]
    }

    /// “003-第三章 落幕” → “第三章 落幕”；“12.txt” 保持 “12”
    static func chapterTitle(fromFileName name: String) -> String {
        let stripped = name.replacingOccurrences(of: "^[0-9]+[\\s._\\-、]+", with: "", options: .regularExpression)
        return stripped.isEmpty ? name : stripped
    }

    static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    /// 按扩展名读出文字行
    static func readLines(_ url: URL) throws -> [SourceLine] {
        let ext = url.pathExtension.lowercased()
        let data = try Data(contentsOf: url)
        let lines: [SourceLine]
        switch ext {
        case "docx": lines = try docxLines(data)
        case "doc", "rtf", "odt", "html", "htm":
            // 交给系统的文档读取器（和“文本编辑”同一套）
            var attrs: NSDictionary?
            guard let a = try? NSAttributedString(url: url, options: [:], documentAttributes: &attrs) else { throw ImportError.unreadable }
            lines = textLines(a.string.replacingOccurrences(of: "\u{2028}", with: "\n"))
        case "txt", "text", "md", "markdown", "":
            guard let s = decodeText(data) else { throw ImportError.unreadable }
            lines = textLines(s)
        default: throw ImportError.unsupported(ext)
        }
        return lines
    }

    /// 文件名里常见的《》和“作者：xxx”去掉
    static func cleanBookTitle(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "《"), let r2 = t.range(of: "》", range: r.upperBound..<t.endIndex) {
            t = String(t[r.upperBound..<r2.lowerBound])
        }
        for sep in ["作者：", "作者:", " by "] {
            if let r = t.range(of: sep) { t = String(t[..<r.lowerBound]) }
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "_-—")))
        return t.isEmpty ? s : t
    }

    /// 开头 30 行里的“作者：xxx”
    static func findAuthor(_ lines: [SourceLine]) -> String {
        for l in lines.prefix(30) {
            let t = clean(l.text)
            for p in ["作者：", "作者:", "作者 ", "Author:", "author:"] where t.hasPrefix(p) {
                let a = clean(String(t.dropFirst(p.count)))
                if !a.isEmpty && a.count <= 20 { return a }
            }
        }
        return ""
    }

    // MARK: 文本编码

    /// 依次尝试 BOM、UTF-8、GB18030（含 GBK/GB2312）、Big5、UTF-16
    static func decodeText(_ data: Data) -> String? {
        var s: String?
        let b = [UInt8](data.prefix(4))
        if b.count >= 3, b[0] == 0xEF, b[1] == 0xBB, b[2] == 0xBF {
            s = String(data: data.dropFirst(3), encoding: .utf8)
        } else if b.count >= 2, b[0] == 0xFF, b[1] == 0xFE {
            s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF {
            s = String(data: data.dropFirst(2), encoding: .utf16BigEndian)
        }
        if s == nil { s = String(data: data, encoding: .utf8) }
        if s == nil, data.count % 2 == 0 {
            // 没有 BOM 的 UTF-16：两种字节序都试，取解出来像中文/英文文本的那个
            for enc in [String.Encoding.utf16LittleEndian, .utf16BigEndian] {
                if let t = String(data: data, encoding: enc), textScore(t) > 0.9 { s = t; break }
            }
        }
        if s == nil { s = String(data: data, encoding: encoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))) }
        if s == nil { s = String(data: data, encoding: encoding(CFStringEncoding(CFStringEncodings.big5.rawValue))) }
        guard var text = s else { return nil }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        return text
    }

    private static func encoding(_ cf: CFStringEncoding) -> String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    /// 常见字符（汉字、中文标点、ASCII、全角符号）所占比例
    private static func textScore(_ s: String) -> Double {
        var good = 0, total = 0
        for u in s.unicodeScalars.prefix(2000) {
            total += 1
            switch u.value {
            case 0x09, 0x0A, 0x0D, 0x20...0x7E, 0x3000...0x303F, 0x4E00...0x9FFF, 0xFF00...0xFFEF, 0x2010...0x206F: good += 1
            default: break
            }
        }
        return total == 0 ? 0 : Double(good) / Double(total)
    }

    /// 按行切开，换行符和 NSString.enumerateLines 一致（\n、\r、\r\n、U+0085、U+2028、U+2029），
    /// 末尾的换行不多出一个空行。直接在 Swift 字符串上切：enumerateLines 切出的是桥接字符串，
    /// 之后拼接、修剪每个字都要走一次 Objective-C 调用，几十万字导入慢好几倍。
    static func splitLines(_ s: String) -> [String] {
        var s = s
        s.makeContiguousUTF8()   // 从 NSString 来的（RTF、GB18030 解码）先转成原生字符串
        let us = s.unicodeScalars
        var out: [String] = []
        var start = us.startIndex
        var i = start
        while i < us.endIndex {
            switch us[i] {
            case "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}":
                out.append(String(us[start..<i]))
                var next = us.index(after: i)
                if us[i] == "\r", next < us.endIndex, us[next] == "\n" { next = us.index(after: next) }
                start = next
                i = next
            default:
                i = us.index(after: i)
            }
        }
        if start < us.endIndex { out.append(String(us[start..<us.endIndex])) }
        return out
    }

    static func textLines(_ s: String) -> [SourceLine] {
        let lines = splitLines(s).map { SourceLine(text: $0) }
        // Markdown 标题：# 第一卷 / ## 第一章。# 后面必须有空格（CommonMark 的规定），
        // 否则 TXT 里“#话题#”这类段落会被当成标题、开头的 # 被吃掉
        return lines.map { l in
            // 绝大多数行不以 # 开头：先看第一个非空格字符，免得每行都复制一遍
            guard let first = l.text.unicodeScalars.first(where: { !CharacterSet.whitespaces.contains($0) }), first == "#" else { return l }
            let t = l.text.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("#") else { return l }
            let level = t.prefix { $0 == "#" }.count
            guard let after = t.dropFirst(level).first, after == " " || after == "\t" || after == "\u{3000}" else { return l }
            let rest = t.dropFirst(level).trimmingCharacters(in: .whitespaces)
            guard level <= 6, !rest.isEmpty else { return l }
            return SourceLine(text: rest, headingLevel: level)
        }
    }

    // MARK: 分章

    private static let numerals = "0-9０-９零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟"
    private static let sep = "[\\s\u{3000}:：、.．·\\-—_]"
    static let chapterRegex = try! NSRegularExpression(pattern:
        "^(?:正文[\\s\u{3000}]*)?(第[\(numerals)]+[章回节集幕话折]|(序章|序言|序幕|楔子|引子|引言|前言|尾声|后记|终章|完结感言|番外|外传|间章)(?=\(sep)|[\(numerals)]|$)|Chapter\\s*\\d+|CHAPTER\\s*\\d+)")
    static let volumeRegex = try! NSRegularExpression(pattern: "^第[\(numerals)]+[卷部册](?=\(sep)|$)|^(卷[\(numerals)]+)(?=\(sep)|$)")

    private static let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\u{FEFF}\t"))
    private static let bracketPairs: [Character: Character] = ["【": "】", "[": "]", "〖": "〗", "［": "］", "《": "》"]

    static func clean(_ line: String) -> String {
        let t = line.trimmingCharacters(in: trimSet)
        // 【第一章 风起】、[第一章]、〖第一卷〗：去掉外面的括号
        let pairs = bracketPairs
        if let f = t.first, let close = pairs[f], t.last == close, t.count > 2 {
            let inner = String(t.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if isChapterTitle(inner) || isVolumeTitle(inner) { return inner }
        }
        return t
    }

    /// “1. 风起”“12、重逢”这类纯数字章名：至少 3 个、编号大致连续才认，避免把正文里的列表当章名
    static let numericTitleRegex = try! NSRegularExpression(pattern: "^([0-9]{1,4})[.、．:：\\s]\\s*\\S.{0,30}$")
    static func numericTitleIndices(_ lines: [SourceLine]) -> Set<Int> {
        var hits: [(Int, Int)] = []
        for (i, l) in lines.enumerated() where l.text.count <= 36 && !looksLikeSentence(l.text) {
            let ns = l.text as NSString
            if let m = numericTitleRegex.firstMatch(in: l.text, range: NSRange(location: 0, length: ns.length)),
               let n = Int(ns.substring(with: m.range(at: 1))) {
                hits.append((i, n))
            }
        }
        guard hits.count >= 3 else { return [] }
        let consecutive = zip(hits, hits.dropFirst()).filter { $1.1 == $0.1 + 1 }.count
        guard Double(consecutive) >= Double(hits.count - 1) * 0.8 else { return [] }
        return Set(hits.map(\.0))
    }

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// 两个标题正则都锚在行首，能匹配的行第一个字只可能是这些。
    /// 先看首字，绝大多数正文行不用数字数、不用跑正则（几十万字导入快很多）
    static let chapterFirstChars: Set<Unicode.Scalar> = ["正", "第", "序", "楔", "引", "前", "尾", "后", "终", "完", "番", "外", "间", "C"]
    static let volumeFirstChars: Set<Unicode.Scalar> = ["第", "卷"]

    /// 不超过 max 个字（UTF-16 长度不超过时一定不超过，不用逐字数）
    private static func isShort(_ s: String, max: Int) -> Bool {
        s.utf16.count <= max || s.count <= max
    }

    /// 像标题的行：短、以“第X章”等开头，不像一句正文
    static func isChapterTitle(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first, chapterFirstChars.contains(f),
              isShort(s, max: 40), matches(chapterRegex, s) else { return false }
        return !looksLikeSentence(s)
    }

    static func isVolumeTitle(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first, volumeFirstChars.contains(f),
              isShort(s, max: 40), matches(volumeRegex, s) else { return false }
        return !looksLikeSentence(s)
    }

    /// “第一章写完了，他说。”这样的正文
    private static func looksLikeSentence(_ s: String) -> Bool {
        let punct = s.filter { "，。！？；,;!?”\"".contains($0) }.count
        if s.hasSuffix("。") || s.hasSuffix("，") { return true }
        return punct >= 2 && s.count > 20
    }

    /// 按章节标题分卷分章。
    /// 优先认“第X章/第X卷”等标题；认不出时退回到 Word/Markdown 的标题样式；
    /// 都没有就整篇按长度切成若干部分，免得一章几十万字。
    static func split(_ lines: [SourceLine], title: String) -> ImportedBook {
        // clean 里的 trimmingCharacters 返回桥接字符串：转成原生的，后面拼接整章正文快得多
        let cleaned = lines.map { l -> SourceLine in
            var t = clean(l.text)
            t.makeContiguousUTF8()
            return SourceLine(text: t, headingLevel: l.headingLevel)
        }
        let regexChapters = cleaned.filter { isChapterTitle($0.text) }.count
        let headingLevels = Set(cleaned.compactMap(\.headingLevel))
        let numeric = regexChapters == 0 && headingLevels.isEmpty ? numericTitleIndices(cleaned) : []

        enum Kind { case volume, chapter, body }
        func kind(_ l: SourceLine) -> Kind {
            if regexChapters > 0 {
                if isVolumeTitle(l.text) { return .volume }
                if isChapterTitle(l.text) { return .chapter }
                // 正则认出了章，但 Word 里另有“标题 1”且不是章：当卷
                if let lv = l.headingLevel, lv == headingLevels.min(), headingLevels.count > 1, !l.text.isEmpty { return .volume }
                return .body
            }
            if let lv = l.headingLevel, !l.text.isEmpty {
                if isVolumeTitle(l.text) { return .volume }
                if headingLevels.count > 1 && lv == headingLevels.min() { return .volume }
                return .chapter
            }
            if isVolumeTitle(l.text) { return .volume }
            return .body
        }

        var volumes: [ImportedBook.Volume] = []
        var curVolume: ImportedBook.Volume?
        var curChapter: ImportedBook.Chapter?
        var curBody: [String] = []
        var preface: [String] = []

        func closeChapter() {
            guard var ch = curChapter else { return }
            ch.text = curBody.joined(separator: "\n")
            if curVolume == nil { curVolume = ImportedBook.Volume(title: "第一卷", chapters: []) }
            curVolume!.chapters.append(ch)
            curChapter = nil
            curBody = []
        }
        func closeVolume() {
            closeChapter()
            if let v = curVolume { volumes.append(v) }
            curVolume = nil
        }

        for (index, l) in cleaned.enumerated() {
            switch numeric.contains(index) ? .chapter : kind(l) {
            case .volume:
                closeVolume()
                curVolume = ImportedBook.Volume(title: l.text, chapters: [])
            case .chapter:
                closeChapter()
                var t = l.text
                if t.hasPrefix("正文"), t.count > 2 { t = clean(String(t.dropFirst(2))) }
                curChapter = ImportedBook.Chapter(title: t, text: "")
            case .body:
                guard !l.text.isEmpty else { continue }
                if curChapter != nil {
                    curBody.append(l.text)
                } else if curVolume == nil {
                    preface.append(l.text) // 第一章之前的文字
                } else {
                    // 卷名和本卷第一章之间的文字
                    curChapter = ImportedBook.Chapter(title: "引子", text: "")
                    curBody.append(l.text)
                }
            }
        }
        closeVolume()

        // 开头只有书名/作者的几行就丢掉，否则留作“前言”
        while let first = preface.first {
            let t = first.replacingOccurrences(of: "《", with: "").replacingOccurrences(of: "》", with: "")
            let isTitleLine = t == title || (first.hasPrefix("《") && first.hasSuffix("》")) || first.hasPrefix("书名")
            guard isTitleLine || first.hasPrefix("作者") || first.lowercased().hasPrefix("author") else { break }
            preface.removeFirst()
        }
        preface.removeAll { ["目录", "目 录", "目錄", "正文"].contains($0) }
        // 只剩一两行短字（多半是书名、副标题）就不单独成章
        volumes = dropTableOfContents(volumes).filter { !$0.chapters.isEmpty }
        if !volumes.isEmpty, preface.count <= 2, preface.allSatisfy({ $0.count <= 30 && !$0.contains("。") }) { preface = [] }
        if !preface.isEmpty {
            let pre = ImportedBook.Chapter(title: "前言", text: preface.joined(separator: "\n"))
            if volumes.isEmpty {
                volumes = [ImportedBook.Volume(title: "第一卷", chapters: [pre])]
            } else {
                volumes[0].chapters.insert(pre, at: 0)
            }
        }


        // 一章都没认出来、又很长：按段落切成若干部分
        if regexChapters == 0 && headingLevels.isEmpty && numeric.isEmpty, volumes.count == 1, volumes[0].chapters.count == 1 {
            let text = volumes[0].chapters[0].text
            if text.count > 30_000 {
                volumes[0].chapters = chunk(text, size: 8_000)
            } else {
                volumes[0].chapters[0].title = "第一章"
            }
        }
        return ImportedBook(title: title, volumes: volumes)
    }

    /// 很多 TXT 开头有目录：一串没有正文的章节名，后面才是正文。去掉这些空章。
    static func dropTableOfContents(_ volumes: [ImportedBook.Volume]) -> [ImportedBook.Volume] {
        let all = volumes.flatMap(\.chapters)
        var later: [String: Int] = [:]
        for ch in all where !ch.text.isEmpty { later[ch.title, default: 0] += 1 }
        let emptyCount = all.filter(\.text.isEmpty).count
        guard emptyCount > 0 else { return volumes }
        return volumes.map { v in
            var v = v
            v.chapters = v.chapters.filter { ch in !(ch.text.isEmpty && later[ch.title] != nil) }
            return v
        }
    }

    static func chunk(_ text: String, size: Int) -> [ImportedBook.Chapter] {
        var parts: [ImportedBook.Chapter] = []
        var buf: [String] = []
        var n = 0
        func flush() {
            guard !buf.isEmpty else { return }
            parts.append(.init(title: "第" + ChineseNumber.from(parts.count + 1) + "部分", text: buf.joined(separator: "\n")))
            buf = []; n = 0
        }
        for p in text.components(separatedBy: "\n") {
            buf.append(p); n += p.count
            if n >= size { flush() }
        }
        flush()
        return parts
    }

    // MARK: DOCX

    static func docxLines(_ data: Data) throws -> [SourceLine] {
        let zip: ZipReader
        do { zip = try ZipReader(data) } catch { throw ImportError.badDocx("不是有效的 .docx（zip）文件") }
        guard let xml = try zip.read("word/document.xml") else { throw ImportError.badDocx("缺少 word/document.xml") }
        let styles = (try? zip.read("word/styles.xml")).flatMap { $0 }.map(DocxStyles.parse) ?? [:]
        let parser = DocxParser(styles: styles)
        let p = XMLParser(data: xml)
        p.delegate = parser
        guard p.parse() else { throw ImportError.badDocx(p.parserError?.localizedDescription ?? "XML 错误") }
        return parser.lines
    }
}

/// styles.xml：样式 ID → 大纲级别（“标题 1”=1）
enum DocxStyles {
    static func parse(_ data: Data) -> [String: Int] {
        let d = Delegate()
        let p = XMLParser(data: data)
        p.delegate = d
        p.parse()
        return d.levels
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var levels: [String: Int] = [:]
        private var styleID: String?
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            switch localName(name) {
            case "style": styleID = attr(attributes, "styleId")
            case "name":
                if let id = styleID, let v = attr(attributes, "val")?.lowercased() {
                    if v.hasPrefix("heading "), let n = Int(v.dropFirst(8)) { levels[id] = n }
                    if v == "title" { levels[id] = 0 }
                }
            case "outlineLvl":
                if let id = styleID, let v = attr(attributes, "val"), let n = Int(v), n < 9 { levels[id] = n + 1 }
            default: break
            }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if localName(name) == "style" { styleID = nil }
        }
    }
}

private func localName(_ qname: String) -> String {
    if let i = qname.lastIndex(of: ":") { return String(qname[qname.index(after: i)...]) }
    return qname
}

private func attr(_ a: [String: String], _ local: String) -> String? {
    for (k, v) in a where localName(k) == local { return v }
    return nil
}

/// 从 document.xml 取出段落文字和标题级别
private final class DocxParser: NSObject, XMLParserDelegate {
    let styles: [String: Int]
    var lines: [SourceLine] = []
    private var text = ""
    private var level: Int?
    private var inText = false
    private var depthInDeleted = 0

    init(styles: [String: Int]) { self.styles = styles }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch localName(name) {
        case "p": text = ""; level = nil
        case "t": inText = depthInDeleted == 0
        case "tab": if depthInDeleted == 0 { text += " " }
        case "br", "cr":
            // 段内换行：当作分段（中文书稿里基本都是这个意思）
            if depthInDeleted == 0 { finishParagraph(keepLevel: true) }
        case "del", "moveFrom": depthInDeleted += 1
        case "pStyle":
            if let v = attr(attributes, "val") {
                if let lv = styles[v] { level = lv == 0 ? nil : lv }
                else if v.lowercased().hasPrefix("heading"), let n = Int(v.dropFirst(7)) { level = n }
            }
        case "outlineLvl":
            if let v = attr(attributes, "val"), let n = Int(v), n < 9 { level = n + 1 }
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch localName(name) {
        case "t": inText = false
        case "p": finishParagraph(keepLevel: false)
        case "del", "moveFrom": depthInDeleted = max(0, depthInDeleted - 1)
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { text += string }
    }

    private func finishParagraph(keepLevel: Bool) {
        lines.append(SourceLine(text: text, headingLevel: level))
        text = ""
        if !keepLevel { level = nil }
    }
}

// MARK: - 最小 ZIP 读取器（存储 + deflate，够读 .docx）

struct ZipReader {
    struct Entry { let name: String; let method: UInt16; let compressedSize: Int; let size: Int; let localOffset: Int }
    enum ZipError: Error { case notZip, corrupt, unsupportedMethod }

    let data: Data
    private(set) var entries: [String: Entry] = [:]

    init(_ data: Data) throws {
        self.data = Data(data) // 下标从 0 开始
        let countTotal = self.data.count
        guard countTotal >= 22 else { throw ZipError.notZip }
        try self.data.withUnsafeBytes { rawBuf in
            let bytes = rawBuf.bindMemory(to: UInt8.self)
            var eocd = -1
            var i = countTotal - 22
            let stop = max(0, countTotal - 22 - 65_535)
            while i >= stop {
                if bytes[i] == 0x50, bytes[i + 1] == 0x4B, bytes[i + 2] == 0x05, bytes[i + 3] == 0x06 { eocd = i; break }
                i -= 1
            }
            guard eocd >= 0 else { throw ZipError.notZip }
            let count = Int(Self.u16(bytes, eocd + 10))
            var p = Int(Self.u32(bytes, eocd + 16))
            for _ in 0..<count {
                guard p + 46 <= countTotal, Self.u32(bytes, p) == 0x02014b50 else { throw ZipError.corrupt }
                let method = Self.u16(bytes, p + 10)
                let csize = Int(Self.u32(bytes, p + 20))
                let size = Int(Self.u32(bytes, p + 24))
                let nlen = Int(Self.u16(bytes, p + 28))
                let elen = Int(Self.u16(bytes, p + 30))
                let clen = Int(Self.u16(bytes, p + 32))
                let off = Int(Self.u32(bytes, p + 42))
                guard p + 46 + nlen <= countTotal else { throw ZipError.corrupt }
                let name = String(decoding: UnsafeBufferPointer(rebasing: bytes[(p + 46)..<(p + 46 + nlen)]), as: UTF8.self)
                entries[name] = Entry(name: name, method: method, compressedSize: csize, size: size, localOffset: off)
                p += 46 + nlen + elen + clen
            }
        }
    }

    func read(_ name: String) throws -> Data? {
        guard let e = entries[name] else { return nil }
        let p = e.localOffset
        guard p + 30 <= data.count else { throw ZipError.corrupt }
        let nlen = Int(data[p + 26]) | Int(data[p + 27]) << 8
        let elen = Int(data[p + 28]) | Int(data[p + 29]) << 8
        let start = p + 30 + nlen + elen
        guard start + e.compressedSize <= data.count else { throw ZipError.corrupt }
        let raw = data.subdata(in: start..<(start + e.compressedSize))
        switch e.method {
        case 0: return raw
        case 8: return try Self.inflate(raw, size: e.size)
        default: throw ZipError.unsupportedMethod
        }
    }

    /// COMPRESSION_ZLIB 在 Apple 平台上就是原始 deflate（RFC 1951），正好是 zip 用的格式
    static func inflate(_ raw: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            raw.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, raw.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw ZipError.corrupt }
        return out
    }

    private static func u16(_ b: UnsafeBufferPointer<UInt8>, _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    private static func u32(_ b: UnsafeBufferPointer<UInt8>, _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}
