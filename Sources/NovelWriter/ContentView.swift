import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @ObservedObject var app: AppModel
    var body: some View { ContentView(app: app, store: app.store).id(ObjectIdentifier(app.store)) }
}

struct ContentView: View {
    @ObservedObject var app: AppModel
    let store: BookStore
    @AppStorage(Pref.fontFamily) private var fontFamily = "Songti SC"
    @AppStorage(Pref.fontSize) private var fontSize = 18.0
    @AppStorage(Pref.lineHeight) private var lineHeight = 1.8
    @AppStorage(Pref.paragraphSpacing) private var paragraphSpacing = 10.0
    @AppStorage(Pref.indentChars) private var indentChars = 2.0
    @AppStorage(Pref.theme) private var theme = EditorTheme.autoRaw
    @AppStorage(Pref.columnWidth) private var columnWidth = 760.0
    @AppStorage(Pref.typewriter) private var typewriter = false
    @AppStorage(Pref.spotlight) private var spotlight = false
    @AppStorage(Pref.autoPair) private var autoPair = false
    @AppStorage(Pref.showInspector) private var showInspector = true
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var showFormat = false
    @State private var showSprint = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var format: EditorFormat {
        EditorFormat(fontFamily: fontFamily, fontSize: fontSize, lineHeight: lineHeight, paragraphSpacing: paragraphSpacing,
                     indentChars: indentChars, theme: EditorTheme.resolve(theme, dark: colorScheme == .dark), columnWidth: columnWidth)
    }

    private var inspectorVisible: Bool { showInspector && !app.focusMode }
    private var paper: Color { Color(nsColor: format.theme.background) }

    @ViewBuilder private var inspectorContent: some View {
        InspectorView(
            store: store, notes: store.notes,
            onExpandGraph: { app.activeSheet = .relationGraph },
            onOpenStoryBoard: { app.activeSheet = .storyBoard },
            onRenameEntity: { app.openRenameEntity(initial: $0) },
            onInsertText: { app.insertIntoEditor($0) }
        )
    }

