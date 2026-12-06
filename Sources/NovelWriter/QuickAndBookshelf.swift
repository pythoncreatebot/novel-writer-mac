import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 全局快速跳转面板（⌘P：章节 / 设定库 / 书架）

struct QuickItem: Identifiable, Hashable {
    enum Target: Hashable {
        case chapter(UUID)
        case codex(UUID)
        case book(URL)
    }
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let target: Target
    let score: Int
}

enum QuickSearch {
    /// 模糊打分：精确前缀 > 包含 > 子序列匹配，确定性排序
    static func matchScore(query: String, in text: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return 0 }
        let t = text.lowercased()
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - min(200, t.count) }
        if let r = t.range(of: q) {
            let pos = t.distance(from: t.startIndex, to: r.lowerBound)
            return 500 - min(200, pos)
        }
        // 子序列模糊匹配（如“d10z”或“风夜”）
        var ti = t.startIndex
        var gaps = 0
        for ch in q {
            guard let found = t[ti...].firstIndex(of: ch) else { return nil }
            gaps += t.distance(from: ti, to: found)
            ti = t.index(after: found)
        }
        return max(1, 200 - gaps)
    }

    @MainActor
    static func items(query: String, store: BookStore, books: [(URL, String)], limit: Int = 60) -> [QuickItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [QuickItem] = []

        for v in store.manifest.volumes {
            for ch in v.chapters {
                let hay = [ch.title, ch.storyTime ?? "", ch.pov ?? ""].joined(separator: " ")
                let s = q.isEmpty ? 10 : matchScore(query: q, in: hay)
                if let s {
                    let meta = [v.title, ch.status?.label, ch.storyTime].compactMap { $0 }.joined(separator: " · ")
                    out.append(QuickItem(id: "c:\(ch.id)", title: ch.title, subtitle: meta,
                                         symbol: "doc.text", target: .chapter(ch.id), score: s + 20))
                }
            }
        }
        for e in store.notes.data.codex {
            let hay = [e.name, e.aliases ?? "", (e.tags ?? []).joined(separator: " ")].joined(separator: " ")
            if let s = q.isEmpty ? 5 : matchScore(query: q, in: hay) {
                out.append(QuickItem(id: "x:\(e.id)", title: e.name.isEmpty ? "（未命名）" : e.name,
                                     subtitle: e.kind.label + (e.aliases.map { " · \($0)" } ?? ""),
                                     symbol: e.kind.symbol, target: .codex(e.id), score: s + 10))
            }
        }
        for (url, title) in books where url != store.folder {
            if let s = q.isEmpty ? 1 : matchScore(query: q, in: title) {
                out.append(QuickItem(id: "b:\(url.path)", title: title, subtitle: "切换书稿",
                                     symbol: "book.closed", target: .book(url), score: s))
            }
        }
        if !q.isEmpty {
            out.sort { a, b in a.score != b.score ? a.score > b.score : a.title < b.title }
        }
        return Array(out.prefix(limit))
    }
}

struct QuickSwitcherSheet: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var selection: String?
    @FocusState private var focused: Bool

    private var results: [QuickItem] {
        let bookPairs = app.books.map { ($0, app.title(of: $0)) }
        return QuickSearch.items(query: query, store: store, books: bookPairs)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("快速跳转：输入章名、设定名、人物或书名…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { openSelected(inReference: false) }
            }
            .padding(14)
            Divider()
            List(results, selection: $selection) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(1)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer()
                    if case .chapter(let cid) = item.target {
                        Button("对照") {
                            store.referenceChapterID = cid
                            dismiss()
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .help("在右侧参考栏只读打开这章")
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { open(item) }
                .tag(item.id)
            }
            .listStyle(.plain)
            .overlay { if results.isEmpty { Text("没有匹配项").foregroundStyle(.secondary) } }
            Divider()
            HStack {
                Text("回车跳转 · 点击“对照”在分屏参考栏打开 · Esc 关闭")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 560, height: 420)
        .onAppear { focused = true; selection = results.first?.id }
        .onChange(of: query) { _ in selection = results.first?.id }
    }

    private func openSelected(inReference: Bool) {
        let target = results.first { $0.id == selection } ?? results.first
        if let target { open(target, inReference: inReference) }
    }

    private func open(_ item: QuickItem, inReference: Bool = false) {
        switch item.target {
        case .chapter(let id):
            if inReference { store.referenceChapterID = id } else { store.selectedChapterID = id }
        case .codex(let id):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
            UserDefaults.standard.set(true, forKey: Pref.showInspector)
            store.notes.revealEntryID = id
        case .book(let url):
            app.open(url)
        }
        dismiss()
    }
}

