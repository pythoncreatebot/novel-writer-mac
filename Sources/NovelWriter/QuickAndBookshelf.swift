import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 全局快速跳转（⌘P）

struct QuickItem: Identifiable, Hashable {
    enum Target: Hashable { case chapter(UUID), codex(UUID), book(URL), hit(BookStore.SearchHit) }
    let id: String; let title: String; let subtitle: String; let symbol: String; let target: Target; let score: Int
}

/// ⌘P 的范围：全部 / 章节 / 设定 / 伏笔 / 正文
enum QuickScope: String, CaseIterable, Identifiable {
    case all = "全部", chapters = "章节", codex = "设定", foreshadow = "伏笔", body = "正文"
    var id: String { rawValue }
}

enum QuickSearch {
    /// 正文搜索最多列出的条数：大书里高频字也只取前这么多处，结果来得快、列表不卡
    static let bodyLimit = 30
    /// 章节、设定、伏笔各自最多列出的条数
    static let listLimit = 60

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

    /// 伏笔的副标题：状态 + 埋在哪章 + 回收在哪章
    @MainActor
    static func foreshadowSubtitle(_ e: CodexEntry, store: BookStore) -> String {
        var parts = [e.resolved ? "伏笔 · 已回收" : "伏笔 · 未回收"]
        if let p = e.plantedChapter, let ch = store.chapter(p) { parts.append("埋于 \(ch.title)") }
        if let r = e.resolvedChapter, let ch = store.chapter(r) { parts.append("收于 \(ch.title)") }
        return parts.joined(separator: " · ")
    }

    /// 章节、设定、伏笔、书名（不含正文），内存里算，几千条也是毫秒级
    @MainActor
    static func items(query: String, store: BookStore, books: [(URL, String)], scope: QuickScope = .all, limit: Int = listLimit) -> [QuickItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var out: [QuickItem] = []
        if scope == .all || scope == .chapters {
            for v in store.manifest.volumes {
                for ch in v.chapters {
                    if let s = q.isEmpty ? 10 : matchScore(query: q, in: [ch.title, ch.storyTime ?? "", ch.pov ?? ""].joined(separator: " ")) {
                        out.append(QuickItem(id: "c:\(ch.id)", title: ch.title, subtitle: [v.title, ch.status?.label, ch.storyTime].compactMap { $0 }.joined(separator: " · "),
                                             symbol: "doc.text", target: .chapter(ch.id), score: s + 20))
                    }
                }
            }
        }
        if scope != .chapters && scope != .body {
            for e in store.notes.data.codex {
                let isF = e.kind == .foreshadow
                if scope == .codex && isF { continue }
                if scope == .foreshadow && !isF { continue }
                var s = q.isEmpty ? (isF ? (e.resolved ? 4 : 6) : 5) : matchScore(query: q, in: [e.name, e.aliases ?? "", (e.tags ?? []).joined(separator: " ")].joined(separator: " "))
                // 伏笔常常记得内容记不得名字：名字没中再看描述（只认连续包含，分数排在名字命中之后）
                if s == nil, isF, e.detail.localizedCaseInsensitiveContains(q) { s = 150 }
                guard let s else { continue }
                // 伏笔加一点分，同分时排在其他设定前；未回收的再靠前一点
                let bonus = isF ? (e.resolved ? 11 : 13) : 10
                out.append(QuickItem(id: "x:\(e.id)", title: e.name.isEmpty ? (isF ? "（未命名伏笔）" : "（未命名）") : e.name,
                                     subtitle: isF ? foreshadowSubtitle(e, store: store) : e.kind.label + (e.aliases.map { " · \($0)" } ?? ""),
                                     symbol: isF ? (e.resolved ? "checkmark.seal" : "sparkle") : e.kind.symbol, target: .codex(e.id), score: s + bonus))
            }
        }
        if scope == .all {
            for (url, title) in books where url != store.folder {
                if let s = q.isEmpty ? 1 : matchScore(query: q, in: title) {
                    out.append(QuickItem(id: "b:\(url.path)", title: title, subtitle: "切换书稿", symbol: "book.closed", target: .book(url), score: s))
                }
            }
        }
        if !q.isEmpty || scope == .foreshadow { out.sort { $0.score != $1.score ? $0.score > $1.score : $0.title < $1.title } }
        return Array(out.prefix(limit))
    }

