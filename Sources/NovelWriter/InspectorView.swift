import SwiftUI

/// 右侧资料栏：单层主分段 + 轻量化二级导航 + 舒展元数据卡片
struct InspectorView: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    var onExpandGraph: () -> Void = {}
    var onOpenStoryBoard: () -> Void = {}
    var onRenameEntity: (String) -> Void = { _ in }
    var onInsertText: (String) -> Void = { _ in }
    @AppStorage(Pref.inspectorTab) private var tab = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { Text("本章").tag(4); Text("设定库").tag(0); Text("大纲").tag(1); Text("关系图").tag(2); Text("统计").tag(3) }
                .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 10).padding(.vertical, 8)
            Divider()
            Group {
                switch tab {
                case 0: CodexPanel(store: store, notes: notes, people: store.people, onRenameEntity: onRenameEntity)
                case 1: OutlinePanel(store: store, notes: notes, onOpenStoryBoard: onOpenStoryBoard, onInsertText: onInsertText)
                case 2: RelationInspectorPanel(store: store, notes: notes, onExpand: onExpandGraph)
                case 3: StatsPanel(store: store, stats: store.stats)
                default: ChapterBriefPanel(store: store, notes: notes)
                }
            }
            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: tab)
        }
        .frame(minWidth: 276, idealWidth: 316, maxWidth: 440)
    }
}

// MARK: - 设定库