// MARK: - 参考章节分屏（双栏只读对照）

struct ReferencePane: View {
    @ObservedObject var store: BookStore
    let chapterID: UUID
    let theme: EditorTheme

    private var chapter: ChapterMeta? { store.chapter(chapterID) }
    private var text: String { store.readChapter(chapterID) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "book.pages").foregroundStyle(.secondary)
                Picker("参考章节", selection: Binding(
                    get: { chapterID },
                    set: { store.referenceChapterID = $0 })) {
                    ForEach(store.manifest.volumes) { v in
                        Section(v.title) {
                            ForEach(v.chapters) { c in Text(c.title).tag(c.id) }
                        }
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 220)
                Text("\(WordCounter.count(text)) 字")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("编辑此章") {
                    let prev = store.selectedChapterID
                    store.selectedChapterID = chapterID
                    store.referenceChapterID = prev
                }
                .controlSize(.small)
                .help("把参考章和当前编辑章对调")
                Button { store.referenceChapterID = nil } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("关闭参考栏")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.bar)
            Divider()
            ReadOnlyText(text: text)
        }
        .frame(minWidth: 300, idealWidth: 380)
    }
}

// MARK: - 书架管理面板

struct BookshelfSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showArchived = false
    @State private var infoList: [BookSummary] = []
    @State private var deleteTarget: BookSummary?
    @State private var editingMeta: BookSummary?
    @State private var editSynopsis = ""
    @State private var editAuthor = ""

    struct BookSummary: Identifiable {
        var id: URL { url }
        let url: URL
        var title: String
        var author: String
        var synopsis: String
        var words: Int
        var chapters: Int
        var modified: Date
        var archived: Bool
        var coverName: String?
    }

    private var visible: [BookSummary] { infoList.filter { showArchived || !$0.archived } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("书架管理").font(.headline)
                Spacer()
                Toggle("显示已归档", isOn: $showArchived).font(.callout)
                Button("新建书…") { dismiss(); DispatchQueue.main.async { app.showNewBook = true } }
            }
            List(visible) { b in
                HStack(alignment: .top, spacing: 12) {
                    coverThumb(b)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(b.title).font(.headline)
                            if b.url == app.store.folder {
                                Text("当前").font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                            }
                            if b.archived {
                                Text("已归档").font(.caption2).foregroundStyle(.secondary)
                                    .padding(.horizontal, 6).padding(.vertical, 1)
                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                            }
                            Spacer()
                            Text("\(b.chapters) 章 · \(SidebarFormat.volumeWords(b.words))")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !b.author.isEmpty { Text("作者：\(b.author)").font(.caption).foregroundStyle(.secondary) }
                        if !b.synopsis.isEmpty { Text(b.synopsis).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                        HStack(spacing: 10) {
                            Text("更新于 \(b.modified.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2).foregroundStyle(.tertiary)
                            Spacer()
                            Button("打开") { app.open(b.url); dismiss() }.disabled(b.url == app.store.folder)
                            Button("简介/封面") {
                                editingMeta = b; editAuthor = b.author; editSynopsis = b.synopsis
                            }
                            Button(b.archived ? "取消归档" : "归档") { toggleArchive(b) }
                            Button("删书", role: .destructive) { deleteTarget = b }
                                .disabled(infoList.count <= 1)
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
            HStack {
                Text("共 \(infoList.count) 本书 · 删除的书稿会移入系统废纸篓，不会彻底抹除。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 660, minHeight: 480)
        .onAppear(perform: reload)
        .sheet(item: $editingMeta) { b in
            VStack(alignment: .leading, spacing: 12) {
                Text("书稿信息 · \(b.title)").font(.headline)
                TextField("作者署名", text: $editAuthor).textFieldStyle(.roundedBorder)
                Text("简介").font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $editSynopsis)
                    .frame(height: 100)
                    .padding(4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button("选择 EPUB 封面图片…") { pickCover(for: b) }
                    if b.coverName != nil {
                        Button("恢复默认封面") { clearCover(for: b) }
                    }
                    Spacer()
                    Button("取消") { editingMeta = nil }
                    Button("保存") { saveMeta(b); editingMeta = nil }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20).frame(width: 440)
        }
        .confirmationDialog("把「\(deleteTarget?.title ?? "")」移到废纸篓？", isPresented: Binding(
            get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("移到废纸篓", role: .destructive) {
                if let b = deleteTarget { moveBookToTrash(b) }
                deleteTarget = nil
            }
        }
    }

    @ViewBuilder
    private func coverThumb(_ b: BookSummary) -> some View {
        if let name = b.coverName, let img = NSImage(contentsOf: b.url.appendingPathComponent(name)) {
            Image(nsImage: img).resizable().scaledToFill()
                .frame(width: 44, height: 62).clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor.opacity(0.12))
                .frame(width: 44, height: 62)
                .overlay(Image(systemName: "book.closed").foregroundStyle(.secondary))
        }
    }

    private func reload() {
        app.books = AppModel.listBooks()
        let fm = FileManager.default
        infoList = app.books.map { url in
            let m = (try? Data(contentsOf: url.appendingPathComponent("book.json")))
                .flatMap { try? JSONDecoder.app.decode(BookManifest.self, from: $0) }
            let st = (try? Data(contentsOf: url.appendingPathComponent("stats.json")))
                .flatMap { try? JSONDecoder.app.decode(BookStats.self, from: $0) }
            let mod = (try? fm.attributesOfItem(atPath: url.appendingPathComponent("book.json").path)[.modificationDate] as? Date) ?? Date()
            let chCount = m?.volumes.reduce(0) { $0 + $1.chapters.count } ?? 0
            let words = st?.chapterCounts.values.reduce(0, +) ?? 0
            return BookSummary(url: url, title: m?.title ?? url.lastPathComponent, author: m?.author ?? "",
                               synopsis: m?.synopsis ?? "", words: words, chapters: chCount, modified: mod,
                               archived: m?.archived ?? false, coverName: m?.coverImage)
        }.sorted { $0.modified > $1.modified }
    }

    private func mutateManifest(_ b: BookSummary, _ change: (inout BookManifest) -> Void) {
        if b.url == app.store.folder {
            change(&app.store.manifest)
            app.store.saveManifest()
        } else {
            let murl = b.url.appendingPathComponent("book.json")
            if let d = try? Data(contentsOf: murl), var m = try? JSONDecoder.app.decode(BookManifest.self, from: d) {
                change(&m)
                try? JSONEncoder.app.encode(m).write(to: murl, options: .atomic)
            }
        }
        reload()
    }

    private func toggleArchive(_ b: BookSummary) { mutateManifest(b) { $0.archived = !($0.archived ?? false) } }

    private func saveMeta(_ b: BookSummary) {
        mutateManifest(b) {
            $0.author = editAuthor.trimmingCharacters(in: .whitespaces).isEmpty ? nil : editAuthor.trimmingCharacters(in: .whitespaces)
            $0.synopsis = editSynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editSynopsis
        }
    }

    private func pickCover(for b: BookSummary) {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.png, .jpeg]
        p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let src = p.url else { return }
        let ext = src.pathExtension.lowercased() == "png" ? "png" : "jpg"
        let name = "cover." + ext
        let dst = b.url.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dst)
        if (try? FileManager.default.copyItem(at: src, to: dst)) != nil {
            mutateManifest(b) { $0.coverImage = name }
        }
    }

    private func clearCover(for b: BookSummary) {
        if let name = b.coverName { try? FileManager.default.removeItem(at: b.url.appendingPathComponent(name)) }
        mutateManifest(b) { $0.coverImage = nil }
    }

    private func moveBookToTrash(_ b: BookSummary) {
        if b.url == app.store.folder {
            guard let other = infoList.first(where: { $0.url != b.url }) else { return }
            app.open(other.url)
        }
        try? FileManager.default.trashItem(at: b.url, resultingItemURL: nil)
        reload()
    }
}