    /// 正文命中转成列表项：标题是命中处前后文，副标题是章名
    static func bodyItems(_ hits: [BookStore.SearchHit]) -> [QuickItem] {
        hits.enumerated().map { i, h in
            QuickItem(id: "h:\(h.chapterID):\(h.range.location)", title: h.context.trimmingCharacters(in: .whitespaces),
                      subtitle: "正文 · \(h.chapterTitle)", symbol: "text.quote", target: .hit(h), score: -i)
        }
    }
}

struct QuickSwitcherSheet: View {
    @ObservedObject var app: AppModel
    let store: BookStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("quickScope") private var scopeRaw = QuickScope.all.rawValue
    @State private var query = ""
    @State private var selection: String?
    @State private var listed: [QuickItem] = []
    @State private var bodyHits: [QuickItem] = []
    @State private var bodyPending = false
    @State private var bodyTask: DispatchWorkItem?
    @FocusState private var focused: Bool

    private var scope: QuickScope { QuickScope(rawValue: scopeRaw) ?? .all }
    private var results: [QuickItem] { scope == .body ? bodyHits : listed + bodyHits }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $query).textFieldStyle(.plain).font(.title3).focused($focused)
                    .onSubmit { if let t = results.first(where: { $0.id == selection }) ?? results.first { open(t) } }
                if bodyPending { ProgressView().controlSize(.small) }
            }.padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)
            HStack(spacing: 4) {
                ForEach(QuickScope.allCases) { sc in
                    Button { scopeRaw = sc.rawValue } label: {
                        Text(sc.rawValue).font(.callout.weight(scope == sc ? .medium : .regular))
                            .foregroundStyle(scope == sc ? Color.accentColor : Color.secondary)
                            .padding(.horizontal, 9).padding(.vertical, 3)
                            .background(scope == sc ? Color.accentColor.opacity(0.15) : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer()
                if scope == .all || scope == .body, !trimmed.isEmpty, !bodyPending {
                    let n = bodyHits.count
                    Text(n == 0 ? "正文无命中" : (n >= QuickSearch.bodyLimit ? "正文前 \(n) 处" : "正文 \(n) 处")).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 12).padding(.bottom, 8)
            Divider()
            List(results, selection: $selection) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        if case .hit = item.target { Text(highlighted(item.title)).lineLimit(1) } else { Text(item.title).lineLimit(1) }
                        if !item.subtitle.isEmpty { Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                    if case .chapter(let cid) = item.target {
                        Button("对照") { store.referenceChapterID = cid; dismiss() }.buttonStyle(.borderless).font(.caption)
                    }
                }.contentShape(Rectangle()).onTapGesture { open(item) }.tag(item.id)
            }
            .listStyle(.plain)
            .overlay { if results.isEmpty && !bodyPending { Text(emptyText).foregroundStyle(.secondary) } }
            Divider()
            HStack {
                Text("回车跳转 · ⌘1–5 切范围 · 点“对照”在分屏打开 · Esc 关闭").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 12).padding(.vertical, 8)
            // ⌘1–5 切范围（隐藏按钮只为挂快捷键）
            ZStack {
                ForEach(Array(QuickScope.allCases.enumerated()), id: \.offset) { i, sc in
                    Button("") { scopeRaw = sc.rawValue }.keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: .command)
                }
            }.frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
        }
        .frame(width: 600, height: 460)
        .onAppear { focused = true; refresh() }
        .onChange(of: query) { _ in refresh() }
        .onChange(of: scopeRaw) { _ in refresh() }
        .onDisappear { bodyTask?.cancel() }
    }

    private var prompt: String {
        switch scope {
        case .all: "快速跳转：章名、人物、伏笔、书名，或正文里的一句话…"
        case .chapters: "搜章名、故事时间、视角…"
        case .codex: "搜人物、地点、势力、标签…"
        case .foreshadow: "搜伏笔名字或内容…"
        case .body: "搜正文（最多列出前 \(QuickSearch.bodyLimit) 处）…"
        }
    }
    private var emptyText: String {
        if trimmed.isEmpty && scope == .body { return "输入要找的字句" }
        if scope == .foreshadow && trimmed.isEmpty { return "还没有伏笔：在设定库建一条“伏笔”" }
        return "没有匹配项"
    }

    /// 章节/设定/伏笔立即出；正文停手 150ms 后再搜，只取前 bodyLimit 处
    private func refresh() {
        listed = scope == .body ? [] : QuickSearch.items(query: query, store: store, books: app.books.map { ($0, app.title(of: $0)) }, scope: scope)
        bodyTask?.cancel(); bodyTask = nil
        let q = trimmed
        guard (scope == .all || scope == .body), !q.isEmpty else { bodyHits = []; bodyPending = false; selection = results.first?.id; return }
        bodyPending = true
        selection = results.first?.id
        let work = DispatchWorkItem { [store] in
            let hits = store.search(q, regex: false, limit: QuickSearch.bodyLimit)
            guard q == trimmed else { return }
            bodyHits = QuickSearch.bodyItems(hits); bodyPending = false
            if selection == nil || !results.contains(where: { $0.id == selection }) { selection = results.first?.id }
        }
        bodyTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (scope == .body ? 0.12 : 0.18), execute: work)
    }

    private func highlighted(_ s: String) -> Text {
        guard !trimmed.isEmpty, let r = s.range(of: trimmed, options: .caseInsensitive) else { return Text(s) }
        return Text(String(s[..<r.lowerBound])) + Text(String(s[r])).bold().foregroundColor(.accentColor) + Text(String(s[r.upperBound...]))
    }

    private func open(_ item: QuickItem) {
        switch item.target {
        case .chapter(let id): store.selectedChapterID = id
        case .codex(let id): UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = id
        case .book(let url): app.open(url)
        case .hit(let h): store.jump(to: h)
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

// MARK: - 交互式功能上手指南、故事板卡片墙与全书联动改名

struct WelcomeSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showShortcuts = false

    private let shortcuts: [(String, String)] = [
        ("⌘N / ⇧⌘N", "新建章节 / 新建卷"), ("⌥⌘D", "查光标处设定浮窗"), ("⌥⌘M", "卷级故事板卡片墙"),
        ("⌥⌘G", "人物与势力关系图"), ("⌘P", "快速跳章/查设定/换书"), ("⇧⌘F", "全书搜索替换"),
        ("⌥⌘\\", "左右对照前文分屏"), ("⌥⌘B", "防吃书书稿体检"), ("⌥⌘L", "一键规范标点空行"),
        ("⌥⌘Y", "本章历史版本对比"), ("⌥⌘K", "在光标处拆分本章"), ("⇧⌘↩", "全屏专注模式"),
        ("⌥⌘R", "语音朗读校对"), ("⌥⌘0", "显示/隐藏右侧资料栏"), ("⇧⌘E", "导出 TXT/Word/PDF/EPUB"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("一眼看懂 power 的核心功能").font(.title2.bold())
                    Text("左栏管目录 · 中间专注写 · 右栏防吃书。点击下方任意卡片可以直接打开对应功能。").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("导入书稿…") { dismiss(); DispatchQueue.main.async { app.activeSheet = .importBook } }.controlSize(.small)
                Button("看示例书") { dismiss(); DispatchQueue.main.async { app.openSampleBook() } }.controlSize(.small)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                guideCard("text.magnifyingglass", "正文速查设定卡", "⌥⌘D",
                          "写到老人物/地名忘设定？光标停在名字上按 ⌥⌘D 或右键，立刻浮出状态、演变和关系，不切界面不打断思路。") {
                    dismiss(); DispatchQueue.main.async { app.lookupCodexAtCaret() }
                }
                guideCard("point.3.connected.trianglepath.dotted", "人物 & 势力关系图", "⌥⌘G",
                          "思维导图式画清师徒、死敌、结盟、暗线；开“仅看本章相关”时，写到谁自动亮出谁的关系网。") {
                    dismiss(); DispatchQueue.main.async { app.activeSheet = .relationGraph }
                }
                guideCard("rectangle.grid.2x2", "卷级故事板（卡片大纲）", "⌥⌘M",
                          "一屏卡片墙纵览整卷每章的时间、地点、视角人物、梗概和伏笔埋收，直接调顺序把控高潮节奏。") {
                    dismiss(); DispatchQueue.main.async { app.activeSheet = .storyBoard }
                }
                guideCard("tray.full", "设定库 · 大纲 · 灵感箱", "⌥⌘0",
                          "右侧资料栏：自动识别正文人物、追踪伏笔、记三层大纲；“灵感箱”随时存金句/废稿并一键插回正文。") {
                    UserDefaults.standard.set(true, forKey: Pref.showInspector); dismiss()
                }
                guideCard("checkmark.shield", "防吃书体检 & 联动改名", "⌥⌘B",
                          "一键查已故角色复活、超过 30 章未收伏笔、人名错字、口头禅；联动改名同步更新正文、设定和大纲。") {
                    dismiss(); DispatchQueue.main.async { app.activeSheet = .bookCheck }
                }
                guideCard("doc.on.doc", "对照分屏 · 冲刺 · 导出", "⇧⌘E",
                          "支持左右对照前文（⌥⌘\\）、每 10 分钟历史版本、码字冲刺倒计时，及一键导出网文 TXT/Word/PDF/EPUB。") {
                    dismiss(); DispatchQueue.main.async { app.activeSheet = .export }
                }
            }

            DisclosureGroup("常用快捷键速查（共 \(shortcuts.count) 组）", isExpanded: $showShortcuts) {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 5) {
                    ForEach(shortcuts, id: \.1) { s in
                        HStack(spacing: 8) {
                            Text(s.0).font(.caption.monospaced()).foregroundStyle(Color.accentColor).frame(width: 82, alignment: .leading)
                            Text(s.1).font(.caption)
                        }
                    }
                }.padding(.top, 4)
            }.font(.callout.weight(.medium))

            HStack {
                Text("随时可以从顶部「工具 → 功能上手指南」或菜单栏「帮助」再次打开。").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("开始写作") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width: 680)
    }

    private func guideCard(_ icon: String, _ title: String, _ key: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon).foregroundStyle(Color.accentColor)
                    Text(title).font(.callout.weight(.semibold))
                    Spacer()
                    Text(key).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1).background(Color.primary.opacity(0.06), in: Capsule())
                }
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(11).frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .hoverCard(cornerRadius: 11, hoverScale: 1.015)
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(SpringPressButtonStyle())
    }
}