    var body: some View {
        // 浮光：整窗铺一张纸，侧栏、资料栏、工具栏和状态胶囊都浮在纸上。
        // macOS 26 用系统 Liquid Glass；macOS 13–15 退回普通毛玻璃，功能一样。
        let split = NavigationSplitView(columnVisibility: $columns) {
            SidebarView(store: store).navigationSplitViewColumnWidth(min: 190, ideal: 236, max: 360)
        } detail: {
            HStack(spacing: 0) {
                EditorColumn(app: app, store: store, format: format, typewriter: typewriter || app.focusMode,
                             spotlight: spotlight, autoPair: autoPair, focusMode: app.focusMode, showSprint: $showSprint)
                if inspectorVisible {
                    inspectorContent
                        .frame(width: FloatingLayout.inspectorWidth)
                        .floatingPanel()
                        .padding(.vertical, FloatingLayout.gap).padding(.trailing, FloatingLayout.gap).padding(.leading, 4)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .background(paper.ignoresSafeArea())
            .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: inspectorVisible)
        }
        .background(paper.ignoresSafeArea())
        .background(WindowAppearanceMatcher(dark: EditorTheme(rawValue: theme)?.isDark))
        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) { split.toolbar { capsuleToolbar } } else { split.toolbar { classicToolbar } }
            #else
            split.toolbar { classicToolbar }
            #endif
        }
        .onChange(of: app.focusMode) { focus in withAnimation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion)) { columns = focus ? .detailOnly : .all } }
        .sheet(item: $app.activeSheet) { sheetView($0) }
        .onAppear {
            let d = UserDefaults.standard
            guard !d.bool(forKey: "didShowWelcome"), !SelfTest.isActive, !LaunchProbe.isActive else { return }
            d.set(true, forKey: "didShowWelcome")
            if app.books.count <= 1 && store.stats.total == 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.activeSheet = .welcome } }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                guard let url, Importer.supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
                DispatchQueue.main.async { app.pendingImportURL = url; app.activeSheet = .importBook }
            }
            return true
        }
    }

    @ViewBuilder private func sheetView(_ s: ActiveSheet) -> some View {
        switch s {
        case .search: SearchSheet(store: store, initialQuery: app.prefilledSearchQuery)
        case .history: if let id = store.selectedChapterID { HistorySheet(store: store, chapterID: id) } else { Text("未选择章节").padding(40) }
        case .trash: TrashSheet(store: store)
        case .export: ExportSheet(app: app, store: store)
        case .importBook: ImportSheet(app: app)
        case .cleanup: CleanupSheet(store: store)
        case .renumber: RenumberSheet(store: store)
        case .bookCheck: BookCheckSheet(store: store)
        case .welcome: WelcomeSheet(app: app)
        case .quickSwitcher: QuickSwitcherSheet(app: app, store: store)
        case .bookshelf: BookshelfSheet(app: app)
        case .relationGraph: RelationGraphSheet(store: store, notes: store.notes)
        case .storyBoard: StoryBoardSheet(store: store, notes: store.notes)
        case .renameEntity: EntityRenameSheet(store: store, initialOld: app.prefilledRenameOld)
        case .newBook: NameSheet(title: "新建书", placeholder: "书名", initial: "", action: "创建") { app.newBook(title: $0) }
        case .renameBook: NameSheet(title: "重命名这本书", placeholder: "书名", initial: store.manifest.title, action: "确定") { app.renameBook($0) }
        }
    }

    // MARK: 胶囊工具栏：书架 ｜ 写（新章/故事板/关系图） ｜ 查（搜索/排版/工具） ｜ 资料栏

    private var bookshelfMenu: some View {
        Menu {
            ForEach(app.books, id: \.self) { url in
                Button { app.open(url) } label: { url == store.folder ? Label(app.title(of: url), systemImage: "checkmark") : Label(app.title(of: url), systemImage: "book") }
            }
            Divider()
            Button("书架管理（切换/归档/封面）…") { app.activeSheet = .bookshelf }
            Button("新建书…") { app.activeSheet = .newBook }
            Button("导入书稿（TXT / Word）…") { app.activeSheet = .importBook }
            Button("重命名这本书…") { app.activeSheet = .renameBook }
        } label: { Label("书架", systemImage: "books.vertical").labelStyle(.titleAndIcon) }.help("切换、新建、导入或管理多本书稿")
    }

    @ViewBuilder private var writeButtons: some View {
        Button { store.addChapter() } label: { Label("新章", systemImage: "square.and.pencil").labelStyle(.titleAndIcon) }.help("新建一章（⌘N）")
        Button { app.activeSheet = .storyBoard } label: { Label("故事板", systemImage: "rectangle.grid.2x2").labelStyle(.titleAndIcon) }.help("卡片墙：一屏看全卷每章时间、地点、视角、梗概与伏笔（⌥⌘M）")
        Button { app.activeSheet = .relationGraph } label: { Label("关系图", systemImage: "point.3.connected.trianglepath.dotted").labelStyle(.titleAndIcon) }.help("人物与势力思维导图：写本章时自动亮出相关人物关系（⌥⌘G）")
    }

    @ViewBuilder private var lookButtons: some View {
        Button { app.prefilledSearchQuery = ""; app.activeSheet = .search } label: { Label("搜索", systemImage: "magnifyingglass").labelStyle(.titleAndIcon) }.help("全书搜索正文、章名、大纲与设定，支持替换（⇧⌘F）")
        Button { showFormat.toggle() } label: { Label("排版", systemImage: "textformat.size").labelStyle(.titleAndIcon) }.help("调整正文字体、字号、行距、纸张背景与栏宽")
            .popover(isPresented: $showFormat, arrowEdge: .bottom) { FormatControls().padding(16).frame(width: FormatControls.panelWidth) }
        Menu {
            Section("写作与对照") {
                Button("查光标处设定卡（不切栏浮窗看资料）⌥⌘D") { app.lookupCodexAtCaret() }
                Button("快速跳转（章名/人物/伏笔/正文）⌘P") { app.activeSheet = .quickSwitcher }
                Button(store.referenceChapterID == nil ? "左右对照前文（分屏看另一章）⌥⌘\\" : "关闭左右对照分屏") { app.toggleReferencePane() }
                Button(app.focusMode ? "退出全屏专注模式 ⇧⌘↩" : "全屏专注模式（隐藏左右栏）⇧⌘↩") { app.toggleFocus() }
                Button("码字冲刺（定时/定字倒计时）…") { showSprint = true }
                Button(app.speech.isSpeaking ? "停止语音朗读" : "语音朗读校对（听出错别字）⌥⌘R") { app.speakFromCurrentEditor() }
            }
            Section("防吃书与整理") {
                Button("书稿体检（防吃书/错字/久未收伏笔/口头禅）⌥⌘B") { app.activeSheet = .bookCheck }
                Button("全书联动改名（正文+设定+大纲同步改）…") { app.openRenameEntity() }
                Button("一键规范标点与空行（排版整理）⌥⌘L") { app.activeSheet = .cleanup }
                Button("本章历史版本（每 10 分钟自动留档）⌥⌘Y") { app.activeSheet = .history }
                Button("回收站（恢复已删章节）…") { app.activeSheet = .trash }
            }
            Section("导出与备份") {
                Button("复制本章（网文首行缩进格式）⌥⇧⌘C") { app.copyCurrentChapterForWeb() }
                Button("导出整书（TXT / Word / PDF / EPUB）⇧⌘E") { app.activeSheet = .export }
                Button("立即备份到 iCloud 云盘") { app.backup(silent: false) }
            }
            Section("编辑器手感") {
                Toggle("打字机滚动（打字行固定在屏幕正中）", isOn: $typewriter)
                Toggle("段落聚光灯（淡化非当前段，减少分心）", isOn: $spotlight)
                Toggle("中文引号/括号自动成对补全", isOn: $autoPair)
            }
            Divider()
            Button("功能上手指南（一眼看懂所有功能）…") { app.activeSheet = .welcome }
        } label: { Label("工具", systemImage: "wrench.and.screwdriver").labelStyle(.titleAndIcon) }.help("查设定、防吃书体检、联动改名、对照分屏、导出与上手指南")
    }

    private var inspectorButton: some View {
        Button { withAnimation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion)) { showInspector.toggle() } } label: { Label("资料栏", systemImage: "sidebar.right").labelStyle(.titleAndIcon) }.help("显示/隐藏右侧：设定库、大纲、灵感箱、关系图与统计（⌥⌘0）")
    }

    @ToolbarContentBuilder private var classicToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { bookshelfMenu }
        ToolbarItemGroup(placement: .primaryAction) { writeButtons; lookButtons; inspectorButton }
    }

    #if compiler(>=6.2)
    /// macOS 26：每组按钮各自一颗玻璃胶囊
    @available(macOS 26.0, *)
    @ToolbarContentBuilder private var capsuleToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) { bookshelfMenu }
        ToolbarItemGroup(placement: .primaryAction) { writeButtons }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItemGroup(placement: .primaryAction) { lookButtons }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) { inspectorButton }
    }
    #endif
}

