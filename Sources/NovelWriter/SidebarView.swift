import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// 左侧卷/章列表：书稿的主结构
///
/// 列表本身是原生 NSOutlineView（固定行高、只建可见行），不走 SwiftUI List：
/// 50 万字、200 多章时，SwiftUI List 每次切章都要重新比对全部行、逐行量行高、再滚动，
/// 占了切章和开窗口时间的大头。这里切章只改一行选中状态。
struct SidebarView: View {
    /// 不订阅 store：切章、打字时这个视图不重算，列表自己听需要的那几个变化
    let store: BookStore
    @State private var confirmDeleteVolume: Volume?
    /// 按章名筛选（章节多时快速跳转）
    @State private var filter = ""

    var body: some View {
        VStack(spacing: 0) {
            if !filter.trimmingCharacters(in: .whitespaces).isEmpty {
                FilteredChapterList(store: store, filter: filter)
            } else {
                ChapterOutline(store: store) { confirmDeleteVolume = $0 }
            }

            Divider()
            HStack(spacing: 12) {
                Button { store.addChapter() } label: { Label("新章节", systemImage: "doc.badge.plus") }
                    .help("新建章节 ⌘N")
                Button { store.addVolume() } label: { Label("新卷", systemImage: "folder.badge.plus") }
                    .help("新建卷 ⇧⌘N")
                Spacer()
            }
            .buttonStyle(.borderless)
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .searchable(text: $filter, placement: .sidebar, prompt: "查找章节")
        .alert("删除整卷？", isPresented: Binding(get: { confirmDeleteVolume != nil }, set: { if !$0 { confirmDeleteVolume = nil } }),
               presenting: confirmDeleteVolume) { v in
            Button("移到回收站", role: .destructive) { store.deleteVolume(v.id) }
            Button("取消", role: .cancel) {}
        } message: { v in
            Text("「\(v.title)」中的 \(v.chapters.count) 个章节会移到回收站，可以恢复。")
        }
    }
}

/// 筛选章名时的平铺列表（只在搜索框有字时出现，行数少）
private struct FilteredChapterList: View {
    @ObservedObject var store: BookStore
    let filter: String

    private var items: [(ChapterMeta, String)] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return store.manifest.volumes.flatMap { v in
            v.chapters.filter { $0.title.localizedCaseInsensitiveContains(q) }.map { ($0, v.title) }
        }
    }

    var body: some View {
        let items = items
        List(selection: $store.selectedChapterID) {
            ForEach(items, id: \.0.id) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.0.title).lineLimit(1)
                    Text(item.1).font(.caption2).foregroundStyle(.secondary)
                }
                .tag(item.0.id)
            }
        }
        .listStyle(.sidebar)
        .overlay { if items.isEmpty { Text("没有匹配的章节").foregroundStyle(.secondary) } }
    }
}

/// 字数显示：本章“3200”、超过一万“1.2万”
enum SidebarFormat {
    static func chapterCount(_ n: Int) -> String {
        n >= 10000 ? String(format: "%.1f万", Double(n) / 10000) : "\(n)"
    }
    static func volumeWords(_ n: Int) -> String {
        n >= 10000 ? String(format: "%.1f万字", Double(n) / 10000) : "\(n)字"
    }
}

// MARK: - 原生章节列表

