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

    private var format: EditorFormat {
        EditorFormat(fontFamily: fontFamily, fontSize: fontSize, lineHeight: lineHeight, paragraphSpacing: paragraphSpacing,
                     indentChars: indentChars, theme: EditorTheme.resolve(theme, dark: colorScheme == .dark), columnWidth: columnWidth)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(store: store).navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 360)
        } detail: {
            HStack(spacing: 0) {
                EditorColumn(app: app, store: store, format: format, typewriter: typewriter || app.focusMode,
                             spotlight: spotlight, autoPair: autoPair, focusMode: app.focusMode, showSprint: $showSprint)
                if showInspector && !app.focusMode {
                    Divider()
                    InspectorView(store: store, notes: store.notes) { app.activeSheet = .relationGraph }.frame(width: 316)
                }
            }.background(Color(nsColor: format.theme.background))
        }
        .toolbar { toolbar }
        .onChange(of: app.focusMode) { focus in withAnimation(.easeInOut(duration: 0.2)) { columns = focus ? .detailOnly : .all } }
        .sheet(item: $app.activeSheet) { sheetView($0) }
        .onAppear {
            let d = UserDefaults.standard
            guard !d.bool(forKey: "didShowWelcome"), !SelfTest.isActive else { return }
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
        case .newBook: NameSheet(title: "新建书", placeholder: "书名", initial: "", action: "创建") { app.newBook(title: $0) }
        case .renameBook: NameSheet(title: "重命名这本书", placeholder: "书名", initial: store.manifest.title, action: "确定") { app.renameBook($0) }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Menu {
                ForEach(app.books, id: \.self) { url in
                    Button { app.open(url) } label: { url == store.folder ? Label(app.title(of: url), systemImage: "checkmark") : Label(app.title(of: url), systemImage: "book") }
                }
                Divider()
                Button("书架管理…") { app.activeSheet = .bookshelf }
                Button("新建书…") { app.activeSheet = .newBook }
                Button("导入书稿（TXT / Word）…") { app.activeSheet = .importBook }
                Button("重命名这本书…") { app.activeSheet = .renameBook }
            } label: { Label("书架", systemImage: "books.vertical") }.help("切换、新建或管理书架")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { store.addChapter() } label: { Label("新章节", systemImage: "square.and.pencil") }.help("新建章节 ⌘N")
            Button { app.activeSheet = .quickSwitcher } label: { Label("快跳", systemImage: "bolt") }.help("快速跳转 ⌘P")
            Button { app.prefilledSearchQuery = ""; app.activeSheet = .search } label: { Label("搜索", systemImage: "magnifyingglass") }.help("全书搜索替换 ⇧⌘F")
            Button { app.activeSheet = .relationGraph } label: { Label("关系图", systemImage: "point.3.connected.trianglepath.dotted") }.help("人物与势力关系图 ⌥⌘G")
            Button { showFormat.toggle() } label: { Label("排版", systemImage: "textformat.size") }.help("字体、行距、主题")
                .popover(isPresented: $showFormat, arrowEdge: .bottom) { FormatControls().padding(16).frame(width: FormatControls.panelWidth) }
            Button { app.toggleFocus() } label: { Label("专注", systemImage: app.focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.help("专注模式 ⇧⌘↩")
            Menu {
                Button(store.referenceChapterID == nil ? "参考章节分屏对照…" : "关闭参考章节分屏") { app.toggleReferencePane() }
                Button("码字冲刺…") { showSprint = true }
                Button(app.speech.isSpeaking ? "停止朗读校对" : "从光标处朗读校对") { app.speakFromCurrentEditor() }
                Divider()
                Button("本章历史版本…") { app.activeSheet = .history }
                Button("书稿体检…") { app.activeSheet = .bookCheck }
                Button("排版整理…") { app.activeSheet = .cleanup }
                Button("回收站…") { app.activeSheet = .trash }
                Divider()
                Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb() }
                Button("导出…") { app.activeSheet = .export }
                Divider()
                Toggle("打字机滚动", isOn: $typewriter); Toggle("段落聚光灯", isOn: $spotlight); Toggle("中文引号自动补全", isOn: $autoPair)
                Button("立即备份") { app.backup(silent: false) }
            } label: { Label("更多", systemImage: "ellipsis.circle") }
            Button { showInspector.toggle() } label: { Label("资料栏", systemImage: "sidebar.right") }.help("设定库、大纲、关系图、统计 ⌥⌘0")
        }
    }
}

