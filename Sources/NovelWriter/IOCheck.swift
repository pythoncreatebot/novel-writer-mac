import AppKit
import Foundation
import PDFKit

/// 导入/导出自检：CI 运行 `NovelWriter --check-io <输出目录> [--docx 样例.docx]`
/// 产出 export-* 与 demo-book 供 scripts/check_exports.py、epubcheck 与截图检查使用。
@MainActor
enum IOCheck {
    private static var log: [String] = []
    private static var failures = 0

    private static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        log.append((ok ? "- ✅ " : "- ❌ ") + name + (ok ? "" : "：" + detail()))
        if !ok { failures += 1 }
    }

    private static func titles(_ b: ImportedBook) -> [[String]] { b.volumes.map { $0.chapters.map(\.title) } }

    static func run(outputDir: URL, sampleDocx: URL?) -> Int32 {
        let fm = FileManager.default
        try? fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        log = ["# 导入/导出自检", ""]
        failures = 0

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

        for f in [ExportFormat.txt, .webTxt] {
            let url = outputDir.appendingPathComponent("export-\(f.rawValue).txt")
            let got = try? Importer.load(url)
            check(got.map(titles) == wantTitles, "\(f.label) 再导入章节一致", "\(got.map(titles) ?? [])")
        }

        if let data = try? Data(contentsOf: outputDir.appendingPathComponent("export-docx.docx")),
           let zip = try? ZipReader(data) {
            let ok = ["[Content_Types].xml", "_rels/.rels", "word/document.xml", "word/styles.xml", "word/footer1.xml", "docProps/core.xml"]
                .allSatisfy { (try? zip.read($0)).flatMap { $0 }.map { XMLParser(data: $0).parse() } == true }
            let got = Importer.split((try? Importer.docxLines(data)) ?? [], title: book.title)
            check(ok && titles(got) == wantTitles, "DOCX XML 合法且再导入一致")
        } else { check(false, "DOCX 读取") }

        if let data = try? Data(contentsOf: outputDir.appendingPathComponent("export-epub.epub")),
           let zip = try? ZipReader(data) {
            let mimeFirst = data.count > 38 && String(decoding: data[30..<38], as: UTF8.self) == "mimetype"
            let xmlOK = zip.entries.keys.filter { [".xhtml", ".opf", ".xml"].contains(where: $0.hasSuffix) }
                .allSatisfy { (try? zip.read($0)).flatMap { $0 }.map { XMLParser(data: $0).parse() } == true }
            let png = (try? zip.read("OEBPS/cover.png")).flatMap { $0 }
            try? png?.write(to: outputDir.appendingPathComponent("export-epub-cover.png"))
            check(mimeFirst && xmlOK && png != nil, "EPUB 结构、XML 与封面合法")
        } else { check(false, "EPUB 读取") }

        if let pdf = PDFDocument(url: outputDir.appendingPathComponent("export-pdf.pdf")) {
            let root = pdf.outlineRoot
            let vols = (0..<(root?.numberOfChildren ?? 0)).compactMap { root?.child(at: $0) }
            let marks = vols.flatMap { v in (0..<v.numberOfChildren).compactMap { v.child(at: $0)?.label } }
            check(pdf.pageCount >= 2 && marks == wantTitles.flatMap { $0 }, "PDF 页数与书签目录正确", "\(pdf.pageCount) 页 \(marks)")
        } else { check(false, "PDF 打开") }

        if let sampleDocx {
            if let got = try? Importer.load(sampleDocx) {
                check(got.volumes.map(\.title) == ["上部", "下部"] && titles(got) == [["相遇", "别离"], ["重逢"]],
                      "Word 样例按标题 1/2 分卷分章", "\(titles(got))")
            } else { check(false, "读取 Word 样例") }
        }

        // 截图用示例书（CI 用 -currentBookPath 打开）
        let demo = outputDir.appendingPathComponent("demo-book", isDirectory: true)
        try? fm.removeItem(at: demo)
        if var demoBook = try? Importer.load(outputDir.appendingPathComponent("export-webTxt.txt")) {
            demoBook.title = "自检样书"
            try? BookStore.createBook(demoBook, in: demo)
        }

        log.insert(failures == 0 ? "**全部通过**" : "**\(failures) 项失败**", at: 2)
        log.insert("", at: 3)
        let report = log.joined(separator: "\n") + "\n"
        try? Data(report.utf8).write(to: outputDir.appendingPathComponent("io-check.md"))
        print(report)
        return failures == 0 ? 0 : 1
    }
}