private struct CodexPanel: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @ObservedObject var people: PeopleScanner
    var onRenameEntity: (String) -> Void = { _ in }
    @State private var kind: CodexKind = .character
    @AppStorage("codexPeopleCollapsed") private var peopleCollapsed = false
    @State private var showAllPeople = false
    @State private var query = ""
    @State private var selectedTag: String?
    @State private var selected: UUID?
    @State private var inChapter = false
    @State private var chapterText = ""
    @Namespace private var codexPillNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var allTags: [String] { Set(notes.data.codex.filter { inChapter || $0.kind == kind }.flatMap { $0.tags ?? [] }.filter { !$0.isEmpty }).sorted() }
    private var filtered: [CodexEntry] {
        notes.data.codex.filter { e in
            (query.isEmpty || e.name.localizedCaseInsensitiveContains(query) || (e.aliases ?? "").localizedCaseInsensitiveContains(query)
             || e.detail.localizedCaseInsensitiveContains(query) || (e.tags ?? []).contains { $0.localizedCaseInsensitiveContains(query) })
            && (selectedTag == nil || (e.tags ?? []).contains(selectedTag!))
            && (inChapter ? CodexMentions.appears(e, in: chapterText) : e.kind == kind)
        }
    }
    private var pendingPeople: [PersonCandidate] { PeopleScanner.pending(people.candidates, codex: notes.data.codex, ignored: notes.data.ignoredNames ?? []) }
    private var showPeople: Bool { !inChapter && kind == .character && people.ready && (!pendingPeople.isEmpty || !(notes.data.ignoredNames ?? []).isEmpty) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        pill("本章", active: inChapter) { inChapter = true; selected = nil; selectedTag = nil; refreshChapterText() }
                        ForEach(CodexKind.allCases) { k in
                            let badge = k == .character && people.ready && !pendingPeople.isEmpty ? " \(pendingPeople.count)" : ""
                            pill(k.label + badge, active: !inChapter && kind == k) { kind = k; inChapter = false; selected = nil; selectedTag = nil }
                        }
                    }
                }
                Button { add() } label: { Image(systemName: "plus") }.buttonStyle(.borderless).help("新增\(kind.label)").accessibilityLabel("新增\(kind.label)")
            }.padding(.horizontal, 10).padding(.top, 8)

            TextField(inChapter ? "搜索本章出现的条目" : "搜索\(kind.label)或标签", text: $query)
                .textFieldStyle(.roundedBorder).padding(.horizontal, 10).padding(.vertical, 8)

            if selected == nil && !allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) { tagChip(nil, "全部"); ForEach(allTags, id: \.self) { tagChip($0, $0) } }.padding(.horizontal, 10).padding(.bottom, 6)
                }
            }
            if let id = selected, notes.data.codex.contains(where: { $0.id == id }) {
                CodexEditor(store: store, notes: notes, entry: entryBinding(id), onRenameEntity: onRenameEntity, openEntry: { id in
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { selected = id }
                }) {
                    withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { selected = nil }
                }
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            } else if filtered.isEmpty && !showPeople {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: inChapter ? "text.magnifyingglass" : kind.symbol).font(.title2).foregroundStyle(.tertiary)
                    Text(inChapter ? "本章正文里还没有出现设定库中的名字" : (query.isEmpty && selectedTag == nil ? (kind == .character && people.scanning ? "正在自动识别正文里的人物…" : "还没有\(kind.label)设定") : "没有匹配的条目"))
                        .foregroundStyle(.secondary).font(.callout)
                    if query.isEmpty && selectedTag == nil {
                        Text(inChapter ? "写到已建人物、势力或地点时会自动列在这里，方便核对不吃书。" : "记下\(kind.label)资料后，写正文按 ⌥⌘D 可光标处浮窗速查；人名写满 3 次也会自动识别。")
                            .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal, 18)
                        if !inChapter { Button("+ 新建\(kind.label)") { add() }.controlSize(.small).padding(.top, 2) }
                    }
                }
                Spacer()
            } else {
                List {
                    if showPeople && selectedTag == nil {
                        peopleSection(pendingPeople.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) })
                        if !filtered.isEmpty { Section("已建人物（\(filtered.count)）") { ForEach(filtered) { entryRow($0) } } }
                    } else { ForEach(filtered) { entryRow($0) } }
                }.listStyle(.plain)
            }
        }
        .onAppear { refreshChapterText(); reveal(); people.activate() }
        .onReceive(notes.$revealEntryID.dropFirst()) { _ in DispatchQueue.main.async { reveal() } }
        .onReceive(people.$revealToken.dropFirst()) { _ in inChapter = false; kind = .character; selected = nil; selectedTag = nil; query = ""; peopleCollapsed = false }
        .onReceive(store.$selectedChapterID.dropFirst()) { id in if inChapter { refreshChapterText(.some(id)) } }
        .onReceive(store.$reloadToken.dropFirst()) { _ in if inChapter { DispatchQueue.main.async { refreshChapterText() } } }
    }

    private func pill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), action) } label: {
            Text(title).font(.callout.weight(active ? .medium : .regular)).foregroundStyle(active ? Color.accentColor : Color.secondary)
                .lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 3)
                .background {
                    if active {
                        Capsule().fill(Color.accentColor.opacity(0.15))
                            .matchedGeometryEffect(id: "codex-pill", in: codexPillNS)
                    }
                }
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
    private func tagChip(_ tag: String?, _ title: String) -> some View {
        Button { selectedTag = tag } label: {
            Text(title).font(.caption).padding(.horizontal, 7).padding(.vertical, 2)
                .background(selectedTag == tag ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06), in: Capsule())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func peopleSection(_ list: [PersonCandidate]) -> some View {
        Section {
            if !peopleCollapsed {
                if list.isEmpty { Text(query.isEmpty ? "没有新的人物了" : "没有匹配的人物").font(.caption).foregroundStyle(.secondary) }
                ForEach(showAllPeople ? list : Array(list.prefix(6))) { c in
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name).font(.body.weight(.medium))
                            Text("\(c.count) 次 · \(c.chapterCount) 章 · 首次 \(c.firstChapterTitle)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button("加入") { notes.data.codex.append(CodexEntry(kind: .character, name: c.name)); notes.scheduleSave() }.buttonStyle(.borderless)
                        Button { ignore(c.name) } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.borderless).accessibilityLabel("忽略\(c.name)")
                    }
                    .padding(.vertical, 2).contentShape(Rectangle())
                    .onTapGesture { store.jump(to: .init(chapterID: c.firstChapterID, chapterTitle: c.firstChapterTitle, range: c.firstRange, context: c.context)) }
                    .help("首次出场：\(c.context)\n点一下跳过去")
                    .contextMenu {
                        ForEach([CodexKind.character, .place, .other]) { k in Button("加入为\(k.label)") { notes.data.codex.append(CodexEntry(kind: k, name: c.name)); notes.scheduleSave() } }
                        let chars = notes.data.codex.filter { $0.kind == .character && !$0.name.isEmpty }
                        if !chars.isEmpty {
                            Menu("作为别名加到") { ForEach(chars) { e in Button(e.name) { update(e.id) { let cur = ($0.aliases ?? "").trimmingCharacters(in: .whitespaces); $0.aliases = cur.isEmpty ? c.name : cur + "、" + c.name } } } }
                        }
                        Divider(); Button("忽略") { ignore(c.name) }
                    }
                }
                if list.count > 6 { Button(showAllPeople ? "收起" : "再显示 \(list.count - 6) 个") { showAllPeople.toggle() }.buttonStyle(.borderless).font(.caption) }
            }
        } header: {
            HStack(spacing: 6) {
                Button { peopleCollapsed.toggle() } label: { HStack(spacing: 4) { Image(systemName: peopleCollapsed ? "chevron.right" : "chevron.down").font(.caption2); Text("正文里识别出的人物（\(list.count)）") } }.buttonStyle(.plain)
                if people.scanning { ProgressView().controlSize(.mini) }
                Spacer()
                let ignored = notes.data.ignoredNames ?? []
                if !ignored.isEmpty {
                    Menu("已忽略 \(ignored.count)") {
                        ForEach(ignored, id: \.self) { name in Button("恢复“\(name)”") { let l = ignored.filter { $0 != name }; notes.data.ignoredNames = l.isEmpty ? nil : l; notes.scheduleSave() } }
                        Divider(); Button("全部恢复") { notes.data.ignoredNames = nil; notes.scheduleSave() }
                    }.menuStyle(.borderlessButton).fixedSize().font(.caption)
                }
            }
        }
    }

    private func entryRow(_ e: CodexEntry) -> some View {
        Button { withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { selected = e.id } } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(e.name.isEmpty ? "（未命名）" : e.name).font(.body.weight(.medium))
                    if e.kind == .foreshadow {
                        Text(e.resolved ? "已回收" : "未回收").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background((e.resolved ? Color.green : Color.orange).opacity(0.2), in: Capsule())
                    } else if let st = e.status, st != .active {
                        Text(st.label).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1).background((st == .deceased ? Color.red : Color.secondary).opacity(0.18), in: Capsule())
                    }
                }
                if let tags = e.tags, !tags.isEmpty { Text(tags.map { "#\($0)" }.joined(separator: " ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty { Text("又名 " + a).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if !e.detail.isEmpty { Text(e.detail).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.vertical, 2)
        .contextMenu {
            Button("编辑") { selected = e.id }
            if e.kind == .foreshadow {
                Button(e.resolved ? "标为未回收" : "标为已回收（本章）") { update(e.id) { $0.resolved.toggle(); if $0.resolved, $0.resolvedChapter == nil { $0.resolvedChapter = store.selectedChapterID } } }
            }
            Menu("移到") { ForEach(CodexKind.allCases.filter { $0 != e.kind }) { k in Button(k.label) { update(e.id) { $0.kind = k } } } }
            Divider()
            Button("删除", role: .destructive) { notes.deleteCodexEntry(e.id); store.pruneGraphPositions(validIDs: Set(notes.data.codex.map(\.id))) }
        }
    }

    private func refreshChapterText(_ id: UUID?? = nil) { guard inChapter, let cur = (id ?? store.selectedChapterID) else { chapterText = ""; return }; store.flushHandler?(); chapterText = store.readChapter(cur) }
    private func ignore(_ name: String) { var l = notes.data.ignoredNames ?? []; if !l.contains(name) { l.append(name) }; notes.data.ignoredNames = l; notes.scheduleSave() }
    private func entryBinding(_ id: UUID) -> Binding<CodexEntry> {
        let fb = CodexEntry(kind: kind, name: "")
        return Binding(get: { notes.data.codex.first { $0.id == id } ?? fb }, set: { v in if let i = notes.data.codex.firstIndex(where: { $0.id == id }) { notes.data.codex[i] = v } })
    }
    private func reveal() {
        guard let id = notes.revealEntryID else { return }; notes.revealEntryID = nil
        guard let e = notes.data.codex.first(where: { $0.id == id }) else { return }
        inChapter = false; kind = e.kind; query = ""; selectedTag = nil; selected = id
    }
    private func update(_ id: UUID, _ change: (inout CodexEntry) -> Void) { guard let i = notes.data.codex.firstIndex(where: { $0.id == id }) else { return }; change(&notes.data.codex[i]); notes.scheduleSave() }
    private func add() {
        inChapter = false; var e = CodexEntry(kind: kind, name: ""); if kind == .foreshadow { e.plantedChapter = store.selectedChapterID }
        notes.data.codex.append(e); notes.scheduleSave(); query = ""; selectedTag = nil; selected = e.id
    }
}

private struct CodexEditor: View {
    let store: BookStore
    @ObservedObject var notes: NotesStore
    @Binding var entry: CodexEntry
    let onRenameEntity: (String) -> Void
    let openEntry: (UUID) -> Void, close: () -> Void
    @State private var confirmDelete = false
    @State private var mentions: [CodexMention]?
    @State private var newEventNote = ""
    @State private var showAddRelation = false
    @AppStorage("codexShowMentions") private var showMentions = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button { close() } label: { Label("返回", systemImage: "chevron.left") }.buttonStyle(.borderless); Spacer()
                    if !entry.name.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button("全书改名") { onRenameEntity(entry.name) }.buttonStyle(.borderless).font(.caption).help("一键同步修改正文、设定、大纲和关系里的这个名字")
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash") }.buttonStyle(.borderless).accessibilityLabel("删除这个条目")
                }
                TextField("名称", text: $entry.name).textFieldStyle(.roundedBorder).font(.title3)
                TextField("别名、外号（逗号或空格分隔）", text: Binding(get: { entry.aliases ?? "" }, set: { entry.aliases = $0.isEmpty ? nil : $0 })).textFieldStyle(.roundedBorder)
                TextField("标签（如：主角团、反派、第一卷）", text: Binding(
                    get: { (entry.tags ?? []).joined(separator: "、") },
                    set: { let p = $0.components(separatedBy: CharacterSet(charactersIn: ",，、;；/").union(.whitespaces)).filter { !$0.isEmpty }; entry.tags = p.isEmpty ? nil : Array(Set(p)).sorted() }
                )).textFieldStyle(.roundedBorder)

                if entry.kind != .foreshadow {
                    Picker("状态", selection: Binding(get: { entry.status ?? .active }, set: { entry.status = $0 == .active ? nil : $0 })) {
                        ForEach(CodexStatus.allCases) { Text($0.label).tag($0) }
                    }.pickerStyle(.segmented)
                } else {
                    Toggle("已回收", isOn: $entry.resolved)
                    ChapterPicker(title: "埋下于", store: store, selection: $entry.plantedChapter)
                    ChapterPicker(title: "回收于", store: store, selection: $entry.resolvedChapter)
                    progressSection
                }

                Text(entry.kind == .character ? "外貌、性格、关系…（支持 [[条目名]] 互链）" : "描述（支持 [[条目名]] 互链）").font(.caption).foregroundStyle(.secondary)
                NoteTextEditor(text: $entry.detail, placeholder: entry.kind == .character ? "外貌、性格、经历、关系…" : "填写描述…", documentID: entry.id)
                    .frame(minHeight: 100).noteCardStyle()

                let linked = CodexMentions.links(in: entry.detail)
                if !linked.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(linked, id: \.self) { name in
                                if let t = notes.findEntry(named: name) { Button("→ \(t.name)") { openEntry(t.id) }.controlSize(.small) }
                                else { Button("+ 建「\(name)」") { let ne = CodexEntry(kind: .character, name: name); notes.data.codex.append(ne); notes.scheduleSave(); openEntry(ne.id) }.controlSize(.small) }
                            }
                        }
                    }
                }
                if entry.kind == .character || entry.kind == .faction {
                    let rels = notes.relations(for: entry.id), byID = Dictionary(notes.data.codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    VStack(alignment: .leading, spacing: 4) {
                        HStack { Text("人物/势力关系（\(rels.count)）").font(.caption).foregroundStyle(.secondary); Spacer(); Button("+ 加关系") { showAddRelation = true }.buttonStyle(.borderless).font(.caption) }
                        ForEach(rels) { r in
                            let oid = r.fromID == entry.id ? r.toID : r.fromID, arrow = !r.directed ? "↔" : (r.fromID == entry.id ? "→" : "←")
                            HStack(spacing: 4) {
                                Circle().fill(r.tone.color).frame(width: 6, height: 6)
                                Button("\(arrow) \(byID[oid]?.name ?? "?")") { openEntry(oid) }.buttonStyle(.plain).font(.caption.weight(.medium))
                                Text(r.label).font(.caption2).foregroundStyle(r.tone.color); Spacer()
                                Button { notes.removeRelation(r.id) } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.borderless)
                            }
                        }
                    }
                }
                eventsSection; mentionsSection
            }.padding(10)
        }
        .onChange(of: entry) { _ in notes.scheduleSave() }
        .task(id: CodexMentions.names(of: entry)) { await loadMentions() }
        .sheet(isPresented: $showAddRelation) { RelationEditorSheet(store: store, notes: notes, initialFromID: entry.id) }
        .confirmationDialog("删除这个条目？", isPresented: $confirmDelete) {
            Button("删除", role: .destructive) { let id = entry.id; close(); notes.deleteCodexEntry(id); store.pruneGraphPositions(validIDs: Set(notes.data.codex.map(\.id))) }
        }
    }

    @ViewBuilder private var progressSection: some View {
        let list = entry.progressChapters ?? []
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("中间推进章（\(list.count)）").font(.caption).foregroundStyle(.secondary); Spacer()
                if let cur = store.selectedChapterID, !list.contains(cur) { Button("+ 记本章") { var a = list; a.append(cur); entry.progressChapters = a }.buttonStyle(.borderless).font(.caption) }
            }
            ForEach(list, id: \.self) { cid in
                HStack {
                    Button(store.chapter(cid)?.title ?? "已删章节") { store.selectedChapterID = cid }.buttonStyle(.plain).font(.caption); Spacer()
                    Button { let a = list.filter { $0 != cid }; entry.progressChapters = a.isEmpty ? nil : a } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.borderless)
                }
            }
        }
    }

    @ViewBuilder private var eventsSection: some View {
        let events = entry.events ?? []
        VStack(alignment: .leading, spacing: 4) {
            Text("阶段演变（\(events.count)）").font(.caption).foregroundStyle(.secondary)
            ForEach(events) { ev in
                HStack(alignment: .top, spacing: 4) {
                    if let cid = ev.chapterID, let ch = store.chapter(cid) { Button(ch.title) { store.selectedChapterID = cid }.buttonStyle(.borderless).font(.caption2).foregroundStyle(Color.accentColor) }
                    Text(ev.note).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                    Button { let r = events.filter { $0.id != ev.id }; entry.events = r.isEmpty ? nil : r } label: { Image(systemName: "xmark").font(.caption2) }.buttonStyle(.borderless)
                }
            }
            HStack(spacing: 4) {
                TextField("记本章变更（如：突破/断臂）", text: $newEventNote).textFieldStyle(.roundedBorder).font(.caption).onSubmit(addEvent)
                Button("记", action: addEvent).controlSize(.small).disabled(newEventNote.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
    private func addEvent() {
        let t = newEventNote.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }
        var a = entry.events ?? []; a.append(CodexEvent(chapterID: store.selectedChapterID, note: t)); entry.events = a; newEventNote = ""
    }

    @ViewBuilder private var mentionsSection: some View {
        DisclosureGroup(isExpanded: $showMentions) {
            if let mentions {
                if mentions.isEmpty { Text(CodexMentions.names(of: entry).isEmpty ? "先填名称" : "正文里还没出现过").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                else {
                    if let last = mentions.last, let idx = store.chapterOrder(last.chapterID), store.allChapters.count - 1 - idx >= 10 {
                        Text("上次出场：\(last.chapterTitle)（距最新章已有 \(store.allChapters.count - 1 - idx) 章未出场）").font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                    }
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(mentions) { m in
                            Button { store.jump(to: .init(chapterID: m.chapterID, chapterTitle: m.chapterTitle, range: m.firstRange, context: m.context)) } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack { Text(m.chapterTitle).font(.callout); Spacer(); Text("\(m.count) 次").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                                    Text(m.context).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } else { ProgressView().controlSize(.small) }
        } label: {
            Text(mentions.map { $0.isEmpty ? "出场章节：无" : "出场 \($0.count) 章、共 \($0.reduce(0) { $0 + $1.count }) 次 · 首次 \($0[0].chapterTitle)" } ?? "出场章节").font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func loadMentions() async {
        try? await Task.sleep(nanoseconds: 200_000_000); guard !Task.isCancelled else { return }
        let names = CodexMentions.names(of: entry); guard !names.isEmpty else { mentions = []; return }
        let chs = store.allChapters, texts = store.chapterTextsArray(chs, verifyDisk: false)
        let res = await Task.detached(priority: .utility) { CodexMentions.find(names: names, in: zip(chs, texts).map { ChapterSource(id: $0.id, title: $0.title, text: $1) }) }.value
        if !Task.isCancelled { mentions = res }
    }
}

// MARK: - 三层大纲、伏笔线与统计

private struct OutlinePanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    let onOpenStoryBoard: () -> Void
    let onInsertText: (String) -> Void
    @State private var mode = 0
    @State private var selectedVolumeID: UUID?

    private func statusColor(_ s: ChapterStatus) -> Color { switch s { case .draft: .secondary; case .revise: .orange; case .buffered: .blue; case .published: .green } }
    private func statusHint(_ s: ChapterStatus) -> String {
        switch s { case .draft: "草稿 · 正在写"; case .revise: "待修 · 回头改"; case .buffered: "存稿 · 攒着待发"; case .published: "已发 · 已上传" }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                SubTabBar(items: [(0, "本章"), (1, "卷纲"), (2, "总纲"), (3, "伏笔"), (4, "灵感")], selection: $mode)
                Button(action: onOpenStoryBoard) { Image(systemName: "rectangle.grid.2x2").font(.caption) }
                    .buttonStyle(.borderless).help("打开故事板卡片墙（⌥⌘M）：一屏看全卷节奏与伏笔")
            }.padding(.horizontal, 8).padding(.vertical, 6)
            Divider()
            switch mode {
            case 0:
                if let id = store.selectedChapterID, let ch = store.chapter(id) {
                    let st = ch.status ?? .draft
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(ch.title).font(.headline).lineLimit(1); Spacer()
                            Menu {
                                ForEach(ChapterStatus.allCases) { s in
                                    Button { store.setStatus(id, s) } label: { s == st ? Label(statusHint(s), systemImage: "checkmark") : Label(statusHint(s), systemImage: s.symbol) }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(statusColor(st)).frame(width: 6, height: 6)
                                    Text(st.label).font(.caption.weight(.medium))
                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 8)).foregroundStyle(.tertiary)
                                }.padding(.horizontal, 8).padding(.vertical, 3).background(Color.primary.opacity(0.06), in: Capsule())
                            }.menuStyle(.borderlessButton).fixedSize().help("标记本章进度：标“存稿”会自动统计可撑几天、支持单独导出")
                        }
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                metaField("clock", "故事时间（如：第三夜）", text: Binding(get: { store.chapter(id)?.storyTime ?? "" }, set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: $0, storyPlace: c?.storyPlace, pov: c?.pov) }))
                                metaField("mappin.and.ellipse", "发生地点（如：黑风城）", text: Binding(get: { store.chapter(id)?.storyPlace ?? "" }, set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: c?.storyTime, storyPlace: $0, pov: c?.pov) }))
                            }
                            metaField("person", "视角人物（本章跟谁的视角写）", text: Binding(get: { store.chapter(id)?.pov ?? "" }, set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: c?.storyTime, storyPlace: c?.storyPlace, pov: $0) }))
                        }
                        NoteTextEditor(text: notes.synopsisBinding(id), placeholder: "写本章梗概、剧情要点、埋/收伏笔…", documentID: id).noteCardStyle()
                        Text("填写时间、地点、视角和梗概后，可在顶部「故事板」一屏总览全卷节奏。").font(.caption).foregroundStyle(.secondary)
                    }.padding(10)
                } else { Spacer(); Text("未选择章节").foregroundStyle(.secondary); Spacer() }
            case 1:
                let curVolID = selectedVolumeID ?? store.selectedChapterID.flatMap { store.volumeIndex(containing: $0) }.map { store.manifest.volumes[$0].id } ?? store.manifest.volumes.first?.id
                if let vid = curVolID {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("选择卷", selection: Binding(get: { vid }, set: { selectedVolumeID = $0 })) { ForEach(store.manifest.volumes) { Text($0.title).tag($0.id) } }.labelsHidden()
                        NoteTextEditor(text: notes.volumeOutlineBinding(vid), placeholder: "写本卷主线、起承转合、高潮与预计字数…", documentID: vid).noteCardStyle()
                        Text("写本卷要讲的核心剧情与高潮，切章时随时对照不跑偏。").font(.caption).foregroundStyle(.secondary)
                    }.padding(10)
                } else { Spacer(); Text("还没有卷").foregroundStyle(.secondary); Spacer() }
            case 2:
                VStack(alignment: .leading, spacing: 8) {
                    NoteTextEditor(text: Binding(get: { notes.data.outline }, set: { notes.data.outline = $0; notes.scheduleSave() }),
                                   placeholder: "写全书总纲、核心冲突、主角成长线与大结局走向…", documentID: "book-outline").noteCardStyle()
                    Text("全书总纲：无论写到哪一章，都能随时回头核对主线方向。").font(.caption).foregroundStyle(.secondary)
                }.padding(10)
            case 3: ForeshadowLine(store: store, notes: notes)
            default: ScrapPanel(notes: notes, onInsertText: onInsertText)
            }
        }
    }

    private func metaField(_ icon: String, _ placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption2).foregroundStyle(.secondary).frame(width: 12)
            TextField(placeholder, text: text).textFieldStyle(.plain).font(.caption)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }
}

