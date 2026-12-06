import AppKit
import Compression
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct ImportedBook: Equatable {
    struct Chapter: Equatable { var title: String; var text: String }
    struct Volume: Equatable { var title: String; var chapters: [Chapter] }
    var title: String
    var volumes: [Volume]
    var author: String = ""
    var chapterCount: Int { volumes.reduce(0) { $0 + $1.chapters.count } }
    var wordCount: Int { volumes.reduce(0) { $0 + $1.chapters.reduce(0) { $0 + WordCounter.count($1.text) } } }
}

enum ImportError: LocalizedError {
    case unsupported(String), unreadable, badDocx(String), empty
    var errorDescription: String? {
        switch self {
        case .unsupported(let ext): "不支持 .\(ext) 文件，请选择 TXT、Word（.docx/.doc）、RTF 或 ODT。Pages 文稿请先导出为 Word。"
        case .unreadable: "读不出文件内容，可能不是文本文件。"
        case .badDocx(let why): "Word 文件解析失败：\(why)"
        case .empty: "文件里没有正文。"
        }
    }
}

struct SourceLine: Equatable { var text: String; var headingLevel: Int? = nil }

enum Importer {
    static let supportedExtensions = ["txt", "text", "md", "markdown", "docx", "doc", "rtf", "odt", "html", "htm"]

    static func load(_ url: URL) throws -> ImportedBook {
        if isDirectory(url) { return try loadFolder(url) }
        let lines = try readLines(url)
        var book = split(lines, title: cleanBookTitle(url.deletingPathExtension().lastPathComponent))
        book.author = findAuthor(lines)
        return try nonEmpty(book)
    }

    static func load(_ urls: [URL]) throws -> ImportedBook {
        if urls.count == 1 { return try load(urls[0]) }
        let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var chapters: [ImportedBook.Chapter] = [], volumes: [ImportedBook.Volume] = []
        for u in sorted {
            if isDirectory(u) { volumes += try loadFolder(u).volumes } else { chapters += try chaptersFromFile(u) }
        }
        if !chapters.isEmpty { volumes.insert(.init(title: "第一卷", chapters: chapters), at: 0) }
        return try nonEmpty(ImportedBook(title: sorted.first?.deletingLastPathComponent().lastPathComponent ?? "导入的书", volumes: volumes))
    }

    static func loadFolder(_ dir: URL) throws -> ImportedBook {
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        var volumes: [ImportedBook.Volume] = [], loose: [ImportedBook.Chapter] = []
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
        guard book.chapterCount > 0, book.wordCount > 0 else { throw ImportError.empty }; return book
    }

    static func chaptersFromFile(_ url: URL) throws -> [ImportedBook.Chapter] {
        let lines = try readLines(url).map { SourceLine(text: clean($0.text), headingLevel: $0.headingLevel) }
        if lines.filter({ isChapterTitle($0.text) }).count >= 2 {
            return split(lines, title: url.deletingPathExtension().lastPathComponent).volumes.flatMap(\.chapters)
        }
        var body = lines.map(\.text).filter { !$0.isEmpty }
        var title = chapterTitle(fromFileName: url.deletingPathExtension().lastPathComponent)
        if let first = body.first, isChapterTitle(first) || (lines.first(where: { !$0.text.isEmpty })?.headingLevel != nil && first.count <= 40) {
            title = first; body.removeFirst()
        }
        return [ImportedBook.Chapter(title: title, text: body.joined(separator: "\n"))]
    }

    static func chapterTitle(fromFileName name: String) -> String {
        let s = name.replacingOccurrences(of: "^[0-9]+[\\s._\\-、]+", with: "", options: .regularExpression)
        return s.isEmpty ? name : s
    }

