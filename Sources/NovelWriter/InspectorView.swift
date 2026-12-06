import SwiftUI

/// 右侧资料栏：设定库 / 大纲与伏笔线 / 字数统计
struct InspectorView: View {
    /// 不订阅整个 store：切章时资料栏只有真正用到当前章节的面板（大纲）才刷新
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @AppStorage(Pref.inspectorTab) private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("设定库").tag(0)
                Text("大纲").tag(1)
                Text("统计").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            Divider()
            switch tab {
            case 0: CodexPanel(store: store, notes: notes, people: store.people)
            case 1: OutlinePanel(store: store, notes: notes)
            default: StatsPanel(stats: store.stats)
            }
        }
        .frame(minWidth: 260, idealWidth: 300, maxWidth: 420)
        .background(.background)
    }
}

// MARK: - 设定库

private struct CodexPanel: View {
    /// 不订阅 store，切章不重画设定库；“本章”模式靠下面的 onReceive 跟着切章刷新
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @ObservedObject var people: PeopleScanner
    @State private var kind: CodexKind = .character
    @AppStorage("codexPeopleCollapsed") private var peopleCollapsed = false
    @State private var showAllPeople = false
    @State private var query = ""
    @State private var selected: UUID?
    /// “本章”：只看当前章节里出现过名字的条目
    @State private var inChapter = false
    @State private var chapterText = ""

    private var filtered: [CodexEntry] {
        notes.data.codex.filter { e in
            let matchesQuery = query.isEmpty || e.name.localizedCaseInsensitiveContains(query)
                || (e.aliases ?? "").localizedCaseInsensitiveContains(query)
                || e.detail.localizedCaseInsensitiveContains(query)
            if inChapter {
                return matchesQuery && CodexMentions.appears(e, in: chapterText)
            }
            return e.kind == kind && matchesQuery
        }
    }