private struct EditorColumn: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    let format: EditorFormat, typewriter: Bool, spotlight: Bool, autoPair: Bool, focusMode: Bool
    @Binding var showSprint: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if let c = store.externalConflict {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("「\(c.chapterTitle)」在磁盘上被其他设备或程序修改了。").font(.callout); Spacer()
                    Button("加载磁盘版") { store.resolveExternalConflict(useDisk: true) }.controlSize(.small)
                    Button("保留本地版") { store.resolveExternalConflict(useDisk: false) }.controlSize(.small)
                }.padding(.horizontal, 14).padding(.vertical, 8).background(Color.orange.opacity(0.14))
                .transition(.move(edge: .top).combined(with: .opacity))
                Divider()
            }
            HStack(spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    EditorView(store: store, chapterID: store.selectedChapterID, reloadToken: store.reloadToken,
                               format: format, typewriter: typewriter, spotlight: spotlight, autoPair: autoPair) { handleAction($0) }
                    if let entry = app.quickLookupEntry {
                        QuickLookupCard(app: app, store: store, entry: entry)
                            .padding(16)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.94, anchor: .topTrailing).combined(with: .opacity),
                                removal: .scale(scale: 0.96, anchor: .topTrailing).combined(with: .opacity)
                            ))
                    }
                    if let toast = app.toastMessage {
                        Text(toast).font(.caption.weight(.medium)).foregroundStyle(.primary)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .adaptiveGlass(in: Capsule())
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, focusMode ? 18 : 54)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if !focusMode {
                        StatusBar(stats: store.stats, sprint: app.sprint, speech: app.speech, buffered: store.bufferedSummary, theme: format.theme, showSprint: $showSprint)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.horizontal, 14).padding(.bottom, 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: app.quickLookupEntry?.id)
                .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: app.toastMessage)
                .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: focusMode)

                if let refID = store.referenceChapterID, !focusMode {
                    Divider()
                    ReferencePane(store: store, chapterID: refID, theme: format.theme)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: store.referenceChapterID != nil)
        }
        .animation(Motion.resolve(Motion.smooth, reduceMotion: reduceMotion), value: store.externalConflict?.id)
        .navigationTitle(store.selectedChapterID.flatMap { store.chapter($0)?.title } ?? store.manifest.title)
        .navigationSubtitle(store.manifest.title)
        .onReceive(store.stats.$total) { app.sprint.updateProgress(currentTotalWords: $0) }
    }

    private func handleAction(_ action: EditorView.EditorContextAction) {
        switch action {
        case .quickLookupCard(let e): app.quickLookupEntry = e
        case .lookupCodex(let e):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = e.id
        case .addCodex(let name, let kind):
            var e = CodexEntry(kind: kind, name: name); if kind == .foreshadow { e.plantedChapter = store.selectedChapterID }
            store.notes.data.codex.append(e); store.notes.scheduleSave()
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = e.id
        case .searchBook(let q): app.prefilledSearchQuery = q; app.activeSheet = .search
        case .renameEntity(let q): app.openRenameEntity(initial: q)
        case .speakFrom(let loc, let text): app.speech.speak(text, baseOffset: loc) { [weak app] in app?.highlightSpeechRange($0) }
        case .stopSpeaking: app.speech.stop()
        }
    }
}

