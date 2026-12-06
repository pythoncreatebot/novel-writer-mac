import SwiftUI

/// 右侧资料栏：设定库 / 大纲与时间线 / 关系图 / 字数统计
struct InspectorView: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    var onExpandGraph: () -> Void = {}
    @AppStorage(Pref.inspectorTab) private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("设定库").tag(0)
                Text("大纲").tag(1)
                Text("关系图").tag(2)
                Text("统计").tag(3)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(10)
            Divider()
            switch tab {
            case 0: CodexPanel(store: store, notes: notes, people: store.people)
            case 1: OutlinePanel(store: store, notes: notes)
            case 2: RelationInspectorPanel(store: store, notes: notes, onExpand: onExpandGraph)
            default: StatsPanel(store: store, stats: store.stats)
            }
        }
        .frame(minWidth: 270, idealWidth: 310, maxWidth: 440)
        .background(.background)
    }
}

// MARK: - 设定库（标签分组、状态演变、久未出场提醒、[[条目互链]]、多节点伏笔）

private struct CodexPanel: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @ObservedObject var people: PeopleScanner
    @State private var kind: CodexKind = .character
    @AppStorage("codexPeopleCollapsed") private var peopleCollapsed = false
    @State private var showAllPeople = false
    @State private var query = ""
    @State private var selectedTag: String?
    @State private var selected: UUID?
    @State private var inChapter = false
    @State private var chapterText = ""

    private var allTags: [String] {
        var s = Set<String>()
        for e in notes.data.codex where inChapter || e.kind == kind {
            for t in (e.tags ?? []) where !t.isEmpty { s.insert(t) }
        }
        return s.sorted()
    }

    private var filtered: [CodexEntry] {
        notes.data.codex.filter { e in
            let matchesQuery = query.isEmpty || e.name.localizedCaseInsensitiveContains(query)
                || (e.aliases ?? "").localizedCaseInsensitiveContains(query)
                || e.detail.localizedCaseInsensitiveContains(query)
                || (e.tags ?? []).contains { $0.localizedCaseInsensitiveContains(query) }
            let matchesTag = selectedTag == nil || (e.tags ?? []).contains(selectedTag!)
            guard matchesQuery && matchesTag else { return false }
            return inChapter ? CodexMentions.appears(e, in: chapterText) : e.kind == kind
        }
    }

    private func refreshChapterText(_ chapterID: UUID?? = nil) {
        let current = chapterID ?? store.selectedChapterID
        guard inChapter, let id = current else { chapterText = ""; return }
        store.flushHandler?()
        chapterText = store.readChapter(id)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Button { inChapter = true; selected = nil; selectedTag = nil; refreshChapterText() } label: {
                            Text("本章").font(.callout)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(inChapter ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("本章正文里出现过的人物、势力、地点、伏笔")
                        ForEach(CodexKind.allCases) { k in
                            Button { kind = k; inChapter = false; selected = nil; selectedTag = nil } label: {
                                HStack(spacing: 2) {
                                    Text(k.label).font(.callout)
                                    if k == .character && pendingCount > 0 {
                                        Text("\(pendingCount)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                }
                                .lineLimit(1).fixedSize()
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(!inChapter && kind == k ? Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Button { add() } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless)
                    .help("新增\(kind.label)")
                    .accessibilityLabel("新增\(kind.label)")
            }
            .padding(.horizontal, 10).padding(.top, 8)

            TextField(inChapter ? "搜索本章出现的条目" : "搜索\(kind.label)或标签", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 10).padding(.vertical, 8)

            if selected == nil && !allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        tagChip(nil, "全部")
                        ForEach(allTags, id: \.self) { t in tagChip(t, t) }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 6)
                }
            }

            if let id = selected, notes.data.codex.contains(where: { $0.id == id }) {
                CodexEditor(store: store, notes: notes, entry: entryBinding(id),
                            openEntry: { targetID in selected = targetID }) { selected = nil }
            } else if filtered.isEmpty && !showPeopleSection {
                Spacer()
                Text(inChapter ? "本章还没有出现设定库里的名字" :
                        (query.isEmpty && selectedTag == nil ? (kind == .character && people.scanning ? "正在识别正文里的人物…" : "还没有\(kind.label)，点右上角 + 新增")
                         : "没有匹配的条目"))
                    .foregroundStyle(.secondary).font(.callout)
                Spacer()
            } else {
                List {
                    if showPeopleSection && selectedTag == nil {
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
            inChapter = false; kind = .character; selected = nil; selectedTag = nil; query = ""; peopleCollapsed = false
        }
        .onReceive(store.$selectedChapterID.dropFirst()) { id in if inChapter { refreshChapterText(.some(id)) } }
        .onReceive(store.$reloadToken.dropFirst()) { _ in if inChapter { DispatchQueue.main.async { refreshChapterText() } } }
    }

    private func tagChip(_ tag: String?, _ title: String) -> some View {
        let on = selectedTag == tag
        return Button { selectedTag = tag } label: {
            Text(title).font(.caption)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(on ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06), in: Capsule())
        }
        .buttonStyle(.plain)
    }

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
                    Text(query.isEmpty ? "没有新的人物了" : "没有匹配的人物").font(.caption).foregroundStyle(.secondary)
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
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if people.scanning { ProgressView().controlSize(.mini) }
                Spacer()
                let ignored = notes.data.ignoredNames ?? []
                if !ignored.isEmpty {
                    Menu("已忽略 \(ignored.count)") {
                        ForEach(ignored, id: \.self) { name in Button("恢复“\(name)”") { unignore(name) } }
                        Divider()
                        Button("全部恢复") { notes.data.ignoredNames = nil; notes.scheduleSave() }
                    }
                    .menuStyle(.borderlessButton).fixedSize().font(.caption)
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
            Button("加入") { addPerson(c, as: .character) }.buttonStyle(.borderless)
            Button { ignore(c.name) } label: { Image(systemName: "xmark").font(.caption) }
                .buttonStyle(.borderless).accessibilityLabel("忽略\(c.name)")
        }
        .padding(.vertical, 2).contentShape(Rectangle())
        .onTapGesture { jump(c) }
        .help("首次出场：\(c.context)\n点一下跳过去")
        .contextMenu {
            Button("加入为人物") { addPerson(c, as: .character) }
            Button("加入为地点") { addPerson(c, as: .place) }
            Button("加入为其他") { addPerson(c, as: .other) }
            let chars = notes.data.codex.filter { $0.kind == .character && !$0.name.isEmpty }
            if !chars.isEmpty {
                Menu("作为别名加到") { ForEach(chars) { e in Button(e.name) { addAlias(c.name, to: e.id) } } }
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
                HStack(spacing: 5) {
                    Text(e.name.isEmpty ? "（未命名）" : e.name).font(.body.weight(.medium))
                    if e.kind == .foreshadow {
                        Text(e.resolved ? "已回收" : "未回收")
                            .font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .background((e.resolved ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                    } else if let st = e.status, st != .active {
                        Text(st.label)
                            .font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .background((st == .deceased ? Color.red : Color.secondary).opacity(0.18), in: Capsule())
                    }
                }
                if let tags = e.tags, !tags.isEmpty {
                    Text(tags.map { "#\($0)" }.joined(separator: " ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty {
                    Text("又名 " + a).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                if !e.detail.isEmpty {
                    Text(e.detail).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.vertical, 2)
        .contextMenu { rowMenu(e) }
    }

    private func entryBinding(_ id: UUID) -> Binding<CodexEntry> {
        let fallback = CodexEntry(kind: kind, name: "")
        return Binding(
            get: { notes.data.codex.first { $0.id == id } ?? fallback },
            set: { v in if let i = notes.data.codex.firstIndex(where: { $0.id == id }) { notes.data.codex[i] = v } })
    }

    private func reveal() {
        guard let id = notes.revealEntryID else { return }
        notes.revealEntryID = nil
        guard let e = notes.data.codex.first(where: { $0.id == id }) else { return }
        inChapter = false; kind = e.kind; query = ""; selectedTag = nil; selected = id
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
            notes.deleteCodexEntry(e.id)
            store.pruneGraphPositions(validIDs: Set(notes.data.codex.map(\.id)))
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
        query = ""; selectedTag = nil; selected = e.id
    }
}

private struct CodexEditor: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @Binding var entry: CodexEntry
    let openEntry: (UUID) -> Void
    let close: () -> Void
    @State private var confirmDelete = false
    @State private var mentions: [CodexMention]?
    @State private var newEventNote = ""
    @State private var showAddRelation = false
    @AppStorage("codexShowMentions") private var showMentions = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button { close() } label: { Label("返回", systemImage: "chevron.left") }.buttonStyle(.borderless)
                    Spacer()
                    Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless).accessibilityLabel("删除这个条目")
                }
                TextField("名称", text: $entry.name).textFieldStyle(.roundedBorder).font(.title3)
                TextField("别名、外号（逗号或空格分隔）", text: Binding(
                    get: { entry.aliases ?? "" },
                    set: { entry.aliases = $0.isEmpty ? nil : $0 }))
                    .textFieldStyle(.roundedBorder)
                TextField("标签（如：主角团、反派、第一卷）", text: Binding(
                    get: { (entry.tags ?? []).joined(separator: "、") },
                    set: {
                        let sep = CharacterSet(charactersIn: ",，、;；/").union(.whitespaces)
                        let parts = $0.components(separatedBy: sep).filter { !$0.isEmpty }
                        entry.tags = parts.isEmpty ? nil : Array(Set(parts)).sorted()
                    }))
                    .textFieldStyle(.roundedBorder)

                if entry.kind != .foreshadow {
                    Picker("状态", selection: Binding(
                        get: { entry.status ?? .active },
                        set: { entry.status = $0 == .active ? nil : $0 })) {
                        ForEach(CodexStatus.allCases) { s in Text(s.label).tag(s) }
                    }
                    .pickerStyle(.segmented)
                } else {
                    Toggle("已回收", isOn: $entry.resolved)
                    chapterPicker("埋下于", selection: $entry.plantedChapter)
                    chapterPicker("回收于", selection: $entry.resolvedChapter)
                    progressChaptersSection
                }

                Text(entry.kind == .character ? "外貌、性格、关系…（支持 [[条目名]] 互链）" : "描述（支持 [[条目名]] 互链）")
                    .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $entry.detail)
                    .font(.body).frame(minHeight: 90)
                    .scrollContentBackground(.hidden).padding(4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))

                let linked = CodexMentions.links(in: entry.detail)
                if !linked.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(linked, id: \.self) { name in
                                if let target = notes.findEntry(named: name) {
                                    Button("→ \(target.name)") { openEntry(target.id) }
                                        .controlSize(.small)
                                } else {
                                    Button("+ 建「\(name)」") {
                                        let ne = CodexEntry(kind: .character, name: name)
                                        notes.data.codex.append(ne)
                                        notes.scheduleSave()
                                        openEntry(ne.id)
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                if entry.kind == .character || entry.kind == .faction {
                    relationsSection
                }
                eventsSection
                mentionsSection
            }
            .padding(10)
        }
        .onChange(of: entry) { _ in notes.scheduleSave() }
        .task(id: CodexMentions.names(of: entry)) { await loadMentions() }
        .sheet(isPresented: $showAddRelation) {
            RelationEditorSheet(store: store, notes: notes, initialFromID: entry.id)
        }
        .confirmationDialog("删除这个条目？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) {
                let id = entry.id; close()
                notes.deleteCodexEntry(id)
                store.pruneGraphPositions(validIDs: Set(notes.data.codex.map(\.id)))
            }
        }
    }

    @ViewBuilder
    private var relationsSection: some View {
        let rels = notes.relations(for: entry.id)
        let byID = Dictionary(notes.data.codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("人物/势力关系（\(rels.count)）").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("+ 加关系") { showAddRelation = true }
                    .buttonStyle(.borderless).font(.caption)
            }
            ForEach(rels) { r in
                let otherID = r.fromID == entry.id ? r.toID : r.fromID
                let otherName = byID[otherID]?.name ?? "?"
                let arrow = !r.directed ? "↔" : (r.fromID == entry.id ? "→" : "←")
                HStack(spacing: 4) {
                    Circle().fill(r.tone.color).frame(width: 6, height: 6)
                    Button("\(arrow) \(otherName)") { openEntry(otherID) }
                        .buttonStyle(.plain).font(.caption.weight(.medium))
                    Text(r.label).font(.caption2).foregroundStyle(r.tone.color)
                    Spacer()
                    Button { notes.removeRelation(r.id) } label: { Image(systemName: "xmark").font(.caption2) }
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder
    private var progressChaptersSection: some View {
        let list = entry.progressChapters ?? []
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("中间推进章（\(list.count)）").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let cur = store.selectedChapterID, !list.contains(cur) {
                    Button("+ 记本章") {
                        var arr = entry.progressChapters ?? []
                        arr.append(cur)
                        entry.progressChapters = arr
                    }
                    .buttonStyle(.borderless).font(.caption)
                }
            }
            ForEach(list, id: \.self) { cid in
                HStack {
                    Button(store.chapter(cid)?.title ?? "已删章节") { store.selectedChapterID = cid }
                        .buttonStyle(.plain).font(.caption)
                    Spacer()
                    Button {
                        let arr = (entry.progressChapters ?? []).filter { $0 != cid }
                        entry.progressChapters = arr.isEmpty ? nil : arr
                    } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder
    private var eventsSection: some View {
        let events = entry.events ?? []
        VStack(alignment: .leading, spacing: 4) {
            Text("阶段演变（\(events.count)）").font(.caption).foregroundStyle(.secondary)
            ForEach(events) { ev in
                HStack(alignment: .top, spacing: 4) {
                    if let cid = ev.chapterID, let ch = store.chapter(cid) {
                        Button(ch.title) { store.selectedChapterID = cid }
                            .buttonStyle(.borderless).font(.caption2).foregroundStyle(Color.accentColor)
                    }
                    Text(ev.note).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        let rest = (entry.events ?? []).filter { $0.id != ev.id }
                        entry.events = rest.isEmpty ? nil : rest
                    } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.borderless)
                }
            }
            HStack(spacing: 4) {
                TextField("记本章变更（如：突破金丹/断臂）", text: $newEventNote)
                    .textFieldStyle(.roundedBorder).font(.caption)
                    .onSubmit(addEvent)
                Button("记") { addEvent() }.controlSize(.small)
                    .disabled(newEventNote.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addEvent() {
        let t = newEventNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var arr = entry.events ?? []
        arr.append(CodexEvent(chapterID: store.selectedChapterID, note: t))
        entry.events = arr
        newEventNote = ""
    }

    @ViewBuilder
    private var mentionsSection: some View {
        DisclosureGroup(isExpanded: $showMentions) {
            if let mentions {
                if mentions.isEmpty {
                    Text(CodexMentions.names(of: entry).isEmpty ? "先填名称" : "正文里还没出现过")
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    if let gap = gapSinceLastMention(mentions) {
                        Text(gap).font(.caption).foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                    }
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
                        }
                    }
                }
            } else {
                ProgressView().controlSize(.small)
            }
        } label: {
            Text(mentionsTitle).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func gapSinceLastMention(_ list: [CodexMention]) -> String? {
        guard let last = list.last, let lastIdx = store.chapterOrder(last.chapterID) else { return nil }
        let total = store.allChapters.count
        let gap = total - 1 - lastIdx
        guard gap >= 10 else { return nil }
        return "上次出场：\(last.chapterTitle)（距最新章已有 \(gap) 章未出场）"
    }

    private var mentionsTitle: String {
        guard let mentions else { return "出场章节" }
        if mentions.isEmpty { return "出场章节：无" }
        let total = mentions.reduce(0) { $0 + $1.count }
        return "出场 \(mentions.count) 章、共 \(total) 次 · 首次 \(mentions[0].chapterTitle)"
    }

    @MainActor private func loadMentions() async {
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard !Task.isCancelled else { return }
        let names = CodexMentions.names(of: entry)
        guard !names.isEmpty else { mentions = []; return }
        let chapters = store.allChapters
        let texts = store.allChapterTexts()
        let result = await Task.detached(priority: .utility) {
            let sources = chapters.map { ChapterSource(id: $0.id, title: $0.title, text: texts[$0.id] ?? "") }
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

// MARK: - 三层大纲（本章 + 卷纲 + 总纲）与伏笔/时间线

private struct OutlinePanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @State private var mode = 0
    @State private var selectedVolumeID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $mode) {
                Text("本章").tag(0)
                Text("卷纲").tag(1)
                Text("总纲").tag(2)
                Text("伏笔/线").tag(3)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 10).padding(.top, 8)

            switch mode {
            case 0:
                if let id = store.selectedChapterID, let ch = store.chapter(id) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(ch.title).font(.headline).lineLimit(1)
                            Spacer()
                            Picker("", selection: Binding(
                                get: { ch.status ?? .draft },
                                set: { store.setStatus(id, $0) })) {
                                ForEach(ChapterStatus.allCases) { st in Text(st.label).tag(st) }
                            }
                            .labelsHidden().frame(width: 78)
                        }
                        HStack(spacing: 6) {
                            TextField("故事时间", text: Binding(
                                get: { ch.storyTime ?? "" },
                                set: { store.setChapterMeta(id, storyTime: $0, storyPlace: ch.storyPlace, pov: ch.pov) }))
                                .textFieldStyle(.roundedBorder).font(.caption)
                            TextField("地点", text: Binding(
                                get: { ch.storyPlace ?? "" },
                                set: { store.setChapterMeta(id, storyTime: ch.storyTime, storyPlace: $0, pov: ch.pov) }))
                                .textFieldStyle(.roundedBorder).font(.caption)
                            TextField("POV视角", text: Binding(
                                get: { ch.pov ?? "" },
                                set: { store.setChapterMeta(id, storyTime: ch.storyTime, storyPlace: ch.storyPlace, pov: $0) }))
                                .textFieldStyle(.roundedBorder).font(.caption)
                        }
                        TextEditor(text: notes.synopsisBinding(id))
                            .scrollContentBackground(.hidden).padding(4)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        Text("写这一章要发生什么、时间地点与 POV，方便几百章后核对不吃书。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                } else {
                    Spacer(); Text("未选择章节").foregroundStyle(.secondary); Spacer()
                }
            case 1:
                let curVolID = selectedVolumeID
                    ?? store.selectedChapterID.flatMap { store.volumeIndex(containing: $0) }.map { store.manifest.volumes[$0].id }
                    ?? store.manifest.volumes.first?.id
                if let vid = curVolID {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("选择卷", selection: Binding(get: { vid }, set: { selectedVolumeID = $0 })) {
                            ForEach(store.manifest.volumes) { v in Text(v.title).tag(v.id) }
                        }
                        .labelsHidden()
                        TextEditor(text: notes.volumeOutlineBinding(vid))
                            .scrollContentBackground(.hidden).padding(4)
                            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                        Text("本卷主线、起承转合、高潮与预计字数。").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                } else {
                    Spacer(); Text("还没有卷").foregroundStyle(.secondary); Spacer()
                }
            case 2:
                TextEditor(text: Binding(get: { notes.data.outline },
                                         set: { notes.data.outline = $0; notes.scheduleSave() }))
                    .scrollContentBackground(.hidden).padding(4)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    .padding(10)
            default:
                ForeshadowLine(store: store, notes: notes)
            }
        }
    }
}

/// 伏笔线 & 故事时间线：支持仅看未回收、按卷筛选、长跨度未收提醒、中间推进章与时间/POV 展示
private struct ForeshadowLine: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @State private var onlyUnresolved = false
    @State private var volumeFilter: UUID? = nil

    var body: some View {
        let foreshadows = notes.data.codex.filter { $0.kind == .foreshadow }
        let open = foreshadows.filter { !$0.resolved }
        let totalCount = store.allChapters.count
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Toggle("仅未收", isOn: $onlyUnresolved).font(.caption)
                Spacer()
                Picker("卷", selection: $volumeFilter) {
                    Text("全部卷").tag(UUID?.none)
                    ForEach(store.manifest.volumes) { v in Text(v.title).tag(UUID?.some(v.id)) }
                }
                .labelsHidden().controlSize(.small).frame(maxWidth: 130)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)

            List {
                if !open.isEmpty {
                    Section("未回收（\(open.count)）") {
                        ForEach(open) { f in
                            let gap = f.plantedChapter.flatMap { store.chapterOrder($0) }.map { totalCount - 1 - $0 }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(f.name.isEmpty ? "（未命名）" : f.name)
                                    Spacer()
                                    if let gap, gap >= 30 {
                                        Text("已埋 \(gap) 章").font(.caption2).foregroundStyle(.orange)
                                    }
                                }
                                if let p = f.plantedChapter, let ch = store.chapter(p) {
                                    let prog = (f.progressChapters ?? []).count
                                    Text("埋于 \(ch.title)" + (prog > 0 ? " · 推进 \(prog) 处" : ""))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            .onTapGesture { if let p = f.plantedChapter { store.selectedChapterID = p } }
                            .contextMenu {
                                if let p = f.plantedChapter {
                                    Button("在参考栏打开埋下章") { store.referenceChapterID = p }
                                }
                            }
                        }
                    }
                }
                if !onlyUnresolved {
                    ForEach(store.manifest.volumes.filter { volumeFilter == nil || volumeFilter == $0.id }) { v in
                        Section(v.title) {
                            ForEach(v.chapters) { ch in
                                let planted = foreshadows.filter { $0.plantedChapter == ch.id }
                                let progressed = foreshadows.filter { ($0.progressChapters ?? []).contains(ch.id) }
                                let resolved = foreshadows.filter { $0.resolvedChapter == ch.id }
                                let meta = [ch.storyTime, ch.storyPlace, ch.pov].compactMap { $0 }.joined(separator: " · ")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ch.title).font(.body.weight(.medium))
                                    if !meta.isEmpty {
                                        Text(meta).font(.caption2).foregroundStyle(Color.accentColor)
                                    }
                                    if let s = notes.data.synopses[ch.id], !s.isEmpty {
                                        Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                                    }
                                    ForEach(planted) { f in Label("埋：" + f.name, systemImage: "leaf").font(.caption).foregroundStyle(.orange) }
                                    ForEach(progressed) { f in Label("推：" + f.name, systemImage: "arrow.forward.circle").font(.caption).foregroundStyle(.blue) }
                                    ForEach(resolved) { f in Label("收：" + f.name, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green) }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture { store.selectedChapterID = ch.id }
                                .contextMenu {
                                    Button("在参考栏打开") { store.referenceChapterID = ch.id }
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
    }
}

// MARK: - 统计（存稿、连续写作天数、14 天柱状图 + 90 天热力图）

private struct StatsPanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var stats: StatsStore
    @AppStorage(Pref.dailyGoal) private var goal = 3000

    var body: some View {
        let days14 = stats.recentDays(14)
        let days90 = stats.recentDays(91)
        let maxV = max(goal, days14.map(\.1).max() ?? 1, 1)
        let streak = stats.streakDays()
        let buffered = store.bufferedSummary

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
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
                HStack {
                    Text("连续写作").foregroundStyle(.secondary)
                    Spacer()
                    Text("\(streak) 天").font(.callout.monospacedDigit().weight(.medium))
                }
                statRow("本章", stats.currentChapter, sub: nil)
                statRow("全书", stats.total, sub: "\(store.allChapters.count) 章")
                if buffered.chapters > 0 {
                    statRow("存稿", buffered.words, sub: "\(buffered.chapters) 章")
                }
                Stepper(value: $goal, in: 500...30000, step: 500) { Text("每日目标 \(goal) 字") }

                Text("近 14 天").font(.headline).padding(.top, 4)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days14, id: \.0) { d in
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(d.1 >= goal ? Color.green.opacity(0.7) : Color.accentColor.opacity(0.55))
                                .frame(height: max(2, CGFloat(max(0, d.1)) / CGFloat(maxV) * 80))
                            Text(String(d.0.suffix(2))).font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                        .help("\(d.0)：\(d.1) 字")
                    }
                }
                .frame(height: 100, alignment: .bottom)

                Text("近 90 天热力图").font(.headline).padding(.top, 4)
                let cols = Array(repeating: GridItem(.fixed(16), spacing: 3), count: 13)
                LazyVGrid(columns: cols, spacing: 3) {
                    ForEach(days90, id: \.0) { d in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(heatColor(d.1, goal: goal))
                            .frame(width: 15, height: 15)
                            .help("\(d.0)：\(d.1) 字")
                    }
                }

                Text("字数按不计空格、计标点的网文口径统计。").font(.caption).foregroundStyle(.secondary)
            }
            .padding(12)
        }
    }

    private func heatColor(_ words: Int, goal: Int) -> Color {
        if words <= 0 { return Color.primary.opacity(0.06) }
        let ratio = Double(words) / Double(max(1, goal))
        if ratio >= 1.0 { return Color.green.opacity(0.85) }
        if ratio >= 0.5 { return Color.green.opacity(0.55) }
        return Color.green.opacity(0.28)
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
