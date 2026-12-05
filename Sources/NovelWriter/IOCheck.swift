import AppKit
import Foundation
import PDFKit

/// 导入/导出自检。CI 里运行：NovelWriter --check-io <输出目录> [--docx 样例.docx]
/// 结果写到 <输出目录>/io-check.md，导出的样例文件留在同一目录，供 epubcheck / python-docx 再校验。
@MainActor
enum IOCheck {
    private static var log: [String] = []
    private static var failures = 0

    private static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        let d = ok ? "" : "：" + detail()
        log.append((ok ? "- ✅ " : "- ❌ ") + name + d)
        if !ok { failures += 1 }
    }

    private static func titles(_ b: ImportedBook) -> [[String]] { b.volumes.map { $0.chapters.map(\.title) } }

    static let sampleTXT = """
    《测试之书》
    作者：某人

    目录
    第一章 风起
    第二章 云涌

    第一卷 少年
    第一章 风起
    　　天色将晚，山门外起了风。

    　　他推开门。
    第二章 云涌
    第二章写完了，他说，这一章很长很长很长很长很长。
    第三章写完了。
    第二卷 江湖
    楔子
    江湖路远。
    正文 第三章：落幕
    尾声将至。
    番外一 后来
    很久以后。
    """

    static func run(outputDir: URL, sampleDocx: URL?) -> Int32 {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        log = ["# 导入/导出自检", ""]

        // 1. 按标题分卷分章
        log.append("## 导入分章")
        let expected = [["第一章 风起", "第二章 云涌"], ["楔子", "第三章：落幕", "番外一 后来"]]
        let b = Importer.split(Importer.textLines(sampleTXT), title: "测试之书")
        check(b.volumes.map(\.title) == ["第一卷 少年", "第二卷 江湖"], "识别卷名", "\(b.volumes.map(\.title))")
        check(titles(b) == expected, "识别章名、去掉开头目录、正文里的“第二章写完了”不误判", "\(titles(b))")
        check(b.volumes.first?.chapters.first?.text == "天色将晚，山门外起了风。\n他推开门。", "去掉段首空格和空行",
              b.volumes.first?.chapters.first?.text ?? "nil")
        check(b.volumes.first?.chapters[1].text.contains("第三章写完了。") == true, "正文句子保留在章内")

        let noVol = Importer.split(Importer.textLines("简介：这是一个关于少年和江湖的故事。\n第1章 开始\n正文一\n第2章 继续\n正文二"), title: "书")
        check(titles(noVol) == [["前言", "第1章 开始", "第2章 继续"]], "无卷名时放进第一卷，开头简介成为前言", "\(titles(noVol))")

        let md = Importer.split(Importer.textLines("# 上部\n## 相遇\n正文\n## 别离\n正文\n# 下部\n## 重逢\n正文"), title: "书")
        check(titles(md) == [["相遇", "别离"], ["重逢"]] && md.volumes.map(\.title) == ["上部", "下部"], "Markdown 标题分卷分章", "\(titles(md))")

        let long = String(repeating: "这是没有章节标题的一段正文，用来测试自动切分。\n", count: 3000)
        let chunked = Importer.split(Importer.textLines(long), title: "书")
        check(chunked.chapterCount > 3 && chunked.wordCount == WordCounter.count(long), "没有章节标题的长文自动切成若干部分",
              "\(chunked.chapterCount) 章")
        let short = Importer.split(Importer.textLines("只有一段。"), title: "书")
        check(titles(short) == [["第一章"]], "短文成为第一章", "\(titles(short))")

        let bracket = Importer.split(Importer.textLines("【第一章 风起】\n正文\n[第二章 云涌]\n正文"), title: "书")
        check(titles(bracket) == [["第一章 风起", "第二章 云涌"]], "【第一章】带括号的章名", "\(titles(bracket))")
        let numeric = Importer.split(Importer.textLines("1. 风起\n正文一\n2、云涌\n正文二\n3 落幕\n正文三"), title: "书")
        check(titles(numeric) == [["1. 风起", "2、云涌", "3 落幕"]], "“1. 风起”这类纯数字章名（连续 3 个以上）", "\(titles(numeric))")
        let list = Importer.split(Importer.textLines("第一章 开始\n要做的事：\n1. 买菜\n2. 做饭\n3. 洗碗"), title: "书")
        check(titles(list) == [["第一章 开始"]], "正文里的编号列表不当章名", "\(titles(list))")

        // 2. 编码
        log.append("")
        log.append("## 文本编码")
        let crlf = sampleTXT.replacingOccurrences(of: "\n", with: "\r\n")
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let variants: [(String, Data?)] = [
            ("UTF-8", sampleTXT.data(using: .utf8)),
            ("UTF-8 带 BOM + Windows 换行", Data([0xEF, 0xBB, 0xBF]) + Data(crlf.utf8)),
            ("GBK/GB18030", sampleTXT.data(using: gbk)),
            ("UTF-16 带 BOM", sampleTXT.data(using: .utf16)),
            ("UTF-16LE 无 BOM", sampleTXT.data(using: .utf16LittleEndian)),
        ]
        for (i, (name, data)) in variants.enumerated() {
            guard let data else { check(false, name, "无法编码样例"); continue }
            let url = outputDir.appendingPathComponent("import-encoding-\(i + 1).txt")
            try? data.write(to: url)
            let r = Result { try Importer.load(url) }
            switch r {
            case .success(let got):
                check(titles(got) == expected, "读取 \(name)", "\(titles(got))")
                if i == 0 { check(got.author == "某人", "识别“作者：”行", got.author) }
            case .failure(let e): check(false, "读取 \(name)", "\(e)")
            }
        }

        // 旧版 Word .doc、RTF、ODT：系统文档读取器
        let attributed = NSAttributedString(string: sampleTXT)
        let range = NSRange(location: 0, length: attributed.length)
        for (ext, type) in [("doc", NSAttributedString.DocumentType.docFormat), ("rtf", .rtf), ("odt", .openDocument)] {
            let url = outputDir.appendingPathComponent("import-sample.\(ext)")
            do {
                let data = try attributed.data(from: range, documentAttributes: [.documentType: type])
                try data.write(to: url)
                let got = try Importer.load(url)
                check(titles(got) == expected, "读取 .\(ext)", "\(titles(got))")
            } catch {
                check(false, "读取 .\(ext)", "\(error)")
            }
        }

        // 一章一个文件 / 文件夹
        let folderIn = outputDir.appendingPathComponent("import-folder/我的书", isDirectory: true)
        try? fm.removeItem(at: folderIn.deletingLastPathComponent())
        try? fm.createDirectory(at: folderIn.appendingPathComponent("第二卷 江湖"), withIntermediateDirectories: true)
        let files: [(String, String)] = [("001 第一章 风起.txt", "天色\n他"), ("002.txt", "第二章 云涌\n正文"), ("010-番外.txt", "后来"),
                                         ("第二卷 江湖/1.txt", "第三章 落幕\n江湖"), (".DS_Store", "x")]
        for (name, text) in files { try? Data(text.utf8).write(to: folderIn.appendingPathComponent(name)) }
        switch Result(catching: { try Importer.load(folderIn) }) {
        case .success(let got):
            check(titles(got) == [["第一章 风起", "第二章 云涌", "番外"], ["第三章 落幕"]] && got.volumes.map(\.title) == ["正文", "第二卷 江湖"]
                  && got.title == "我的书", "导入文件夹：一个文件一章、子文件夹一卷、按文件名顺序",
                  "\(got.volumes.map(\.title)) \(titles(got))")
        case .failure(let e): check(false, "导入文件夹", "\(e)")
        }
        let picked = [folderIn.appendingPathComponent("010-番外.txt"), folderIn.appendingPathComponent("001 第一章 风起.txt")]
        let multi = try? Importer.load(picked)
        check(multi.map(titles) == [["第一章 风起", "番外"]] && multi?.volumes.first?.chapters.first?.text == "天色\n他",
              "多选文件：按文件名排序，各成一章", "\(multi.map(titles) ?? [])")

        // 3. 导出
        log.append("")
        log.append("## 导出")
        let book = ExportBook(title: "自检样书 & <特别版>", parts: [
            .init(title: "第一卷 少年", chapters: [
                .init(title: "第一章 风起", paragraphs: ["天色将晚，山门外起了风。", "他说：“你好 & 再见 <tag>”😀", "控制字符\u{0001}要去掉"]),
                .init(title: "第二章 云涌", paragraphs: ["第二段正文。"]),
            ]),
            .init(title: "第二卷 江湖", chapters: [
                .init(title: "第三章 落幕", paragraphs: (1...200).map { "第 \($0) 段：江湖路远，后会有期。" }),
            ]),
        ], includeVolumeTitles: true, author: "某 & 人")
        let wantTitles = [["第一章 风起", "第二章 云涌"], ["第三章 落幕"]]
        for f in ExportFormat.allCases where f != .chapterFiles {
            let url = outputDir.appendingPathComponent("export-\(f.rawValue).\(f.ext)")
            try? fm.removeItem(at: url)
            do {
                try Exporter.export(book, format: f, to: url)
                let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
                check(size > 100, "导出 \(f.label)（\(size) 字节）", "文件太小")
            } catch {
                check(false, "导出 \(f.label)", "\(error)")
            }
        }

        // 每章一个 TXT
        let chapterDir = outputDir.appendingPathComponent("export-chapters", isDirectory: true)
        try? fm.removeItem(at: chapterDir)
        do {
            let dir = try Exporter.chapterFiles(book, to: chapterDir)
            let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted()
            check(names == ["001 第一章 风起.txt", "002 第二章 云涌.txt", "003 第三章 落幕.txt"], "每章一个 TXT：文件名带序号", "\(names)")
            let again = try Exporter.chapterFiles(book, to: chapterDir)
            check(again.lastPathComponent == "export-chapters 2", "文件夹已存在时不覆盖，另起名字", again.lastPathComponent)
            let back = try Importer.load(dir)
            check(back.volumes.flatMap(\.chapters).map(\.title) == wantTitles.flatMap { $0 }, "每章一个 TXT 再导入章节一致",
                  "\(back.volumes.flatMap(\.chapters).map(\.title))")
        } catch {
            check(false, "每章一个 TXT", "\(error)")
        }

        // TXT / 网文 TXT 再导入
        for f in [ExportFormat.txt, .webTxt] {
            let url = outputDir.appendingPathComponent("export-\(f.rawValue).txt")
            if let got = try? Importer.load(url) {
                check(titles(got) == wantTitles, "\(f.label) 再导入章节一致", "\(titles(got))")
                check(got.volumes.first?.chapters.first?.text.contains("你好 & 再见 <tag>") == true, "\(f.label) 特殊字符原样保留")
            } else {
                check(false, "\(f.label) 再导入", "读取失败")
            }
        }
        if let web = try? String(contentsOf: outputDir.appendingPathComponent("export-webTxt.txt"), encoding: .utf8) {
            check(web.contains("\u{3000}\u{3000}天色将晚"), "网文 TXT 段首两个全角空格")
            check(web.contains("风起\n\n\u{3000}\u{3000}"), "网文 TXT 章名后空行")
            let tight = Exporter.webChapter(.init(title: "第一章", paragraphs: ["甲", "乙"]), blankLine: false)
            check(tight == "第一章\n\n\u{3000}\u{3000}甲\n\u{3000}\u{3000}乙\n", "网文格式可选段间不空行", tight.debugDescription)
        }

        // DOCX：结构和再导入
        let docxURL = outputDir.appendingPathComponent("export-docx.docx")
        if let data = try? Data(contentsOf: docxURL), let zip = try? ZipReader(data) {
            for part in ["[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/styles.xml", "word/footer1.xml", "docProps/core.xml"] {
                let xml = (try? zip.read(part)).flatMap { $0 }
                check(xml.map(isWellFormedXML) == true, "DOCX \(part) 是合法 XML")
            }
            let got = Importer.split((try? Importer.docxLines(data)) ?? [], title: book.title)
            check(titles(got) == wantTitles, "DOCX 再导入章节一致", "\(titles(got))")
            check(got.volumes.map(\.title) == ["第一卷 少年", "第二卷 江湖"], "DOCX 再导入卷名一致", "\(got.volumes.map(\.title))")
            check(got.volumes.first?.chapters.first?.text.contains("控制字符要去掉") == true, "DOCX 去掉了控制字符")
        } else {
            check(false, "DOCX 能按 zip 读取")
        }

        // EPUB：结构
        let epubURL = outputDir.appendingPathComponent("export-epub.epub")
        if let data = try? Data(contentsOf: epubURL), let zip = try? ZipReader(data) {
            let mimeName = data.count > 38 ? String(decoding: data[30..<38], as: UTF8.self) : ""
            check(mimeName == "mimetype", "EPUB 第一个文件是 mimetype")
            check((try? zip.read("mimetype")).flatMap { $0 }.map { String(decoding: $0, as: UTF8.self) } == "application/epub+zip", "EPUB mimetype 内容正确")
            var allXML = true
            for name in zip.entries.keys where name.hasSuffix(".xhtml") || name.hasSuffix(".opf") || name.hasSuffix(".xml") {
                if (try? zip.read(name)).flatMap({ $0 }).map(isWellFormedXML) != true { allXML = false; log.append("  - 不合法：\(name)") }
            }
            let png = (try? zip.read("OEBPS/cover.png")).flatMap { $0 }
            check(png.flatMap { NSImage(data: $0) }.map { $0.size.width > 0 } == true, "EPUB 带封面图")
            try? png?.write(to: outputDir.appendingPathComponent("export-epub-cover.png"))
            check(allXML, "EPUB 所有 XHTML/OPF 都是合法 XML（\(zip.entries.count) 个文件）")
        } else {
            check(false, "EPUB 能按 zip 读取")
        }

        // PDF
        let pdfURL = outputDir.appendingPathComponent("export-pdf.pdf")
        if let pdf = PDFDocument(url: pdfURL) {
            let text = pdf.string ?? ""
            check(pdf.pageCount >= 2, "PDF 有 \(pdf.pageCount) 页")
            check(text.contains("第三章 落幕") && text.contains("江湖路远"), "PDF 能提取到中文正文")
            let title = pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String
            check(title == book.title, "PDF 文档信息带书名", title ?? "nil")
            let root = pdf.outlineRoot
            let vols = (0..<(root?.numberOfChildren ?? 0)).compactMap { root?.child(at: $0) }
            check(vols.compactMap(\.label) == ["第一卷 少年", "第二卷 江湖"], "PDF 书签按卷分组", "\(vols.compactMap(\.label))")
            let chapterMarks = vols.flatMap { v in (0..<v.numberOfChildren).compactMap { v.child(at: $0)?.label } }
            check(chapterMarks == wantTitles.flatMap { $0 }, "PDF 书签包含每一章", "\(chapterMarks)")
            let pageIdx = vols.flatMap { v in (0..<v.numberOfChildren).compactMap { v.child(at: $0)?.destination?.page }.map { pdf.index(for: $0) } }
            check(pageIdx == pageIdx.sorted() && Set(pageIdx).count == pageIdx.count && (pageIdx.first ?? 0) >= 1,
                  "PDF 书签页码递增、每章另起一页", "\(pageIdx)")
        } else {
            check(false, "PDF 能打开")
        }

        // 4. Word 样例（CI 用 python-docx 生成的标准 docx，deflate 压缩、标题样式）
        if let sampleDocx {
            log.append("")
            log.append("## Word 样例")
            switch Result(catching: { try Importer.load(sampleDocx) }) {
            case .success(let got):
                check(got.volumes.map(\.title) == ["上部", "下部"], "按“标题 1”分卷", "\(got.volumes.map(\.title))")
                check(titles(got) == [["相遇", "别离"], ["重逢"]], "按“标题 2”分章", "\(titles(got))")
                check(got.volumes.first?.chapters.first?.text == "春天的雨。\n他撑着伞。", "段落和软回车", got.volumes.first?.chapters.first?.text ?? "")
            case .failure(let e):
                check(false, "读取 Word 样例", "\(e)")
            }
        }

        // 5. 速度：50 万字 TXT
        log.append("")
        log.append("## 速度")
        var big = ""
        for i in 1...250 {
            big += "第\(i)章 标题\(i)\n"
            for _ in 0..<40 { big += "　　这是一段五十字左右的正文，用来模拟真实书稿里的段落长度，看看导入会不会卡顿。\n" }
        }
        let bigURL = outputDir.appendingPathComponent("import-big.txt")
        try? Data(big.utf8).write(to: bigURL)
        let t0 = Date()
        let bigBook = try? Importer.load(bigURL)
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        check(bigBook?.chapterCount == 250, "50 万字 TXT 分出 250 章", "\(bigBook?.chapterCount ?? 0)")
        check(ms < 3000, "50 万字 TXT 导入用时 \(ms) 毫秒", "太慢")
        let folder = outputDir.appendingPathComponent("imported-book", isDirectory: true)
        try? fm.removeItem(at: folder)
        if let bigBook {
            let t1 = Date()
            do {
                try BookStore.createBook(bigBook, in: folder)
                let ms2 = Int(Date().timeIntervalSince(t1) * 1000)
                let files = (try? fm.contentsOfDirectory(atPath: folder.appendingPathComponent("chapters").path).count) ?? 0
                check(files == 250, "写成书稿：250 个章节文件，用时 \(ms2) 毫秒", "\(files) 个文件")
                let store = BookStore(folder: folder, defaultTitle: "x")
                check(store.allChapters.count == 250 && store.stats.total == bigBook.wordCount, "应用能打开导入的书，字数一致",
                      "\(store.allChapters.count) 章 \(store.stats.total) 字")
            } catch {
                check(false, "写成书稿", "\(error)")
            }
        }

        // 截图用的示例书（CI 用 -currentBookPath 打开它）
        let demo = outputDir.appendingPathComponent("demo-book", isDirectory: true)
        try? fm.removeItem(at: demo)
        if var demoBook = try? Importer.load(outputDir.appendingPathComponent("export-webTxt.txt")) {
            demoBook.title = "自检样书"
            try? BookStore.createBook(demoBook, in: demo)
        }

        let parsed = ["十二": 12, "一百零五": 105, "两千零一": 2001, "十": 10, "三万五千": 35000, "九十九": 99].allSatisfy { ChineseNumber.parse($0.key) == $0.value }
        let roundTrip = (1...3000).allSatisfy { ChineseNumber.parse(ChineseNumber.from($0)) == $0 }
        check(parsed && roundTrip, "中文数字解析（1～3000 往返一致）")

        // 章节操作：重新编号、拆分、合并
        log.append("")
        log.append("## 章节操作")
        let opsFolder = outputDir.appendingPathComponent("ops-book", isDirectory: true)
        try? fm.removeItem(at: opsFolder)
        let opsBook = ImportedBook(title: "操作", volumes: [
            .init(title: "第一卷", chapters: [.init(title: "第一章 甲", text: "一"), .init(title: "楔子", text: "楔")]),
            .init(title: "第二卷", chapters: [.init(title: "第五章 乙", text: "二"), .init(title: "第9章", text: "三\n第十章 丁\n四")]),
        ])
        if (try? BookStore.createBook(opsBook, in: opsFolder)) != nil {
            let store = BookStore(folder: opsFolder, defaultTitle: "操作")
            let changes = store.renumberPreview()
            check(changes.map(\.new) == ["第二章 乙", "第3章"], "重新编号：跨卷连续、跳过楔子、沿用数字写法", "\(changes.map(\.new))")
            store.applyRenumber(changes)
            let last = store.allChapters[3].id
            let splitAt = (store.readChapter(last) as NSString).range(of: "第十章").location
            let newID = store.splitChapter(last, at: splitAt)
            check(newID.flatMap { store.chapter($0)?.title } == "第十章 丁" && store.readChapter(newID!) == "四"
                  && store.readChapter(last) == "三", "在光标处拆分：用下一行章名当新章标题",
                  "\(store.allChapters.map(\.title))")
            let total = store.stats.total
            store.mergeWithNext(last)
            check(store.allChapters.count == 4 && store.readChapter(last) == "三\n第十章 丁\n四" && store.trash.count == 1,
                  "与下一章合并：标题留在正文、下一章进回收站", "\(store.allChapters.map(\.title)) \(store.readChapter(last))")
            check(store.stats.total == total + WordCounter.count("第十章 丁"), "合并后全书字数正确", "\(store.stats.total) vs \(total)")
            store.selectedChapterID = last
            let added = store.addChapter()
            check(store.chapter(added)?.title == "第4章", "新章节接着上一章编号（第3章 → 第4章）", store.chapter(added)?.title ?? "")
            store.selectedChapterID = store.allChapters[0].id
            let added2 = store.addChapter()
            check(store.chapter(added2)?.title == "第二章", "在第一章后新建：第二章", store.chapter(added2)?.title ?? "")
        } else {
            check(false, "建章节操作测试书")
        }

        // 追加到空书：替换掉默认的空章节
        let emptyFolder = outputDir.appendingPathComponent("empty-book", isDirectory: true)
        try? fm.removeItem(at: emptyFolder)
        let emptyStore = BookStore(folder: emptyFolder, defaultTitle: "空书")
        emptyStore.appendImported(Importer.split(Importer.textLines(sampleTXT), title: "测试之书"))
        check(emptyStore.manifest.volumes.map(\.title) == ["第一卷 少年", "第二卷 江湖"] && emptyStore.allChapters.count == 5,
              "导入到空书：不留默认的空“第一章”", "\(emptyStore.manifest.volumes.map(\.title))")
        check(emptyStore.stats.total == emptyStore.allChapters.reduce(0) { $0 + WordCounter.count(emptyStore.readChapter($1.id)) },
              "导入到空书：字数统计正确")

        // 示例书：能建出来，体检干净（没有空章、待办、半角标点）
        let sampleFolder = outputDir.appendingPathComponent("sample-book", isDirectory: true)
        try? fm.removeItem(at: sampleFolder)
        if (try? BookStore.createBook(SampleBook.book, in: sampleFolder)) != nil {
            let s = BookStore(folder: sampleFolder, defaultTitle: "")
            let issues = BookCheck.run(s, minWords: 0)
            check(s.allChapters.count == 6 && issues.isEmpty, "示例书：6 章，体检无问题",
                  issues.map { "\($0.kind.rawValue):\($0.chapterTitle)" }.joined(separator: "，"))
        } else {
            check(false, "建示例书")
        }

        // 书稿体检
        let checkFolder = outputDir.appendingPathComponent("check-book", isDirectory: true)
        try? fm.removeItem(at: checkFolder)
        let checkBook = ImportedBook(title: "体检", volumes: [.init(title: "第一卷", chapters: [
            .init(title: "第一章 起", text: String(repeating: "正文", count: 600)),
            .init(title: "第二章 空", text: ""),
            .init(title: "第四章 短", text: "这里TODO待补,还没写"),
            .init(title: "第四章 短", text: String(repeating: "正文", count: 600)),
        ])])
        if (try? BookStore.createBook(checkBook, in: checkFolder)) != nil {
            let issues = BookCheck.run(BookStore(folder: checkFolder, defaultTitle: "体检"), minWords: 1000)
            let kinds = Set(issues.map(\.kind))
            check(kinds == Set(BookIssue.Kind.allCases), "书稿体检找出空章、短章、重名、跳号、待办、半角标点",
                  issues.map { "\($0.kind.rawValue):\($0.chapterTitle)" }.joined(separator: "，"))
            check(issues.filter { $0.chapterTitle == "第一章 起" }.isEmpty, "正常章节不误报")
        }

        // 排版整理
        log.append("")
        log.append("## 排版整理")
        let messy = "　　他说,\"走吧...\"  \n\n   她点头.天色已晚--真的 晚了!\nVersion 1.5, OK...\n"
        let cleaned = TextCleanup.clean(messy, CleanupOptions())
        let want = "他说，“走吧……”\n她点头。天色已晚——真的晚了！\nVersion 1.5, OK……"
        check(cleaned == want, "标点全角、引号、省略号破折号、空格空行", cleaned.debugDescription)
        check(TextCleanup.clean(want, CleanupOptions()) == want, "整理结果再整理不变")

        // 6. 外观
        log.append("")
        log.append("## 设定库出场统计")
        do {
            var e = CodexEntry(kind: .character, name: "沈砚")
            e.aliases = "砚哥、小沈 , 沈砚"
            let names = CodexMentions.names(of: e)
            check(names == ["小沈", "沈砚", "砚哥"], "别名拆分、去重、按长度排序", "\(names)")
            let a = UUID(), b = UUID(), c = UUID()
            let chs = [ChapterSource(id: a, title: "第一章", text: "沈砚推门进来。\n砚哥，你来了。小沈笑了笑。"),
                       ChapterSource(id: b, title: "第二章", text: "雨下了一夜。"),
                       ChapterSource(id: c, title: "第三章", text: "　　他想起沈砚的话。")]
            let m = CodexMentions.find(names: names, in: chs)
            check(m.map(\.chapterID) == [a, c], "只列出出现过的章节", "\(m.map(\.chapterTitle))")
            check(m.first?.count == 3, "名字和别名一起计数，“沈砚”不重复算“砚”", "\(m.first?.count ?? -1)")
            check(m.first?.firstRange == NSRange(location: 0, length: 2), "记录第一次出现的位置")
            check(m.last?.context.contains("沈砚") == true, "带上下文")
            check(CodexMentions.appears(e, in: "砚哥走了") && !CodexMentions.appears(e, in: "雨夜"), "本章筛选按别名也能找到")
            check(CodexMentions.find(names: [], in: chs).isEmpty, "名称为空时不查找")
            let old = Data(#"{"id":"\#(UUID().uuidString)","kind":"place","name":"青石镇","detail":"","resolved":false}"#.utf8)
            let decoded = try? JSONDecoder().decode(CodexEntry.self, from: old)
            check(decoded?.name == "青石镇" && decoded?.aliases == nil, "旧设定库数据（没有别名字段）照常读取")
            let big = ChapterSource(id: UUID(), title: "长章", text: String(repeating: "沈砚走过青石街，雨还在下。", count: 40_000))
            let t0 = Date()
            let bm = CodexMentions.find(names: names, in: [big])
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            check(bm.first?.count == 40_000, "五十万字里统计出场（\(ms) ms）", "\(bm.first?.count ?? -1)")
        }

        log.append("## 设定集导出")
        do {
            let c1 = UUID(), c2 = UUID()
            var notes = BookNotes()
            notes.outline = "少年下山，卷入江湖。"
            notes.synopses = [c1: "雨夜，沈砚来到客栈。", c2: "  "]
            var shen = CodexEntry(kind: .character, name: "沈砚", detail: "说书人。")
            shen.aliases = "砚哥"
            notes.codex = [shen,
                           CodexEntry(kind: .foreshadow, name: "灯笼", detail: "是暗号。", resolved: true, plantedChapter: c1, resolvedChapter: c2),
                           CodexEntry(kind: .place, name: "", detail: "")]
            let md = NotesExport.markdown(title: "测试书", notes: notes, chapters: [
                .init(id: c1, title: "第一章 雨夜", volume: "第一卷"), .init(id: c2, title: "第二章 灯笼", volume: "第一卷")])
            check(md.hasPrefix("# 测试书 · 设定集") && md.contains("## 全书大纲\n\n少年下山"), "设定集有书名和大纲")
            check(md.contains("**第一章 雨夜**　雨夜，沈砚来到客栈。") && !md.contains("**第二章 灯笼**"), "只列出写了梗概的章节")
            check(md.contains("## 人物（1）") && md.contains("- 别名：砚哥") && md.contains("说书人。"), "人物带别名和描述")
            check(md.contains("- 状态：已回收") && md.contains("- 埋于：第一章 雨夜") && md.contains("- 回收于：第二章 灯笼"), "伏笔带埋/收章节")
            check(md.contains("（未命名）"), "未命名条目也导出")
            let empty = NotesExport.markdown(title: "空", notes: BookNotes(), chapters: [])
            check(empty.contains("还没有设定"), "空设定集有提示")
            try? Data(md.utf8).write(to: outputDir.appendingPathComponent("export-notes.md"))
        }

        log.append("## 深色模式")
        check(EditorTheme.resolve(EditorTheme.autoRaw, dark: true) == .night && EditorTheme.resolve(EditorTheme.autoRaw, dark: false) == .paper,
              "背景“自动”：深色用夜间、浅色用暖纸")
        check(EditorTheme.resolve("green", dark: true) == .green, "手动选的背景不受外观影响")

        log.insert(failures == 0 ? "**全部通过**" : "**\(failures) 项失败**", at: 2)
        log.insert("", at: 3)
        let report = log.joined(separator: "\n") + "\n"
        try? Data(report.utf8).write(to: outputDir.appendingPathComponent("io-check.md"))
        print(report)
        return failures == 0 ? 0 : 1
    }

    private static func isWellFormedXML(_ data: Data) -> Bool {
        let p = XMLParser(data: data)
        return p.parse()
    }
}
