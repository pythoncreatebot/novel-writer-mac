import AppKit
import SwiftUI

// MARK: - macOS 原生质感与动效原语（自动遵守系统「减弱动态效果」与 macOS 26 液态玻璃适配）

enum Motion {
    static let snappy = Animation.spring(response: 0.24, dampingFraction: 0.86)
    static let smooth = Animation.spring(response: 0.32, dampingFraction: 0.85)
    static let graph = Animation.spring(response: 0.40, dampingFraction: 0.82)
    static func resolve(_ anim: Animation, reduceMotion: Bool) -> Animation? { reduceMotion ? nil : anim }
}

/// 按压轻微回弹按钮样式（卡片、色块、指南项通用，贴近 macOS 触感反馈）
struct SpringPressButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var scale: CGFloat = 0.985
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1.0)
            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// 悬停微亮与轻阴影卡片修饰器（用于故事板、上手指南、书架与关系节点）
struct HoverCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 10
    var highlighted: Bool = false
    var hoverScale: CGFloat = 1.01
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(hovered ? 0.96 : 0.78))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .strokeBorder(
                        highlighted ? Color.accentColor : Color.primary.opacity(hovered ? 0.20 : 0.09),
                        lineWidth: highlighted ? 1.8 : 1
                    )
            )
            .shadow(color: .black.opacity(hovered ? 0.11 : 0.04), radius: hovered ? 8 : 2, y: hovered ? 3 : 1)
            .scaleEffect(hovered && !reduceMotion ? hoverScale : 1.0)
            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: hovered)
            .onHover { hovered = $0 }
    }
}

/// 轻量化子标签栏（带苹果标志性 matchedGeometryEffect 滑动高亮胶囊 + 悬停微亮）
struct SubTabBar<T: Hashable>: View {
    let items: [(T, String)]
    @Binding var selection: T
    @Namespace private var pillNS
    @State private var hovered: T?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 3) {
            ForEach(items, id: \.0) { value, title in
                let on = selection == value
                Button {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { selection = value }
                } label: {
                    Text(title)
                        .font(.callout.weight(on ? .medium : .regular))
                        .foregroundStyle(on ? Color.accentColor : (hovered == value ? Color.primary : Color.secondary))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background {
                            if on {
                                Capsule().fill(Color.accentColor.opacity(0.15))
                                    .matchedGeometryEffect(id: "subtab-pill", in: pillNS)
                            } else if hovered == value {
                                Capsule().fill(Color.primary.opacity(0.06))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .onHover { h in hovered = h ? value : (hovered == value ? nil : hovered) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// 统一章节下拉选择器（分卷展示，4 处共用）
struct ChapterPicker: View {
    let title: String
    let store: BookStore
    @Binding var selection: UUID?
    var emptyLabel: String = "未指定"
    var body: some View {
        Picker(title, selection: $selection) {
            Text(emptyLabel).tag(UUID?.none)
            ForEach(store.manifest.volumes) { v in
                Section(v.title) { ForEach(v.chapters) { c in Text(c.title).tag(UUID?.some(c.id)) } }
            }
        }
    }
}

extension View {
    /// 统一柔和卡片输入框边框（适配浅色/深色外观）
    func noteCardStyle() -> some View {
        self.background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }

    func hoverCard(cornerRadius: CGFloat = 10, highlighted: Bool = false, hoverScale: CGFloat = 1.01) -> some View {
        modifier(HoverCardModifier(cornerRadius: cornerRadius, highlighted: highlighted, hoverScale: hoverScale))
    }

    /// 跨版本原生玻璃材质：macOS 26 (Xcode 27+) 自动启用 Liquid Glass，macOS 13–15 优雅回退为毛玻璃 + 高光描边
    @ViewBuilder
    func adaptiveGlass<S: InsettableShape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        }
        #else
        self.background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
        #endif
    }
}

// MARK: - 原生多行笔记输入框（防首行汉字裁切 + 切文档自动清空 Undo 栈 + 拼音组字安全）

struct NoteTextEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String = ""
    /// 文档身份标识：切换章节/卷/设定条目时自动清空 Undo 栈，杜绝 ⌘Z 跨章串改
    var documentID: AnyHashable? = nil

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteTextEditor
        weak var textView: NoteTextView?
        var lastDocumentID: AnyHashable?
        init(_ parent: NoteTextEditor) { self.parent = parent; self.lastDocumentID = parent.documentID }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            tv.needsDisplay = true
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
                let origin = NSPoint(x: textContainerOrigin.x + (textContainer?.lineFragmentPadding ?? 5), y: textContainerOrigin.y)
                (placeholder as NSString).draw(at: origin, withAttributes: attrs)
            }
        }
    }

    private static var defaultAttrs: [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle(); p.lineSpacing = 4
        return [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: p]
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage(), lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 260, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true; lm.addTextContainer(tc)
        let tv = NoteTextView(frame: NSRect(x: 0, y: 0, width: 260, height: 120), textContainer: tc)
        tv.isEditable = true; tv.isSelectable = true; tv.isRichText = false; tv.importsGraphics = false
        tv.allowsUndo = true; tv.isVerticallyResizable = true; tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]; tv.drawsBackground = false
        tv.textContainerInset = NSSize(width: 8, height: 10)
        let attrs = Self.defaultAttrs
        tv.defaultParagraphStyle = attrs[.paragraphStyle] as? NSParagraphStyle
        tv.font = attrs[.font] as? NSFont
        tv.textColor = .labelColor; tv.insertionPointColor = .labelColor; tv.typingAttributes = attrs
        tv.placeholder = placeholder; tv.delegate = context.coordinator
        tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
        context.coordinator.textView = tv

        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true; scroll.borderType = .noBorder; scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? NoteTextView else { return }
        tv.textColor = .labelColor; tv.insertionPointColor = .labelColor
        if tv.placeholder != placeholder { tv.placeholder = placeholder; tv.needsDisplay = true }
        let docChanged = context.coordinator.lastDocumentID != documentID
        if docChanged { context.coordinator.lastDocumentID = documentID }
        if !tv.hasMarkedText() && (docChanged || tv.string != text) {
            let attrs = Self.defaultAttrs
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.typingAttributes = attrs
            if docChanged {
                tv.undoManager?.removeAllActions()
                scroll.contentView.scroll(to: .zero)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            tv.needsDisplay = true
        }
    }
}

