import AppKit
import Compression
import Foundation
import PDFKit
import UniformTypeIdentifiers
import zlib

enum ExportFormat: String, CaseIterable, Identifiable {
    case txt, webTxt, chapterFiles, docx, pdf, epub
    var id: String { rawValue }
    var label: String {
        switch self {
        case .txt: "纯文本 TXT"
        case .webTxt: "网文平台 TXT（段首两全角空格、段间空行）"
        case .chapterFiles: "每章一个 TXT（网文格式，放进一个文件夹，按章上传用）"
        case .docx: "Word 文档 DOCX"
        case .pdf: "PDF"
        case .epub: "电子书 EPUB"
        }
    }
    var ext: String { switch self { case .txt, .webTxt: "txt"; case .chapterFiles: ""; default: rawValue } }
}

struct ExportBook {
    struct Chapter { var title: String; var paragraphs: [String] }
    struct Part { var title: String; var chapters: [Chapter] }
    var title: String, parts: [Part], includeVolumeTitles: Bool, author: String = "", coverData: Data? = nil
    private static let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}"))
    static func paragraphs(_ text: String) -> [String] { text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: trimSet) }.filter { !$0.isEmpty } }
}

enum Exporter {
    @MainActor
    static func makeBook(_ store: BookStore, volumeIDs: Set<UUID>? = nil, chapterIDs: Set<UUID>? = nil,
                         chapterRange: ClosedRange<Int>? = nil, statusFilter: Set<ChapterStatus>? = nil, includeVolumeTitles: Bool) -> ExportBook {
        store.flushHandler?()
        var effectiveIDs = chapterIDs
        if let r = chapterRange {
            let flat = store.allChapters, lo = max(0, r.lowerBound), hi = min(flat.count - 1, r.upperBound)
            let rangeSet = lo <= hi ? Set(flat[lo...hi].map(\.id)) : Set<UUID>()
            effectiveIDs = effectiveIDs.map { $0.intersection(rangeSet) } ?? rangeSet
        }
        let texts = store.allChapterTexts(verifyDisk: false)
        let parts = store.manifest.volumes.filter { volumeIDs == nil || volumeIDs!.contains($0.id) }.compactMap { v -> ExportBook.Part? in
            let chs = v.chapters.filter { (effectiveIDs == nil || effectiveIDs!.contains($0.id)) && (statusFilter == nil || statusFilter!.contains($0.status ?? .draft)) }
                .map { ExportBook.Chapter(title: $0.title, paragraphs: ExportBook.paragraphs(texts[$0.id] ?? "")) }
            return chs.isEmpty ? nil : ExportBook.Part(title: v.title, chapters: chs)
        }
        let cover = store.manifest.coverImage.flatMap { try? Data(contentsOf: store.folder.appendingPathComponent($0)) }
        return ExportBook(title: store.manifest.title, parts: parts, includeVolumeTitles: includeVolumeTitles, author: store.manifest.author ?? "", coverData: cover)
    }

    @MainActor static func export(_ book: ExportBook, format: ExportFormat, to url: URL) throws {
        switch format {
        case .txt: try Data(plainText(book).utf8).write(to: url, options: .atomic)
        case .webTxt: try Data(webText(book).utf8).write(to: url, options: .atomic)
        case .chapterFiles: try chapterFiles(book, to: url)
        case .docx: try docx(book).write(to: url, options: .atomic)
        case .epub: try epub(book).write(to: url, options: .atomic)
        case .pdf: try pdf(book, to: url)
        }
    }