    static func isDirectory(_ url: URL) -> Bool { (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }

    static func readLines(_ url: URL) throws -> [SourceLine] {
        let ext = url.pathExtension.lowercased(), data = try Data(contentsOf: url)
        switch ext {
        case "docx": return try docxLines(data)
        case "doc", "rtf", "odt", "html", "htm":
            var attrs: NSDictionary?
            guard let a = try? NSAttributedString(url: url, options: [:], documentAttributes: &attrs) else { throw ImportError.unreadable }
            return textLines(a.string.replacingOccurrences(of: "\u{2028}", with: "\n"))
        case "txt", "text", "md", "markdown", "":
            guard let s = decodeText(data) else { throw ImportError.unreadable }; return textLines(s)
        default: throw ImportError.unsupported(ext)
        }
    }

    static func cleanBookTitle(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "《"), let r2 = t.range(of: "》", range: r.upperBound..<t.endIndex) { t = String(t[r.upperBound..<r2.lowerBound]) }
        for sep in ["作者：", "作者:", " by "] { if let r = t.range(of: sep) { t = String(t[..<r.lowerBound]) } }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "_-—")))
        return t.isEmpty ? s : t
    }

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

    static func decodeText(_ data: Data) -> String? {
        var s: String?; let b = [UInt8](data.prefix(4))
        if b.count >= 3, b[0] == 0xEF, b[1] == 0xBB, b[2] == 0xBF { s = String(data: data.dropFirst(3), encoding: .utf8) }
        else if b.count >= 2, b[0] == 0xFF, b[1] == 0xFE { s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) }
        else if b.count >= 2, b[0] == 0xFE, b[1] == 0xFF { s = String(data: data.dropFirst(2), encoding: .utf16BigEndian) }
        if s == nil { s = String(data: data, encoding: .utf8) }
        if s == nil, data.count % 2 == 0 {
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

    private static func encoding(_ cf: CFStringEncoding) -> String.Encoding { String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)) }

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

    static func splitLines(_ s: String) -> [String] {
        var s = s; s.makeContiguousUTF8()
        let us = s.unicodeScalars; var out: [String] = [], start = us.startIndex, i = start
        while i < us.endIndex {
            switch us[i] {
            case "\n", "\r", "\u{85}", "\u{2028}", "\u{2029}":
                out.append(String(us[start..<i]))
                var next = us.index(after: i)
                if us[i] == "\r", next < us.endIndex, us[next] == "\n" { next = us.index(after: next) }
                start = next; i = next
            default: i = us.index(after: i)
            }
        }
        if start < us.endIndex { out.append(String(us[start..<us.endIndex])) }
        return out
    }

    static func textLines(_ s: String) -> [SourceLine] {
        splitLines(s).map { raw in
            guard let first = raw.unicodeScalars.first(where: { !CharacterSet.whitespaces.contains($0) }), first == "#" else { return SourceLine(text: raw) }
            let t = raw.trimmingCharacters(in: .whitespaces), level = t.prefix { $0 == "#" }.count
            guard level > 0, level <= 6, let after = t.dropFirst(level).first, after == " " || after == "\t" || after == "\u{3000}" else { return SourceLine(text: raw) }
            let rest = t.dropFirst(level).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? SourceLine(text: raw) : SourceLine(text: rest, headingLevel: level)
        }
    }

    // MARK: 分章

    private static let numerals = "0-9０-９零〇一二两三四五六七八九十百千万壹贰叁肆伍陆柒捌玖拾佰仟"
    private static let sep = "[\\s\u{3000}:：、.．·\\-—_]"
    static let chapterRegex = try! NSRegularExpression(pattern:
        "^(?:正文[\\s\u{3000}]*)?(第[\(numerals)]+[章回节集幕话折]|(序章|序言|序幕|楔子|引子|引言|前言|尾声|后记|终章|完结感言|番外|外传|间章)(?=\(sep)|[\(numerals)]|$)|Chapter\\s*\\d+|CHAPTER\\s*\\d+)")
    static let volumeRegex = try! NSRegularExpression(pattern: "^第[\(numerals)]+[卷部册](?=\(sep)|$)|^(卷[\(numerals)]+)(?=\(sep)|$)")
    static let numericTitleRegex = try! NSRegularExpression(pattern: "^([0-9]{1,4})[.、．:：\\s]\\s*\\S.{0,30}$")
    private static let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\u{FEFF}\t"))
    private static let bracketPairs: [Character: Character] = ["【": "】", "[": "]", "〖": "〗", "［": "］", "《": "》"]
    static let chapterFirstChars: Set<Unicode.Scalar> = ["正", "第", "序", "楔", "引", "前", "尾", "后", "终", "完", "番", "外", "间", "C"]
    static let volumeFirstChars: Set<Unicode.Scalar> = ["第", "卷"]

    static func clean(_ line: String) -> String {
        let t = line.trimmingCharacters(in: trimSet)
        if let f = t.first, let close = bracketPairs[f], t.last == close, t.count > 2 {
            let inner = String(t.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            if isChapterTitle(inner) || isVolumeTitle(inner) { return inner }
        }
        return t
    }

    static func numericTitleIndices(_ lines: [SourceLine]) -> Set<Int> {
        var hits: [(Int, Int)] = []
        for (i, l) in lines.enumerated() where l.text.count <= 36 && !looksLikeSentence(l.text) {
            let ns = l.text as NSString
            if let m = numericTitleRegex.firstMatch(in: l.text, range: NSRange(location: 0, length: ns.length)),
               let n = Int(ns.substring(with: m.range(at: 1))) { hits.append((i, n)) }
        }
        guard hits.count >= 3, Double(zip(hits, hits.dropFirst()).filter { $1.1 == $0.1 + 1 }.count) >= Double(hits.count - 1) * 0.8 else { return [] }
        return Set(hits.map(\.0))
    }

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }
    private static func isShort(_ s: String, max: Int) -> Bool { s.utf16.count <= max || s.count <= max }
    static func isChapterTitle(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first, chapterFirstChars.contains(f), isShort(s, max: 40), matches(chapterRegex, s) else { return false }
        return !looksLikeSentence(s)
    }
    static func isVolumeTitle(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first, volumeFirstChars.contains(f), isShort(s, max: 40), matches(volumeRegex, s) else { return false }
        return !looksLikeSentence(s)
    }
    private static func looksLikeSentence(_ s: String) -> Bool {
        if s.hasSuffix("。") || s.hasSuffix("，") { return true }
        return s.filter { "，。！？；,;!?”\"".contains($0) }.count >= 2 && s.count > 20
    }

    static func split(_ lines: [SourceLine], title: String) -> ImportedBook {
        let cleaned = lines.map { l -> SourceLine in var t = clean(l.text); t.makeContiguousUTF8(); return SourceLine(text: t, headingLevel: l.headingLevel) }
        let regexChapters = cleaned.filter { isChapterTitle($0.text) }.count
        let headingLevels = Set(cleaned.compactMap(\.headingLevel))
        let numeric = regexChapters == 0 && headingLevels.isEmpty ? numericTitleIndices(cleaned) : []

        enum Kind { case volume, chapter, body }
        func kind(_ l: SourceLine) -> Kind {
            if regexChapters > 0 {
                if isVolumeTitle(l.text) { return .volume }
                if isChapterTitle(l.text) { return .chapter }
                if let lv = l.headingLevel, lv == headingLevels.min(), headingLevels.count > 1, !l.text.isEmpty { return .volume }
                return .body
            }
            if let lv = l.headingLevel, !l.text.isEmpty {
                if isVolumeTitle(l.text) || (headingLevels.count > 1 && lv == headingLevels.min()) { return .volume }
                return .chapter
            }
            return isVolumeTitle(l.text) ? .volume : .body
        }

        var volumes: [ImportedBook.Volume] = [], curVol: ImportedBook.Volume?, curCh: ImportedBook.Chapter?, curBody: [String] = [], preface: [String] = []
        func closeCh() {
            guard var ch = curCh else { return }
            ch.text = curBody.joined(separator: "\n")
            if curVol == nil { curVol = .init(title: "第一卷", chapters: []) }
            curVol!.chapters.append(ch); curCh = nil; curBody = []
        }
        func closeVol() { closeCh(); if let v = curVol { volumes.append(v) }; curVol = nil }

        for (index, l) in cleaned.enumerated() {
            switch numeric.contains(index) ? .chapter : kind(l) {
            case .volume: closeVol(); curVol = .init(title: l.text, chapters: [])
            case .chapter:
                closeCh(); var t = l.text
                if t.hasPrefix("正文"), t.count > 2 { t = clean(String(t.dropFirst(2))) }
                curCh = .init(title: t, text: "")
            case .body:
                guard !l.text.isEmpty else { continue }
                if curCh != nil { curBody.append(l.text) }
                else if curVol == nil { preface.append(l.text) }
                else { curCh = .init(title: "引子", text: ""); curBody.append(l.text) }
            }
        }
        closeVol()

        while let first = preface.first {
            let t = first.replacingOccurrences(of: "《", with: "").replacingOccurrences(of: "》", with: "")
            guard t == title || (first.hasPrefix("《") && first.hasSuffix("》")) || first.hasPrefix("书名")
                    || first.hasPrefix("作者") || first.lowercased().hasPrefix("author") else { break }
            preface.removeFirst()
        }
        preface.removeAll { ["目录", "目 录", "目錄", "正文"].contains($0) }
        volumes = dropTableOfContents(volumes).filter { !$0.chapters.isEmpty }
        if !volumes.isEmpty, preface.count <= 2, preface.allSatisfy({ $0.count <= 30 && !$0.contains("。") }) { preface = [] }
        if !preface.isEmpty {
            let pre = ImportedBook.Chapter(title: "前言", text: preface.joined(separator: "\n"))
            if volumes.isEmpty { volumes = [.init(title: "第一卷", chapters: [pre])] } else { volumes[0].chapters.insert(pre, at: 0) }
        }
        if regexChapters == 0 && headingLevels.isEmpty && numeric.isEmpty, volumes.count == 1, volumes[0].chapters.count == 1 {
            let text = volumes[0].chapters[0].text
            if text.count > 30_000 { volumes[0].chapters = chunk(text, size: 8_000) } else { volumes[0].chapters[0].title = "第一章" }
        }
        return ImportedBook(title: title, volumes: volumes)
    }

    static func dropTableOfContents(_ volumes: [ImportedBook.Volume]) -> [ImportedBook.Volume] {
        let all = volumes.flatMap(\.chapters)
        guard all.contains(where: { $0.text.isEmpty }) else { return volumes }
        let nonEmpty = Set(all.filter { !$0.text.isEmpty }.map(\.title))
        return volumes.map { v in var v = v; v.chapters = v.chapters.filter { !($0.text.isEmpty && nonEmpty.contains($0.title)) }; return v }
    }

    static func chunk(_ text: String, size: Int) -> [ImportedBook.Chapter] {
        var parts: [ImportedBook.Chapter] = [], buf: [String] = [], n = 0
        func flush() { guard !buf.isEmpty else { return }; parts.append(.init(title: "第" + ChineseNumber.from(parts.count + 1) + "部分", text: buf.joined(separator: "\n"))); buf = []; n = 0 }
        for p in text.components(separatedBy: "\n") { buf.append(p); n += p.count; if n >= size { flush() } }
        flush(); return parts
    }

    static func docxLines(_ data: Data) throws -> [SourceLine] {
        let zip: ZipReader; do { zip = try ZipReader(data) } catch { throw ImportError.badDocx("不是有效的 .docx（zip）文件") }
        guard let xml = try zip.read("word/document.xml") else { throw ImportError.badDocx("缺少 word/document.xml") }
        let styles = (try? zip.read("word/styles.xml")).flatMap { $0 }.map(DocxStyles.parse) ?? [:]
        let parser = DocxParser(styles: styles), p = XMLParser(data: xml); p.delegate = parser
        guard p.parse() else { throw ImportError.badDocx(p.parserError?.localizedDescription ?? "XML 错误") }
        return parser.lines
    }
}