/// 卷级故事板（卡片大纲墙，⌥⌘M）：一屏看全卷节奏、时间地点视角、梗概与伏笔，可直接编辑梗概与调章序
struct StoryBoardSheet: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var volumeFilter: UUID? = nil
    @State private var statusFilter: ChapterStatus? = nil
    @State private var query = ""

    private func statusColor(_ s: ChapterStatus) -> Color { switch s { case .draft: .secondary; case .revise: .orange; case .buffered: .blue; case .published: .green } }

    var body: some View {
        let grouped = ForeshadowGrouping.build(from: notes.data.codex)
        let vols = store.manifest.volumes.filter { volumeFilter == nil || volumeFilter == $0.id }
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("故事板 · 章节卡片墙").font(.headline)
                    Text("一屏总览每章的时间、地点、视角、梗概与伏笔；点卡片跳去写作，点左右箭头调整章序。").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TextField("搜章名/梗概/视角", text: $query).textFieldStyle(.roundedBorder).frame(width: 170)
                Picker("卷", selection: $volumeFilter) {
                    Text("全部卷").tag(UUID?.none)
                    ForEach(store.manifest.volumes) { Text($0.title).tag(UUID?.some($0.id)) }
                }.labelsHidden().frame(width: 120)
                Picker("状态", selection: $statusFilter) {
                    Text("全部状态").tag(ChapterStatus?.none)
                    ForEach(ChapterStatus.allCases) { Text($0.label).tag(ChapterStatus?.some($0)) }
                }.labelsHidden().frame(width: 96)
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(vols) { v in
                        let chs = v.chapters.filter { ch in
                            let st = ch.status ?? .draft
                            let okStatus = statusFilter == nil || statusFilter == st
                            let syn = notes.data.synopses[ch.id] ?? ""
                            let okQuery = query.isEmpty || ch.title.localizedCaseInsensitiveContains(query) || syn.localizedCaseInsensitiveContains(query)
                                || (ch.pov ?? "").localizedCaseInsensitiveContains(query) || (ch.storyPlace ?? "").localizedCaseInsensitiveContains(query)
                            return okStatus && okQuery
                        }
                        if !chs.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(v.title).font(.headline)
                                    Text("\(chs.count) 章").font(.caption).foregroundStyle(.secondary)
                                    if let vo = notes.data.volumeOutlines?[v.id], !vo.isEmpty {
                                        Text("· " + vo.replacingOccurrences(of: "\n", with: " ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Button("+ 在此卷新章") { let id = store.addChapter(inVolume: v.id); store.renamingID = nil; store.selectedChapterID = id }.controlSize(.small)
                                }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 12)], spacing: 12) {
                                    ForEach(Array(chs.enumerated()), id: \.element.id) { idx, ch in
                                        chapterCard(ch, in: v, index: idx, total: chs.count, grouped: grouped)
                                    }
                                }
                                .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: chs.map(\.id))
                            }
                        }
                    }
                }.padding(16)
            }
        }.frame(minWidth: 940, minHeight: 620)
    }

    private func chapterCard(_ ch: ChapterMeta, in vol: Volume, index: Int, total: Int, grouped: ForeshadowGrouping) -> some View {
        let st = ch.status ?? .draft, words = store.stats.counts[ch.id] ?? 0
        let isCur = store.selectedChapterID == ch.id
        let planted = grouped.planted[ch.id] ?? [], prog = grouped.progressed[ch.id] ?? [], res = grouped.resolved[ch.id] ?? []
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Circle().fill(statusColor(st)).frame(width: 7, height: 7)
                Text(ch.title).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer()
                Text("\(words)字").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            let meta = [ch.storyTime, ch.storyPlace, ch.pov.map { "视角:\($0)" }].compactMap { $0 }.filter { !$0.isEmpty }
            if !meta.isEmpty {
                Text(meta.joined(separator: " · ")).font(.caption2).foregroundStyle(Color.accentColor).lineLimit(1)
            }
            TextField("点此写本章一句梗概…", text: notes.synopsisBinding(ch.id), axis: .vertical)
                .textFieldStyle(.plain).font(.caption).foregroundStyle(.secondary).lineLimit(2...4)
            if !planted.isEmpty || !prog.isEmpty || !res.isEmpty {
                HStack(spacing: 4) {
                    if !planted.isEmpty { Text("埋\(planted.count)").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background(Color.orange.opacity(0.18), in: Capsule()) }
                    if !prog.isEmpty { Text("推\(prog.count)").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background(Color.blue.opacity(0.18), in: Capsule()) }
                    if !res.isEmpty { Text("收\(res.count)").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background(Color.green.opacity(0.18), in: Capsule()) }
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Menu(st.label) {
                    ForEach(ChapterStatus.allCases) { s in Button(s.label) { store.setStatus(ch.id, s) } }
                }.menuStyle(.borderlessButton).fixedSize().font(.caption2)
                Spacer()
                if query.isEmpty && statusFilter == nil {
                    Button {
                        withAnimation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion)) {
                            store.insertChapter(ch.id, intoVolume: vol.id, at: max(0, index - 1))
                        }
                    } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.borderless).font(.caption2).disabled(index == 0).help("向前移一章")
                    Button {
                        withAnimation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion)) {
                            store.insertChapter(ch.id, intoVolume: vol.id, at: min(vol.chapters.count, index + 2))
                        }
                    } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.borderless).font(.caption2).disabled(index + 1 >= total).help("向后移一章")
                }
                Button("去写") { store.selectedChapterID = ch.id; dismiss() }.controlSize(.mini)
            }
        }
        .padding(10).frame(minHeight: 142, alignment: .topLeading)
        .hoverCard(cornerRadius: 10, highlighted: isCur, hoverScale: 1.015)
    }
}