    @discardableResult static func chapterFiles(_ book: ExportBook, to url: URL) throws -> URL {
        let fm = FileManager.default; var dir = url, i = 2
        while fm.fileExists(atPath: dir.path) { dir = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + " \(i)", isDirectory: true); i += 1 }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let all = book.parts.flatMap(\.chapters), width = max(3, String(all.count).count), blank = webBlankLine
        for (n, ch) in all.enumerated() {
            let num = String(repeating: "0", count: max(0, width - String(n + 1).count)) + String(n + 1)
            var title = String(String.UnicodeScalarView(ch.title.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F && $0.value != 0xFFFE && $0.value != 0xFFFF }))
                .replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
            while title.utf8.count > 200 { title.removeLast() }
            try Data(webChapter(ch, blankLine: blank).utf8).write(to: dir.appendingPathComponent("\(num) \(title).txt"), options: .atomic)
        }
        return dir
    }

    static func plainText(_ book: ExportBook) -> String {
        var out = book.title + "\n" + (book.author.isEmpty ? "" : "作者：" + book.author + "\n") + "\n"
        out.reserveCapacity(book.parts.count * 4096)
        for p in book.parts {
            if book.includeVolumeTitles { out += "\n" + p.title + "\n\n" }
            for ch in p.chapters { out += ch.title + "\n\n" + ch.paragraphs.joined(separator: "\n") + "\n\n" }
        }
        return out
    }
    static var webBlankLine: Bool { UserDefaults.standard.object(forKey: "webBlankLine") as? Bool ?? true }
    static func webChapter(_ ch: ExportBook.Chapter, blankLine: Bool = webBlankLine) -> String {
        ch.title + "\n\n" + ch.paragraphs.map { "\u{3000}\u{3000}" + $0 }.joined(separator: blankLine ? "\n\n" : "\n") + "\n"
    }
    static func webText(_ book: ExportBook) -> String {
        let blank = webBlankLine; var out = ""; out.reserveCapacity(book.parts.count * 4096)
        for p in book.parts { if book.includeVolumeTitles { out += p.title + "\n\n\n" }; for ch in p.chapters { out += webChapter(ch, blankLine: blank) + "\n\n" } }
        return out
    }

    static func xmlEscape(_ s: String) -> String {
        if s.utf8.allSatisfy({ $0 >= 0x20 && $0 != 0x26 && $0 != 0x3C && $0 != 0x3E && $0 != 0x22 && $0 != 0xEF }) { return s }
        var r = String.UnicodeScalarView(); r.reserveCapacity(s.unicodeScalars.count + 8)
        for u in s.unicodeScalars {
            switch u {
            case "&": r.append(contentsOf: "&amp;".unicodeScalars); case "<": r.append(contentsOf: "&lt;".unicodeScalars)
            case ">": r.append(contentsOf: "&gt;".unicodeScalars); case "\"": r.append(contentsOf: "&quot;".unicodeScalars)
            default: let v = u.value; if (v < 0x20 && v != 0x09) || v == 0xFFFE || v == 0xFFFF { continue }; r.append(u)
            }
        }
        return String(r)
    }

    static func docx(_ book: ExportBook) -> Data {
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main", xh = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        var chunks = ["<w:p><w:pPr><w:pStyle w:val=\"Title\"/></w:pPr><w:r><w:t>\(xmlEscape(book.title))</w:t></w:r></w:p>"], first = true
        func heading(_ text: String, _ style: String) {
            let brk = first ? "" : "<w:pageBreakBefore/>"; first = false
            chunks.append("<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(brk)</w:pPr><w:r><w:t xml:space=\"preserve\">\(xmlEscape(text))</w:t></w:r></w:p>")
        }
        for part in book.parts {
            if book.includeVolumeTitles { heading(part.title, "Heading1") }
            for ch in part.chapters {
                heading(ch.title, "Heading2")
                for p in ch.paragraphs { chunks.append("<w:p><w:r><w:t xml:space=\"preserve\">\(xmlEscape(p))</w:t></w:r></w:p>") }
            }
        }
        let now = ISO8601DateFormatter().string(from: Date())
        let parts: [(String, String)] = [
            ("[Content_Types].xml", xh + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/><Override PartName=\"/word/footer1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml\"/><Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/></Types>"),
            ("_rels/.rels", xh + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"word/document.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/></Relationships>"),
            ("word/_rels/document.xml.rels", xh + "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/><Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer\" Target=\"footer1.xml\"/></Relationships>"),
            ("word/document.xml", xh + "<w:document xmlns:w=\"\(w)\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><w:body>\(chunks.joined())<w:sectPr><w:footerReference w:type=\"default\" r:id=\"rId2\"/><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"851\" w:footer=\"992\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"),
            ("word/styles.xml", xh + "<w:styles xmlns:w=\"\(w)\"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Times New Roman\" w:hAnsi=\"Times New Roman\" w:eastAsia=\"宋体\" w:cs=\"Times New Roman\"/><w:sz w:val=\"24\"/><w:szCs w:val=\"24\"/><w:lang w:val=\"en-US\" w:eastAsia=\"zh-CN\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after=\"120\" w:line=\"400\" w:lineRule=\"auto\"/><w:ind w:firstLineChars=\"200\" w:firstLine=\"480\"/></w:pPr></w:pPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style><w:style w:type=\"paragraph\" w:styleId=\"Title\"><w:name w:val=\"Title\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:jc w:val=\"center\"/><w:ind w:firstLineChars=\"0\" w:firstLine=\"0\"/><w:spacing w:before=\"1200\" w:after=\"600\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"44\"/><w:szCs w:val=\"44\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:pPr><w:keepNext/><w:jc w:val=\"center\"/><w:ind w:firstLineChars=\"0\" w:firstLine=\"0\"/><w:spacing w:before=\"600\" w:after=\"600\"/><w:outlineLvl w:val=\"0\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"36\"/><w:szCs w:val=\"36\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading2\"><w:name w:val=\"heading 2\"/><w:basedOn w:val=\"Normal\"/><w:next w:val=\"Normal\"/><w:pPr><w:keepNext/><w:jc w:val=\"center\"/><w:ind w:firstLineChars=\"0\" w:firstLine=\"0\"/><w:spacing w:before=\"360\" w:after=\"360\"/><w:outlineLvl w:val=\"1\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"32\"/><w:szCs w:val=\"32\"/></w:rPr></w:style></w:styles>"),
            ("word/footer1.xml", xh + "<w:ftr xmlns:w=\"\(w)\"><w:p><w:pPr><w:jc w:val=\"center\"/><w:ind w:firstLineChars=\"0\" w:firstLine=\"0\"/><w:spacing w:after=\"0\"/></w:pPr><w:r><w:rPr><w:sz w:val=\"18\"/></w:rPr><w:fldChar w:fldCharType=\"begin\"/></w:r><w:r><w:rPr><w:sz w:val=\"18\"/></w:rPr><w:instrText xml:space=\"preserve\"> PAGE </w:instrText></w:r><w:r><w:rPr><w:sz w:val=\"18\"/></w:rPr><w:fldChar w:fldCharType=\"separate\"/></w:r><w:r><w:rPr><w:sz w:val=\"18\"/></w:rPr><w:t>1</w:t></w:r><w:r><w:rPr><w:sz w:val=\"18\"/></w:rPr><w:fldChar w:fldCharType=\"end\"/></w:r></w:p></w:ftr>"),
            ("docProps/core.xml", xh + "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\"><dc:title>\(xmlEscape(book.title))</dc:title><dc:creator>\(xmlEscape(book.author))</dc:creator><dc:language>zh-CN</dc:language><dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created><dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified></cp:coreProperties>"),
        ]
        var zip = ZipWriter(); for (n, xml) in parts { zip.add(n, Data(xml.utf8)) }; return zip.finish()
    }

    static func epub(_ book: ExportBook) -> Data {
        var zip = ZipWriter()
        zip.add("mimetype", Data("application/epub+zip".utf8))
        zip.add("META-INF/container.xml", Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>".utf8))
        zip.add("OEBPS/style.css", Data("body{font-family:\"Songti SC\",\"STSong\",\"SimSun\",serif;line-height:1.8;margin:0 5%}h1{text-align:center;margin-top:30%;font-size:1.6em}h2{text-align:center;font-size:1.3em;margin:1.5em 0}p{text-indent:2em;margin:0 0 .6em 0}.cover{text-align:center;margin-top:35%;font-size:2em;text-indent:0}.author{text-align:center;text-indent:0;margin-top:2em}.coverimg{text-align:center;margin:0;padding:0}.coverimg img{max-width:100%;max-height:100%}".utf8))

        var manifest = "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n<item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>\n"
        let cover = book.coverData ?? coverPNG(title: book.title, author: book.author)
        let isJPG = cover.map { $0.count >= 2 && $0[0] == 0xFF && $0[1] == 0xD8 } ?? false
        let coverFile = isJPG ? "cover.jpg" : "cover.png"
        if let cover { zip.add("OEBPS/" + coverFile, cover); manifest += "<item id=\"cover-img\" href=\"\(coverFile)\" media-type=\"\(isJPG ? "image/jpeg" : "image/png")\" properties=\"cover-image\"/>\n" }

        var specs: [(String, String, String)] = [], spine = "", nav = "", n = 0
        func alloc(_ title: String, _ body: String) -> String {
            n += 1; let f = "p\(n).xhtml"; specs.append((f, title, body))
            manifest += "<item id=\"p\(n)\" href=\"\(f)\" media-type=\"application/xhtml+xml\"/>\n"; spine += "<itemref idref=\"p\(n)\"/>\n"; return f
        }
        if cover != nil { _ = alloc(book.title, "<div class=\"coverimg\"><img src=\"\(coverFile)\" alt=\"\(xmlEscape(book.title))\"/></div>") }
        _ = alloc(book.title, "<p class=\"cover\">\(xmlEscape(book.title))</p>" + (book.author.isEmpty ? "" : "<p class=\"author\">\(xmlEscape(book.author)) 著</p>"))

        let flat = book.parts.flatMap(\.chapters), bodies = LockedArray<String>(repeating: "", count: flat.count)
        DispatchQueue.concurrentPerform(iterations: flat.count) { i in
            bodies.storage[i] = "<h2>\(xmlEscape(flat[i].title))</h2>\n" + flat[i].paragraphs.map { "<p>\(xmlEscape($0))</p>" }.joined(separator: "\n")
        }
        var ci = 0
        for part in book.parts {
            let vf = book.includeVolumeTitles ? alloc(part.title, "<h1>\(xmlEscape(part.title))</h1>") : nil
            var chNav = ""
            for ch in part.chapters { let f = alloc(ch.title, bodies.storage[ci]); ci += 1; chNav += "<li><a href=\"\(f)\">\(xmlEscape(ch.title))</a></li>\n" }
            nav += vf.map { "<li><a href=\"\($0)\">\(xmlEscape(part.title))</a>\(chNav.isEmpty ? "" : "<ol>\n\(chNav)</ol>")</li>\n" } ?? chNav
        }
        let prep = LockedArray<ZipWriter.PreparedEntry?>(repeating: nil, count: specs.count)
        DispatchQueue.concurrentPerform(iterations: specs.count) { i in
            let (f, t, b) = specs[i]
            let html = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" xml:lang=\"zh-CN\" lang=\"zh-CN\"><head><meta charset=\"UTF-8\"/><title>\(xmlEscape(t))</title><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/></head><body>\(b)</body></html>"
            prep.storage[i] = ZipWriter.prepareEntry("OEBPS/" + f, Data(html.utf8), compress: false)
        }
        for e in prep.storage { if let e { zip.appendPrepared(e) } }
        zip.add("OEBPS/nav.xhtml", Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><!DOCTYPE html><html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\" xml:lang=\"zh-CN\" lang=\"zh-CN\"><head><meta charset=\"UTF-8\"/><title>目录</title></head><body><nav epub:type=\"toc\" id=\"toc\"><h1>目录</h1><ol>\n\(nav)</ol></nav></body></html>".utf8))
        let mod = ISO8601DateFormatter().string(from: Date())
        zip.add("OEBPS/content.opf", Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"bookid\" xml:lang=\"zh-CN\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:identifier id=\"bookid\">urn:uuid:\(UUID().uuidString.lowercased())</dc:identifier><dc:title>\(xmlEscape(book.title))</dc:title><dc:language>zh-CN</dc:language>\(book.author.isEmpty ? "" : "<dc:creator>\(xmlEscape(book.author))</dc:creator>")\(cover == nil ? "" : "<meta name=\"cover\" content=\"cover-img\"/>")<meta property=\"dcterms:modified\">\(mod)</meta></metadata><manifest>\n\(manifest)</manifest><spine>\n\(spine)</spine></package>".utf8))
        return zip.finish()
    }

    static func coverPNG(title: String, author: String) -> Data? {
        let w = 1200, h = 1800
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx; defer { NSGraphicsContext.restoreGraphicsState() }
        let ink = NSColor(srgbRed: 0.23, green: 0.17, blue: 0.12, alpha: 1)
        NSColor(srgbRed: 0.961, green: 0.933, blue: 0.863, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
        ink.withAlphaComponent(0.55).setStroke()
        let f1 = NSBezierPath(rect: NSRect(x: 70, y: 70, width: w - 140, height: h - 140)); f1.lineWidth = 3; f1.stroke()
        let f2 = NSBezierPath(rect: NSRect(x: 86, y: 86, width: w - 172, height: h - 172)); f2.lineWidth = 1; f2.stroke()
        let center = NSMutableParagraphStyle(); center.alignment = .center; center.lineBreakMode = .byWordWrapping
        let tf = NSFontManager.shared.convert(EditorFormat.font(family: "Songti SC", size: title.count > 12 ? 84 : (title.count > 6 ? 108 : 132)), toHaveTrait: .boldFontMask)
        let t = NSAttributedString(string: title, attributes: [.font: tf, .foregroundColor: ink, .paragraphStyle: center])
        let box = NSRect(x: 150, y: 0, width: w - 300, height: 900), used = t.boundingRect(with: box.size, options: [.usesLineFragmentOrigin, .usesFontLeading])
        t.draw(with: NSRect(x: box.minX, y: CGFloat(h) * 0.58 - used.height / 2, width: box.width, height: used.height + 10), options: [.usesLineFragmentOrigin, .usesFontLeading])
        if !author.isEmpty {
            NSAttributedString(string: author + "　著", attributes: [.font: EditorFormat.font(family: "Songti SC", size: 48), .foregroundColor: ink.withAlphaComponent(0.8), .paragraphStyle: center])
                .draw(with: NSRect(x: 150, y: 520, width: w - 300, height: 80), options: [.usesLineFragmentOrigin])
        }
        NSColor(srgbRed: 0.70, green: 0.18, blue: 0.15, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: w / 2 - 45, y: 300, width: 90, height: 90), xRadius: 10, yRadius: 10).fill()
        return rep.representation(using: .png, properties: [:])
    }

    @MainActor static func pdf(_ book: ExportBook, to url: URL) throws {
        let pageW: CGFloat = 595, pageH: CGFloat = 842, mx: CGFloat = 64, my: CGFloat = 72
        let bodyFont = EditorFormat.font(family: "Songti SC", size: 12)
        let titleFont = NSFontManager.shared.convert(EditorFormat.font(family: "Songti SC", size: 17), toHaveTrait: .boldFontMask)
        let body = NSMutableParagraphStyle(); body.lineHeightMultiple = 1.6; body.paragraphSpacing = 5; body.firstLineHeadIndent = 24
        let center = NSMutableParagraphStyle(); center.alignment = .center; center.paragraphSpacingBefore = 18; center.paragraphSpacing = 18
        let cover = NSMutableParagraphStyle(); cover.alignment = .center; cover.paragraphSpacingBefore = 200; cover.paragraphSpacing = 24

        let out = NSMutableAttributedString(); var breakChars: [Int] = [], titleChars: [Int] = []
        func add(_ s: String, _ font: NSFont, _ style: NSParagraphStyle) { out.append(NSAttributedString(string: s + "\n", attributes: [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.black])) }
        add(book.title, NSFontManager.shared.convert(titleFont, toSize: 26), cover)
        let author = book.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { let by = NSMutableParagraphStyle(); by.alignment = .center; add(author + " 著", EditorFormat.font(family: "Songti SC", size: 14), by) }
        for part in book.parts {
            var justBroke = false
            if book.includeVolumeTitles { breakChars.append(out.length); titleChars.append(out.length); justBroke = true; add(part.title, NSFontManager.shared.convert(titleFont, toSize: 20), center) }
            for ch in part.chapters {
                if !justBroke { breakChars.append(out.length) }; justBroke = false; titleChars.append(out.length)
                add(ch.title, titleFont, center); for p in ch.paragraphs { add(p, bodyFont, body) }
            }
        }
        let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
        info.jobDisposition = .save; info.paperSize = NSSize(width: pageW, height: pageH)
        info.topMargin = my; info.bottomMargin = my; info.leftMargin = mx; info.rightMargin = mx
        info.horizontalPagination = .fit; info.verticalPagination = .automatic; info.isHorizontallyCentered = false; info.isVerticallyCentered = false

        let width = pageW - mx * 2, storage = NSTextStorage(), lm = NSLayoutManager(), tc = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        storage.addLayoutManager(lm); lm.addTextContainer(tc)
        let tv = PDFPageTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100), textContainer: tc)
        tv.footer = book.title; tv.textContainer?.widthTracksTextView = false; tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0; tv.isVerticallyResizable = true; tv.backgroundColor = .white; tv.textStorage?.setAttributedString(out)
        lm.ensureLayout(for: tc); tv.setFrameSize(NSSize(width: width, height: lm.usedRect(for: tc).height + 20))
        tv.breakYs = breakChars.compactMap { $0 < out.length ? lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: $0), effectiveRange: nil).minY : nil }
        let titleYs: [CGFloat] = titleChars.map { $0 < out.length ? lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: $0), effectiveRange: nil).minY : .greatestFiniteMagnitude }
        tv.paginate(pageHeight: pageH - my * 2)
        let op = NSPrintOperation(view: tv, printInfo: info); op.showsPrintPanel = false; op.showsProgressPanel = false
        if !op.run() { throw CocoaError(.fileWriteUnknown) }
        let tops = tv.pageRects.map(\.minY)
        addPDFOutline(book, at: url, titlePages: tops.isEmpty ? nil : (titleYs.map { y in max(0, tops.lastIndex { $0 <= y + 0.5 } ?? 0) }, tops.count))
    }

    static var lastOutlineUsedLayoutPages = false
    static func addPDFOutline(_ book: ExportBook, at url: URL, titlePages: (pages: [Int], count: Int)? = nil) {
        guard let doc = PDFDocument(url: url) else { return }
        var attrs = doc.documentAttributes ?? [:]; attrs[PDFDocumentAttribute.titleAttribute] = book.title; attrs[PDFDocumentAttribute.creatorAttribute] = "小说写作"
        if !book.author.isEmpty { attrs[PDFDocumentAttribute.authorAttribute] = book.author }; doc.documentAttributes = attrs
        var entries: [(String, Bool)] = []
        for p in book.parts { if book.includeVolumeTitles { entries.append((p.title, true)) }; for c in p.chapters { entries.append((c.title, false)) } }
        let known = titlePages.flatMap { $0.count == doc.pageCount ? $0.pages : nil }; lastOutlineUsedLayoutPages = known != nil
        var pages: ArraySlice<Int?> = known.map { k in ArraySlice(entries.indices.map { k.indices.contains($0) ? k[$0] : nil }) }
            ?? outlinePages(heads: (0..<doc.pageCount).map { Array((doc.page(at: $0)?.string ?? "").components(separatedBy: .newlines).map(outlineNorm).filter { !$0.isEmpty }.prefix(3)) }, entries: entries)[...]
        func item(_ t: String, _ p: PDFPage) -> PDFOutline { let o = PDFOutline(); o.label = t; o.destination = PDFDestination(page: p, at: NSPoint(x: 0, y: p.bounds(for: .mediaBox).height)); return o }
        let root = PDFOutline()
        for part in book.parts {
            var parent = root
            if book.includeVolumeTitles, let i = pages.popFirst() ?? nil, let page = doc.page(at: i) { let v = item(part.title, page); root.insertChild(v, at: root.numberOfChildren); parent = v }
            for ch in part.chapters { if let i = pages.popFirst() ?? nil, let page = doc.page(at: i) { parent.insertChild(item(ch.title, page), at: parent.numberOfChildren) } }
            if parent !== root { parent.isOpen = true }
        }
        if root.numberOfChildren > 0 { doc.outlineRoot = root }; doc.write(to: url)
    }

    static func outlineNorm(_ s: String) -> String { s.precomposedStringWithCompatibilityMapping.components(separatedBy: .whitespacesAndNewlines).joined() }
    static func outlinePages(heads: [[String]], entries: [(title: String, isVolume: Bool)]) -> [Int?] {
        var cursor = 1
        return entries.map { e in
            let t = outlineNorm(e.title); guard !t.isEmpty else { return nil }
            for i in cursor..<heads.count where heads[i].contains(where: { $0 == t || $0.hasPrefix(t) }) { cursor = e.isVolume ? i : i + 1; return i }
            return nil
        }
    }
}