// MARK: - 只读大文本预览与段落差异对比

struct ReadOnlyText: NSViewRepresentable {
    let text: String
    var compareTo: String? = nil

    final class Coordinator { var lastKey = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage(), lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = true; lm.addTextContainer(tc)
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), textContainer: tc)
        tv.isEditable = false; tv.isVerticallyResizable = true; tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 14, height: 14)
        let scroll = EditorScrollView(); scroll.hasVerticalScroller = true; scroll.documentView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let key = text + "\u{0}" + (compareTo ?? "\u{1}")
        guard let tv = scroll.documentView as? NSTextView, context.coordinator.lastKey != key else { return }
        context.coordinator.lastKey = key
        let p = NSMutableParagraphStyle(); p.lineHeightMultiple = 1.5; p.paragraphSpacing = 6; p.firstLineHeadIndent = 28
        let base: [NSAttributedString.Key: Any] = [.font: EditorFormat.font(family: "Songti SC", size: 14), .paragraphStyle: p, .foregroundColor: NSColor.textColor]
        guard let current = compareTo else { tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: base)); return }
        let old = text.components(separatedBy: "\n"), new = current.components(separatedBy: "\n")
        var removed = Set<Int>(), inserted = Set<Int>()
        for c in new.difference(from: old) {
            switch c { case .remove(let o, _, _): removed.insert(o); case .insert(let o, _, _): inserted.insert(o) }
        }
        var remA = base; remA[.foregroundColor] = NSColor.systemRed; remA[.strikethroughStyle] = NSUnderlineStyle.single.rawValue; remA[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.08)
        var insA = base; insA[.foregroundColor] = NSColor.systemGreen; insA[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.10)
        var dimA = base; dimA[.foregroundColor] = NSColor.secondaryLabelColor
        let out = NSMutableAttributedString()
        var i = 0, j = 0
        while i < old.count || j < new.count {
            if i < old.count && removed.contains(i) { out.append(NSAttributedString(string: old[i] + "\n", attributes: remA)); i += 1 }
            else if j < new.count && inserted.contains(j) { out.append(NSAttributedString(string: new[j] + "\n", attributes: insA)); j += 1 }
            else { if j < new.count { out.append(NSAttributedString(string: new[j] + "\n", attributes: dimA)) }; i += 1; j += 1 }
        }
        if removed.isEmpty && inserted.isEmpty { out.insert(NSAttributedString(string: "（和当前正文完全一样）\n", attributes: dimA), at: 0) }
        tv.textStorage?.setAttributedString(out)
    }
}