enum DocxStyles {
    static func parse(_ data: Data) -> [String: Int] {
        let d = Delegate(), p = XMLParser(data: data); p.delegate = d; p.parse(); return d.levels
    }
    private final class Delegate: NSObject, XMLParserDelegate {
        var levels: [String: Int] = [:]; private var styleID: String?
        func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
            switch localName(name) {
            case "style": styleID = attr(a, "styleId")
            case "name":
                if let id = styleID, let v = attr(a, "val")?.lowercased() {
                    if v.hasPrefix("heading "), let n = Int(v.dropFirst(8)) { levels[id] = n } else if v == "title" { levels[id] = 0 }
                }
            case "outlineLvl": if let id = styleID, let v = attr(a, "val"), let n = Int(v), n < 9 { levels[id] = n + 1 }
            default: break
            }
        }
        func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if localName(name) == "style" { styleID = nil }
        }
    }
}

private func localName(_ q: String) -> String { q.lastIndex(of: ":").map { String(q[q.index(after: $0)...]) } ?? q }
private func attr(_ a: [String: String], _ local: String) -> String? { a.first { localName($0.key) == local }?.value }

private final class DocxParser: NSObject, XMLParserDelegate {
    let styles: [String: Int]; var lines: [SourceLine] = []
    private var text = "", level: Int?, inText = false, depthInDeleted = 0
    init(styles: [String: Int]) { self.styles = styles }
    func parser(_ p: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch localName(name) {
        case "p": text = ""; level = nil
        case "t": inText = depthInDeleted == 0
        case "tab": if depthInDeleted == 0 { text += " " }
        case "br", "cr": if depthInDeleted == 0 { finish(keepLevel: true) }
        case "del", "moveFrom": depthInDeleted += 1
        case "pStyle":
            if let v = attr(a, "val") {
                if let lv = styles[v] { level = lv == 0 ? nil : lv }
                else if v.lowercased().hasPrefix("heading"), let n = Int(v.dropFirst(7)) { level = n }
            }
        case "outlineLvl": if let v = attr(a, "val"), let n = Int(v), n < 9 { level = n + 1 }
        default: break
        }
    }
    func parser(_ p: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch localName(name) { case "t": inText = false; case "p": finish(keepLevel: false); case "del", "moveFrom": depthInDeleted = max(0, depthInDeleted - 1); default: break }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { if inText { text += s } }
    private func finish(keepLevel: Bool) { lines.append(SourceLine(text: text, headingLevel: level)); text = ""; if !keepLevel { level = nil } }
}

// MARK: - 最小 ZIP 读取器

struct ZipReader {
    struct Entry { let name: String; let method: UInt16; let compressedSize: Int; let size: Int; let localOffset: Int }
    enum ZipError: Error { case notZip, corrupt, unsupportedMethod }
    let data: Data
    private(set) var entries: [String: Entry] = [:]