private struct EditorColumn: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    let format: EditorFormat, typewriter: Bool, spotlight: Bool, autoPair: Bool, focusMode: Bool
    @Binding var showSprint: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let c = store.externalConflict {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("「\(c.chapterTitle)」在磁盘上被其他设备或程序修改了。").font(.callout); Spacer()
                    Button("加载磁盘版") { store.resolveExternalConflict(useDisk: true) }.controlSize(.small)
                    Button("保留本地版") { store.resolveExternalConflict(useDisk: false) }.controlSize(.small)
                }.padding(.horizontal, 14).padding(.vertical, 8).background(Color.orange.opacity(0.14))
                Divider()
            }
            HStack(spacing: 0) {
                EditorView(store: store, chapterID: store.selectedChapterID, reloadToken: store.reloadToken,
                           format: format, typewriter: typewriter, spotlight: spotlight, autoPair: autoPair) { handleAction($0) }
                if let refID = store.referenceChapterID, !focusMode { Divider(); ReferencePane(store: store, chapterID: refID, theme: format.theme) }
            }
            if !focusMode {
                StatusBar(stats: store.stats, sprint: app.sprint, speech: app.speech, buffered: store.bufferedSummary, theme: format.theme, showSprint: $showSprint)
            }
        }
        .navigationTitle(store.selectedChapterID.flatMap { store.chapter($0)?.title } ?? store.manifest.title)
        .navigationSubtitle(store.manifest.title)
        .onReceive(store.stats.$total) { app.sprint.updateProgress(currentTotalWords: $0) }
    }

    private func handleAction(_ action: EditorView.EditorContextAction) {
        switch action {
        case .lookupCodex(let e):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = e.id
        case .addCodex(let name, let kind):
            var e = CodexEntry(kind: kind, name: name); if kind == .foreshadow { e.plantedChapter = store.selectedChapterID }
            store.notes.data.codex.append(e); store.notes.scheduleSave()
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); store.notes.revealEntryID = e.id
        case .searchBook(let q): app.prefilledSearchQuery = q; app.activeSheet = .search
        case .speakFrom(let loc, let text): app.speech.speak(text, baseOffset: loc) { [weak app] in app?.highlightSpeechRange($0) }
        case .stopSpeaking: app.speech.stop()
        }
    }
}

struct StatusBar: View {
    @ObservedObject var stats: StatsStore
    @ObservedObject var sprint: WritingSprint
    @ObservedObject var speech: SpeechProofreader
    let buffered: (chapters: Int, words: Int), theme: EditorTheme
    @Binding var showSprint: Bool
    @AppStorage(Pref.dailyGoal) private var goal = 3000

    var body: some View {
        HStack(spacing: 10) {
            Text("本章 \(stats.currentChapter.formatted()) 字").lineLimit(1)
            if stats.selectedWords > 0 { Text("选中 \(stats.selectedWords.formatted())").foregroundStyle(Color.accentColor).lineLimit(1) }
            Text("全书 \(SidebarFormat.volumeWords(stats.total))").lineLimit(1)
            if buffered.chapters > 0 { Text("存稿 \(buffered.chapters)章").lineLimit(1).help("已标“存稿”：\(buffered.chapters) 章 · \(buffered.words.formatted()) 字") }
            if let err = stats.saveError { Label(err, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).lineLimit(1) }
            else if let saved = stats.lastSaved { Text("已保存 \(saved.formatted(date: .omitted, time: .shortened))").lineLimit(1) }
            Spacer(minLength: 4)
            if speech.isSpeaking {
                HStack(spacing: 5) {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                    Button(speech.isPaused ? "继续" : "暂停") { speech.togglePause() }.buttonStyle(.borderless)
                    Button("停止") { speech.stop() }.buttonStyle(.borderless)
                }
            }
            if sprint.active {
                let w = sprint.written(currentTotalWords: stats.total)
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text(sprint.mode == .timed ? "\(sprint.formattedRemaining) · +\(w)字" : "\(w)/\(sprint.targetWords)字").lineLimit(1)
                    Button("结束") { sprint.stop() }.buttonStyle(.borderless)
                }
            } else if let msg = sprint.finishedBanner {
                HStack(spacing: 4) { Text(msg).foregroundStyle(.green).lineLimit(1); Button("×") { sprint.finishedBanner = nil }.buttonStyle(.borderless) }
            }
            Button { showSprint.toggle() } label: {
                HStack(spacing: 6) {
                    Text("今日 \(max(0, stats.today).formatted())/\(goal.formatted())").lineLimit(1)
                    ProgressView(value: min(1, Double(max(0, stats.today)) / Double(max(1, goal)))).frame(width: 64).tint(stats.today >= goal ? .green : .accentColor)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("点击开启码字冲刺")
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
        .font(.caption.monospacedDigit()).foregroundStyle(Color(nsColor: theme.text).opacity(0.68))
        .padding(.horizontal, 14).frame(height: 26).background(Color(nsColor: theme.background))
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
