import AppKit
import Compression
import Foundation
import PDFKit
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case txt, webTxt, chapterFiles, docx, pdf, epub
    var id: String { rawValue }
    var label: String {
        switch self {
        case .txt: return "纯文本 TXT"
        case .webTxt: return "网文平台 TXT（段首两全角空格、段间空行）"
        case .chapterFiles: return "每章一个 TXT（网文格式，放进一个文件夹，按章上传用）"
        case .docx: return "Word 文档 DOCX"
        case .pdf: return "PDF"
        case .epub: return "电子书 EPUB"
        }
    }
    var ext: String {
        switch self {
        case .txt, .webTxt: return "txt"
        case .chapterFiles: return ""
        default: return rawValue
        }
    }
}

/// 导出内容：按卷章组织的纯文本
struct ExportBook {
    struct Chapter { var title: String; var paragraphs: [String] }
    struct Part { var title: String; var chapters: [Chapter] }
    var title: String
    var parts: [Part]
    var includeVolumeTitles: Bool
    var author: String = ""
    /// 自定义 EPUB 封面图片数据（可选；为空时自动生成简洁暖纸封面）
    var coverData: Data? = nil

    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}"))) }
            .filter { !$0.isEmpty }
    }
}

enum Exporter {
    @MainActor
    static func makeBook(_ store: BookStore, volumeIDs: Set<UUID>? = nil, chapterIDs: Set<UUID>? = nil,
                         chapterRange: ClosedRange<Int>? = nil, statusFilter: Set<ChapterStatus>? = nil,
                         includeVolumeTitles: Bool) -> ExportBook {
        store.flushHandler?()
        var effectiveIDs = chapterIDs
        if let r = chapterRange {
            let flat = store.allChapters
            let lo = max(0, r.lowerBound), hi = min(flat.count - 1, r.upperBound)
            let rangeSet = lo <= hi ? Set(flat[lo...hi].map(\.id)) : Set<UUID>()
            effectiveIDs = effectiveIDs.map { $0.intersection(rangeSet) } ?? rangeSet
        }
        let texts = store.allChapterTexts()
        let parts = store.manifest.volumes
            .filter { volumeIDs == nil || volumeIDs!.contains($0.id) }
            .compactMap { v -> ExportBook.Part? in
                let chs = v.chapters.filter { ch in
                    if let ids = effectiveIDs, !ids.contains(ch.id) { return false }
                    if let sf = statusFilter, !sf.contains(ch.status ?? .draft) { return false }
                    return true
                }.map {
                    ExportBook.Chapter(title: $0.title, paragraphs: ExportBook.paragraphs(texts[$0.id] ?? ""))
                }
                return chs.isEmpty ? nil : ExportBook.Part(title: v.title, chapters: chs)
            }
        let customCover: Data? = store.manifest.coverImage.flatMap { name in
            let url = store.folder.appendingPathComponent(name)
            return try? Data(contentsOf: url)
        }
        return ExportBook(title: store.manifest.title, parts: parts, includeVolumeTitles: includeVolumeTitles,
                          author: store.manifest.author ?? "", coverData: customCover)
    }

    @MainActor
    static func export(_ book: ExportBook, format: ExportFormat, to url: URL) throws {
        switch format {
        case .txt: try Data(plainText(book).utf8).write(to: url, options: .atomic)
        case .webTxt: try Data(webText(book).utf8).write(to: url, options: .atomic)
        case .chapterFiles: try chapterFiles(book, to: url)
        case .docx: try docx(book).write(to: url, options: .atomic)
        case .epub: try epub(book).write(to: url, options: .atomic)
        case .pdf: try pdf(book, to: url)
        }
    }

    // MARK: TXT