struct ChapterOutline: NSViewRepresentable {
    let store: BookStore
    let confirmDeleteVolume: (Volume) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        c.confirmDeleteVolume = confirmDeleteVolume
        return c.makeView()
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.confirmDeleteVolume = confirmDeleteVolume
    }

    static let dragPrefix = "chapter:"

    /// 列表里的一项：卷或章。NSOutlineView 按对象身份认行，所以每个 id 只建一个
    final class Node: NSObject {
        let id: UUID
        let isVolume: Bool
        init(id: UUID, isVolume: Bool) { self.id = id; self.isVolume = isVolume }
    }

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
        let store: BookStore
        var confirmDeleteVolume: ((Volume) -> Void)?
        weak var outline: NSOutlineView?
        private var volumes: [Volume] = []
        private var nodes: [UUID: Node] = [:]
        /// 章节 id → 所在卷下标（右键菜单、拖放用）
        private var volumeOf: [UUID: Int] = [:]
        private var collapsed = Set<UUID>()
        private var selectedID: UUID?
        /// 程序改选中时不回写 store
        private var syncing = false
        private var bag = Set<AnyCancellable>()
        private var editing: (id: UUID, original: String, field: NSTextField)?
        private var abandonEdit = false
        private var didInitialScroll = false

        init(store: BookStore) {
            self.store = store
            self.collapsed = store.collapsedVolumes
            super.init()
        }

        func makeView() -> NSScrollView {
            let ov = SidebarOutlineView()
            ov.coordinator = self
            let col = NSTableColumn(identifier: .init("main"))
            col.resizingMask = .autoresizingMask
            ov.addTableColumn(col)
            ov.outlineTableColumn = col
            ov.headerView = nil
            ov.style = .sourceList
            ov.rowSizeStyle = .custom
            ov.usesAutomaticRowHeights = false
            ov.rowHeight = 24
            ov.floatsGroupRows = false
            ov.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
            ov.backgroundColor = .clear
            ov.allowsMultipleSelection = false
            ov.allowsEmptySelection = true
            ov.autoresizesOutlineColumn = false
            ov.indentationPerLevel = 6
            ov.dataSource = self
            ov.delegate = self
            ov.target = self
            ov.doubleAction = #selector(doubleClicked(_:))
            ov.registerForDraggedTypes([.string])
            ov.setDraggingSourceOperationMask(.move, forLocal: true)
            ov.setAccessibilityLabel("章节列表")
            let menu = NSMenu()
            menu.delegate = self
            ov.menu = menu
            outline = ov

            let scroll = NSScrollView()
            scroll.documentView = ov
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .noBorder

            // @Published 在赋值前发出新值：直接用传来的值，不回头读 store
            store.$manifest
                .sink { [weak self] m in self?.reload(m.volumes) }
                .store(in: &bag)
            store.$selectedChapterID
                .sink { [weak self] id in self?.select(id, scroll: true) }
                .store(in: &bag)
            store.$renamingID
                .sink { [weak self] id in
                    // 新建章节时 manifest 和 renamingID 连着改，等这一轮改完、行建好再进入编辑
                    DispatchQueue.main.async { self?.beginRename(id) }
                }
                .store(in: &bag)
            // 写盘后刷新可见行的字数（不跟每次按键刷新）
            store.stats.$lastSaved
                .dropFirst()
                .sink { [weak self] _ in DispatchQueue.main.async { self?.refreshVisibleCounts() } }
                .store(in: &bag)
            return scroll
        }

        // MARK: 数据

        private func node(_ id: UUID, volume: Bool) -> Node {
            if let n = nodes[id] { return n }
            let n = Node(id: id, isVolume: volume)
            nodes[id] = n
            return n
        }

        private func reload(_ newVolumes: [Volume]) {
            guard let ov = outline else { volumes = newVolumes; return }
            if newVolumes == volumes { return }
            volumes = newVolumes
            volumeOf.removeAll(keepingCapacity: true)
            var live = Set<UUID>()
            for (vi, v) in volumes.enumerated() {
                live.insert(v.id)
                for ch in v.chapters { volumeOf[ch.id] = vi; live.insert(ch.id) }
            }
            nodes = nodes.filter { live.contains($0.key) }
            collapsed.formIntersection(live)
            store.collapsedVolumes = collapsed
            let wasEditing = editing != nil
            syncing = true
            ov.reloadData()
            for v in volumes where !collapsed.contains(v.id) { ov.expandItem(node(v.id, volume: true)) }
            syncing = false
            select(selectedID, scroll: false)
            if wasEditing { editing = nil }
        }

        private func volume(_ id: UUID) -> Volume? { volumes.first { $0.id == id } }

        private func chapter(_ id: UUID) -> ChapterMeta? {
            guard let vi = volumeOf[id] else { return nil }
            return volumes[vi].chapters.first { $0.id == id }
        }

        // MARK: 选中

        private func select(_ id: UUID?, scroll: Bool) {
            selectedID = id
            guard let ov = outline else { return }
            guard let id, let vi = volumeOf[id] else {
                if ov.selectedRow >= 0 { syncing = true; ov.deselectAll(nil); syncing = false }
                return
            }
            let vol = node(volumes[vi].id, volume: true)
            if !ov.isItemExpanded(vol) {
                collapsed.remove(vol.id)
                store.collapsedVolumes = collapsed
                syncing = true; ov.expandItem(vol); syncing = false
            }
            let row = ov.row(forItem: node(id, volume: false))
            guard row >= 0 else { return }
            if ov.selectedRow != row {
                syncing = true
                ov.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                syncing = false
            }
            // 选中的章不在可视区才滚过去（只做最小滚动）
            if scroll { ov.scrollRowToVisible(row) }
        }

        /// 打开书时让上次的章节出现在列表中部
        func viewDidAppear() {
            guard !didInitialScroll, let ov = outline, let id = selectedID else { return }
            didInitialScroll = true
            let row = ov.row(forItem: nodes[id])
            guard row >= 0, let clip = ov.enclosingScrollView?.contentView else { return }
            let r = ov.rect(ofRow: row)
            let y = max(0, min(r.midY - clip.bounds.height / 2, ov.bounds.height - clip.bounds.height))
            if r.maxY > clip.bounds.height { clip.scroll(to: NSPoint(x: 0, y: y)); ov.enclosingScrollView?.reflectScrolledClipView(clip) }
        }

        // MARK: NSOutlineViewDataSource

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let n = item as? Node else { return volumes.count }
            guard n.isVolume, let v = volume(n.id) else { return 0 }
            return v.chapters.count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let n = item as? Node else { return node(volumes[index].id, volume: true) }
            return node(volume(n.id)!.chapters[index].id, volume: false)
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as? Node)?.isVolume ?? false
        }

        // MARK: NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
            (item as? Node)?.isVolume ?? false
        }

        func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
            !((item as? Node)?.isVolume ?? true)
        }

        func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
            (item as? Node)?.isVolume == true ? 28 : 24
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let n = item as? Node else { return nil }
            let ident = NSUserInterfaceItemIdentifier(n.isVolume ? "vol" : "ch")
            let cell = (outlineView.makeView(withIdentifier: ident, owner: nil) as? RowCell) ?? {
                let c = RowCell(header: n.isVolume)
                c.identifier = ident
                c.title.delegate = self
                return c
            }()
            configure(cell, n)
            return cell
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
                let statusTag: String
                switch ch.status {
                case .buffered: statusTag = "存 "
                case .revise: statusTag = "修 "
                case .published: statusTag = "发 "
                default: statusTag = ""
                }
                let detail = statusTag + (count > 0 ? SidebarFormat.chapterCount(count) : "")
                cell.set(title: ch.title, detail: detail.trimmingCharacters(in: .whitespaces))
                let statusAcc = ch.status.map { "，\($0.label)" } ?? ""
                cell.title.setAccessibilityLabel(count > 0 ? "\(ch.title)\(statusAcc)，\(count) 字" : ch.title + statusAcc)
            }
        }

        private func refreshVisibleCounts() {
            guard let ov = outline else { return }
            let rows = ov.rows(in: ov.visibleRect)
            guard rows.length > 0 else { return }
            for row in rows.location..<(rows.location + rows.length) {
                guard let n = ov.item(atRow: row) as? Node,
                      let cell = ov.view(atColumn: 0, row: row, makeIfNecessary: false) as? RowCell,
                      editing?.field !== cell.title else { continue }
                configure(cell, n)
            }
        }

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard !syncing, let ov = outline else { return }
            let row = ov.selectedRow
            guard row >= 0, let n = ov.item(atRow: row) as? Node, !n.isVolume else { return }
            selectedID = n.id
            if store.selectedChapterID != n.id { store.selectedChapterID = n.id }
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            if let n = notification.userInfo?["NSObject"] as? Node {
                collapsed.insert(n.id)
                store.collapsedVolumes = collapsed
            }
        }

        func outlineViewItemDidExpand(_ notification: Notification) {
            if let n = notification.userInfo?["NSObject"] as? Node {
                collapsed.remove(n.id)
                store.collapsedVolumes = collapsed
            }
        }

        private func collapseOtherVolumes(except keepID: UUID) {
            guard let ov = outline else { return }
            syncing = true
            for v in volumes {
                let vn = node(v.id, volume: true)
                if v.id == keepID {
                    collapsed.remove(v.id)
                    ov.expandItem(vn)
                } else {
                    collapsed.insert(v.id)
                    ov.collapseItem(vn)
                }
            }
            syncing = false
            store.collapsedVolumes = collapsed
        }

        private func expandAllVolumes() {
            guard let ov = outline else { return }
            syncing = true
            collapsed.removeAll()
            for v in volumes { ov.expandItem(node(v.id, volume: true)) }
            syncing = false
            store.collapsedVolumes = collapsed
        }

        // MARK: 重命名

        @objc func doubleClicked(_ sender: Any?) {
            guard let ov = outline, ov.clickedRow >= 0, let n = ov.item(atRow: ov.clickedRow) as? Node, n.isVolume else { return }
            store.renamingID = n.id
        }

        private func beginRename(_ id: UUID?) {
            guard let ov = outline else { return }
            guard let id else {
                // 外部取消重命名：不提交
                if let e = editing { abandonEdit = true; e.field.window?.makeFirstResponder(ov) }
                return
            }
            if editing?.id == id { return }
            guard let n = nodes[id] else { return }
            let row = ov.row(forItem: n)
            guard row >= 0 else { return }
            ov.scrollRowToVisible(row)
            guard let cell = ov.view(atColumn: 0, row: row, makeIfNecessary: true) as? RowCell else { return }
            let original = n.isVolume ? (volume(id)?.title ?? "") : (chapter(id)?.title ?? "")
            editing = (id, original, cell.title)
            abandonEdit = false
            cell.beginEditing()
            ov.window?.makeFirstResponder(cell.title)
            cell.title.currentEditor()?.selectAll(nil)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let e = editing, (obj.object as? NSTextField) === e.field else { return }
            editing = nil
            let text = e.field.stringValue
            (e.field.superview as? RowCell)?.endEditing()
            let abandon = abandonEdit
            abandonEdit = false
            if abandon { e.field.stringValue = e.original; return }
            // 提交放到下一轮：结束编辑的回调里不要重载列表
            DispatchQueue.main.async { [store] in
                store.rename(e.id, to: text)
                if store.renamingID == e.id { store.renamingID = nil }
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard let e = editing, control === e.field else { return false }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                // Esc：放弃修改
                e.field.stringValue = e.original
                outline?.window?.makeFirstResponder(outline)
                return true
            }
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                outline?.window?.makeFirstResponder(outline)
                return true
            }
            return false
        }

        // MARK: 右键菜单

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let ov = outline, ov.clickedRow >= 0, let n = ov.item(atRow: ov.clickedRow) as? Node else { return }
            let store = self.store
            if n.isVolume {
                guard let v = volume(n.id) else { return }
                menu.addItem(ActionItem("重命名卷") { store.renamingID = v.id })
                menu.addItem(ActionItem("在此卷新建章节") { store.addChapter(inVolume: v.id) })
                menu.addItem(ActionItem("上移") { store.moveVolume(v.id, by: -1) })
                menu.addItem(ActionItem("下移") { store.moveVolume(v.id, by: 1) })
                menu.addItem(.separator())
                menu.addItem(ActionItem("折叠其他卷") { [weak self] in self?.collapseOtherVolumes(except: v.id) })
                menu.addItem(ActionItem("展开全部卷") { [weak self] in self?.expandAllVolumes() })
                menu.addItem(.separator())
                menu.addItem(ActionItem("删除整卷…") { [weak self] in self?.confirmDeleteVolume?(v) })
            } else {
                let id = n.id
                guard let vi = volumeOf[id] else { return }
                let vol = volumes[vi]
                let ci = vol.chapters.firstIndex { $0.id == id } ?? 0
                let curStatus = vol.chapters[ci].status ?? .draft
                menu.addItem(ActionItem("在参考栏打开（对照阅读）") { store.referenceChapterID = id })
                let statusMenu = NSMenuItem(title: "状态（\(curStatus.label)）", action: nil, keyEquivalent: "")
                let ssub = NSMenu()
                for st in ChapterStatus.allCases {
                    let it = ActionItem(st.label) { store.setStatus(id, st) }
                    if st == curStatus { it.state = .on }
                    ssub.addItem(it)
                }
                statusMenu.submenu = ssub
                menu.addItem(statusMenu)
                menu.addItem(.separator())
                menu.addItem(ActionItem("重命名") { store.renamingID = id })
                menu.addItem(ActionItem("在下方新建章节") { store.selectedChapterID = id; store.addChapter() })
                let move = NSMenuItem(title: "移动到", action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for v in volumes where v.id != vol.id {
                    sub.addItem(ActionItem(v.title) { store.moveChapter(id, toVolume: v.id) })
                }
                move.submenu = sub
                move.isEnabled = !sub.items.isEmpty
                menu.addItem(move)
                let merge = ActionItem("与下一章合并") { store.mergeWithNext(id) }
                if ci + 1 >= vol.chapters.count { merge.action = nil }
                menu.addItem(merge)
                menu.addItem(.separator())
                menu.addItem(ActionItem("删除（移到回收站）") { store.deleteChapter(id) })
            }
        }

        // MARK: 拖动排序

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let n = item as? Node, !n.isVolume, editing == nil else { return nil }
            return (ChapterOutline.dragPrefix + n.id.uuidString) as NSString
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                         proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            guard draggedChapter(info) != nil, let n = item as? Node else { return [] }
            if n.isVolume {
                // 落在卷标题上：放到这卷末尾
                if index == NSOutlineViewDropOnItemIndex, let v = volume(n.id) {
                    outlineView.setDropItem(n, dropChildIndex: v.chapters.count)
                }
                return .move
            }
            // 落在某一章上：插到它前面
            guard let vi = volumeOf[n.id], let ci = volumes[vi].chapters.firstIndex(where: { $0.id == n.id }) else { return [] }
            outlineView.setDropItem(node(volumes[vi].id, volume: true), dropChildIndex: ci)
            return .move
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
            guard let id = draggedChapter(info), let n = item as? Node, n.isVolume else { return false }
            let at = index < 0 ? (volume(n.id)?.chapters.count ?? 0) : index
            store.insertChapter(id, intoVolume: n.id, at: at)
            return true
        }

        private func draggedChapter(_ info: NSDraggingInfo) -> UUID? {
            guard let s = info.draggingPasteboard.string(forType: .string), s.hasPrefix(ChapterOutline.dragPrefix) else { return nil }
            return UUID(uuidString: String(s.dropFirst(ChapterOutline.dragPrefix.count)))
        }
    }
}

