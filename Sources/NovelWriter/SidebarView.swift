import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct SidebarView: View {
    let store: BookStore
    @State private var confirmDeleteVolume: Volume?
    @State private var filter = ""

    var body: some View {
        VStack(spacing: 0) {
            if !filter.trimmingCharacters(in: .whitespaces).isEmpty {
                FilteredChapterList(store: store, filter: filter)
            } else {
                ChapterOutline(store: store) { confirmDeleteVolume = $0 }
            }
            TodayGoalCard(stats: store.stats).padding(.horizontal, 10).padding(.top, 6)
            HStack(spacing: 12) {
                Button { store.addChapter() } label: { Label("新章节", systemImage: "doc.badge.plus") }.help("新建章节 ⌘N")
                Button { store.addVolume() } label: { Label("新卷", systemImage: "folder.badge.plus") }.help("新建卷 ⇧⌘N")
                Spacer()
            }
            .buttonStyle(.borderless).labelStyle(.titleAndIcon).font(.callout)
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .searchable(text: $filter, placement: .sidebar, prompt: "查找章节")
        .alert("删除整卷？", isPresented: Binding(get: { confirmDeleteVolume != nil }, set: { if !$0 { confirmDeleteVolume = nil } }),
               presenting: confirmDeleteVolume) { v in
            Button("移到回收站", role: .destructive) { store.deleteVolume(v.id) }
            Button("取消", role: .cancel) {}
        } message: { v in Text("「\(v.title)」中的 \(v.chapters.count) 个章节会移到回收站，可以恢复。") }
    }
}

private struct FilteredChapterList: View {
    @ObservedObject var store: BookStore
    let filter: String
    private var items: [(ChapterMeta, String)] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return store.manifest.volumes.flatMap { v in v.chapters.filter { $0.title.localizedCaseInsensitiveContains(q) }.map { ($0, v.title) } }
    }
    var body: some View {
        let list = items
        List(selection: $store.selectedChapterID) {
            ForEach(list, id: \.0.id) { ch, vTitle in
                VStack(alignment: .leading, spacing: 1) {
                    Text(ch.title).lineLimit(1); Text(vTitle).font(.caption2).foregroundStyle(.secondary)
                }.tag(ch.id)
            }
        }
        .listStyle(.sidebar)
        .overlay { if list.isEmpty { Text("没有匹配的章节").foregroundStyle(.secondary) } }
    }
}

enum SidebarFormat {
    static func chapterCount(_ n: Int) -> String { n >= 10000 ? String(format: "%.1f万", Double(n) / 10000) : "\(n)" }
    static func volumeWords(_ n: Int) -> String { n >= 10000 ? String(format: "%.1f万字", Double(n) / 10000) : "\(n)字" }
}

// MARK: - 原生 NSOutlineView 章节列表（忽略仅改 storyTime/place/pov 的无结构改动，零无效 reloadData）