    private func refreshChapterText(_ chapterID: UUID?? = nil) {
        // Published 在赋值前发出新值，所以切章时用传进来的新章节
        let current = chapterID ?? store.selectedChapterID
        guard inChapter, let id = current else { chapterText = ""; return }
        store.flushHandler?()
        chapterText = store.readChapter(id)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Button { inChapter = true; selected = nil; refreshChapterText() } label: {
                    Text("本章")
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(inChapter ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .help("本章正文里出现过的人物、地点、伏笔")
                ForEach(CodexKind.allCases) { k in
                    Button { kind = k; inChapter = false; selected = nil } label: {
                        HStack(spacing: 2) {
                            Text(k.label)
                            if k == .character && pendingCount > 0 {
                                Text("\(pendingCount)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .lineLimit(1)
                        .fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(!inChapter && kind == k ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(k == .character && pendingCount > 0
                          ? "人物（\(notes.data.codex.filter { $0.kind == k }.count) 条，另有 \(pendingCount) 个正文里识别出的名字待确认）"
                          : "\(k.label)（\(notes.data.codex.filter { $0.kind == k }.count) 条）")
                }
                Spacer()
                Button { add() } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("新增\(kind.label)")
                    .accessibilityLabel("新增\(kind.label)")
            }
            .padding(.horizontal, 10).padding(.top, 8)
            TextField(inChapter ? "搜索本章出现的条目" : "搜索\(kind.label)", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(10)

            if let id = selected, notes.data.codex.contains(where: { $0.id == id }) {
                CodexEditor(store: store, notes: notes, entry: entryBinding(id)) { selected = nil }
            } else if filtered.isEmpty && !showPeopleSection {
                Spacer()
                Text(inChapter ? "本章还没有出现设定库里的名字" :
                        (query.isEmpty ? (kind == .character && people.scanning ? "正在识别正文里的人物…" : "还没有\(kind.label)，点右上角 + 新增")
                         : "没有匹配的条目"))
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
            } else {
                List {
                    if showPeopleSection {
                        peopleSection(pendingPeople.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) })
                        if !filtered.isEmpty {
                            Section("已建人物（\(filtered.count)）") { ForEach(filtered) { e in entryRow(e) } }
                        }
                    } else {
                        ForEach(filtered) { e in entryRow(e) }
                    }
                }
                .listStyle(.plain)
            }
        }
        .onAppear { refreshChapterText(); reveal(); people.activate() }
        .onReceive(notes.$revealEntryID.dropFirst()) { _ in DispatchQueue.main.async { reveal() } }
        .onReceive(people.$revealToken.dropFirst()) { _ in
            inChapter = false; kind = .character; selected = nil; query = ""; peopleCollapsed = false
        }
        .onReceive(store.$selectedChapterID.dropFirst()) { id in if inChapter { refreshChapterText(.some(id)) } }
        .onReceive(store.$reloadToken.dropFirst()) { _ in if inChapter { DispatchQueue.main.async { refreshChapterText() } } }
    }

    // MARK: 正文里识别出的人物

    private var pendingPeople: [PersonCandidate] {
        PeopleScanner.pending(people.candidates, codex: notes.data.codex, ignored: notes.data.ignoredNames ?? [])
    }

    private var pendingCount: Int { people.ready ? pendingPeople.count : 0 }

    private var showPeopleSection: Bool {
        guard !inChapter, kind == .character, people.ready else { return false }
        return !pendingPeople.isEmpty || !(notes.data.ignoredNames ?? []).isEmpty
    }

    @ViewBuilder
    private func peopleSection(_ list: [PersonCandidate]) -> some View {
        let limit = 6
        Section {
            if !peopleCollapsed {
                if list.isEmpty {
                    Text(query.isEmpty ? "没有新的人物了" : "没有匹配的人物")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(showAllPeople ? list : Array(list.prefix(limit))) { c in candidateRow(c) }
                if list.count > limit {
                    Button(showAllPeople ? "收起" : "再显示 \(list.count - limit) 个") { showAllPeople.toggle() }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
        } header: {
            HStack(spacing: 6) {
                Button { peopleCollapsed.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: peopleCollapsed ? "chevron.right" : "chevron.down").font(.caption2)
                        Text("正文里识别出的人物（\(list.count)）")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("按姓氏、称呼和“某某说/道”自动找出的名字，按出现次数排序。点“加入”收进设定库，点 × 忽略")
                if people.scanning { ProgressView().controlSize(.mini) }
                Spacer()
                let ignored = notes.data.ignoredNames ?? []
                if !ignored.isEmpty {
                    Menu("已忽略 \(ignored.count)") {
                        ForEach(ignored, id: \.self) { name in
                            Button("恢复“\(name)”") { unignore(name) }
                        }
                        Divider()
                        Button("全部恢复") { notes.data.ignoredNames = nil; notes.scheduleSave() }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .font(.caption)
                }
            }
        }
    }

    private func candidateRow(_ c: PersonCandidate) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.body.weight(.medium))
                Text("\(c.count) 次 · \(c.chapterCount) 章 · 首次 \(c.firstChapterTitle)")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("加入") { addPerson(c, as: .character) }
                .buttonStyle(.borderless)
                .help("加入设定库的人物")
            Button { ignore(c.name) } label: { Image(systemName: "xmark").font(.caption) }
                .buttonStyle(.borderless)
                .help("不是人物，以后不再提示")
                .accessibilityLabel("忽略\(c.name)")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { jump(c) }
        .help("首次出场：\(c.context)\n点一下跳过去")
        .contextMenu {
            Button("加入为人物") { addPerson(c, as: .character) }
            Button("加入为地点") { addPerson(c, as: .place) }
            Button("加入为其他") { addPerson(c, as: .other) }
            let chars = notes.data.codex.filter { $0.kind == .character && !$0.name.isEmpty }
            if !chars.isEmpty {
                Menu("作为别名加到") {
                    ForEach(chars) { e in Button(e.name) { addAlias(c.name, to: e.id) } }
                }
            }
            Divider()
            Button("跳到首次出场") { jump(c) }
            Button("忽略") { ignore(c.name) }
        }
    }

    private func addPerson(_ c: PersonCandidate, as k: CodexKind) {
        notes.data.codex.append(CodexEntry(kind: k, name: c.name))
        notes.scheduleSave()
    }

    private func addAlias(_ name: String, to id: UUID) {
        update(id) { x in
            let cur = (x.aliases ?? "").trimmingCharacters(in: .whitespaces)
            x.aliases = cur.isEmpty ? name : cur + "、" + name
        }
    }

    private func ignore(_ name: String) {
        var list = notes.data.ignoredNames ?? []
        if !list.contains(name) { list.append(name) }
        notes.data.ignoredNames = list
        notes.scheduleSave()
    }

    private func unignore(_ name: String) {
        let list = (notes.data.ignoredNames ?? []).filter { $0 != name }
        notes.data.ignoredNames = list.isEmpty ? nil : list
        notes.scheduleSave()
    }

    private func jump(_ c: PersonCandidate) {
        store.jump(to: BookStore.SearchHit(chapterID: c.firstChapterID, chapterTitle: c.firstChapterTitle,
                                           range: c.firstRange, context: c.context))
    }

    private func entryRow(_ e: CodexEntry) -> some View {
        Button { selected = e.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(e.name.isEmpty ? "（未命名）" : e.name).font(.body.weight(.medium))
                    if e.kind == .foreshadow {
                        Text(e.resolved ? "已回收" : "未回收")
                            .font(.caption2)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background((e.resolved ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                    }
                }
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty {
                    Text("又名 " + a).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if !e.detail.isEmpty {
                    Text(e.detail).font(.callout).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .contextMenu { rowMenu(e) }
    }

    private func entryBinding(_ id: UUID) -> Binding<CodexEntry> {
        let fallback = CodexEntry(kind: kind, name: "")
        return Binding(
            get: { notes.data.codex.first { $0.id == id } ?? fallback },
            set: { v in
                if let i = notes.data.codex.firstIndex(where: { $0.id == id }) { notes.data.codex[i] = v }
            })
    }

    private func reveal() {
        guard let id = notes.revealEntryID else { return }
        notes.revealEntryID = nil
        guard let e = notes.data.codex.first(where: { $0.id == id }) else { return }
        inChapter = false
        kind = e.kind
        query = ""
        selected = id
    }

    @ViewBuilder
    private func rowMenu(_ e: CodexEntry) -> some View {
        Button("编辑") { selected = e.id }
        if e.kind == .foreshadow {
            Button(e.resolved ? "标为未回收" : "标为已回收（本章）") {
                update(e.id) { x in
                    x.resolved.toggle()
                    if x.resolved, x.resolvedChapter == nil { x.resolvedChapter = store.selectedChapterID }
                }
            }
        }
        Menu("移到") {
            ForEach(CodexKind.allCases.filter { $0 != e.kind }) { k in
                Button(k.label) { update(e.id) { $0.kind = k } }
            }
        }
        Divider()
        Button("删除", role: .destructive) {
            notes.data.codex.removeAll { $0.id == e.id }
            notes.scheduleSave()
        }
    }

    private func update(_ id: UUID, _ change: (inout CodexEntry) -> Void) {
        guard let i = notes.data.codex.firstIndex(where: { $0.id == id }) else { return }
        change(&notes.data.codex[i])
        notes.scheduleSave()
    }

    private func add() {
        inChapter = false
        var e = CodexEntry(kind: kind, name: "")
        if kind == .foreshadow { e.plantedChapter = store.selectedChapterID }
        notes.data.codex.append(e)
        notes.scheduleSave()
        query = ""
        selected = e.id
    }
}

private struct CodexEditor: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @Binding var entry: CodexEntry
    let close: () -> Void
    @State private var confirmDelete = false
    @State private var mentions: [CodexMention]?
    @AppStorage("codexShowMentions") private var showMentions = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { close() } label: { Label("返回", systemImage: "chevron.left") }
                    .buttonStyle(.borderless)
                Spacer()
                Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("删除这个条目")
                    .accessibilityLabel("删除这个条目")
            }
            TextField("名称", text: $entry.name)
                .textFieldStyle(.roundedBorder)
                .font(.title3)
            TextField("别名、外号（逗号或空格分隔）", text: Binding(
                get: { entry.aliases ?? "" },
                set: { entry.aliases = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.roundedBorder)
                .help("“本章”筛选和出场统计也会按别名找")
            if entry.kind == .foreshadow {
                Toggle("已回收", isOn: $entry.resolved)
                chapterPicker("埋下于", selection: $entry.plantedChapter)
                chapterPicker("回收于", selection: $entry.resolvedChapter)
            }
            Text(entry.kind == .character ? "外貌、性格、经历、关系…" : "描述")
                .font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $entry.detail)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(4)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
            mentionsSection
        }
        .padding(10)
        .onChange(of: entry) { _ in notes.scheduleSave() }
        .task(id: CodexMentions.names(of: entry)) { await loadMentions() }
        .confirmationDialog("删除这个条目？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                let id = entry.id
                close()
                notes.data.codex.removeAll { $0.id == id }
                notes.scheduleSave()
            }
        }
    }

    @ViewBuilder
    private var mentionsSection: some View {
        DisclosureGroup(isExpanded: $showMentions) {
            if let mentions {
                if mentions.isEmpty {
                    Text(CodexMentions.names(of: entry).isEmpty ? "先填名称" : "正文里还没出现过")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(mentions) { m in
                                Button { jump(m) } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        HStack {
                                            Text(m.chapterTitle).font(.callout)
                                            Spacer()
                                            Text("\(m.count) 次").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        }
                                        Text(m.context).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("跳到这一章第一次出现的位置")
                            }
                        }
                    }
                    .frame(maxHeight: 150)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        } label: {
            Text(mentionsTitle).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var mentionsTitle: String {
        guard let mentions else { return "出场章节" }
        if mentions.isEmpty { return "出场章节：无" }
        let total = mentions.reduce(0) { $0 + $1.count }
        let first = mentions[0].chapterTitle
        return "出场 \(mentions.count) 章、共 \(total) 次 · 首次在 \(first)"
    }

    @MainActor private func loadMentions() async {
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !Task.isCancelled else { return }
        let names = CodexMentions.names(of: entry)
        guard !names.isEmpty else { mentions = []; return }
        store.flushHandler?()
        store.drainIO()
        let files = store.allChapters.map { (id: $0.id, title: $0.title, url: store.chapterURL($0.id)) }
        // 读文件和查找都在后台做，几十万字也不卡打字
        let result = await Task.detached(priority: .utility) {
            let sources = files.map { f in
                ChapterSource(id: f.id, title: f.title,
                              text: String(decoding: (try? Data(contentsOf: f.url)) ?? Data(), as: UTF8.self))
            }
            return CodexMentions.find(names: names, in: sources)
        }.value
        guard !Task.isCancelled else { return }
        mentions = result
    }

    private func jump(_ m: CodexMention) {
        store.jump(to: BookStore.SearchHit(chapterID: m.chapterID, chapterTitle: m.chapterTitle,
                                           range: m.firstRange, context: m.context))
    }

    private func chapterPicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("未指定").tag(UUID?.none)
            ForEach(store.manifest.volumes) { v in
                Section(v.title) {
                    ForEach(v.chapters) { c in Text(c.title).tag(UUID?.some(c.id)) }
                }
            }
        }
    }
}

// MARK: - 大纲与伏笔线

private struct OutlinePanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @State private var mode = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("本章梗概").tag(0)
                Text("全书大纲").tag(1)
                Text("伏笔线").tag(2)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 10).padding(.top, 8)

            switch mode {
            case 0:
                if let id = store.selectedChapterID, let ch = store.chapter(id) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ch.title).font(.headline)
                        TextEditor(text: notes.synopsisBinding(id))
                            .scrollContentBackground(.hidden)
                            .padding(4)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        Text("写这一章要发生什么、要埋/收哪些伏笔。").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                } else {
                    Spacer(); Text("未选择章节").foregroundStyle(.secondary); Spacer()
                }
            case 1:
                TextEditor(text: Binding(get: { notes.data.outline },
                                         set: { notes.data.outline = $0; notes.scheduleSave() }))
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    .padding(10)
            default:
                ForeshadowLine(store: store, notes: notes)
            }
        }
    }
}