    /// 每章一个网文格式 TXT，文件名“001 第一章 风起.txt”，按全书顺序编号。
    /// 目标文件夹已存在时不覆盖，改名为“xxx 2”。返回实际写入的文件夹。
    @discardableResult
    static func chapterFiles(_ book: ExportBook, to url: URL) throws -> URL {
        let fm = FileManager.default
        var dir = url
        var i = 2
        while fm.fileExists(atPath: dir.path) {
            dir = url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + " \(i)", isDirectory: true)
            i += 1
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let all = book.parts.flatMap(\.chapters)
        let width = max(3, String(all.count).count)
        for (n, ch) in all.enumerated() {
            let num = String(repeating: "0", count: max(0, width - String(n + 1).count)) + String(n + 1)
            // 文件名：/ 和 : 换成全角；去掉控制字符和 U+FFFE/U+FFFF（APFS 不收）；
            // 最长 255 字节（UTF-8），章名太长时截短，留出序号和 .txt 的位置
            var title = String(String.UnicodeScalarView(ch.title.unicodeScalars.filter {
                $0.value >= 0x20 && $0.value != 0x7F && $0.value != 0xFFFE && $0.value != 0xFFFF
            }))
            title = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
            while title.utf8.count > 200 { title.removeLast() }
            let name = num + " " + title
            try Data(webChapter(ch).utf8).write(to: dir.appendingPathComponent(name + ".txt"), options: .atomic)
        }
        return dir
    }

    static func plainText(_ book: ExportBook) -> String {
        var out = book.title + "\n"
        if !book.author.isEmpty { out += "作者：" + book.author + "\n" }
        out += "\n"
        for part in book.parts {
            if book.includeVolumeTitles { out += "\n" + part.title + "\n\n" }
            for ch in part.chapters {
                out += ch.title + "\n\n"
                out += ch.paragraphs.joined(separator: "\n") + "\n\n"
            }
        }
        return out
    }

    /// 网文后台常见格式：章节名单独一行，段首两个全角空格，段与段之间空一行
    /// 网文格式段与段之间是否空一行（有的平台要空行，有的不要），导出面板里可改
    static var webBlankLine: Bool { UserDefaults.standard.object(forKey: "webBlankLine") as? Bool ?? true }

    static func webChapter(_ ch: ExportBook.Chapter, blankLine: Bool = webBlankLine) -> String {
        ch.title + "\n\n" + ch.paragraphs.map { "\u{3000}\u{3000}" + $0 }.joined(separator: blankLine ? "\n\n" : "\n") + "\n"
    }

    static func webText(_ book: ExportBook) -> String {
        var out = ""
        for part in book.parts {
            if book.includeVolumeTitles { out += part.title + "\n\n\n" }
            for ch in part.chapters { out += webChapter(ch) + "\n\n" }
        }
        return out
    }

    // MARK: DOCX

