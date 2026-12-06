import AppKit
import SwiftUI
import XCTest
@testable import NovelWriter

/// 左侧原生章节列表：选中双向同步、增删改后列表跟着变、拖动排序、字数刷新
@MainActor
final class SidebarTests: XCTestCase {
    private var window: NSWindow?
    private var folder: URL!

    override func tearDown() async throws {
        window?.close()
        window = nil
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func makeStore(chapters: Int = 30, volumes: Int = 3) throws -> BookStore {
        let made = try TestBook.make(chapters: chapters, charsPerChapter: 300, volumes: volumes)
        folder = made.folder
        return BookStore(folder: made.folder, defaultTitle: "列表测试")
    }

    private func show(_ store: BookStore) -> NSOutlineView {
        let host = NSHostingView(rootView: SidebarView(store: store).frame(width: 240, height: 700))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 700), styleMask: [.titled],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        w.orderFrontRegardless()
        window = w
        settle()
        return find(NSOutlineView.self, in: host)!
    }

    private func settle() {
        for _ in 0..<3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            window?.contentView?.layoutSubtreeIfNeeded()
            window?.displayIfNeeded()
        }
    }

    private func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let v = view as? T { return v }
        for s in view.subviews { if let v = find(type, in: s) { return v } }
        return nil
    }

    private func id(_ ov: NSOutlineView, _ row: Int) -> UUID? { (ov.item(atRow: row) as? ChapterOutline.Node)?.id }

    private func titles(_ ov: NSOutlineView) -> [String] {
        (0..<ov.numberOfRows).compactMap { (ov.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue }
    }

    func testShowsVolumesAndChaptersInOrder() throws {
        let store = try makeStore()
        let ov = show(store)
        let expected = store.manifest.volumes.flatMap { [$0.id] + $0.chapters.map(\.id) }
        XCTAssertEqual(ov.numberOfRows, expected.count)
        XCTAssertEqual((0..<ov.numberOfRows).map { id(ov, $0) }, expected)
        XCTAssertEqual(titles(ov).first, store.manifest.volumes[0].title)
    }

    func testSelectionSyncsBothWays() throws {
        let store = try makeStore()
        let ov = show(store)
        // store → 列表
        let target = store.manifest.volumes[2].chapters[5].id
        store.selectedChapterID = target
        settle()
        XCTAssertEqual(id(ov, ov.selectedRow), target)
        XCTAssertTrue(ov.visibleRect.intersects(ov.rect(ofRow: ov.selectedRow)), "选中的章要滚进可视区")
        // 列表 → store
        let row = ov.row(forItem: ov.item(atRow: 2))
        ov.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        XCTAssertEqual(store.selectedChapterID, id(ov, row))
        // 卷标题不能选
        let volRow = ov.row(forItem: ov.item(atRow: 0))
        XCTAssertFalse(ov.delegate!.outlineView!(ov, shouldSelectItem: ov.item(atRow: volRow)!))
    }

    func testStructureChangesReloadList() throws {
        let store = try makeStore()
        let ov = show(store)
        let before = ov.numberOfRows
        store.selectedChapterID = store.manifest.volumes[0].chapters[0].id
        let new = store.addChapter()
        store.renamingID = nil
        settle()
        XCTAssertEqual(ov.numberOfRows, before + 1)
        XCTAssertEqual(id(ov, ov.selectedRow), new)
        XCTAssertEqual(id(ov, 2), new, "新章插在当前章下面")

        store.rename(new, to: "改过的名字")
        settle()
        XCTAssertTrue(titles(ov).contains("改过的名字"))

        store.deleteChapter(new)
        settle()
        XCTAssertEqual(ov.numberOfRows, before)
        XCTAssertNotEqual(id(ov, ov.selectedRow), new)

        store.addVolume()
        store.renamingID = nil
        settle()
        XCTAssertEqual(ov.numberOfRows, before + 2)
    }

    func testDragMovesChapter() throws {
        let store = try makeStore()
        let ov = show(store)
        let ch = store.manifest.volumes[0].chapters[0].id
        let target = store.manifest.volumes[1]
        let volItem = ov.item(atRow: (0..<ov.numberOfRows).first { id(ov, $0) == target.id }!)
        // 直接走数据源的接收逻辑（模拟拖放落点：第二卷第 2 个位置）
        let pb = NSPasteboard(name: .init("sidebar-test"))
        pb.clearContents()
        pb.setString("chapter:" + ch.uuidString, forType: .string)
        final class FakeDrag: NSObject, NSDraggingInfo {
            let pb: NSPasteboard
            init(_ pb: NSPasteboard) { self.pb = pb }
            var draggingDestinationWindow: NSWindow? { nil }
            var draggingSourceOperationMask: NSDragOperation { .move }
            var draggingLocation: NSPoint { .zero }
            var draggedImageLocation: NSPoint { .zero }
            var draggedImage: NSImage? { nil }
            var draggingPasteboard: NSPasteboard { pb }
            var draggingSource: Any? { nil }
            var draggingSequenceNumber: Int { 0 }
            func slideDraggedImage(to screenPoint: NSPoint) {}
            var draggingFormation: NSDraggingFormation = .default
            var animatesToDestination = false
            var numberOfValidItemsForDrop = 1
            func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?,
                                        classes classArray: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                        using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
            var springLoadingHighlight: NSSpringLoadingHighlight { .none }
            func resetSpringLoading() {}
        }
        let ok = ov.dataSource!.outlineView!(ov, acceptDrop: FakeDrag(pb), item: volItem, childIndex: 1)
        XCTAssertTrue(ok)
        XCTAssertEqual(store.manifest.volumes[1].chapters[1].id, ch)
        XCTAssertFalse(store.manifest.volumes[0].chapters.contains { $0.id == ch })
        settle()
        XCTAssertEqual(ov.numberOfRows, store.manifest.volumes.reduce(0) { $0 + 1 + $1.chapters.count })
    }

    func testCountsRefreshAfterSave() throws {
        let store = try makeStore()
        let ov = show(store)
        let ch = store.manifest.volumes[0].chapters[0].id
        store.writeChapter(ch, String(repeating: "字", count: 12345))
        store.drainIO()
        settle()
        let row = (0..<ov.numberOfRows).first { id(ov, $0) == ch }!
        let cell = ov.view(atColumn: 0, row: row, makeIfNecessary: false)!
        let texts = cell.subviews.compactMap { ($0 as? NSTextField)?.stringValue }
        XCTAssertTrue(texts.contains("1.2万"), "\(texts)")
    }

    /// 切章时列表的开销：跳着切（要滚动）和点相邻的章（不用滚动）
    func testSwitchCost() throws {
        let made = try TestBook.make(chapters: 200, charsPerChapter: 100, volumes: 10)
        folder = made.folder
        let store = BookStore(folder: made.folder, defaultTitle: "列表测试")
        _ = show(store)
        var jump: [Double] = []
        for i in 0..<40 {
            let id = made.chapterIDs[(i * 7 + 3) % made.chapterIDs.count]
            jump.append(Perf.ms {
                store.selectedChapterID = id
                RunLoop.main.run(until: Date())
                window?.contentView?.layoutSubtreeIfNeeded()
                window?.displayIfNeeded()
            })
        }
        var near: [Double] = []
        for i in 0..<40 {
            let id = made.chapterIDs[100 + i % 10]
            near.append(Perf.ms {
                store.selectedChapterID = id
                RunLoop.main.run(until: Date())
                window?.contentView?.layoutSubtreeIfNeeded()
                window?.displayIfNeeded()
            })
        }
        Perf.report("章节列表·跳着切章（200 章，要滚动）", Perf.Stats(samples: jump).summary)
        Perf.report("章节列表·点相邻章（200 章）", Perf.Stats(samples: near).summary)
    }
}
