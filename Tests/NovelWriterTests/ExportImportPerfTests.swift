import AppKit
import PDFKit
import XCTest
@testable import NovelWriter

/// 50 万字书的导出（六种格式）和导入（TXT、DOCX）耗时
@MainActor
final class ExportImportPerfTests: XCTestCase {
    func testExportAndImportBigBook() throws {
        let made = try TestBook.make(chapters: 200, charsPerChapter: 2500, volumes: 10)
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("perf-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: out)
            try? FileManager.default.removeItem(at: made.folder)
        }
        let store = BookStore(folder: made.folder, defaultTitle: "导出测试")
        var book: ExportBook!
        let gather = Perf.ms { book = Exporter.makeBook(store, includeVolumeTitles: true) }
        Perf.report("导出·读全书分段（50 万字）", ms: gather)

        var urls: [ExportFormat: URL] = [:]
        for f in ExportFormat.allCases {
            let url = out.appendingPathComponent("书." + (f.ext.isEmpty ? "dir" : f.ext) + (f == .webTxt ? ".web" : ""))
            let t = try Perf.ms { try Exporter.export(book, format: f, to: url) }
            urls[f] = url
            Perf.report("导出·\(f.rawValue)（50 万字）", ms: t)
        }
        if let pdf = urls[.pdf], let doc = PDFDocumentProbe.pageCount(pdf) {
            Perf.report("导出·PDF 页数", "\(doc) 页")
        }

        var txtBook: ImportedBook?
        let txt = try Perf.ms { txtBook = try Importer.load(urls[.txt]!) }
        Perf.report("导入·TXT 分章（50 万字，\(txtBook?.chapterCount ?? 0) 章）", ms: txt)
        XCTAssertEqual(txtBook?.chapterCount, 200)

        var docxBook: ImportedBook?
        let docx = try Perf.ms { docxBook = try Importer.load(urls[.docx]!) }
        Perf.report("导入·DOCX 分章（50 万字，\(docxBook?.chapterCount ?? 0) 章）", ms: docx)
        XCTAssertEqual(docxBook?.chapterCount, 200)

        let target = out.appendingPathComponent("新书", isDirectory: true)
        let create = try Perf.ms { try BookStore.createBook(txtBook!, in: target) }
        Perf.report("导入·写成新书（200 个章节文件）", ms: create)
    }
}

private enum PDFDocumentProbe {
    static func pageCount(_ url: URL) -> Int? { PDFDocument(url: url)?.pageCount }
}