struct ChapterOutline: NSViewRepresentable {
    let store: BookStore
    let confirmDeleteVolume: (Volume) -> Void
    static let dragPrefix = "chapter:"

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }
    func makeNSView(context: Context) -> NSScrollView { context.coordinator.confirmDeleteVolume = confirmDeleteVolume; return context.coordinator.makeView() }
    func updateNSView(_ nsView: NSScrollView, context: Context) { context.coordinator.confirmDeleteVolume = confirmDeleteVolume }

    final class Node: NSObject {
        let id: UUID; let isVolume: Bool
        init(id: UUID, isVolume: Bool) { self.id = id; self.isVolume = isVolume }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
        let store: BookStore
        var confirmDeleteVolume: ((Volume) -> Void)?
        weak var outline: NSOutlineView?
        private var volumes: [Volume] = []
        private var nodes: [UUID: Node] = [:]
        private var volumeOf: [UUID: Int] = [:]
        private var collapsed = Set<UUID>()
        private var selectedID: UUID?
        private var syncing = false, abandonEdit = false, didInitialScroll = false
        private var bag = Set<AnyCancellable>()
        private var editing: (id: UUID, original: String, field: NSTextField)?

        init(store: BookStore) { self.store = store; self.collapsed = store.collapsedVolumes; super.init() }

        func makeView() -> NSScrollView {
            let ov = SidebarOutlineView(); ov.coordinator = self
            let col = NSTableColumn(identifier: .init("main")); col.resizingMask = .autoresizingMask
            ov.addTableColumn(col); ov.outlineTableColumn = col; ov.headerView = nil
            ov.style = .sourceList; ov.rowSizeStyle = .custom; ov.usesAutomaticRowHeights = false; ov.rowHeight = 24
            ov.floatsGroupRows = false; ov.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            ov.backgroundColor = .clear; ov.allowsMultipleSelection = false; ov.allowsEmptySelection = true
            ov.autoresizesOutlineColumn = false; ov.indentationPerLevel = 6
            ov.dataSource = self; ov.delegate = self; ov.target = self; ov.doubleAction = #selector(doubleClicked(_:))
            ov.registerForDraggedTypes([.string]); ov.setDraggingSourceOperationMask(.move, forLocal: true)
            ov.setAccessibilityLabel("章节列表")
            let menu = NSMenu(); menu.delegate = self; ov.menu = menu; outline = ov

            let scroll = NSScrollView(); scroll.documentView = ov; scroll.drawsBackground = false
            scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .noBorder

            store.$manifest.sink { [weak self] in self?.reload($0.volumes) }.store(in: &bag)
            store.$selectedChapterID.sink { [weak self] in self?.select($0, scroll: true) }.store(in: &bag)
            store.$renamingID.sink { [weak self] id in DispatchQueue.main.async { self?.beginRename(id) } }.store(in: &bag)
            store.stats.$lastSaved.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.refreshVisibleCounts() } }.store(in: &bag)
            return scroll
        }

        private func node(_ id: UUID, volume: Bool) -> Node {
            if let n = nodes[id] { return n }
            let n = Node(id: id, isVolume: volume); nodes[id] = n; return n
        }

        /// 侧栏只关心卷/章结构、标题与状态；编辑故事时间/地点/POV 时无需重建列表
        private static func sidebarEqual(_ a: [Volume], _ b: [Volume]) -> Bool {
            guard a.count == b.count else { return false }
            for i in 0..<a.count {
                let va = a[i], vb = b[i]
                guard va.id == vb.id, va.title == vb.title, va.chapters.count == vb.chapters.count else { return false }
                for j in 0..<va.chapters.count {
                    let ca = va.chapters[j], cb = vb.chapters[j]
                    if ca.id != cb.id || ca.title != cb.title || ca.status != cb.status { return false }
                }
            }
            return true
        }

        private func reload(_ newVolumes: [Volume]) {
            guard let ov = outline else { volumes = newVolumes; return }
            if Self.sidebarEqual(newVolumes, volumes) { volumes = newVolumes; return }
            volumes = newVolumes
            volumeOf.removeAll(keepingCapacity: true)
            var live = Set<UUID>()
            for (vi, v) in volumes.enumerated() {
                live.insert(v.id); for ch in v.chapters { volumeOf[ch.id] = vi; live.insert(ch.id) }
            }
            nodes = nodes.filter { live.contains($0.key) }
            collapsed.formIntersection(live); store.collapsedVolumes = collapsed
            let wasEditing = editing != nil
            syncing = true; ov.reloadData()
            for v in volumes where !collapsed.contains(v.id) { ov.expandItem(node(v.id, volume: true)) }
            syncing = false
            select(selectedID, scroll: false)
            if wasEditing { editing = nil }
        }

        private func volume(_ id: UUID) -> Volume? { volumes.first { $0.id == id } }
        private func chapter(_ id: UUID) -> ChapterMeta? { volumeOf[id].flatMap { volumes[$0].chapters.first { $0.id == id } } }

        private func select(_ id: UUID?, scroll: Bool) {
            selectedID = id; guard let ov = outline else { return }
            guard let id, let vi = volumeOf[id] else {
                if ov.selectedRow >= 0 { syncing = true; ov.deselectAll(nil); syncing = false }; return
            }
            let vol = node(volumes[vi].id, volume: true)
            if !ov.isItemExpanded(vol) {
                collapsed.remove(vol.id); store.collapsedVolumes = collapsed
                syncing = true; ov.expandItem(vol); syncing = false
            }
            let row = ov.row(forItem: node(id, volume: false)); guard row >= 0 else { return }
            if ov.selectedRow != row { syncing = true; ov.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false); syncing = false }
            if scroll { ov.scrollRowToVisible(row) }
        }

        func viewDidAppear() {
            guard !didInitialScroll, let ov = outline, let id = selectedID else { return }
            didInitialScroll = true
            let row = ov.row(forItem: nodes[id]); guard row >= 0, let clip = ov.enclosingScrollView?.contentView else { return }
            let r = ov.rect(ofRow: row)
            if r.maxY > clip.bounds.height {
                let y = max(0, min(r.midY - clip.bounds.height / 2, ov.bounds.height - clip.bounds.height))
                clip.scroll(to: NSPoint(x: 0, y: y)); ov.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        }

        func outlineView(_ ov: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let n = item as? Node else { return volumes.count }
            return n.isVolume ? (volume(n.id)?.chapters.count ?? 0) : 0
        }
        func outlineView(_ ov: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let n = item as? Node else { return node(volumes[index].id, volume: true) }
            return node(volume(n.id)!.chapters[index].id, volume: false)
        }
        func outlineView(_ ov: NSOutlineView, isItemExpandable item: Any) -> Bool { (item as? Node)?.isVolume ?? false }
        func outlineView(_ ov: NSOutlineView, isGroupItem item: Any) -> Bool { (item as? Node)?.isVolume ?? false }
        func outlineView(_ ov: NSOutlineView, shouldSelectItem item: Any) -> Bool { !((item as? Node)?.isVolume ?? true) }
        func outlineView(_ ov: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat { (item as? Node)?.isVolume == true ? 28 : 24 }

        func outlineView(_ ov: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let n = item as? Node else { return nil }
            let ident = NSUserInterfaceItemIdentifier(n.isVolume ? "vol" : "ch")
            let cell = (ov.makeView(withIdentifier: ident, owner: nil) as? RowCell) ?? {
                let c = RowCell(header: n.isVolume); c.identifier = ident; c.title.delegate = self; return c
            }()
            configure(cell, n); return cell
        }

        private func configure(_ cell: RowCell, _ n: Node) {
            let counts = store.stats.counts
            if n.isVolume {
                guard let v = volume(n.id) else { return }
                let words = v.chapters.reduce(0) { $0 + (counts[$1.id] ?? 0) }
                cell.set(title: v.title, detail: "\(v.chapters.count) 章 · \(SidebarFormat.volumeWords(words))")
                cell.title.setAccessibilityLabel("\(v.title)，\(v.chapters.count) 章")
            } else {
                guard let ch = chapter(n.id) else { return }
                let count = counts[n.id] ?? 0
                let tag = ch.status == .buffered ? "存 " : (ch.status == .revise ? "修 " : (ch.status == .published ? "发 " : ""))
                cell.set(title: ch.title, detail: (tag + (count > 0 ? SidebarFormat.chapterCount(count) : "")).trimmingCharacters(in: .whitespaces))
                let acc = ch.status.map { "，\($0.label)" } ?? ""
                cell.title.setAccessibilityLabel(count > 0 ? "\(ch.title)\(acc)，\(count) 字" : ch.title + acc)
            }
        }

        private func refreshVisibleCounts() {
            guard let ov = outline else { return }
            let rows = ov.rows(in: ov.visibleRect); guard rows.length > 0 else { return }
            for row in rows.location..<(rows.location + rows.length) {
                guard let n = ov.item(atRow: row) as? Node, let cell = ov.view(atColumn: 0, row: row, makeIfNecessary: false) as? RowCell, editing?.field !== cell.title else { continue }
                configure(cell, n)
            }
        }

        func outlineViewSelectionDidChange(_ n: Notification) {
            guard !syncing, let ov = outline, ov.selectedRow >= 0, let node = ov.item(atRow: ov.selectedRow) as? Node, !node.isVolume else { return }
            selectedID = node.id; if store.selectedChapterID != node.id { store.selectedChapterID = node.id }
        }
        func outlineViewItemDidCollapse(_ n: Notification) { if let node = n.userInfo?["NSObject"] as? Node { collapsed.insert(node.id); store.collapsedVolumes = collapsed } }
        func outlineViewItemDidExpand(_ n: Notification) { if let node = n.userInfo?["NSObject"] as? Node { collapsed.remove(node.id); store.collapsedVolumes = collapsed } }

        private func setAllExpanded(_ expand: Bool, except keepID: UUID? = nil) {
            guard let ov = outline else { return }; syncing = true
            for v in volumes {
                let vn = node(v.id, volume: true)
                if expand || v.id == keepID { collapsed.remove(v.id); ov.expandItem(vn) } else { collapsed.insert(v.id); ov.collapseItem(vn) }
            }
            syncing = false; store.collapsedVolumes = collapsed
        }

        @objc func doubleClicked(_ sender: Any?) {
            guard let ov = outline, ov.clickedRow >= 0, let n = ov.item(atRow: ov.clickedRow) as? Node, n.isVolume else { return }
            store.renamingID = n.id
        }

        private func beginRename(_ id: UUID?) {
            guard let ov = outline else { return }
            guard let id else { if let e = editing { abandonEdit = true; e.field.window?.makeFirstResponder(ov) }; return }
            guard editing?.id != id, let n = nodes[id] else { return }
            let row = ov.row(forItem: n); guard row >= 0 else { return }
            ov.scrollRowToVisible(row)
            guard let cell = ov.view(atColumn: 0, row: row, makeIfNecessary: true) as? RowCell else { return }
            editing = (id, n.isVolume ? (volume(id)?.title ?? "") : (chapter(id)?.title ?? ""), cell.title)
            abandonEdit = false; cell.beginEditing(); ov.window?.makeFirstResponder(cell.title); cell.title.currentEditor()?.selectAll(nil)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let e = editing, (obj.object as? NSTextField) === e.field else { return }
            editing = nil; let text = e.field.stringValue; (e.field.superview as? RowCell)?.endEditing()
            let abandon = abandonEdit; abandonEdit = false
            if abandon { e.field.stringValue = e.original; return }
            DispatchQueue.main.async { [store] in store.rename(e.id, to: text); if store.renamingID == e.id { store.renamingID = nil } }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
            guard let e = editing, control === e.field else { return false }
            if sel == #selector(NSResponder.cancelOperation(_:)) { e.field.stringValue = e.original; outline?.window?.makeFirstResponder(outline); return true }
            if sel == #selector(NSResponder.insertNewline(_:)) { outline?.window?.makeFirstResponder(outline); return true }
            return false
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let ov = outline, ov.clickedRow >= 0, let n = ov.item(atRow: ov.clickedRow) as? Node else { return }
            let store = self.store
            if n.isVolume, let v = volume(n.id) {
                menu.addItem(ActionItem("重命名卷") { store.renamingID = v.id })
                menu.addItem(ActionItem("在此卷新建章节") { store.addChapter(inVolume: v.id) })
                menu.addItem(ActionItem("上移") { store.moveVolume(v.id, by: -1) })
                menu.addItem(ActionItem("下移") { store.moveVolume(v.id, by: 1) })
                menu.addItem(.separator())
                menu.addItem(ActionItem("折叠其他卷") { [weak self] in self?.setAllExpanded(false, except: v.id) })
                menu.addItem(ActionItem("展开全部卷") { [weak self] in self?.setAllExpanded(true) })
                menu.addItem(.separator())
                menu.addItem(ActionItem("删除整卷…") { [weak self] in self?.confirmDeleteVolume?(v) })
            } else if !n.isVolume, let vi = volumeOf[n.id] {
                let id = n.id, vol = volumes[vi], ci = vol.chapters.firstIndex { $0.id == id } ?? 0
                let cur = vol.chapters[ci].status ?? .draft
                menu.addItem(ActionItem("在参考栏打开（对照阅读）") { store.referenceChapterID = id })
                let stMenu = NSMenuItem(title: "状态（\(cur.label)）", action: nil, keyEquivalent: ""); let ssub = NSMenu()
                for st in ChapterStatus.allCases { let it = ActionItem(st.label) { store.setStatus(id, st) }; if st == cur { it.state = .on }; ssub.addItem(it) }
                stMenu.submenu = ssub; menu.addItem(stMenu); menu.addItem(.separator())
                menu.addItem(ActionItem("重命名") { store.renamingID = id })
                menu.addItem(ActionItem("在下方新建章节") { store.selectedChapterID = id; store.addChapter() })
                let mv = NSMenuItem(title: "移动到", action: nil, keyEquivalent: ""); let msub = NSMenu()
                for v in volumes where v.id != vol.id { msub.addItem(ActionItem(v.title) { store.moveChapter(id, toVolume: v.id) }) }
                mv.submenu = msub; mv.isEnabled = !msub.items.isEmpty; menu.addItem(mv)
                let merge = ActionItem("与下一章合并") { store.mergeWithNext(id) }
                if ci + 1 >= vol.chapters.count { merge.action = nil }
                menu.addItem(merge); menu.addItem(.separator())
                menu.addItem(ActionItem("删除（移到回收站）") { store.deleteChapter(id) })
            }
        }

        func outlineView(_ ov: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let n = item as? Node, !n.isVolume, editing == nil else { return nil }
            return (ChapterOutline.dragPrefix + n.id.uuidString) as NSString
        }
        func outlineView(_ ov: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            guard draggedChapter(info) != nil, let n = item as? Node else { return [] }
            if n.isVolume {
                if index == NSOutlineViewDropOnItemIndex, let v = volume(n.id) { ov.setDropItem(n, dropChildIndex: v.chapters.count) }
                return .move
            }
            guard let vi = volumeOf[n.id], let ci = volumes[vi].chapters.firstIndex(where: { $0.id == n.id }) else { return [] }
            ov.setDropItem(node(volumes[vi].id, volume: true), dropChildIndex: ci); return .move
        }
        func outlineView(_ ov: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
            guard let id = draggedChapter(info), let n = item as? Node, n.isVolume else { return false }
            store.insertChapter(id, intoVolume: n.id, at: index < 0 ? (volume(n.id)?.chapters.count ?? 0) : index); return true
        }
        private func draggedChapter(_ info: NSDraggingInfo) -> UUID? {
            guard let s = info.draggingPasteboard.string(forType: .string), s.hasPrefix(ChapterOutline.dragPrefix) else { return nil }
            return UUID(uuidString: String(s.dropFirst(ChapterOutline.dragPrefix.count)))
        }
    }
}