/// 进入窗口后通知一次（打开书时把上次的章节滚到中间）
private final class SidebarOutlineView: NSOutlineView {
    weak var coordinator: ChapterOutline.Coordinator?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.coordinator?.viewDidAppear()
        }
    }
}

/// 一行：左边标题，右边灰色小字（章字数 / 卷的章数和字数）。手动排版，不用自动布局约束
private final class RowCell: NSTableCellView {
    let title = NSTextField(labelWithString: "")
    let detail = NSTextField(labelWithString: "")
    private let header: Bool

    init(header: Bool) {
        self.header = header
        super.init(frame: .zero)
        title.font = header ? .boldSystemFont(ofSize: NSFont.systemFontSize) : .systemFont(ofSize: NSFont.systemFontSize)
        title.textColor = header ? .secondaryLabelColor : .labelColor
        title.lineBreakMode = .byTruncatingTail
        title.cell?.usesSingleLineMode = true
        title.isEditable = false
        title.isSelectable = false
        title.drawsBackground = false
        title.isBordered = false
        detail.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        detail.textColor = .tertiaryLabelColor
        detail.alignment = .right
        detail.setAccessibilityElement(false)
        addSubview(title)
        addSubview(detail)
        textField = title
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(title t: String, detail d: String) {
        if title.stringValue != t { title.stringValue = t }
        if detail.stringValue != d { detail.stringValue = d; needsLayout = true }
    }

    func beginEditing() {
        title.isEditable = true
        title.isSelectable = true
        title.isBordered = true
        title.bezelStyle = .roundedBezel
        title.isBezeled = true
        title.drawsBackground = true
        title.textColor = .labelColor
        detail.isHidden = true
        needsLayout = true
    }

    func endEditing() {
        title.isEditable = false
        title.isSelectable = false
        title.isBezeled = false
        title.isBordered = false
        title.drawsBackground = false
        title.textColor = header ? .secondaryLabelColor : .labelColor
        detail.isHidden = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let b = bounds
        let dw = detail.isHidden || detail.stringValue.isEmpty ? 0 : ceil(detail.intrinsicContentSize.width) + 3  // 留点余量，等宽数字最后一位不被裁掉
        let th = ceil(title.intrinsicContentSize.height)
        let dh = ceil(detail.intrinsicContentSize.height)
        let gap: CGFloat = dw > 0 ? 4 : 0
        let right: CGFloat = 6
        detail.frame = NSRect(x: b.width - right - dw, y: floor((b.height - dh) / 2), width: dw, height: dh)
        title.frame = NSRect(x: 0, y: floor((b.height - th) / 2), width: max(0, b.width - right - dw - gap), height: th)
    }
}

/// 带闭包的菜单项（侧栏与编辑器右键菜单共用）
@MainActor
final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, _ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(ActionItem.run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func run() { handler() }
}