final class PDFPageTextView: NSTextView {
    var footer = "", breakYs: [CGFloat] = []; private(set) var pageRects: [NSRect] = []
    func paginate(pageHeight: CGFloat) {
        pageRects = []; var top: CGFloat = 0, total = bounds.height
        while top < total - 0.5 {
            let prop = min(top + pageHeight, total); var bot = prop
            adjustPageHeightNew(&bot, top: top, bottom: prop, limit: prop - pageHeight * 0.2)
            if bot <= top + 1 || bot > prop { bot = prop }
            pageRects.append(NSRect(x: 0, y: top, width: bounds.width, height: bot - top)); top = bot
        }
    }
    override func knowsPageRange(_ r: NSRangePointer) -> Bool { guard !pageRects.isEmpty else { return super.knowsPageRange(r) }; r.pointee = NSRange(location: 1, length: pageRects.count); return true }
    override func rectForPage(_ p: Int) -> NSRect { pageRects.indices.contains(p - 1) ? pageRects[p - 1] : super.rectForPage(p) }
    override func adjustPageHeightNew(_ nb: UnsafeMutablePointer<CGFloat>, top ot: CGFloat, bottom ob: CGFloat, limit bl: CGFloat) {
        super.adjustPageHeightNew(nb, top: ot, bottom: ob, limit: bl)
        if let y = breakYs.first(where: { $0 > ot + 1 && $0 < nb.pointee }) { nb.pointee = y }
    }
    override func drawPageBorder(with borderSize: NSSize) {
        super.drawPageBorder(with: borderSize); guard let op = NSPrintOperation.current else { return }
        let text = NSAttributedString(string: "\(footer)  ·  \(op.currentPage)", attributes: [.font: EditorFormat.font(family: "Songti SC", size: 9), .foregroundColor: NSColor.darkGray])
        let size = text.size(), saved = frame
        setFrameOrigin(.zero); setFrameSize(borderSize); lockFocus()
        text.draw(at: NSPoint(x: (borderSize.width - size.width) / 2, y: borderSize.height - 40))
        unlockFocus(); setFrameOrigin(saved.origin); setFrameSize(saved.size)
    }
}