/// 正文内零打断浮窗速查卡（⌥⌘D 或右键触发）：一眼看清人物状态、最近演变与直接关系
private struct QuickLookupCard: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    let entry: CodexEntry

    var body: some View {
        let live = store.notes.data.codex.first { $0.id == entry.id } ?? entry
        let rels = store.notes.relations(for: live.id)
        let byID = Dictionary(store.notes.data.codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: live.kind.symbol).foregroundStyle(live.kind == .faction ? .orange : Color.accentColor)
                Text(live.name.isEmpty ? "（未命名）" : live.name).font(.headline)
                Text(live.kind.label).font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 1).background(Color.primary.opacity(0.07), in: Capsule())
                if let st = live.status, st != .active {
                    Text(st.label).font(.caption2).foregroundStyle(st == .deceased ? .red : .secondary)
                        .padding(.horizontal, 6).padding(.vertical, 1).background((st == .deceased ? Color.red : Color.secondary).opacity(0.16), in: Capsule())
                } else if live.kind == .foreshadow {
                    Text(live.resolved ? "已回收" : "未回收").font(.caption2)
                        .padding(.horizontal, 6).padding(.vertical, 1).background((live.resolved ? Color.green : Color.orange).opacity(0.18), in: Capsule())
                }
                Spacer()
                Button { app.quickLookupEntry = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain).keyboardShortcut(.escape, modifiers: [])
            }
            if let a = live.aliases, !a.isEmpty { Text("别名：\(a)").font(.caption).foregroundStyle(.secondary) }
            if !live.detail.isEmpty { Text(live.detail).font(.callout).lineLimit(4) }
            if let evs = live.events, !evs.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("最近演变").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(evs.suffix(3)) { ev in
                        HStack(spacing: 4) {
                            if let cid = ev.chapterID, let ch = store.chapter(cid) { Text(ch.title).font(.caption2).foregroundStyle(Color.accentColor) }
                            Text(ev.note).font(.caption).lineLimit(1)
                        }
                    }
                }
            }
            if !rels.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("人物/势力关系（\(rels.count)）").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(rels.prefix(4)) { r in
                        let oid = r.fromID == live.id ? r.toID : r.fromID, arrow = !r.directed ? "↔" : (r.fromID == live.id ? "→" : "←")
                        HStack(spacing: 4) {
                            Circle().fill(r.tone.color).frame(width: 6, height: 6)
                            Text("\(arrow) \(byID[oid]?.name ?? "?")").font(.caption.weight(.medium))
                            Text(r.label).font(.caption2).foregroundStyle(r.tone.color)
                        }
                    }
                }
            }
            Divider()
            HStack(spacing: 8) {
                Button("编辑设定") {
                    app.quickLookupEntry = nil
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector)
                    store.notes.revealEntryID = live.id
                }
                if live.kind == .character || live.kind == .faction {
                    Button("关系图") { app.quickLookupEntry = nil; app.activeSheet = .relationGraph }
                }
                if !live.name.isEmpty {
                    Button("全书改名") { app.quickLookupEntry = nil; app.openRenameEntity(initial: live.name) }
                }
                Spacer()
                Text("Esc 关闭").font(.caption2).foregroundStyle(.tertiary)
            }.controlSize(.small)
        }
        .padding(13).frame(width: 316)
        .adaptiveGlass(in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StatusBar: View {
    @ObservedObject var stats: StatsStore
    @ObservedObject var sprint: WritingSprint
    @ObservedObject var speech: SpeechProofreader
    let buffered: (chapters: Int, words: Int), theme: EditorTheme
    @Binding var showSprint: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("本章 \(stats.currentChapter.formatted()) 字").contentTransition(.numericText()).lineLimit(1)
                if stats.selectedWords > 0 {
                    Text("选中 \(stats.selectedWords.formatted())").contentTransition(.numericText()).foregroundStyle(Color.accentColor).lineLimit(1)
                }
                Text("·").foregroundStyle(.tertiary)
                Text("全书 \(SidebarFormat.volumeWords(stats.total))").contentTransition(.numericText()).lineLimit(1)
                if buffered.chapters > 0 {
                    Text("·").foregroundStyle(.tertiary)
                    Text("存稿 \(buffered.chapters)章").lineLimit(1).help("已标“存稿”：\(buffered.chapters) 章 · \(buffered.words.formatted()) 字")
                }
            }
            if let err = stats.saveError {
                Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).lineLimit(1)
            } else if let saved = stats.lastSaved {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(.green.opacity(0.8))
                    Text(saved.formatted(date: .omitted, time: .shortened)).lineLimit(1)
                }.help("已自动保存")
            }
            if speech.isSpeaking {
                Divider().frame(height: 12)
                HStack(spacing: 5) {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                    Button(speech.isPaused ? "继续" : "暂停") { speech.togglePause() }.buttonStyle(.borderless)
                    Button("停止") { speech.stop() }.buttonStyle(.borderless)
                }
            }
            if sprint.active {
                let w = sprint.written(currentTotalWords: stats.total)
                Divider().frame(height: 12)
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text(sprint.mode == .timed ? "\(sprint.formattedRemaining) · +\(w)字" : "\(w)/\(sprint.targetWords)字").contentTransition(.numericText()).lineLimit(1)
                    Button("结束") { sprint.stop() }.buttonStyle(.borderless)
                }
            } else if let msg = sprint.finishedBanner {
                Divider().frame(height: 12)
                HStack(spacing: 4) { Text(msg).foregroundStyle(.green).lineLimit(1); Button("×") { sprint.finishedBanner = nil }.buttonStyle(.borderless) }
            }
            Divider().frame(height: 12)
            Button { showSprint.toggle() } label: {
                Label(sprint.active ? "冲刺中" : "冲刺", systemImage: "flame").labelStyle(.titleAndIcon).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("码字冲刺：定时或定字倒计时（今日目标见左侧卡片）")
            .popover(isPresented: $showSprint, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("码字冲刺").font(.headline)
                    Picker("方式", selection: $sprint.mode) { ForEach(WritingSprint.Mode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    if sprint.mode == .timed { Stepper("时长：\(sprint.targetMinutes) 分钟", value: $sprint.targetMinutes, in: 5...180, step: 5) }
                    else { Stepper("目标：\(sprint.targetWords) 字", value: $sprint.targetWords, in: 200...20000, step: 200) }
                    HStack {
                        if sprint.active { Text("已写 \(sprint.written(currentTotalWords: stats.total)) 字").font(.callout).foregroundStyle(.secondary); Spacer(); Button("停止") { sprint.stop() } }
                        else { Spacer(); Button("开始冲刺") { sprint.start(currentTotalWords: stats.total) }.keyboardShortcut(.defaultAction) }
                    }
                }.padding(14).frame(width: 260)
            }
        }
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        .padding(.horizontal, 14).padding(.vertical, 6)
        .adaptiveGlass(in: Capsule())
        .animation(Motion.resolve(.easeOut(duration: 0.18), reduceMotion: reduceMotion), value: stats.currentChapter)
        .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: sprint.active)
    }
}