/// 全书联动改名弹窗（正文 + 设定库 + [[互链]] + 大纲/梗概 + 关系备注同步替换）
struct EntityRenameSheet: View {
    @ObservedObject var store: BookStore
    var initialOld: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var oldName = ""
    @State private var newName = ""
    @State private var preview = BookStore.EntityRenameReport()
    @State private var resultText = ""

    private var quickPicks: [String] { store.notes.data.codex.map(\.name).filter { !$0.isEmpty }.prefix(12).map { $0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("全书联动改名").font(.headline)
            Text("一次性把人物、势力、地点或功法名在「全部正文 + 设定库 + [[互链]] + 大纲/梗概 + 关系备注」里同步替换，修改前每章自动留历史版本。").font(.callout).foregroundStyle(.secondary)
            if !quickPicks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("快捷选：").font(.caption).foregroundStyle(.secondary)
                        ForEach(quickPicks, id: \.self) { name in
                            Button(name) { oldName = name; updatePreview() }.controlSize(.small)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                TextField("原名字（如：林远）", text: $oldName).textFieldStyle(.roundedBorder).onChange(of: oldName) { _ in updatePreview() }
                Image(systemName: "arrow.right").foregroundStyle(.secondary)
                TextField("改成新名字（如：沈砚）", text: $newName).textFieldStyle(.roundedBorder)
            }
            if !oldName.trimmingCharacters(in: .whitespaces).isEmpty {
                HStack(spacing: 12) {
                    Label("正文 \(preview.bodyHits) 处", systemImage: "doc.text")
                    Label("设定库 \(preview.codexHits) 处", systemImage: "person.2")
                    Label("大纲/梗概 \(preview.noteHits) 处", systemImage: "list.bullet")
                    Label("关系备注 \(preview.relationHits) 处", systemImage: "point.3.connected.trianglepath.dotted")
                }.font(.caption).foregroundStyle(preview.total > 0 ? Color.accentColor : Color.secondary)
            }
            if !resultText.isEmpty { Text(resultText).font(.callout).foregroundStyle(.green) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("全部同步改名") {
                    let rep = store.renameEntity(from: oldName, to: newName, dryRun: false)
                    resultText = "已完成！共更新 \(rep.total) 处（正文 \(rep.bodyHits) · 设定 \(rep.codexHits) · 大纲 \(rep.noteHits) · 关系 \(rep.relationHits)）。"
                    oldName = newName; updatePreview()
                }.keyboardShortcut(.defaultAction).disabled(oldName.trimmingCharacters(in: .whitespaces).isEmpty || newName.trimmingCharacters(in: .whitespaces).isEmpty || oldName == newName || preview.total == 0)
            }
        }
        .padding(20).frame(width: 540)
        .onAppear { if !initialOld.isEmpty { oldName = initialOld; updatePreview() } }
    }

    private func updatePreview() {
        preview = store.renameEntity(from: oldName, to: newName.isEmpty ? oldName + "_tmp" : newName, dryRun: true)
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