struct ForeshadowGrouping {
    let planted: [UUID: [CodexEntry]], progressed: [UUID: [CodexEntry]], resolved: [UUID: [CodexEntry]]
    static func build(from codex: [CodexEntry]) -> ForeshadowGrouping {
        var p: [UUID: [CodexEntry]] = [:], prog: [UUID: [CodexEntry]] = [:], res: [UUID: [CodexEntry]] = [:]
        for e in codex where e.kind == .foreshadow {
            if let cid = e.plantedChapter { p[cid, default: []].append(e) }
            for cid in (e.progressChapters ?? []) { prog[cid, default: []].append(e) }
            if let cid = e.resolvedChapter { res[cid, default: []].append(e) }
        }
        return ForeshadowGrouping(planted: p, progressed: prog, resolved: res)
    }
}

private struct ForeshadowLine: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @State private var onlyUnresolved = false
    @State private var volumeFilter: UUID? = nil

    var body: some View {
        let foreshadows = notes.data.codex.filter { $0.kind == .foreshadow }, open = foreshadows.filter { !$0.resolved }
        let grouped = ForeshadowGrouping.build(from: foreshadows), total = store.allChapters.count
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Toggle("仅未收", isOn: $onlyUnresolved).font(.caption); Spacer()
                Button("+ 记伏笔") {
                    let e = CodexEntry(kind: .foreshadow, name: "新伏笔", plantedChapter: store.selectedChapterID)
                    notes.data.codex.append(e); notes.scheduleSave()
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab); notes.revealEntryID = e.id
                }.buttonStyle(.borderless).font(.caption)
                Picker("卷", selection: $volumeFilter) { Text("全部卷").tag(UUID?.none); ForEach(store.manifest.volumes) { Text($0.title).tag(UUID?.some($0.id)) } }
                    .labelsHidden().controlSize(.small).frame(maxWidth: 110)
            }.padding(.horizontal, 10).padding(.vertical, 6)
            if foreshadows.isEmpty && onlyUnresolved {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "sparkle").font(.title2).foregroundStyle(.tertiary)
                    Text("还没有记录伏笔").font(.callout).foregroundStyle(.secondary)
                    Text("记下在哪里埋的坑、在哪章收回，超过 30 章未收自动标橙提醒防忘。").font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal, 18)
                    Button("+ 在本章埋下伏笔") {
                        let e = CodexEntry(kind: .foreshadow, name: "新伏笔", plantedChapter: store.selectedChapterID)
                        notes.data.codex.append(e); notes.scheduleSave()
                        UserDefaults.standard.set(0, forKey: Pref.inspectorTab); notes.revealEntryID = e.id
                    }.controlSize(.small)
                }
                Spacer()
            } else {
            List {
                if !open.isEmpty {
                    Section("未回收（\(open.count)）") {
                        ForEach(open) { f in
                            let gap = f.plantedChapter.flatMap { store.chapterOrder($0) }.map { total - 1 - $0 }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(f.name.isEmpty ? "（未命名）" : f.name); Spacer(); if let gap, gap >= 30 { Text("已埋 \(gap) 章").font(.caption2).foregroundStyle(.orange) } }
                                if let p = f.plantedChapter, let ch = store.chapter(p) {
                                    let prog = (f.progressChapters ?? []).count
                                    Text("埋于 \(ch.title)" + (prog > 0 ? " · 推进 \(prog) 处" : "")).font(.caption).foregroundStyle(.secondary)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                .onTapGesture { if let p = f.plantedChapter { store.selectedChapterID = p } }
                                .contextMenu { if let p = f.plantedChapter { Button("在参考栏打开埋下章") { store.referenceChapterID = p } } }
                        }
                    }
                }
                if !onlyUnresolved {
                    ForEach(store.manifest.volumes.filter { volumeFilter == nil || volumeFilter == $0.id }) { v in
                        Section(v.title) {
                            ForEach(v.chapters) { ch in
                                let meta = [ch.storyTime, ch.storyPlace, ch.pov].compactMap { $0 }.joined(separator: " · ")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ch.title).font(.body.weight(.medium))
                                    if !meta.isEmpty { Text(meta).font(.caption2).foregroundStyle(Color.accentColor) }
                                    if let s = notes.data.synopses[ch.id], !s.isEmpty { Text(s).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                                    ForEach(grouped.planted[ch.id] ?? []) { Label("埋：" + $0.name, systemImage: "leaf").font(.caption).foregroundStyle(.orange) }
                                    ForEach(grouped.progressed[ch.id] ?? []) { Label("推：" + $0.name, systemImage: "arrow.forward.circle").font(.caption).foregroundStyle(.blue) }
                                    ForEach(grouped.resolved[ch.id] ?? []) { Label("收：" + $0.name, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green) }
                                }.contentShape(Rectangle()).onTapGesture { store.selectedChapterID = ch.id }
                                    .contextMenu { Button("在参考栏打开") { store.referenceChapterID = ch.id } }
                            }
                        }
                    }
                }
            }.listStyle(.plain)
            }
        }
    }
}