private final class SidebarOutlineView: NSOutlineView {
    weak var coordinator: ChapterOutline.Coordinator?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); guard window != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.coordinator?.viewDidAppear() }
    }
}

private final class RowCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    private let header: Bool

    init(header: Bool) {
        self.header = header; super.init(frame: .zero)
        title.font = header ? .boldSystemFont(ofSize: NSFont.systemFontSize) : .systemFont(ofSize: NSFont.systemFontSize)
        title.textColor = header ? .secondaryLabelColor : .labelColor
        title.lineBreakMode = .byTruncatingTail; title.cell?.usesSingleLineMode = true
        title.isEditable = false; title.isSelectable = false; title.drawsBackground = false; title.isBordered = false
        detail.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular); detail.textColor = .tertiaryLabelColor
        detail.alignment = .right; detail.setAccessibilityElement(false)
        addSubview(title); addSubview(detail); textField = title
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(title t: String, detail d: String) {
        if title.stringValue != t { title.stringValue = t }
        if detail.stringValue != d { detail.stringValue = d; needsLayout = true }
    }
    func beginEditing() {
        title.isEditable = true; title.isSelectable = true; title.isBordered = true; title.bezelStyle = .roundedBezel
        title.isBezeled = true; title.drawsBackground = true; title.textColor = .labelColor; detail.isHidden = true; needsLayout = true
    }
    func endEditing() {
        title.isEditable = false; title.isSelectable = false; title.isBezeled = false; title.isBordered = false
        title.drawsBackground = false; title.textColor = header ? .secondaryLabelColor : .labelColor; detail.isHidden = false; needsLayout = true
    }
    override func layout() {
        super.layout(); let b = bounds
        let dw = detail.isHidden || detail.stringValue.isEmpty ? 0 : ceil(detail.intrinsicContentSize.width) + 3
        let th = ceil(title.intrinsicContentSize.height), dh = ceil(detail.intrinsicContentSize.height)
        detail.frame = NSRect(x: b.width - 6 - dw, y: floor((b.height - dh) / 2), width: dw, height: dh)
        title.frame = NSRect(x: 0, y: floor((b.height - th) / 2), width: max(0, b.width - 6 - dw - (dw > 0 ? 4 : 0)), height: th)
    }
}

@MainActor
final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void
    init(_ title: String, _ handler: @escaping @MainActor () -> Void) {
        self.handler = handler; super.init(title: title, action: #selector(run), keyEquivalent: ""); target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { handler() }
}
