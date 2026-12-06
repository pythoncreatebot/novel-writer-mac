import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 全局快速跳转（⌘P）

struct QuickItem: Identifiable, Hashable {
    enum Target: Hashable { case chapter(UUID), codex(UUID), book(URL) }
    let id: String; let title: String; let subtitle: String; let symbol: String; let target: Target; let score: Int
}

enum QuickSearch {
    static func matchScore(query: String, in text: String) -> Int? {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); guard !q.isEmpty else { return 0 }
        let t = text.lowercased()
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - min(200, t.count) }
        if let r = t.range(of: q) { return 500 - min(200, t.distance(from: t.startIndex, to: r.lowerBound)) }
        var ti = t.startIndex, gaps = 0
        for ch in q {
            guard let found = t[ti...].firstIndex(of: ch) else { return nil }
            gaps += t.distance(from: ti, to: found); ti = t.index(after: found)
        }
        return max(1, 200 - gaps)
    }

    @MainActor
    static func items(query: String, store: BookStore, books: [(URL, String)], limit: Int = 60) -> [QuickItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [QuickItem] = []
        for v in store.manifest.volumes {
            for ch in v.chapters {
                if let s = q.isEmpty ? 10 : matchScore(query: q, in: [ch.title, ch.storyTime ?? "", ch.pov ?? ""].joined(separator: " ")) {
                    out.append(QuickItem(id: "c:\(ch.id)", title: ch.title, subtitle: [v.title, ch.status?.label, ch.storyTime].compactMap { $0 }.joined(separator: " · "),
                                         symbol: "doc.text", target: .chapter(ch.id), score: s + 20))
                }
            }
        }
        for e in store.notes.data.codex {
            if let s = q.isEmpty ? 5 : matchScore(query: q, in: [e.name, e.aliases ?? "", (e.tags ?? []).joined(separator: " ")].joined(separator: " ")) {
                out.append(QuickItem(id: "x:\(e.id)", title: e.name.isEmpty ? "（未命名）" : e.name,
                                     subtitle: e.kind.label + (e.aliases.map { " · \($0)" } ?? ""), symbol: e.kind.symbol, target: .codex(e.id), score: s + 10))
            }
        }
        for (url, title) in books where url != store.folder {
            if let s = q.isEmpty ? 1 : matchScore(query: q, in: title) {
                out.append(QuickItem(id: "b:\(url.path)", title: title, subtitle: "切换书稿", symbol: "book.closed", target: .book(url), score: s))
            }
        }
        if !q.isEmpty { out.sort { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title } }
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

    private var results: [QuickItem] { QuickSearch.items(query: query, store: store, books: app.books.map { ($0, app.title(of: $0)) }) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("快速跳转：输入章名、设定名、人物或书名…", text: $query).textFieldStyle(.plain).font(.title3).focused($focused)
                    .onSubmit { if let t = results.first(where: { $0.id == selection }) ?? results.first { open(t) } }
            }.padding(14)
            Divider()
            List(results, selection: $selection) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).lineLimit(1)
                        if !item.subtitle.isEmpty { Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    if case .chapter(let cid) = item.target {
                        Button("对照") { store.referenceChapterID = cid; dismiss() }.buttonStyle(.borderless).font(.caption)
                    }
                }.contentShape(Rectangle()).onTapGesture { open(item) }.tag(item.id)
            }
            .listStyle(.plain).overlay { if results.isEmpty { Text("没有匹配项").foregroundStyle(.secondary) } }
            Divider()
            HStack {
                Text("回车跳转 · 点“对照”在分屏打开 · Esc 关闭").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 560, height: 420)
        .onAppear { focused = true; selection = results.first?.id }
        .onChange(of: query) { _ in selection = results.first?.id }
    }

    private func open(_ item: QuickItem) {
        switch item.target {
        case .chapter(let id): store.selectedChapterID = id
        case .codex(let id): UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = id
        case .book(let url): app.open(url)
        }
        dismiss()
    }
}

// MARK: - 参考章节分屏