/// 灵感碎片箱 / 废稿暂存池：随时记录对话金句、后续桥段或舍不得删的段落，一键插回正文
private struct ScrapPanel: View {
    @ObservedObject var notes: NotesStore
    let onInsertText: (String) -> Void
    @State private var draftTitle = ""
    @State private var draftBody = ""
    @State private var query = ""
    @State private var hideUsed = false

    private var items: [StoryScrap] {
        notes.scraps.filter { s in
            (!hideUsed || !s.used)
                && (query.isEmpty || s.title.localizedCaseInsensitiveContains(query) || s.body.localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                TextField("灵感标题（可选，如：高潮对话 / 废稿备选）", text: $draftTitle).textFieldStyle(.roundedBorder).font(.caption)
                NoteTextEditor(text: $draftBody, placeholder: "随手记下桥段、金句或舍不得删的段落，稍后可一键插入正文…", documentID: "scrap-draft")
                    .frame(height: 76).noteCardStyle()
                HStack {
                    Text("不污染正文，随时调用").font(.caption2).foregroundStyle(.tertiary)
                    Spacer()
                    Button("存入灵感箱") {
                        if notes.addScrap(title: draftTitle, body: draftBody) != nil { draftTitle = ""; draftBody = "" }
                    }.controlSize(.small).disabled(draftBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(.horizontal, 10).padding(.top, 8)
            Divider()
            HStack(spacing: 6) {
                TextField("搜灵感", text: $query).textFieldStyle(.roundedBorder).font(.caption)
                Toggle("隐藏已用", isOn: $hideUsed).font(.caption)
            }.padding(.horizontal, 10)
            if items.isEmpty {
                Spacer()
                Text(notes.scraps.isEmpty ? "灵感箱是空的。上面随手记一条，写到合适章节一键插进正文。" : "没有匹配的灵感")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 18)
                Spacer()
            } else {
                List {
                    ForEach(items) { s in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 4) {
                                if s.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.orange) }
                                if !s.title.isEmpty { Text(s.title).font(.callout.weight(.medium)).strikethrough(s.used).lineLimit(1) }
                                Spacer()
                                if s.used { Text("已用").font(.caption2).foregroundStyle(.secondary) }
                            }
                            Text(s.body).font(.caption).foregroundStyle(s.used ? .tertiary : .secondary).lineLimit(4)
                            HStack(spacing: 8) {
                                Button("插入正文") { onInsertText(s.body) }.buttonStyle(.borderless).font(.caption2)
                                Button(s.pinned ? "取消置顶" : "置顶") { var u = s; u.pinned.toggle(); notes.updateScrap(u) }.buttonStyle(.borderless).font(.caption2)
                                Button(s.used ? "标未用" : "标已用") { var u = s; u.used.toggle(); notes.updateScrap(u) }.buttonStyle(.borderless).font(.caption2)
                                Spacer()
                                Button(role: .destructive) { notes.deleteScrap(s.id) } label: { Image(systemName: "trash").font(.caption2) }.buttonStyle(.borderless)
                            }
                        }.padding(.vertical, 3)
                    }
                }.listStyle(.plain)
            }
        }
    }
}