struct ExportSheet: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format: ExportFormat = .webTxt
    @AppStorage("exportIncludeVolumes") private var includeVolumes = true
    @AppStorage("webBlankLine") private var webBlankLine = true
    enum ScopeMode: String, CaseIterable, Identifiable { case all = "全书", current = "仅当前章", volumes = "按卷选择", range = "按章节范围", buffered = "仅存稿"; var id: String { rawValue } }
    @State private var scopeMode: ScopeMode = .all
    @State private var chosen: Set<UUID> = []
    @State private var rangeFrom = 1
    @State private var rangeTo = 1
    @State private var message = ""
    @State private var issueSummary = ""
    private var totalChapters: Int { max(1, store.allChapters.count) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导出").font(.headline)
            Picker("格式", selection: $format) { ForEach(ExportFormat.allCases) { Text($0.label).tag($0) } }.pickerStyle(.radioGroup)
            TextField("作者署名（可不填）", text: Binding(get: { store.manifest.author ?? "" }, set: { store.manifest.author = $0.isEmpty ? nil : $0; store.saveManifest() })).textFieldStyle(.roundedBorder)
            if format == .webTxt || format == .chapterFiles { Toggle("段与段之间空一行（“复制本章”也按这个来）", isOn: $webBlankLine) }
            Toggle("包含卷名", isOn: $includeVolumes)
            Picker("范围", selection: $scopeMode) { ForEach(ScopeMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
            if scopeMode == .volumes {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(store.manifest.volumes) { v in
                            Toggle(v.title, isOn: Binding(get: { chosen.contains(v.id) }, set: { if $0 { chosen.insert(v.id) } else { chosen.remove(v.id) } }))
                        }
                    }
                }.frame(maxHeight: 110)
            } else if scopeMode == .range {
                HStack(spacing: 12) { Stepper("从第 \(rangeFrom) 章", value: $rangeFrom, in: 1...totalChapters); Stepper("到第 \(rangeTo) 章", value: $rangeTo, in: rangeFrom...totalChapters) }.font(.callout)
            } else if scopeMode == .buffered {
                let b = store.bufferedSummary; Text("当前“存稿”章节：\(b.chapters) 章，共 \(b.words.formatted()) 字。").font(.callout).foregroundStyle(.secondary)
            }
            if !issueSummary.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text("书稿体检：\(issueSummary)").font(.callout).foregroundStyle(.secondary).lineLimit(2); Spacer()
                    Button("查看") { dismiss(); DispatchQueue.main.async { app.activeSheet = .bookCheck } }.controlSize(.small)
                }
            }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb(); message = "已复制到剪贴板。" }
                Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导出…", action: runExport).keyboardShortcut(.defaultAction)
                    .disabled((scopeMode == .volumes && chosen.isEmpty) || (scopeMode == .current && store.selectedChapterID == nil) || (scopeMode == .buffered && store.bufferedSummary.chapters == 0))
            }
        }
        .padding(20).frame(width: 520)
        .task {
            rangeFrom = 1; rangeTo = totalChapters
            let issues = await BookCheck.runAsync(store, minWords: UserDefaults.standard.object(forKey: "bookCheckMinWords") as? Int ?? 1000)
            issueSummary = BookIssue.Kind.allCases.compactMap { k in let n = issues.filter { $0.kind == k }.count; return n == 0 ? nil : "\(k.rawValue) \(n)" }.joined(separator: "、")
        }
    }

    private func runExport() {
        let panel = NSSavePanel(), cur = scopeMode == .current ? store.selectedChapterID.flatMap { store.chapter($0) } : nil
        let suffix = scopeMode == .current ? (cur.map { " " + $0.title } ?? "") : (scopeMode == .range ? " 第\(rangeFrom)-\(rangeTo)章" : (scopeMode == .buffered ? " 存稿" : ""))
        let base = store.manifest.title + suffix
        panel.nameFieldStringValue = format == .chapterFiles ? base + " 分章" : base + "." + format.ext
        if format == .chapterFiles { panel.message = "将新建这个文件夹，每章一个 TXT" }
        else if let type = UTType(filenameExtension: format.ext) { panel.allowedContentTypes = [type] }
        panel.canCreateDirectories = true; guard panel.runModal() == .OK, let url = panel.url else { return }
        let book: ExportBook = switch scopeMode {
        case .all: Exporter.makeBook(store, includeVolumeTitles: includeVolumes)
        case .current: Exporter.makeBook(store, chapterIDs: cur.map { Set([$0.id]) }, includeVolumeTitles: includeVolumes)
        case .volumes: Exporter.makeBook(store, volumeIDs: chosen, includeVolumeTitles: includeVolumes)
        case .range: Exporter.makeBook(store, chapterRange: (rangeFrom - 1)...(rangeTo - 1), includeVolumeTitles: includeVolumes)
        case .buffered: Exporter.makeBook(store, statusFilter: [.buffered], includeVolumeTitles: includeVolumes)
        }
        do {
            if format == .chapterFiles {
                let dir = try Exporter.chapterFiles(book, to: url)
                message = "已导出 \(book.parts.reduce(0) { $0 + $1.chapters.count }) 个文件到：\(dir.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dir])
            } else {
                try Exporter.export(book, format: format, to: url)
                message = "已导出：\(url.lastPathComponent)"; NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        } catch { message = "导出失败：\(error.localizedDescription)" }
    }
}

struct NameSheet: View {
    let title: String, placeholder: String, initial: String, action: String, commit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField(placeholder, text: $text).textFieldStyle(.roundedBorder).onSubmit(submit)
            HStack { Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction); Button(action, action: submit).keyboardShortcut(.defaultAction).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(20).frame(width: 360).onAppear { text = initial }
    }
    private func submit() { guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }; commit(text); dismiss() }
}