struct ReferencePane: View {
    @ObservedObject var store: BookStore
    let chapterID: UUID
    let theme: EditorTheme
    private var text: String { store.readChapter(chapterID) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "book.pages").foregroundStyle(.secondary)
                Picker("参考章节", selection: Binding(get: { chapterID }, set: { store.referenceChapterID = $0 })) {
                    ForEach(store.manifest.volumes) { v in Section(v.title) { ForEach(v.chapters) { Text($0.title).tag($0.id) } } }
                }.labelsHidden().frame(maxWidth: 220)
                Text("\(WordCounter.count(text)) 字").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("编辑此章") { let prev = store.selectedChapterID; store.selectedChapterID = chapterID; store.referenceChapterID = prev }.controlSize(.small)
                Button { store.referenceChapterID = nil } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
            }.padding(.horizontal, 12).padding(.vertical, 6).background(.bar)
            Divider()
            ReadOnlyText(text: text)
        }.frame(minWidth: 300, idealWidth: 380)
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
        var id: URL { url }; let url: URL; var title, author, synopsis: String; var words, chapters: Int; var modified: Date; var archived: Bool; var coverName: String?
    }
    private var visible: [BookSummary] { infoList.filter { showArchived || !$0.archived } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("书架管理").font(.headline); Spacer()
                Toggle("显示已归档", isOn: $showArchived).font(.callout)
                Button("新建书…") { dismiss(); DispatchQueue.main.async { app.activeSheet = .newBook } }
            }
            List(visible) { b in
                HStack(alignment: .top, spacing: 12) {
                    if let name = b.coverName, let img = NSImage(contentsOf: b.url.appendingPathComponent(name)) {
                        Image(nsImage: img).resizable().scaledToFill().frame(width: 44, height: 62).clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.12)).frame(width: 44, height: 62)
                            .overlay(Image(systemName: "book.closed").foregroundStyle(.secondary))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(b.title).font(.headline)
                            if b.url == app.store.folder { Text("当前").font(.caption2).padding(.horizontal, 6).padding(.vertical, 1).background(Color.accentColor.opacity(0.18), in: Capsule()) }
                            if b.archived { Text("已归档").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 1).background(Color.secondary.opacity(0.15), in: Capsule()) }
                            Spacer()
                            Text("\(b.chapters) 章 · \(SidebarFormat.volumeWords(b.words))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !b.author.isEmpty { Text("作者：\(b.author)").font(.caption).foregroundStyle(.secondary) }
                        if !b.synopsis.isEmpty { Text(b.synopsis).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                        HStack(spacing: 10) {
                            Text("更新于 \(b.modified.formatted(date: .abbreviated, time: .shortened))").font(.caption2).foregroundStyle(.tertiary)
                            Spacer()
                            Button("打开") { app.open(b.url); dismiss() }.disabled(b.url == app.store.folder)
                            Button("简介/封面") { editingMeta = b; editAuthor = b.author; editSynopsis = b.synopsis }
                            Button(b.archived ? "取消归档" : "归档") { mutateManifest(b) { $0.archived = !($0.archived ?? false) } }
                            Button("删书", role: .destructive) { deleteTarget = b }.disabled(infoList.count <= 1)
                        }.controlSize(.small)
                    }
                }.padding(.vertical, 4)
            }.listStyle(.inset)
            HStack {
                Text("共 \(infoList.count) 本书 · 删除的书稿会移入系统废纸篓。").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16).frame(minWidth: 660, minHeight: 480).onAppear(perform: reload)
        .sheet(item: $editingMeta) { b in
            VStack(alignment: .leading, spacing: 12) {
                Text("书稿信息 · \(b.title)").font(.headline)
                TextField("作者署名", text: $editAuthor).textFieldStyle(.roundedBorder)
                Text("简介").font(.caption).foregroundStyle(.secondary)
                NoteTextEditor(text: $editSynopsis, placeholder: "写几句故事简介…", documentID: b.url).frame(height: 110).noteCardStyle()
                HStack {
                    Button("选择 EPUB 封面图片…") { pickCover(for: b) }
                    if b.coverName != nil { Button("恢复默认封面") { clearCover(for: b) } }
                    Spacer(); Button("取消") { editingMeta = nil }
                    Button("保存") {
                        mutateManifest(b) {
                            let a = editAuthor.trimmingCharacters(in: .whitespaces)
                            $0.author = a.isEmpty ? nil : a
                            $0.synopsis = editSynopsis.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : editSynopsis
                        }
                        editingMeta = nil
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(20).frame(width: 440)
        }
        .confirmationDialog("把「\(deleteTarget?.title ?? "")」移到废纸篓？", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } })) {
            Button("移到废纸篓", role: .destructive) {
                if let b = deleteTarget {
                    if b.url == app.store.folder, let other = infoList.first(where: { $0.url != b.url }) { app.open(other.url) }
                    try? FileManager.default.trashItem(at: b.url, resultingItemURL: nil); reload()
                }
                deleteTarget = nil
            }
        }
    }

    private func reload() {
        app.books = AppModel.listBooks()
        infoList = app.books.map { url in
            let m = JSONIO.load(BookManifest.self, from: url.appendingPathComponent("book.json"))
            let st = JSONIO.load(BookStats.self, from: url.appendingPathComponent("stats.json"))
            let mod = (try? FileManager.default.attributesOfItem(atPath: url.appendingPathComponent("book.json").path)[.modificationDate] as? Date) ?? Date()
            return BookSummary(url: url, title: m?.title ?? url.lastPathComponent, author: m?.author ?? "", synopsis: m?.synopsis ?? "",
                               words: st?.chapterCounts.values.reduce(0, +) ?? 0, chapters: m?.volumes.reduce(0) { $0 + $1.chapters.count } ?? 0,
                               modified: mod, archived: m?.archived ?? false, coverName: m?.coverImage)
        }.sorted { $0.modified > $1.modified }
    }

    private func mutateManifest(_ b: BookSummary, _ change: (inout BookManifest) -> Void) {
        if b.url == app.store.folder { change(&app.store.manifest); app.store.saveManifest() }
        else if var m = JSONIO.load(BookManifest.self, from: b.url.appendingPathComponent("book.json")) {
            change(&m); JSONIO.save(m, to: b.url.appendingPathComponent("book.json"))
        }
        reload()
    }

    private func pickCover(for b: BookSummary) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.png, .jpeg]; p.allowsMultipleSelection = false
        guard p.runModal() == .OK, let src = p.url else { return }
        let name = "cover." + (src.pathExtension.lowercased() == "png" ? "png" : "jpg"), dst = b.url.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dst)
        if (try? FileManager.default.copyItem(at: src, to: dst)) != nil { mutateManifest(b) { $0.coverImage = name } }
    }

    private func clearCover(for b: BookSummary) {
        if let name = b.coverName { try? FileManager.default.removeItem(at: b.url.appendingPathComponent(name)) }
        mutateManifest(b) { $0.coverImage = nil }
    }
}

