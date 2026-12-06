import AppKit
import SwiftUI

// MARK: - 全书搜索替换（支持正文/章名/梗概大纲/设定库、按卷筛选、逐条替换与参考栏对照）

struct SearchSheet: View {
    @ObservedObject var store: BookStore
    var initialQuery: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var useRegex = false
    @State private var scope = BookStore.SearchScope()
    @State private var hits: [BookStore.SearchHit] = []
    @State private var searched = false
    @State private var message = ""
    @State private var confirmReplace = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全书搜索替换").font(.headline)
            HStack {
                TextField("查找", text: $query).textFieldStyle(.roundedBorder).onSubmit(runSearch)
                Toggle("正则", isOn: $useRegex)
                Button("搜索", action: runSearch).keyboardShortcut(.defaultAction)
            }
            HStack {
                TextField("替换为（仅作用于正文）", text: $replacement).textFieldStyle(.roundedBorder)
                Button("全部替换…") { confirmReplace = true }.disabled(query.isEmpty)
            }
            HStack(spacing: 12) {
                Toggle("正文", isOn: $scope.body)
                Toggle("章名", isOn: $scope.titles)
                Toggle("梗概/大纲", isOn: $scope.notes)
                Toggle("设定库", isOn: $scope.codex)
                Spacer()
                Toggle("仅本章", isOn: Binding(
                    get: { scope.onlyChapter != nil },
                    set: { scope.onlyChapter = $0 ? store.selectedChapterID : nil }))
                    .disabled(store.selectedChapterID == nil)
                Picker("卷", selection: $scope.volumeID) {
                    Text("全部卷").tag(UUID?.none)
                    ForEach(store.manifest.volumes) { v in Text(v.title).tag(UUID?.some(v.id)) }
                }
                .labelsHidden()
                .frame(width: 130)
                .disabled(scope.onlyChapter != nil)
            }
            .font(.callout)

            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            List {
                ForEach(groupedHits, id: \.0) { group in
                    Section("\(group.1)（\(group.2.count)）") {
                        ForEach(group.2) { hit in
                            HStack(spacing: 8) {
                                if let badge = hit.kind.badge {
                                    Text(badge).font(.caption2)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                                Button { store.jump(to: hit) } label: {
                                    Text(highlighted(hit)).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if hit.kind == .body {
                                    Button("对照") { store.referenceChapterID = hit.chapterID }
                                        .buttonStyle(.borderless).font(.caption)
                                        .help("在参考分屏打开此章")
                                    Button("替换") {
                                        if store.replaceHit(hit, query: query, with: replacement, regex: useRegex) {
                                            message = "已替换 1 处。"
                                            runSearch()
                                        }
                                    }
                                    .buttonStyle(.borderless).font(.caption)
                                    .help("仅替换这一处（替换前自动留历史版本）")
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            .overlay { if searched && hits.isEmpty { Text("没有找到").foregroundStyle(.secondary) } }
            HStack {
                Text("点结果跳转；正文结果支持逐条替换或“对照”分屏打开。替换前自动留历史版本。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 660, minHeight: 500)
        .onAppear {
            if !initialQuery.isEmpty && query.isEmpty {
                query = initialQuery
                runSearch()
            }
        }
        .confirmationDialog("把选定范围正文里的「\(query)」全部替换为「\(replacement)」？", isPresented: $confirmReplace) {
            Button("全部替换", role: .destructive) {
                let n = store.replaceAll(query, with: replacement, regex: useRegex,
                                         onlyChapter: scope.onlyChapter, onlyVolume: scope.volumeID)
                message = "已替换 \(n) 处。"
                runSearch()
            }
        }
    }

    private var groupedHits: [(String, String, [BookStore.SearchHit])] {
        var order: [String] = []
        var dict: [String: (String, [BookStore.SearchHit])] = [:]
        for h in hits {
            let key = h.chapterTitle + "|" + h.chapterID.uuidString
            if dict[key] == nil { order.append(key); dict[key] = (h.chapterTitle, []) }
            dict[key]?.1.append(h)
        }
        return order.map { ($0, dict[$0]!.0, dict[$0]!.1) }
    }

    private func highlighted(_ hit: BookStore.SearchHit) -> AttributedString {
        var a = AttributedString(hit.context)
        if !useRegex, let r = a.range(of: query, options: .caseInsensitive) {
            a[r][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = Color.yellow.opacity(0.45)
            a[r][AttributeScopes.SwiftUIAttributes.FontAttribute.self] = Font.body.bold()
        }
        return a
    }

    private func runSearch() {
        hits = store.search(query, regex: useRegex, scope: scope)
        searched = true
        if !query.isEmpty, BookStore.makeRegex(query, regex: useRegex) == nil {
            message = "正则表达式有误"
        } else if hits.count >= 2000 {
            message = "结果太多，只显示前 2000 处"
        } else if !message.hasPrefix("已替换") {
            message = hits.isEmpty ? "" : "共 \(hits.count) 处"
        }
    }
}

// MARK: - 历史版本（支持手动命名锁定里程碑，永不自动清理）

struct HistorySheet: View {
    @ObservedObject var store: BookStore
    let chapterID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var snaps: [BookStore.Snapshot] = []
    @State private var selected: BookStore.Snapshot?
    @State private var preview = ""
    @State private var compare = SelfTest.isActive
    @State private var current = ""
    @State private var showMilestone = false
    @State private var milestoneName = ""

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历史版本 · \(store.chapter(chapterID)?.title ?? "")").font(.headline)
                Spacer()
                Button("存为锁定里程碑…") {
                    milestoneName = ""
                    showMilestone = true
                }
                .controlSize(.small)
                .help("把当前正文存为一个带备注的锁定快照，不受自动清理影响")
            }
            HSplitView {
                List(snaps, selection: $selected) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if let label = store.snapshotLabel(s, for: chapterID) {
                                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                                Text(label).font(.callout.weight(.medium)).lineLimit(1)
                            } else {
                                Text(Self.fmt.string(from: s.date))
                            }
                        }
                        if store.snapshotLabel(s, for: chapterID) != nil {
                            Text(Self.fmt.string(from: s.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .tag(s)
                }
                .frame(minWidth: 190, maxWidth: 240)
                ReadOnlyText(text: preview, compareTo: compare ? current : nil)
                    .frame(minWidth: 380)
            }
            HStack {
                Text(selected == nil ? "7 天内全保留，7–30 天每天 1 份，30 天以上每周 1 份；锁定里程碑永久保留。" :
                        "\(WordCounter.count(preview)) 字")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let s = selected {
                    let isPinned = store.snapshotLabel(s, for: chapterID) != nil
                    Button(isPinned ? "取消锁定" : "锁定此版本") {
                        if isPinned { store.unpinSnapshot(s, for: chapterID) }
                        else { store.pinSnapshot(s, for: chapterID, label: "里程碑 \(Self.fmt.string(from: s.date))") }
                    }
                }
                Toggle("对比当前正文", isOn: $compare)
                    .help("红色删除线：这个版本有、现在没有；绿色：现在新增的段落")
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("恢复到这个版本") {
                    if let s = selected { store.restore(s, to: chapterID); dismiss() }
                }
                .disabled(selected == nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 700, minHeight: 490)
        .onAppear(perform: reload)
        .onChange(of: selected) { s in
            preview = s.flatMap { try? String(contentsOf: $0.url, encoding: .utf8) } ?? ""
        }
        .sheet(isPresented: $showMilestone) {
            NameSheet(title: "保存锁定里程碑", placeholder: "备注（如：大修前备份、给编辑的初稿）", initial: "", action: "保存") { label in
                if let snap = store.createMilestone(chapterID, label: label) {
                    reload()
                    selected = snap
                }
            }
        }
    }

    private func reload() {
        store.flushHandler?()
        snaps = store.snapshots(chapterID)
        current = store.readChapter(chapterID)
        if selected == nil || !snaps.contains(selected!) { selected = snaps.first }
    }
}

// MARK: - 回收站

struct TrashSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected: TrashItem?
    @State private var confirmEmpty = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("回收站").font(.headline)
            if store.trash.isEmpty {
                Spacer()
                Text("回收站是空的").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                HSplitView {
                    List(store.trash, selection: $selected) { item in
                        VStack(alignment: .leading) {
                            Text(item.chapter.title)
                            Text("\(item.volumeTitle) · \(item.deletedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(item)
                    }
                    .frame(minWidth: 200, maxWidth: 260)
                    ReadOnlyText(text: selected.map { store.trashText($0) } ?? "")
                        .frame(minWidth: 340)
                }
            }
            HStack {
                Button("清空回收站…") { confirmEmpty = true }.disabled(store.trash.isEmpty)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("彻底删除") { if let s = selected { store.purge(s); selected = nil } }.disabled(selected == nil)
                Button("恢复") { if let s = selected { store.restoreFromTrash(s); selected = nil } }
                    .disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 440)
        .confirmationDialog("彻底删除回收站里的全部章节？此操作不能撤销。", isPresented: $confirmEmpty) {
            Button("清空", role: .destructive) { store.emptyTrash(); selected = nil }
        }
    }
}

/// 多行纯文本笔记输入框（梗概/大纲/设定/简介/敏感词共用）：
/// 用原生 NSTextView 代替 SwiftUI TextEditor，自带充足顶部内边距（textContainerInset.height = 10），
/// 彻底避免 macOS 上首行汉字（如“黑风城死囚营”）顶部被裁切，同时在中文拼音组字期间不打断输入。
struct NoteTextEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String = ""

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteTextEditor
        weak var textView: NoteTextView?
        init(_ parent: NoteTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            tv.needsDisplay = true
            // 拼音组字中不回写 Binding，防止打断输入法
            if tv.hasMarkedText() { return }
            let val = tv.string
            if parent.text != val { parent.text = val }
        }
    }

    final class NoteTextView: NSTextView {
        var placeholder = ""
        override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
        override func draw(_ dirtyRect: NSRect) {
            super.draw(dirtyRect)
            if string.isEmpty && !placeholder.isEmpty && !hasMarkedText() {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
                    .foregroundColor: NSColor.placeholderTextColor,
                ]
                let origin = NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5),
                                     y: textContainerOrigin.y)
                (placeholder as NSString).draw(at: origin, withAttributes: attrs)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 260, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true
        lm.addTextContainer(tc)
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 260, height: 120), textContainer: tc)
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 6, height: 10)
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.textColor,
            .paragraphStyle: p,
        ]
        tv.defaultParagraphStyle = p
        tv.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        tv.textColor = .textColor
        tv.insertionPointColor = .textColor
        tv.typingAttributes = attrs
        tv.placeholder = placeholder
        tv.delegate = context.coordinator
        tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
        context.coordinator.textView = tv

        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NoteTextView else { return }
        if tv.placeholder != placeholder { tv.placeholder = placeholder; tv.needsDisplay = true }
        if !tv.hasMarkedText() && tv.string != text {
            let p = NSMutableParagraphStyle()
            p.lineSpacing = 4
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
                .foregroundColor: NSColor.textColor,
                .paragraphStyle: p,
            ]
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.typingAttributes = attrs
            tv.needsDisplay = true
        }
    }
}

/// 只读预览（大段文字用原生文本视图，避免 SwiftUI Text 卡顿）
struct ReadOnlyText: NSViewRepresentable {
    let text: String
    var compareTo: String? = nil

    final class Coordinator { var lastKey = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let container = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        lm.addTextContainer(container)
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), textContainer: container)
        tv.isEditable = false
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 14, height: 14)
        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let key = text + "\u{0}" + (compareTo ?? "\u{1}")
        guard let tv = scroll.documentView as? NSTextView, context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        let p = NSMutableParagraphStyle()
        p.lineHeightMultiple = 1.5
        p.paragraphSpacing = 6
        p.firstLineHeadIndent = 28
        let base: [NSAttributedString.Key: Any] = [
            .font: EditorFormat.font(family: "Songti SC", size: 14),
            .paragraphStyle: p,
            .foregroundColor: NSColor.textColor,
        ]
        guard let current = compareTo else {
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: base))
            return
        }
        let old = text.components(separatedBy: "\n")
        let new = current.components(separatedBy: "\n")
        let diff = new.difference(from: old)
        var removed = Set<Int>(), inserted = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let offset, _, _): removed.insert(offset)
            case .insert(let offset, _, _): inserted.insert(offset)
            }
        }
        var removedAttrs = base
        removedAttrs[.foregroundColor] = NSColor.systemRed
        removedAttrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        removedAttrs[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.08)
        var insertedAttrs = base
        insertedAttrs[.foregroundColor] = NSColor.systemGreen
        insertedAttrs[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.10)
        var dimAttrs = base
        dimAttrs[.foregroundColor] = NSColor.secondaryLabelColor

        let out = NSMutableAttributedString()
        var i = 0, j = 0
        while i < old.count || j < new.count {
            if i < old.count && removed.contains(i) {
                out.append(NSAttributedString(string: old[i] + "\n", attributes: removedAttrs)); i += 1
            } else if j < new.count && inserted.contains(j) {
                out.append(NSAttributedString(string: new[j] + "\n", attributes: insertedAttrs)); j += 1
            } else {
                if j < new.count { out.append(NSAttributedString(string: new[j] + "\n", attributes: dimAttrs)) }
                i += 1; j += 1
            }
        }
        if removed.isEmpty && inserted.isEmpty {
            out.insert(NSAttributedString(string: "（和当前正文完全一样）\n", attributes: dimAttrs), at: 0)
        }
        tv.textStorage?.setAttributedString(out)
    }
}

// MARK: - 重新编号章节

struct RenumberSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [BookStore.RenumberChange] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("重新编号章节").font(.headline)
            if changes.isEmpty {
                Spacer()
                Text("章节编号已经是连续的，不需要改。").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                Text("按左侧顺序把“第X章”重新编号（跨卷连续），章名后半部分不变。将修改 \(changes.count) 个章名：")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                List(changes) { c in
                    HStack {
                        Text(c.old).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        Text(c.new).lineLimit(1)
                    }
                }
                .listStyle(.inset)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("重新编号") { store.applyRenumber(changes); dismiss() }
                    .keyboardShortcut(.defaultAction).disabled(changes.isEmpty)
            }
        }
        .padding(20).frame(width: 520, height: 460)
        .onAppear { changes = store.renumberPreview() }
    }
}