enum NotesExport {
    struct ChapterRef { let id: UUID, title: String, volume: String; var volumeID: UUID? = nil, storyTime: String? = nil, storyPlace: String? = nil, pov: String? = nil }
    static func markdown(title: String, notes: BookNotes, chapters: [ChapterRef]) -> String {
        var out = "# \(title) · 设定集\n", titleOf = Dictionary(chapters.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let outline = notes.outline.trimmingCharacters(in: .whitespacesAndNewlines)
        if !outline.isEmpty { out += "\n## 全书大纲\n\n" + outline + "\n" }
        if let vOut = notes.volumeOutlines, !vOut.isEmpty {
            var seen = Set<UUID>(), lines: [String] = []
            for c in chapters { if let vid = c.volumeID, seen.insert(vid).inserted, let s = vOut[vid]?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { lines.append("\n### \(c.volume)\n\n" + s + "\n") } }
            if !lines.isEmpty { out += "\n## 分卷大纲\n" + lines.joined() }
        }
        let syns = chapters.compactMap { c -> (ChapterRef, String)? in
            let s = (notes.synopses[c.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let meta = [c.storyTime, c.storyPlace, c.pov].compactMap { $0 }.joined(separator: " · ")
            return (s.isEmpty && meta.isEmpty) ? nil : (c, meta.isEmpty ? s : (s.isEmpty ? "[\(meta)]" : "[\(meta)] " + s))
        }
        if !syns.isEmpty {
            out += "\n## 章节梗概\n"; var lastVol: String?
            for (c, s) in syns { if c.volume != lastVol { out += "\n### \(c.volume)\n"; lastVol = c.volume }; out += "\n**\(c.title)**　\(s.replacingOccurrences(of: "\n", with: "  \n"))\n" }
        }
        for kind in CodexKind.allCases {
            let entries = notes.codex.filter { $0.kind == kind }; guard !entries.isEmpty else { continue }
            out += "\n## \(kind.label)（\(entries.count)）\n"
            for e in entries {
                out += "\n### \(e.name.isEmpty ? "（未命名）" : e.name)\n"
                var metas: [String] = []
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty { metas.append("- 别名：\(a)") }
                if let tags = e.tags, !tags.isEmpty { metas.append("- 标签：\(tags.joined(separator: "、"))") }
                if let st = e.status, st != .active { metas.append("- 状态：\(st.label)") }
                if kind == .foreshadow {
                    metas.append("- 状态：\(e.resolved ? "已回收" : "未回收")")
                    if let p = e.plantedChapter, let t = titleOf[p] { metas.append("- 埋于：\(t)") }
                    let progs = (e.progressChapters ?? []).compactMap { titleOf[$0] }; if !progs.isEmpty { metas.append("- 推进：\(progs.joined(separator: " → "))") }
                    if let r = e.resolvedChapter, let t = titleOf[r] { metas.append("- 回收于：\(t)") }
                }
                if !metas.isEmpty { out += "\n" + metas.joined(separator: "\n") + "\n" }
                let d = e.detail.trimmingCharacters(in: .whitespacesAndNewlines); if !d.isEmpty { out += "\n" + d + "\n" }
                if let evs = e.events, !evs.isEmpty {
                    out += "\n**阶段演变：**\n" + evs.map { "- \($0.chapterID.flatMap { titleOf[$0] }.map { "\($0)：" } ?? "")\($0.note)\n" }.joined()
                }
            }
        }
        if let rels = notes.relations, !rels.isEmpty {
            let nameOf = Dictionary(notes.codex.map { ($0.id, $0.name.isEmpty ? "（未命名）" : $0.name) }, uniquingKeysWith: { a, _ in a })
            let valid = rels.filter { nameOf[$0.fromID] != nil && nameOf[$0.toID] != nil }
            if !valid.isEmpty {
                out += "\n## 人物与势力关系图谱（\(valid.count)）\n\n" + valid.map { "- **\(nameOf[$0.fromID]!)** \($0.directed ? "→" : "↔") **\(nameOf[$0.toID]!)**：\($0.label) [\($0.tone.label)]\($0.note.map { "（\($0)）" } ?? "")\n" }.joined()
            }
        }
        if outline.isEmpty && (notes.volumeOutlines ?? [:]).isEmpty && syns.isEmpty && notes.codex.isEmpty { out += "\n（还没有设定、大纲或梗概）\n" }
        return out
    }
    @MainActor static func chapterRefs(_ store: BookStore) -> [ChapterRef] {
        store.manifest.volumes.flatMap { v in v.chapters.map { ChapterRef(id: $0.id, title: $0.title, volume: v.title, volumeID: v.id, storyTime: $0.storyTime, storyPlace: $0.storyPlace, pov: $0.pov) } }
    }
    @MainActor static func run(_ store: BookStore) {
        store.notes.saveNow(); let panel = NSSavePanel(); panel.nameFieldStringValue = store.manifest.title + " 设定集.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]; panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Data(markdown(title: store.manifest.title, notes: store.notes.data, chapters: chapterRefs(store)).utf8).write(to: url, options: .atomic); NSWorkspace.shared.activateFileViewerSelecting([url]) }
        catch { NSAlert(error: error).runModal() }
    }
}

struct ZipWriter {
    struct PreparedEntry: Sendable { let nameData: Data, payload: Data, crc: UInt32, uncompressedSize: UInt32, method: UInt16 }
    private var data = Data(), central = Data(), count: UInt16 = 0

    static func crc32(_ d: Data) -> UInt32 {
        d.withUnsafeBytes { buf in buf.bindMemory(to: Bytef.self).baseAddress.map { UInt32(zlib.crc32(0, $0, uInt(buf.count))) } ?? 0 }
    }
    static func deflate(_ raw: Data) -> Data? {
        guard raw.count >= 64 else { return nil }
        var dst = Data(count: raw.count)
        let n = dst.withUnsafeMutableBytes { dp in raw.withUnsafeBytes { sp in compression_encode_buffer(dp.bindMemory(to: UInt8.self).baseAddress!, raw.count, sp.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB) } }
        guard n > 0 && n < raw.count else { return nil }; dst.count = n; return dst
    }
    static func prepareEntry(_ name: String, _ content: Data, compress: Bool = false) -> PreparedEntry {
        let comp = compress ? deflate(content) : nil
        return PreparedEntry(nameData: Data(name.utf8), payload: comp ?? content, crc: crc32(content), uncompressedSize: UInt32(content.count), method: comp != nil ? 8 : 0)
    }
    private static func le16(_ v: UInt16, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
    private static func le32(_ v: UInt32, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF)); d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8(v >> 24)) }

    mutating func appendPrepared(_ e: PreparedEntry) {
        let csize = UInt32(e.payload.count), off = UInt32(data.count), date: UInt16 = (46 << 9) | (1 << 5) | 1
        Self.le32(0x04034b50, &data); Self.le16(20, &data); Self.le16(0x0800, &data); Self.le16(e.method, &data); Self.le16(0, &data); Self.le16(date, &data)
        Self.le32(e.crc, &data); Self.le32(csize, &data); Self.le32(e.uncompressedSize, &data); Self.le16(UInt16(e.nameData.count), &data); Self.le16(0, &data)
        data.append(e.nameData); data.append(e.payload)
        Self.le32(0x02014b50, &central); Self.le16(20, &central); Self.le16(20, &central); Self.le16(0x0800, &central); Self.le16(e.method, &central); Self.le16(0, &central); Self.le16(date, &central)
        Self.le32(e.crc, &central); Self.le32(csize, &central); Self.le32(e.uncompressedSize, &central); Self.le16(UInt16(e.nameData.count), &central)
        Self.le16(0, &central); Self.le16(0, &central); Self.le16(0, &central); Self.le16(0, &central); Self.le32(0, &central); Self.le32(off, &central); central.append(e.nameData)
        count &+= 1
    }
    mutating func add(_ name: String, _ content: Data, compress: Bool = false) { appendPrepared(Self.prepareEntry(name, content, compress: compress)) }
    func finish() -> Data {
        var out = data; out.append(central)
        Self.le32(0x06054b50, &out); Self.le16(0, &out); Self.le16(0, &out); Self.le16(count, &out); Self.le16(count, &out)
        Self.le32(UInt32(central.count), &out); Self.le32(UInt32(data.count), &out); Self.le16(0, &out); return out
    }
}