    init(_ data: Data) throws {
        self.data = Data(data); let total = self.data.count; guard total >= 22 else { throw ZipError.notZip }
        try self.data.withUnsafeBytes { rawBuf in
            let b = rawBuf.bindMemory(to: UInt8.self)
            var eocd = -1, i = total - 22; let stop = max(0, total - 22 - 65_535)
            while i >= stop { if b[i] == 0x50, b[i + 1] == 0x4B, b[i + 2] == 0x05, b[i + 3] == 0x06 { eocd = i; break }; i -= 1 }
            guard eocd >= 0 else { throw ZipError.notZip }
            var p = Int(Self.u32(b, eocd + 16))
            for _ in 0..<Int(Self.u16(b, eocd + 10)) {
                guard p + 46 <= total, Self.u32(b, p) == 0x02014b50 else { throw ZipError.corrupt }
                let method = Self.u16(b, p + 10), csize = Int(Self.u32(b, p + 20)), size = Int(Self.u32(b, p + 24))
                let nlen = Int(Self.u16(b, p + 28)), elen = Int(Self.u16(b, p + 30)), clen = Int(Self.u16(b, p + 32)), off = Int(Self.u32(b, p + 42))
                guard p + 46 + nlen <= total else { throw ZipError.corrupt }
                let name = String(decoding: UnsafeBufferPointer(rebasing: b[(p + 46)..<(p + 46 + nlen)]), as: UTF8.self)
                entries[name] = Entry(name: name, method: method, compressedSize: csize, size: size, localOffset: off)
                p += 46 + nlen + elen + clen
            }
        }
    }