/// 按章节顺序列出梗概和伏笔的埋/收，一眼看清哪些伏笔还没收
private struct ForeshadowLine: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore

    var body: some View {
        let foreshadows = notes.data.codex.filter { $0.kind == .foreshadow }
        let open = foreshadows.filter { !$0.resolved }
        List {
            if !open.isEmpty {
                Section("未回收（\(open.count)）") {
                    ForEach(open) { f in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name.isEmpty ? "（未命名）" : f.name)
                            if let p = f.plantedChapter, let ch = store.chapter(p) {
                                Text("埋于 \(ch.title)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { if let p = f.plantedChapter { store.selectedChapterID = p } }
                        .help(f.plantedChapter == nil ? "还没指定埋下的章节" : "点一下跳到埋下的那一章")
                    }
                }
            }
            ForEach(store.manifest.volumes) { v in
                Section(v.title) {
                    ForEach(v.chapters) { ch in
                        let planted = foreshadows.filter { $0.plantedChapter == ch.id }
                        let resolved = foreshadows.filter { $0.resolvedChapter == ch.id }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(ch.title).font(.body.weight(.medium))
                            if let s = notes.data.synopses[ch.id], !s.isEmpty {
                                Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                            }
                            ForEach(planted) { f in
                                Label(f.name, systemImage: "leaf").font(.caption).foregroundStyle(.orange)
                            }
                            ForEach(resolved) { f in
                                Label(f.name, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { store.selectedChapterID = ch.id }
                    }
                }
            }
        }
        .listStyle(.plain)
    }
}

// MARK: - 统计

private struct StatsPanel: View {
    @ObservedObject var stats: StatsStore
    @AppStorage(Pref.dailyGoal) private var goal = 3000

    var body: some View {
        let days = stats.recentDays(14)
        let maxV = max(goal, days.map(\.1).max() ?? 1, 1)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                statRow("今日", stats.today, sub: "目标 \(goal)")
                ProgressView(value: min(1, Double(max(0, stats.today)) / Double(max(goal, 1))))
                if stats.todaySeconds >= 60 {
                    let minutes = Int(stats.todaySeconds / 60)
                    let speed = Int(Double(max(0, stats.today)) / (stats.todaySeconds / 3600))
                    HStack {
                        Text("今日写作").foregroundStyle(.secondary)
                        Spacer()
                        Text(minutes >= 60 ? "\(minutes / 60) 小时 \(minutes % 60) 分" : "\(minutes) 分钟")
                        Text("约 \(speed.formatted()) 字/小时").font(.caption).foregroundStyle(.secondary)
                    }
                }
                statRow("本章", stats.currentChapter, sub: nil)
                statRow("全书", stats.total, sub: nil)
                Stepper(value: $goal, in: 500...30000, step: 500) {
                    Text("每日目标 \(goal) 字")
                }
                Text("近 14 天").font(.headline).padding(.top, 6)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days, id: \.0) { d in
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(d.1 >= goal ? Color.green.opacity(0.7) : Color.accentColor.opacity(0.55))
                                .frame(height: max(2, CGFloat(max(0, d.1)) / CGFloat(maxV) * 90))
                            Text(String(d.0.suffix(2))).font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        .help("\(d.0)：\(d.1) 字")
                    }
                }
                .frame(height: 110, alignment: .bottom)
                Text("字数按不计空格、计标点的网文口径统计。").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    private func statRow(_ title: String, _ value: Int, sub: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value.formatted()).font(.title3.monospacedDigit())
            if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