private struct StatsPanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var stats: StatsStore
    @AppStorage(Pref.dailyGoal) private var goal = 3000
    @State private var hoveredDay: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let days14 = stats.recentDays(14), days90 = stats.recentDays(91), maxV = max(goal, days14.map(\.1).max() ?? 1, 1), buf = store.bufferedSummary
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                statRow("今日", stats.today, sub: "目标 \(goal)")
                ProgressView(value: min(1, Double(max(0, stats.today)) / Double(max(goal, 1))))
                if stats.todaySeconds >= 60 {
                    let m = Int(stats.todaySeconds / 60), spd = Int(Double(max(0, stats.today)) / (stats.todaySeconds / 3600))
                    HStack { Text("今日写作").foregroundStyle(.secondary); Spacer(); Text(m >= 60 ? "\(m / 60) 小时 \(m % 60) 分" : "\(m) 分钟"); Text("约 \(spd.formatted()) 字/小时").font(.caption).foregroundStyle(.secondary) }
                }
                HStack { Text("连续写作").foregroundStyle(.secondary); Spacer(); Text("\(stats.streakDays()) 天").font(.callout.monospacedDigit().weight(.medium)) }
                statRow("本章", stats.currentChapter, sub: nil); statRow("全书", stats.total, sub: "\(store.allChapters.count) 章")
                if buf.chapters > 0 {
                    let days = max(0, buf.words / max(goal, 1))
                    statRow("存稿", buf.words, sub: "\(buf.chapters) 章 · 约撑 \(days) 天")
                }
                Stepper(value: $goal, in: 500...30000, step: 500) { Text("每日目标 \(goal) 字") }
                Text("近 14 天").font(.headline).padding(.top, 4)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days14, id: \.0) { d in
                        let hov = hoveredDay == d.0
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(d.1 >= goal ? Color.green.opacity(hov ? 0.92 : 0.72) : Color.accentColor.opacity(hov ? 0.85 : 0.55))
                                .frame(height: max(3, CGFloat(max(0, d.1)) / CGFloat(maxV) * 80))
                                .scaleEffect(y: hov && !reduceMotion ? 1.04 : 1.0, anchor: .bottom)
                            Text(String(d.0.suffix(2))).font(.system(size: 9)).foregroundStyle(hov ? .primary : .secondary)
                        }
                        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: hov)
                        .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: d.1)
                        .onHover { h in hoveredDay = h ? d.0 : (hoveredDay == d.0 ? nil : hoveredDay) }
                        .help("\(d.0)：\(d.1) 字")
                    }
                }.frame(height: 100, alignment: .bottom)
                Text("近 90 天热力图").font(.headline).padding(.top, 4)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(16), spacing: 3), count: 13), spacing: 3) {
                    ForEach(days90, id: \.0) { d in
                        let r = Double(d.1) / Double(max(1, goal))
                        RoundedRectangle(cornerRadius: 2).fill(d.1 <= 0 ? Color.primary.opacity(0.06) : Color.green.opacity(r >= 1 ? 0.85 : (r >= 0.5 ? 0.55 : 0.28)))
                            .frame(width: 15, height: 15).help("\(d.0)：\(d.1) 字")
                    }
                }
                Text("字数按不计空格、计标点的网文口径统计。").font(.caption).foregroundStyle(.secondary)
            }.padding(12)
        }
    }
    private func statRow(_ title: String, _ value: Int, sub: String?) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(title).foregroundStyle(.secondary); Spacer(); Text(value.formatted()).font(.title3.monospacedDigit()); if let sub { Text(sub).font(.caption).foregroundStyle(.secondary) } }
    }
}