// MARK: - 欢迎页与示例书

struct WelcomeSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    private let shortcuts: [(String, String)] = [
        ("⌘N", "新建章节"), ("⇧⌘N", "新建卷"), ("⌘P", "快速跳转（章/设定/书）"), ("⌘J", "跳到最新一章"),
        ("⌥⌘↑ / ↓", "上一章 / 下一章"), ("⇧⌘F", "全书搜索替换"), ("⌥⌘\\", "参考章节分屏对照"), ("⌥⌘R", "从光标处朗读校对"),
        ("⌥⌘G", "人物与势力关系图"), ("⌃⌘1–4", "资料栏：设定/大纲/关系图/统计"), ("⇧⌘↩", "专注模式"), ("⌥⌘T", "打字机滚动"),
        ("⌥⌘0", "显示/隐藏资料栏"), ("⌥⌘Y", "本章历史版本"), ("⌥⌘K", "在光标处拆分本章"), ("⇧⌘I", "导入书稿"),
        ("⇧⌘E", "导出"), ("⌥⇧⌘C", "复制本章（网文格式）"), ("⌥⌘L", "排版整理"), ("⌥⌘B", "书稿体检"), ("⌘,", "设置"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("欢迎使用小说写作").font(.title2.bold())
                    Text("书稿自动保存在“文稿/小说写作”里，一章一个文件，并定时备份到 iCloud 云盘。").font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                choice("square.and.arrow.down", "导入已有书稿", "TXT、Word、RTF 或分章文件夹，自动分章") { dismiss(); DispatchQueue.main.async { app.activeSheet = .importBook } }
                choice("book", "看看示例书", "讲功能的小书，边看边试，随时可删") { dismiss(); DispatchQueue.main.async { app.openSampleBook() } }
                choice("square.and.pencil", "直接开始写", "从“第一章”开始，章节列表在左边") { dismiss() }
            }
            Divider(); Text("常用快捷键").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
                ForEach(shortcuts, id: \.1) { s in HStack(spacing: 8) { Text(s.0).font(.callout.monospaced()).frame(width: 90, alignment: .leading); Text(s.1).font(.callout) } }
            }
            HStack {
                Text("可从“帮助 → 欢迎与快捷键”再次打开。").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("开始") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 620)
    }

    private func choice(_ icon: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor)
                Text(title).font(.headline); Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }.padding(12).frame(maxWidth: .infinity, minHeight: 105, alignment: .topLeading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10)).contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).accessibilityLabel(title + "。" + detail)
    }
}

enum SampleBook {
    static let title = "示例：小说写作使用说明"
    static var book: ImportedBook {
        ImportedBook(title: title, volumes: [
            .init(title: "第一卷 上手", chapters: [
                .init(title: "第一章 章节和卷", text: "左边是章节列表，按 ⌘N 新建章、⇧⌘N 新建卷，可拖拽排序，删除的章节会进回收站随时恢复。"),
                .init(title: "第二章 写作和保存", text: "正文停笔自动保存、每十分钟留历史版本（⌥⌘Y），支持排版、打字机滚动、聚光灯与专注模式（⇧⌘↩）。"),
                .init(title: "第三章 设定库与关系图", text: "右侧资料栏（⌥⌘0）包含设定库、三层大纲、人物/势力关系图（⌥⌘G）和字数统计，支持自动识别正文人物与伏笔追踪。"),
            ]),
            .init(title: "第二卷 整理和导出", chapters: [
                .init(title: "第四章 导入已有书稿", text: "支持 TXT、Word、RTF 及分章文件夹拖入自动分章，也可拆分（⌥⌘K）、合并与重新编号。"),
                .init(title: "第五章 体检和排版整理", text: "书稿体检（⌥⌘B）自动检查错别字、敏感词、口头禅与跳号；排版整理（⌥⌘L）一键规范标点与空行。"),
                .init(title: "第六章 导出和上传", text: "支持纯文本、网文 TXT、分章 TXT、DOCX、PDF、EPUB 与 Markdown 设定集导出。"),
            ]),
        ])
    }
}

extension AppModel {
    func openSampleBook() {
        let folder = Self.libraryRoot.appendingPathComponent(SampleBook.title, isDirectory: true)
        if !FileManager.default.fileExists(atPath: folder.appendingPathComponent("book.json").path) {
            try? BookStore.createBook(SampleBook.book, in: folder)
        }
        open(folder)
    }
}
