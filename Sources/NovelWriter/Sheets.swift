import AppKit
import SwiftUI

// MARK: - 全书搜索替换

struct SearchSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var replacement = ""
    @State private var useRegex = false
    @State private var onlyCurrent = false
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
                Toggle("仅本章", isOn: $onlyCurrent).disabled(store.selectedChapterID == nil)
                Button("搜索", action: runSearch).keyboardShortcut(.defaultAction)
            }
            HStack {
                TextField("替换为", text: $replacement).textFieldStyle(.roundedBorder)
                Button("全部替换…") { confirmReplace = true }.disabled(query.isEmpty)
            }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            List {
                ForEach(groupedHits, id: \.0) { group in
                    Section("\(group.1)（\(group.2.count)）") {
                        ForEach(group.2) { hit in
                            Button { store.jump(to: hit) } label: {
                                Text(highlighted(hit)).lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.inset)
            .overlay { if searched && hits.isEmpty { Text("没有找到").foregroundStyle(.secondary) } }
            HStack {
                Text("点结果跳到正文对应位置。替换前会自动给受影响的章节留历史版本。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 460)
        .confirmationDialog("把\(onlyCurrent ? "本章" : "全书")所有「\(query)」替换为「\(replacement)」？", isPresented: $confirmReplace) {
            Button("全部替换", role: .destructive) {
                let n = store.replaceAll(query, with: replacement, regex: useRegex,
                                         onlyChapter: onlyCurrent ? store.selectedChapterID : nil)
                message = "已替换 \(n) 处。"
                runSearch()
            }
        }
    }

    private var groupedHits: [(UUID, String, [BookStore.SearchHit])] {
        var order: [UUID] = []
        var dict: [UUID: (String, [BookStore.SearchHit])] = [:]
        for h in hits {
            if dict[h.chapterID] == nil { order.append(h.chapterID); dict[h.chapterID] = (h.chapterTitle, []) }
            dict[h.chapterID]?.1.append(h)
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
        hits = store.search(query, regex: useRegex)
        if onlyCurrent, let cur = store.selectedChapterID { hits = hits.filter { $0.chapterID == cur } }
        searched = true
        if !query.isEmpty, BookStore.makeRegex(query, regex: useRegex) == nil {
            message = "正则表达式有误"
        } else if hits.count >= 2000 {
            message = "结果太多，只显示前 2000 处"
        } else if message.hasPrefix("已替换") == false {
            message = hits.isEmpty ? "" : "共 \(hits.count) 处"
        }
    }
}

// MARK: - 历史版本

struct HistorySheet: View {
    @ObservedObject var store: BookStore
    let chapterID: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var snaps: [BookStore.Snapshot] = []
    @State private var selected: BookStore.Snapshot?
    @State private var preview = ""
    @State private var compare = SelfTest.isActive // 自检时直接截对比视图
    @State private var current = ""

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm:ss"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("历史版本 · \(store.chapter(chapterID)?.title ?? "")").font(.headline)
            HSplitView {
                List(snaps, selection: $selected) { s in
                    Text(Self.fmt.string(from: s.date)).tag(s)
                }
                .frame(minWidth: 170, maxWidth: 220)
                ReadOnlyText(text: preview, compareTo: compare ? current : nil)
                    .frame(minWidth: 380)
            }
            HStack {
                Text(selected == nil ? "自动保留最近 100 个版本：切换章节、退出、持续写作每 10 分钟各留一个。" :
                        "\(WordCounter.count(preview)) 字")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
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
        .frame(minWidth: 680, minHeight: 480)
        .onAppear {
            store.flushHandler?()
            snaps = store.snapshots(chapterID)
            current = store.readChapter(chapterID)
            selected = snaps.first
        }
        .onChange(of: selected) { s in
            preview = s.flatMap { try? String(contentsOf: $0.url, encoding: .utf8) } ?? ""
        }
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

/// 只读预览（大段文字用原生文本视图，避免 SwiftUI Text 卡顿）
struct ReadOnlyText: NSViewRepresentable {
    let text: String
    /// 不为空时显示对比：text 为旧版本，compareTo 为当前正文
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
        tv.textContainerInset = NSSize(width: 12, height: 12)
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
        // 按段落对比：红色删除线 = 这个版本有、现在没有；绿色 = 现在新增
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