    func read(_ name: String) throws -> Data? {
        guard let e = entries[name] else { return nil }
        let p = e.localOffset; guard p + 30 <= data.count else { throw ZipError.corrupt }
        let start = p + 30 + (Int(data[p + 26]) | Int(data[p + 27]) << 8) + (Int(data[p + 28]) | Int(data[p + 29]) << 8)
        guard start + e.compressedSize <= data.count else { throw ZipError.corrupt }
        let raw = data.subdata(in: start..<(start + e.compressedSize))
        switch e.method { case 0: return raw; case 8: return try Self.inflate(raw, size: e.size); default: throw ZipError.unsupportedMethod }
    }

    static func inflate(_ raw: Data, size: Int) throws -> Data {
        if size == 0 { return Data() }
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { dst in
            raw.withUnsafeBytes { src in
                compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                          src.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard n == size else { throw ZipError.corrupt }; return out
    }

    private static func u16(_ b: UnsafeBufferPointer<UInt8>, _ i: Int) -> UInt16 { UInt16(b[i]) | UInt16(b[i + 1]) << 8 }
    private static func u32(_ b: UnsafeBufferPointer<UInt8>, _ i: Int) -> UInt32 {
        UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}

// MARK: - 并发导入写入与导入面板

extension BookStore {
    nonisolated static func createBook(_ book: ImportedBook, in folder: URL) throws {
        let chapters = folder.appendingPathComponent("chapters", isDirectory: true)
        try FileManager.default.createDirectory(at: chapters, withIntermediateDirectories: true)
        var volumes: [Volume] = [], writeJobs: [(URL, String)] = []
        for v in book.volumes {
            var vol = Volume(title: v.title)
            for ch in v.chapters {
                let meta = ChapterMeta(title: ch.title)
                writeJobs.append((chapters.appendingPathComponent(meta.id.uuidString + ".txt"), ch.text))
                vol.chapters.append(meta)
            }
            volumes.append(vol)
        }
        let errs = LockedArray<Error?>(repeating: nil, count: writeJobs.count)
        DispatchQueue.concurrentPerform(iterations: writeJobs.count) { i in
            do { try Data(writeJobs[i].1.utf8).write(to: writeJobs[i].0, options: .atomic) } catch { errs.storage[i] = error }
        }
        if let err = errs.storage.compactMap({ $0 }).first { throw err }
        var manifest = BookManifest(title: book.title, volumes: volumes)
        manifest.author = book.author.isEmpty ? nil : book.author
        try JSONEncoder.app.encode(manifest).write(to: folder.appendingPathComponent("book.json"), options: .atomic)
    }

    func appendImported(_ book: ImportedBook) {
        flushHandler?()
        if allChapters.count == 1, let only = allChapters.first, readChapter(only.id).isEmpty {
            manifest.volumes.removeAll(); textCache.remove(only.id)
            try? FileManager.default.removeItem(at: chapterURL(only.id))
            stats.remove(only.id); stats.recalcTotal(validIDs: [])
        }
        var newVols: [Volume] = [], first: UUID?
        for v in book.volumes {
            var vol = Volume(title: v.title)
            for ch in v.chapters {
                let meta = ChapterMeta(title: ch.title)
                writeChapterDirect(meta.id, ch.text)
                stats.setCount(meta.id, WordCounter.count(ch.text), countTowardToday: false)
                vol.chapters.append(meta)
                if first == nil { first = meta.id }
            }
            newVols.append(vol)
        }
        manifest.volumes.append(contentsOf: newVols); saveManifest(); stats.persist()
        if let first { selectedChapterID = first }
    }
}

extension AppModel {
    static func uniqueBookFolder(_ title: String) -> URL {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (t.isEmpty ? "导入的书" : t).replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var name = base, i = 2
        while FileManager.default.fileExists(atPath: libraryRoot.appendingPathComponent(name).path) { name = base + " \(i)"; i += 1 }
        return libraryRoot.appendingPathComponent(name, isDirectory: true)
    }

    func importAsNewBook(_ book: ImportedBook) throws {
        let folder = Self.uniqueBookFolder(book.title)
        try BookStore.createBook(book, in: folder)
        activeSheet = nil
        DispatchQueue.main.async { self.open(folder) }
    }
}

struct ImportSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var book: ImportedBook?
    @State private var title = ""
    @State private var intoCurrent = false
    @State private var loading = false
    @State private var error = ""
    @State private var didAutoPick = false

    private var currentIsEmpty: Bool { app.store.allChapters.count <= 1 && app.store.stats.total == 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导入书稿").font(.headline)
            if loading {
                Spacer(); ProgressView("正在读取并分章…").frame(maxWidth: .infinity); Spacer()
            } else if let book {
                TextField("书名", text: $title).textFieldStyle(.roundedBorder).disabled(intoCurrent && !currentIsEmpty)
                Text("识别出 \(book.volumes.count) 卷、\(book.chapterCount) 章，共 \(book.wordCount.formatted()) 字"
                     + (book.author.isEmpty ? "" : "，作者：\(book.author)")).font(.callout)
                List {
                    ForEach(Array(book.volumes.enumerated()), id: \.offset) { _, v in
                        Section(v.title) {
                            ForEach(Array(v.chapters.enumerated()), id: \.offset) { _, ch in
                                HStack { Text(ch.title).lineLimit(1); Spacer(); Text("\(WordCounter.count(ch.text).formatted()) 字").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }.listStyle(.inset)
                Picker("导入到", selection: $intoCurrent) {
                    Text("新建一本书").tag(false)
                    Text(currentIsEmpty ? "放进当前这本空书（《\(app.store.manifest.title)》）" : "追加到《\(app.store.manifest.title)》末尾").tag(true)
                }.pickerStyle(.radioGroup)
                Text("按“第X章”“第X卷”“序章、楔子、番外”或 Word 标题样式自动分章，自动去掉开头目录。").font(.caption).foregroundStyle(.secondary)
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.text").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("选择 TXT、Word、RTF 书稿，或一章一个文件的文件夹；也可以直接拖进来").foregroundStyle(.secondary)
                    if !error.isEmpty { Text(error).foregroundStyle(.red).multilineTextAlignment(.center) }
                }.frame(maxWidth: .infinity)
                Spacer()
            }
            HStack {
                Button(book == nil ? "选择文件…" : "换个文件…", action: pick)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导入", action: commit).keyboardShortcut(.defaultAction).disabled(book == nil || loading)
            }
        }
        .padding(20).frame(width: 560, height: 520)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            var urls: [URL] = []; let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in DispatchQueue.main.async { if let u { urls.append(u) }; group.leave() } }
            }
            group.notify(queue: .main) { if !urls.isEmpty { load(urls) } }
            return !providers.isEmpty
        }
        .onAppear {
            if let pending = app.pendingImportURL { app.pendingImportURL = nil; load([pending]) }
            else if !didAutoPick { didAutoPick = true; DispatchQueue.main.async { pick() } }
        }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true; panel.canChooseDirectories = true
        panel.allowedContentTypes = Importer.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "选择书稿文件，或多选分章文件，或选整个文件夹（子文件夹各成一卷）"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { if book == nil && !loading { dismiss() }; return }
        load(panel.urls)
    }

    private func load(_ us: [URL]) {
        loading = true; error = ""
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try Importer.load(us) } }.value
            loading = false
            switch result {
            case .success(let b): book = b; title = b.title; intoCurrent = currentIsEmpty
            case .failure(let e): book = nil; error = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            }
        }
    }

    private func commit() {
        guard var b = book else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if intoCurrent {
            let wasEmpty = currentIsEmpty
            app.store.appendImported(b)
            if wasEmpty, !t.isEmpty {
                app.store.manifest.title = t; if !b.author.isEmpty { app.store.manifest.author = b.author }
                app.store.saveManifest(); app.objectWillChange.send()
            }
            dismiss(); return
        }
        if !t.isEmpty { b.title = t }
        do { try app.importAsNewBook(b) } catch { self.error = "导入失败：\(error.localizedDescription)"; book = nil }
    }
}