    static func xmlEscape(_ s: String) -> String {
        var r = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u {
            case "&": r.append(contentsOf: "&amp;".unicodeScalars)
            case "<": r.append(contentsOf: "&lt;".unicodeScalars)
            case ">": r.append(contentsOf: "&gt;".unicodeScalars)
            case "\"": r.append(contentsOf: "&quot;".unicodeScalars)
            default:
                // 去掉 XML 1.0 不允许的字符：控制字符（制表符除外；换行在标题、段落里本来就不该有）和 U+FFFE/U+FFFF
                let v = u.value
                if v < 0x20 && v != 0x09 { continue }
                if v == 0xFFFE || v == 0xFFFF { continue }
                r.append(u)
            }
        }
        return String(r)
    }

    static func docx(_ book: ExportBook) -> Data {
        let w = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
        var body = ""
        var first = true
        func heading(_ text: String, style: String) {
            let brk = first ? "" : "<w:pageBreakBefore/>"
            first = false
            body += "<w:p><w:pPr><w:pStyle w:val=\"\(style)\"/>\(brk)</w:pPr><w:r><w:t xml:space=\"preserve\">\(xmlEscape(text))</w:t></w:r></w:p>"
        }
        body += "<w:p><w:pPr><w:pStyle w:val=\"Title\"/></w:pPr><w:r><w:t>\(xmlEscape(book.title))</w:t></w:r></w:p>"
        for part in book.parts {
            if book.includeVolumeTitles { heading(part.title, style: "Heading1") }
            for ch in part.chapters {
                heading(ch.title, style: "Heading2")
                for p in ch.paragraphs {
                    body += "<w:p><w:r><w:t xml:space=\"preserve\">\(xmlEscape(p))</w:t></w:r></w:p>"
                }
            }
        }
        let document = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="\(w)" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><w:body>\(body)<w:sectPr><w:footerReference w:type="default" r:id="rId2"/><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="851" w:footer="992" w:gutter="0"/></w:sectPr></w:body></w:document>
        """
        let styles = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="\(w)">
        <w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman" w:eastAsia="宋体" w:cs="Times New Roman"/><w:sz w:val="24"/><w:szCs w:val="24"/><w:lang w:val="en-US" w:eastAsia="zh-CN"/></w:rPr></w:rPrDefault>
        <w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="400" w:lineRule="auto"/><w:ind w:firstLineChars="200" w:firstLine="480"/></w:pPr></w:pPrDefault></w:docDefaults>
        <w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
        <w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:pPr><w:jc w:val="center"/><w:ind w:firstLineChars="0" w:firstLine="0"/><w:spacing w:before="1200" w:after="600"/></w:pPr><w:rPr><w:b/><w:sz w:val="44"/><w:szCs w:val="44"/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:pPr><w:keepNext/><w:jc w:val="center"/><w:ind w:firstLineChars="0" w:firstLine="0"/><w:spacing w:before="600" w:after="600"/><w:outlineLvl w:val="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="36"/><w:szCs w:val="36"/></w:rPr></w:style>
        <w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:pPr><w:keepNext/><w:jc w:val="center"/><w:ind w:firstLineChars="0" w:firstLine="0"/><w:spacing w:before="360" w:after="360"/><w:outlineLvl w:val="1"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/><w:szCs w:val="32"/></w:rPr></w:style>
        </w:styles>
        """
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/><Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/><Override PartName="/word/footer1.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.footer+xml"/><Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/></Types>
        """
        let rels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/></Relationships>
        """
        let docRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/footer" Target="footer1.xml"/></Relationships>
        """
        var zip = ZipWriter()
        zip.add("[Content_Types].xml", Data(contentTypes.utf8))
        zip.add("_rels/.rels", Data(rels.utf8))
        zip.add("word/_rels/document.xml.rels", Data(docRels.utf8))
        zip.add("word/document.xml", Data(document.utf8))
        zip.add("word/styles.xml", Data(styles.utf8))
        // 页脚居中页码
        zip.add("word/footer1.xml", Data("""
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:ftr xmlns:w="\(w)"><w:p><w:pPr><w:jc w:val="center"/><w:ind w:firstLineChars="0" w:firstLine="0"/><w:spacing w:after="0"/></w:pPr><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:fldChar w:fldCharType="begin"/></w:r><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:instrText xml:space="preserve"> PAGE </w:instrText></w:r><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:t>1</w:t></w:r><w:r><w:rPr><w:sz w:val="18"/></w:rPr><w:fldChar w:fldCharType="end"/></w:r></w:p></w:ftr>
        """.utf8))
        let now = ISO8601DateFormatter().string(from: Date())
        zip.add("docProps/core.xml", Data("""
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"><dc:title>\(xmlEscape(book.title))</dc:title><dc:creator>\(xmlEscape(book.author))</dc:creator><dc:language>zh-CN</dc:language><dcterms:created xsi:type="dcterms:W3CDTF">\(now)</dcterms:created><dcterms:modified xsi:type="dcterms:W3CDTF">\(now)</dcterms:modified></cp:coreProperties>
        """.utf8))
        return zip.finish()
    }

    // MARK: EPUB

    static func epub(_ book: ExportBook) -> Data {
        var zip = ZipWriter()
        zip.add("mimetype", Data("application/epub+zip".utf8))
        zip.add("META-INF/container.xml", Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """.utf8))
        zip.add("OEBPS/style.css", Data("""
        body { font-family: "Songti SC", "STSong", "SimSun", serif; line-height: 1.8; margin: 0 5%; }
        h1 { text-align: center; margin-top: 30%; font-size: 1.6em; }
        h2 { text-align: center; font-size: 1.3em; margin: 1.5em 0; }
        p { text-indent: 2em; margin: 0 0 0.6em 0; }
        .cover { text-align: center; margin-top: 35%; font-size: 2em; text-indent: 0; }
        .author { text-align: center; text-indent: 0; margin-top: 2em; }
        .coverimg { text-align: center; margin: 0; padding: 0; }
        .coverimg img { max-width: 100%; max-height: 100%; }
        """.utf8))

        func page(_ title: String, _ body: String) -> Data {
            Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE html>
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">
            <head><meta charset="UTF-8"/><title>\(xmlEscape(title))</title><link rel="stylesheet" type="text/css" href="style.css"/></head>
            <body>\(body)</body></html>
            """.utf8)
        }

        var manifest = "<item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>\n<item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>\n"
        // 封面图：优先使用自定义封面，否则自动生成简洁暖纸封面
        let cover = book.coverData ?? coverPNG(title: book.title, author: book.author)
        let coverIsJPEG = cover.map { $0.count >= 2 && $0[0] == 0xFF && $0[1] == 0xD8 } ?? false
        let coverFile = coverIsJPEG ? "cover.jpg" : "cover.png"
        let coverMime = coverIsJPEG ? "image/jpeg" : "image/png"
        if let cover {
            zip.add("OEBPS/" + coverFile, cover)
            manifest += "<item id=\"cover-img\" href=\"\(coverFile)\" media-type=\"\(coverMime)\" properties=\"cover-image\"/>\n"
        }
        var spine = ""
        var nav = ""
        var n = 0
        func addPage(_ title: String, _ body: String) -> String {
            n += 1
            let file = "p\(n).xhtml"
            zip.add("OEBPS/" + file, page(title, body))
            manifest += "<item id=\"p\(n)\" href=\"\(file)\" media-type=\"application/xhtml+xml\"/>\n"
            spine += "<itemref idref=\"p\(n)\"/>\n"
            return file
        }
        if cover != nil {
            _ = addPage(book.title, "<div class=\"coverimg\"><img src=\"\(coverFile)\" alt=\"\(xmlEscape(book.title))\"/></div>")
        }
        _ = addPage(book.title, "<p class=\"cover\">\(xmlEscape(book.title))</p>"
                    + (book.author.isEmpty ? "" : "<p class=\"author\">\(xmlEscape(book.author)) 著</p>"))
        for part in book.parts {
            let volFile = book.includeVolumeTitles ? addPage(part.title, "<h1>\(xmlEscape(part.title))</h1>") : nil
            var chapterNav = ""
            for ch in part.chapters {
                let body = "<h2>\(xmlEscape(ch.title))</h2>\n" + ch.paragraphs.map { "<p>\(xmlEscape($0))</p>" }.joined(separator: "\n")
                let f = addPage(ch.title, body)
                chapterNav += "<li><a href=\"\(f)\">\(xmlEscape(ch.title))</a></li>\n"
            }
            if let volFile {
                let sub = chapterNav.isEmpty ? "" : "<ol>\n\(chapterNav)</ol>"
                nav += "<li><a href=\"\(volFile)\">\(xmlEscape(part.title))</a>\(sub)</li>\n"
            } else {
                nav += chapterNav
            }
        }
        zip.add("OEBPS/nav.xhtml", Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN" lang="zh-CN">
        <head><meta charset="UTF-8"/><title>目录</title></head>
        <body><nav epub:type="toc" id="toc"><h1>目录</h1><ol>
        \(nav)</ol></nav></body></html>
        """.utf8))
        let modified = ISO8601DateFormatter().string(from: Date())
        zip.add("OEBPS/content.opf", Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="bookid" xml:lang="zh-CN">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="bookid">urn:uuid:\(UUID().uuidString.lowercased())</dc:identifier>
        <dc:title>\(xmlEscape(book.title))</dc:title>
        <dc:language>zh-CN</dc:language>
        \(book.author.isEmpty ? "" : "<dc:creator>\(xmlEscape(book.author))</dc:creator>")
        \(cover == nil ? "" : "<meta name=\"cover\" content=\"cover-img\"/>")
        <meta property="dcterms:modified">\(modified)</meta>
        </metadata>
        <manifest>
        \(manifest)</manifest>
        <spine>
        \(spine)</spine>
        </package>
        """.utf8))
        return zip.finish()
    }

    /// 1200×1800 的简洁封面：暖纸底、细框、书名、作者、红印章（和应用图标一个风格）
    static func coverPNG(title: String, author: String) -> Data? {
        let w = 1200, h = 1800
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        defer { NSGraphicsContext.restoreGraphicsState() }
        let ink = NSColor(srgbRed: 0.23, green: 0.17, blue: 0.12, alpha: 1)
        NSColor(srgbRed: 0.961, green: 0.933, blue: 0.863, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        let frame = NSBezierPath(rect: NSRect(x: 70, y: 70, width: w - 140, height: h - 140))
        frame.lineWidth = 3
        ink.withAlphaComponent(0.55).setStroke()
        frame.stroke()
        let inner = NSBezierPath(rect: NSRect(x: 86, y: 86, width: w - 172, height: h - 172))
        inner.lineWidth = 1
        inner.stroke()

        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.lineBreakMode = .byWordWrapping
        let size: CGFloat = title.count > 12 ? 84 : (title.count > 6 ? 108 : 132)
        let titleFont = NSFontManager.shared.convert(EditorFormat.font(family: "Songti SC", size: size), toHaveTrait: .boldFontMask)
        let t = NSAttributedString(string: title, attributes: [.font: titleFont, .foregroundColor: ink, .paragraphStyle: center])
        let box = NSRect(x: 150, y: 0, width: w - 300, height: 900)
        let used = t.boundingRect(with: box.size, options: [.usesLineFragmentOrigin, .usesFontLeading])
        t.draw(with: NSRect(x: box.minX, y: CGFloat(h) * 0.58 - used.height / 2, width: box.width, height: used.height + 10),
               options: [.usesLineFragmentOrigin, .usesFontLeading])
        if !author.isEmpty {
            let a = NSAttributedString(string: author + "　著", attributes: [
                .font: EditorFormat.font(family: "Songti SC", size: 48), .foregroundColor: ink.withAlphaComponent(0.8), .paragraphStyle: center])
            a.draw(with: NSRect(x: 150, y: 520, width: w - 300, height: 80), options: [.usesLineFragmentOrigin])
        }
        NSColor(srgbRed: 0.70, green: 0.18, blue: 0.15, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: w / 2 - 45, y: 300, width: 90, height: 90), xRadius: 10, yRadius: 10).fill()
        return rep.representation(using: .png, properties: [:])
    }

    // MARK: PDF

    @MainActor
    static func pdf(_ book: ExportBook, to url: URL) throws {
        let pageW: CGFloat = 595, pageH: CGFloat = 842, marginX: CGFloat = 64, marginY: CGFloat = 72
        let bodyFont = EditorFormat.font(family: "Songti SC", size: 12)
        let titleFont = NSFontManager.shared.convert(EditorFormat.font(family: "Songti SC", size: 17), toHaveTrait: .boldFontMask)
        let body = NSMutableParagraphStyle()
        body.lineHeightMultiple = 1.6
        body.paragraphSpacing = 5
        body.firstLineHeadIndent = 24
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacingBefore = 18
        center.paragraphSpacing = 18

        let out = NSMutableAttributedString()
        func add(_ s: String, font: NSFont, style: NSParagraphStyle) {
            out.append(NSAttributedString(string: s + "\n", attributes: [.font: font, .paragraphStyle: style, .foregroundColor: NSColor.black]))
        }
        // 每卷、每章另起一页（章节紧跟卷名时不再分页）
        var breakChars: [Int] = []
        // 每个书签标题（卷名、章名）在全文里的位置，排版后换算成页码
        var titleChars: [Int] = []
        // 扉页：书名和作者放在页面上部三分之一处
        let cover = NSMutableParagraphStyle()
        cover.alignment = .center
        cover.paragraphSpacingBefore = 200
        cover.paragraphSpacing = 24
        add(book.title, font: NSFontManager.shared.convert(titleFont, toSize: 26), style: cover)
        let author = book.author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty {
            let byline = NSMutableParagraphStyle()
            byline.alignment = .center
            add(author + " 著", font: EditorFormat.font(family: "Songti SC", size: 14), style: byline)
        }
        for part in book.parts {
            var justBroke = false
            if book.includeVolumeTitles {
                breakChars.append(out.length)
                titleChars.append(out.length)
                justBroke = true
                add(part.title, font: NSFontManager.shared.convert(titleFont, toSize: 20), style: center)
            }
            for ch in part.chapters {
                if !justBroke { breakChars.append(out.length) }
                justBroke = false
                titleChars.append(out.length)
                add(ch.title, font: titleFont, style: center)
                for p in ch.paragraphs { add(p, font: bodyFont, style: body) }
            }
        }

        let info = NSPrintInfo(dictionary: [NSPrintInfo.AttributeKey.jobSavingURL: url])
        info.jobDisposition = .save
        info.paperSize = NSSize(width: pageW, height: pageH)
        info.topMargin = marginY
        info.bottomMargin = marginY
        info.leftMargin = marginX
        info.rightMargin = marginX
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false

        let width = pageW - marginX * 2
        // 显式用 TextKit 1：TextKit 2 的视图在这里会丢掉首行缩进
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        lm.addTextContainer(container)
        let tv = PDFPageTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100), textContainer: container)
        tv.footer = book.title
        // 固定排版宽度：画页脚时会临时改视图尺寸，不能让文字跟着重排
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.isVerticallyResizable = true
        tv.backgroundColor = .white
        tv.textStorage?.setAttributedString(out)
        var titleYs: [CGFloat] = []
        if let lm = tv.layoutManager, let tc = tv.textContainer {
            lm.ensureLayout(for: tc)
            tv.setFrameSize(NSSize(width: width, height: lm.usedRect(for: tc).height + 20))
            tv.breakYs = breakChars.compactMap { c -> CGFloat? in
                guard c < out.length else { return nil }
                let g = lm.glyphIndexForCharacter(at: c)
                return lm.lineFragmentRect(forGlyphAt: g, effectiveRange: nil).minY
            }
            titleYs = titleChars.map { c in
                guard c < out.length else { return .greatestFiniteMagnitude }
                return lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: c), effectiveRange: nil).minY
            }
        }
        // 自己分页（和系统分页同一套规则），打印照这个分，书签页码也就直接知道了
        tv.paginate(pageHeight: pageH - marginY * 2)
        let op = NSPrintOperation(view: tv, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        if !op.run() { throw CocoaError(.fileWriteUnknown) }
        // 标题所在页直接按分页算出来，不用再逐页提取文字去找（800 页要两三秒）
        let tops = tv.pageRects.map(\.minY)
        let pages = titleYs.map { y in max(0, (tops.lastIndex { $0 <= y + 0.5 } ?? 0)) }
        addPDFOutline(book, at: url, titlePages: tops.isEmpty ? nil : (pages, tops.count))
    }

    /// 给 PDF 加书签目录（预览的侧栏里能按卷、章跳转）和书名、作者信息。
    /// 卷、章都从新页开始，按顺序找开头几行是该标题的页。
    /// titlePages：排版时算好的各标题页码（卷名、章名按出现顺序）和总页数；
    /// 总页数和实际 PDF 对不上时退回到按页面文字查找。
    /// 测试用：上一次加书签是否用了排版算出的页码
    static var lastOutlineUsedLayoutPages = false

    static func addPDFOutline(_ book: ExportBook, at url: URL, titlePages: (pages: [Int], count: Int)? = nil) {
        guard let doc = PDFDocument(url: url) else { return }
        var attrs = doc.documentAttributes ?? [:]
        attrs[PDFDocumentAttribute.titleAttribute] = book.title
        if !book.author.isEmpty { attrs[PDFDocumentAttribute.authorAttribute] = book.author }
        attrs[PDFDocumentAttribute.creatorAttribute] = "小说写作"
        doc.documentAttributes = attrs

        var entries: [(title: String, isVolume: Bool)] = []
        for part in book.parts {
            if book.includeVolumeTitles { entries.append((part.title, true)) }
            for ch in part.chapters { entries.append((ch.title, false)) }
        }
        let known = titlePages.flatMap { $0.count == doc.pageCount ? $0.pages : nil }
        lastOutlineUsedLayoutPages = known != nil
        var pages: ArraySlice<Int?>
        if let known {
            pages = ArraySlice(entries.indices.map { i -> Int? in known.indices.contains(i) ? known[i] : nil })
        } else {
            // 逐页提取文字很慢（800 页要好几秒），只在算好的页码不可用时才做
            let heads: [[String]] = (0..<doc.pageCount).map { i in
                let lines = (doc.page(at: i)?.string ?? "").components(separatedBy: .newlines)
                    .map(outlineNorm).filter { !$0.isEmpty }
                return Array(lines.prefix(3)) // 页脚可能被提取在最前面
            }
            pages = outlinePages(heads: heads, entries: entries)[...]
        }
        func item(_ title: String, _ page: PDFPage) -> PDFOutline {
            let o = PDFOutline()
            o.label = title
            o.destination = PDFDestination(page: page, at: NSPoint(x: 0, y: page.bounds(for: .mediaBox).height))
            return o
        }
        let root = PDFOutline()
        for part in book.parts {
            var parent = root
            if book.includeVolumeTitles, let p = pages.popFirst(), let i = p, let page = doc.page(at: i) {
                let v = item(part.title, page)
                root.insertChild(v, at: root.numberOfChildren)
                parent = v
            }
            for ch in part.chapters {
                guard let p = pages.popFirst(), let i = p, let page = doc.page(at: i) else { continue }
                parent.insertChild(item(ch.title, page), at: parent.numberOfChildren)
            }
            if parent !== root { parent.isOpen = true }
        }
        guard root.numberOfChildren > 0 else { doc.write(to: url); return }
        doc.outlineRoot = root
        doc.write(to: url)
    }
}

extension Exporter {
    /// PDF 里提取出的文字常把“一”“人”等字映射成康熙部首（⼀ ⼈），NFKC 归一后再比；空白全部去掉
    static func outlineNorm(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// 按顺序给每个书签条目（卷名或章名）找所在页：heads[i] 是第 i 页开头几行（已归一化），第 0 页是扉页。
    /// 返回每个条目的页号，找不到为 nil。
    /// 卷名后紧跟的第一章和卷名同页，所以找到卷名后下一项从同一页找；找到章名后下一项从下一页找，
    /// 否则重名的章（两个“番外”）或互为前缀的章名（“第一章 上”“第一章”）会指到同一页。
    static func outlinePages(heads: [[String]], entries: [(title: String, isVolume: Bool)]) -> [Int?] {
        var cursor = 1
        return entries.map { e in
            let t = outlineNorm(e.title)
            guard !t.isEmpty else { return nil }
            var i = cursor
            while i < heads.count {
                if heads[i].contains(where: { $0 == t || $0.hasPrefix(t) }) {
                    cursor = e.isVolume ? i : i + 1
                    return i
                }
                i += 1
            }
            return nil
        }
    }
}

/// 打印到 PDF 时在页脚画书名和页码
final class PDFPageTextView: NSTextView {
    var footer = ""
    /// 需要另起一页的位置（卷名、章名所在行的顶部）
    var breakYs: [CGFloat] = []
    /// 每页在视图里的范围（paginate 算好后打印照此分页）
    private(set) var pageRects: [NSRect] = []

    /// 按页高分页：和系统一样先让文字行不被拦腰截断（最多往上缩 20%），再在卷、章开头另起一页
    func paginate(pageHeight: CGFloat) {
        pageRects = []
        let total = bounds.height
        var top: CGFloat = 0
        while top < total - 0.5 {
            let proposed = min(top + pageHeight, total)
            var bottom = proposed
            adjustPageHeightNew(&bottom, top: top, bottom: proposed, limit: proposed - pageHeight * 0.2)
            if bottom <= top + 1 || bottom > proposed { bottom = proposed }
            pageRects.append(NSRect(x: 0, y: top, width: bounds.width, height: bottom - top))
            top = bottom
        }
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        guard !pageRects.isEmpty else { return super.knowsPageRange(range) }
        range.pointee = NSRange(location: 1, length: pageRects.count)
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        pageRects.indices.contains(page - 1) ? pageRects[page - 1] : super.rectForPage(page)
    }

    override func adjustPageHeightNew(_ newBottom: UnsafeMutablePointer<CGFloat>, top oldTop: CGFloat,
                                      bottom oldBottom: CGFloat, limit bottomLimit: CGFloat) {
        super.adjustPageHeightNew(newBottom, top: oldTop, bottom: oldBottom, limit: bottomLimit)
        if let y = breakYs.first(where: { $0 > oldTop + 1 && $0 < newBottom.pointee }) {
            newBottom.pointee = y
        }
    }

    override func drawPageBorder(with borderSize: NSSize) {
        super.drawPageBorder(with: borderSize)
        guard let op = NSPrintOperation.current else { return }
        let page = op.currentPage
        let attrs: [NSAttributedString.Key: Any] = [
            .font: EditorFormat.font(family: "Songti SC", size: 9),
            .foregroundColor: NSColor.darkGray,
        ]
        let text = NSAttributedString(string: "\(footer)  ·  \(page)", attributes: attrs)
        let size = text.size()
        let saved = frame
        // drawPageBorder 在整页坐标系下绘制
        setFrameOrigin(.zero)
        setFrameSize(borderSize)
        lockFocus()
        text.draw(at: NSPoint(x: (borderSize.width - size.width) / 2, y: borderSize.height - 40)) // 视图是翻转坐标，靠下
        unlockFocus()
        setFrameOrigin(saved.origin)
        setFrameSize(saved.size)
    }
}

// MARK: - 最小 ZIP 写入器（支持存储与 deflate 压缩；DOCX/EPUB/备份共用）

struct ZipWriter {
    private var data = Data()
    private var central = Data()
    private var count: UInt16 = 0

    private static let crcTable: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ d: Data) -> UInt32 {
        var c: UInt32 = 0xFFFFFFFF
        d.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            for b in buf { c = crcTable[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        }
        return c ^ 0xFFFFFFFF
    }

    /// 原始 deflate（RFC 1951），压缩后不比原文小则返回 nil 改用存储
    static func deflate(_ raw: Data) -> Data? {
        guard raw.count >= 64 else { return nil }
        var dst = Data(count: raw.count)
        let n = dst.withUnsafeMutableBytes { (dp: UnsafeMutableRawBufferPointer) -> Int in
            raw.withUnsafeBytes { (sp: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(dp.bindMemory(to: UInt8.self).baseAddress!, raw.count,
                                          sp.bindMemory(to: UInt8.self).baseAddress!, raw.count,
                                          nil, COMPRESSION_ZLIB)
            }
        }
        guard n > 0 && n < raw.count else { return nil }
        dst.count = n
        return dst
    }

    private static func le16(_ v: UInt16, _ d: inout Data) { d.append(UInt8(v & 0xFF)); d.append(UInt8(v >> 8)) }
    private static func le32(_ v: UInt32, _ d: inout Data) {
        for s in stride(from: 0, to: 32, by: 8) { d.append(UInt8((v >> UInt32(s)) & 0xFF)) }
    }

    mutating func add(_ name: String, _ content: Data, compress: Bool = false) {
        let nameData = Data(name.utf8)
        let crc = Self.crc32(content)
        let compressed = compress ? Self.deflate(content) : nil
        let payload = compressed ?? content
        let method: UInt16 = compressed != nil ? 8 : 0
        let csize = UInt32(payload.count)
        let usize = UInt32(content.count)
        let offset = UInt32(data.count)
        let time: UInt16 = 0, date: UInt16 = (46 << 9) | (1 << 5) | 1 // 2026-01-01

        Self.le32(0x04034b50, &data)
        Self.le16(20, &data); Self.le16(0x0800, &data); Self.le16(method, &data)
        Self.le16(time, &data); Self.le16(date, &data)
        Self.le32(crc, &data); Self.le32(csize, &data); Self.le32(usize, &data)
        Self.le16(UInt16(nameData.count), &data); Self.le16(0, &data)
        data.append(nameData)
        data.append(payload)

        Self.le32(0x02014b50, &central)
        Self.le16(20, &central); Self.le16(20, &central); Self.le16(0x0800, &central); Self.le16(method, &central)
        Self.le16(time, &central); Self.le16(date, &central)
        Self.le32(crc, &central); Self.le32(csize, &central); Self.le32(usize, &central)
        Self.le16(UInt16(nameData.count), &central); Self.le16(0, &central); Self.le16(0, &central)
        Self.le16(0, &central); Self.le16(0, &central); Self.le32(0, &central)
        Self.le32(offset, &central)
        central.append(nameData)
        count += 1
    }

    func finish() -> Data {
        var out = data
        out.append(central)
        Self.le32(0x06054b50, &out)
        Self.le16(0, &out); Self.le16(0, &out)
        Self.le16(count, &out); Self.le16(count, &out)
        Self.le32(UInt32(central.count), &out)
        Self.le32(UInt32(data.count), &out)
        Self.le16(0, &out)
        return out
    }
}
