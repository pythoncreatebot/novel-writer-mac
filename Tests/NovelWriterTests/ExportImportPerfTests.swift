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
        // PDF 最慢：再导一次，同时用系统 sample 抓调用栈
        if let dir = ProcessInfo.processInfo.environment["PERF_REPORT"].map({ URL(fileURLWithPath: $0).deletingLastPathComponent() }) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "6", "1", "-mayDie",
                           "-file", dir.appendingPathComponent("profile-pdf.txt").path]
            try? p.run()
            Thread.sleep(forTimeInterval: 1.5)
            let again = try Perf.ms { try Exporter.export(book, format: .pdf, to: out.appendingPathComponent("again.pdf")) }
            Perf.report("导出·pdf 第二次（抓调用栈时）", ms: again)
            p.waitUntilExit()
        }

        var txtBook: ImportedBook?
        let txt = try Perf.ms { txtBook = try Importer.load(urls[.txt]!) }
        Perf.report("导入·TXT 分章（50 万字，\(txtBook?.chapterCount ?? 0) 章）", ms: txt)
        XCTAssertEqual(txtBook?.chapterCount, 200)

        // 导入时抓调用栈：反复分章 3 秒
        if let dir = ProcessInfo.processInfo.environment["PERF_REPORT"].map({ URL(fileURLWithPath: $0).deletingLastPathComponent() }) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
            p.arguments = [String(ProcessInfo.processInfo.processIdentifier), "3", "1", "-mayDie",
                           "-file", dir.appendingPathComponent("profile-import.txt").path]
            try? p.run()
            while p.isRunning { _ = try? Importer.load(urls[.txt]!) }
        }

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

/// PDF 书签：排版时算出的页码，必须和逐页提取文字找到的页码一致
@MainActor
final class PDFOutlineTests: XCTestCase {
    private func outline(_ url: URL) -> [(String, Int)] {
        guard let doc = PDFDocument(url: url), let root = doc.outlineRoot else { return [] }
        var out: [(String, Int)] = []
        func walk(_ o: PDFOutline) {
            for i in 0..<o.numberOfChildren {
                guard let c = o.child(at: i) else { continue }
                let page = c.destination?.page.map { doc.index(for: $0) } ?? -1
                out.append((c.label ?? "", page))
                walk(c)
            }
        }
        walk(root)
        return out
    }

    func testComputedPagesMatchTextSearch() throws {
        for withVolumes in [true, false] {
            let made = try TestBook.make(chapters: 24, charsPerChapter: 1800, volumes: 3)
            defer { try? FileManager.default.removeItem(at: made.folder) }
            let store = BookStore(folder: made.folder, defaultTitle: "书签测试")
            let book = Exporter.makeBook(store, includeVolumeTitles: withVolumes)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-outline-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let fast = dir.appendingPathComponent("fast.pdf")
            try Exporter.export(book, format: .pdf, to: fast)
            let slow = dir.appendingPathComponent("slow.pdf")
            try FileManager.default.copyItem(at: fast, to: slow)
            Exporter.addPDFOutline(book, at: slow)   // 旧办法：按页面文字找
            let a = outline(fast), b = outline(slow)
            XCTAssertEqual(a.count, (withVolumes ? 3 : 0) + 24)
            XCTAssertEqual(a.map(\.0), b.map(\.0))
            XCTAssertEqual(a.map(\.1), b.map(\.1), "带卷名 \(withVolumes)")
            XCTAssertEqual(a.map(\.1), a.map(\.1).sorted(), "页码递增")
        }
    }
}