// MARK: - 全书搜索替换弹窗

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
                Toggle("正文", isOn: $scope.body); Toggle("章名", isOn: $scope.titles)
                Toggle("梗概/大纲", isOn: $scope.notes); Toggle("设定库", isOn: $scope.codex)
                Spacer()
                Toggle("仅本章", isOn: Binding(get: { scope.onlyChapter != nil }, set: { scope.onlyChapter = $0 ? store.selectedChapterID : nil }))
                    .disabled(store.selectedChapterID == nil)
                Picker("卷", selection: $scope.volumeID) {
                    Text("全部卷").tag(UUID?.none)
                    ForEach(store.manifest.volumes) { v in Text(v.title).tag(UUID?.some(v.id)) }
                }.labelsHidden().frame(width: 125).disabled(scope.onlyChapter != nil)
            }.font(.callout)

            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            List {
                ForEach(groupedHits, id: \.0) { group in
                    Section("\(group.1)（\(group.2.count)）") {
                        ForEach(group.2) { hit in
                            HStack(spacing: 8) {
                                if let badge = hit.kind.badge {
                                    Text(badge).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                                }
                                Button { store.jump(to: hit) } label: {
                                    Text(highlighted(hit)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if hit.kind == .body {
                                    Button("对照") { store.referenceChapterID = hit.chapterID }.buttonStyle(.borderless).font(.caption)
                                    Button("替换") {
                                        if store.replaceHit(hit, query: query, with: replacement, regex: useRegex) { message = "已替换 1 处。"; runSearch() }
                                    }.buttonStyle(.borderless).font(.caption)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.inset)
            .overlay { if searched && hits.isEmpty { Text("没有找到").foregroundStyle(.secondary) } }
            HStack {
                Text("点结果跳转；正文结果支持逐条替换或“对照”分屏打开。替换前自动留历史版本。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16).frame(minWidth: 660, minHeight: 500)
        .onAppear { if !initialQuery.isEmpty && query.isEmpty { query = initialQuery; runSearch() } }
        .confirmationDialog("把选定范围正文里的「\(query)」全部替换为「\(replacement)」？", isPresented: $confirmReplace) {
            Button("全部替换", role: .destructive) {
                let n = store.replaceAll(query, with: replacement, regex: useRegex, onlyChapter: scope.onlyChapter, onlyVolume: scope.volumeID)
                message = "已替换 \(n) 处。"; runSearch()
            }
        }
    }

    private var groupedHits: [(String, String, [BookStore.SearchHit])] {
        var order: [String] = [], dict: [String: (String, [BookStore.SearchHit])] = [:]
        for h in hits {
            let k = h.chapterTitle + "|" + h.chapterID.uuidString
            if dict[k] == nil { order.append(k); dict[k] = (h.chapterTitle, []) }
            dict[k]?.1.append(h)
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
        hits = store.search(query, regex: useRegex, scope: scope); searched = true
        if !query.isEmpty, BookStore.makeRegex(query, regex: useRegex) == nil { message = "正则表达式有误" }
        else if hits.count >= 2000 { message = "结果太多，只显示前 2000 处" }
        else if !message.hasPrefix("已替换") { message = hits.isEmpty ? "" : "共 \(hits.count) 处" }
    }
}

// MARK: - 历史版本 / 回收站 / 重新编号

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

    private static let fmt: DateFormatter = { let f = DateFormatter(); f.dateFormat = "M月d日 HH:mm:ss"; return f }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("历史版本 · \(store.chapter(chapterID)?.title ?? "")").font(.headline)
                Spacer()
                Button("存为锁定里程碑…") { showMilestone = true }.controlSize(.small)
            }
            HSplitView {
                List(snaps, selection: $selected) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if let label = store.snapshotLabel(s, for: chapterID) {
                                Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange)
                                Text(label).font(.callout.weight(.medium)).lineLimit(1)
                            } else { Text(Self.fmt.string(from: s.date)) }
                        }
                        if store.snapshotLabel(s, for: chapterID) != nil {
                            Text(Self.fmt.string(from: s.date)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }.tag(s)
                }.frame(minWidth: 190, maxWidth: 240)
                ReadOnlyText(text: preview, compareTo: compare ? current : nil).frame(minWidth: 380)
            }
            HStack {
                Text(selected == nil ? "7 天内全留，7–30 天每日 1 份，30 天后每周 1 份；里程碑永不删。" : "\(WordCounter.count(preview)) 字")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let s = selected {
                    let pinned = store.snapshotLabel(s, for: chapterID) != nil
                    Button(pinned ? "取消锁定" : "锁定此版本") {
                        if pinned { store.unpinSnapshot(s, for: chapterID) }
                        else { store.pinSnapshot(s, for: chapterID, label: "里程碑 \(Self.fmt.string(from: s.date))") }
                    }
                }
                Toggle("对比当前正文", isOn: $compare)
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("恢复到这个版本") { if let s = selected { store.restore(s, to: chapterID); dismiss() } }
                    .disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16).frame(minWidth: 700, minHeight: 490)
        .onAppear(perform: reload)
        .onChange(of: selected) { s in preview = s.flatMap { try? String(contentsOf: $0.url, encoding: .utf8) } ?? "" }
        .sheet(isPresented: $showMilestone) {
            NameSheet(title: "保存锁定里程碑", placeholder: "备注（如：大修前备份）", initial: "", action: "保存") { label in
                if let snap = store.createMilestone(chapterID, label: label) { reload(); selected = snap }
            }
        }
    }

    private func reload() {
        store.flushHandler?(); snaps = store.snapshots(chapterID); current = store.readChapter(chapterID)
        if selected == nil || !snaps.contains(selected!) { selected = snaps.first }
    }
}

struct TrashSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected: TrashItem?
    @State private var confirmEmpty = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("回收站").font(.headline)
            if store.trash.isEmpty {
                Spacer(); Text("回收站是空的").foregroundStyle(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                HSplitView {
                    List(store.trash, selection: $selected) { item in
                        VStack(alignment: .leading) {
                            Text(item.chapter.title)
                            Text("\(item.volumeTitle) · \(item.deletedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                        }.tag(item)
                    }.frame(minWidth: 200, maxWidth: 260)
                    ReadOnlyText(text: selected.map { store.trashText($0) } ?? "").frame(minWidth: 340)
                }
            }
            HStack {
                Button("清空回收站…") { confirmEmpty = true }.disabled(store.trash.isEmpty)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("彻底删除") { if let s = selected { store.purge(s); selected = nil } }.disabled(selected == nil)
                Button("恢复") { if let s = selected { store.restoreFromTrash(s); selected = nil } }.disabled(selected == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(16).frame(minWidth: 640, minHeight: 440)
        .confirmationDialog("彻底删除回收站里的全部章节？此操作不能撤销。", isPresented: $confirmEmpty) {
            Button("清空", role: .destructive) { store.emptyTrash(); selected = nil }
        }
    }
}

struct RenumberSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var changes: [BookStore.RenumberChange] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("重新编号章节").font(.headline)
            if changes.isEmpty {
                Spacer(); Text("章节编号已经是连续的，不需要改。").foregroundStyle(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                Text("按左侧顺序跨卷连续重编“第X章”，将修改 \(changes.count) 个章名：").font(.callout)
                List(changes) { c in
                    HStack { Text(c.old).foregroundStyle(.secondary).lineLimit(1); Image(systemName: "arrow.right").foregroundStyle(.tertiary); Text(c.new).lineLimit(1) }
                }.listStyle(.inset)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("重新编号") { store.applyRenumber(changes); dismiss() }.keyboardShortcut(.defaultAction).disabled(changes.isEmpty)
            }
        }.padding(20).frame(width: 520, height: 460).onAppear { changes = store.renumberPreview() }
    }
}
