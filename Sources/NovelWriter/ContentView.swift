import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        ContentView(app: app, store: app.store)
            .id(ObjectIdentifier(app.store))
    }
}

struct ContentView: View {
    @ObservedObject var app: AppModel
    /// 不订阅整个 store：切章、改卷章结构时只有编辑器那一栏（EditorColumn）重算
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
        EditorFormat(fontFamily: fontFamily, fontSize: fontSize, lineHeight: lineHeight,
                     paragraphSpacing: paragraphSpacing, indentChars: indentChars,
                     theme: EditorTheme.resolve(theme, dark: colorScheme == .dark), columnWidth: columnWidth)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(store: store)
                .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 380)
        } detail: {
            HStack(spacing: 0) {
                EditorColumn(app: app, store: store, format: format,
                             typewriter: typewriter || app.focusMode,
                             spotlight: spotlight,
                             autoPair: autoPair,
                             focusMode: app.focusMode)
                if showInspector && !app.focusMode {
                    Divider()
                    InspectorView(store: store, notes: store.notes) { app.showRelationGraph = true }
                        .frame(width: 310)
                }
            }
            .background(Color(nsColor: format.theme.background))
        }
        .toolbar { toolbar }
        .onChange(of: app.focusMode) { focus in
            withAnimation(.easeInOut(duration: 0.2)) { columns = focus ? .detailOnly : .all }
        }
        .sheet(isPresented: $app.showSearch) { SearchSheet(store: store, initialQuery: app.prefilledSearchQuery) }
        .sheet(isPresented: $app.showCleanup) { CleanupSheet(store: store) }
        .sheet(isPresented: $app.showTrash) { TrashSheet(store: store) }
        .sheet(isPresented: $app.showExport) { ExportSheet(app: app, store: store) }
        .sheet(isPresented: $app.showImport) { ImportSheet(app: app) }
        .sheet(isPresented: $app.showRenumber) { RenumberSheet(store: store) }
        .sheet(isPresented: $app.showBookCheck) { BookCheckSheet(store: store) }
        .sheet(isPresented: $app.showWelcome) { WelcomeSheet(app: app) }
        .sheet(isPresented: $app.showQuickSwitcher) { QuickSwitcherSheet(app: app, store: store) }
        .sheet(isPresented: $app.showBookshelf) { BookshelfSheet(app: app) }
        .sheet(isPresented: $app.showRelationGraph) { RelationGraphSheet(store: store, notes: store.notes) }
        .onAppear {
            let d = UserDefaults.standard
            guard !d.bool(forKey: "didShowWelcome"), !SelfTest.isActive else { return }
            d.set(true, forKey: "didShowWelcome")
            if app.books.count <= 1 && store.stats.total == 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.showWelcome = true }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in acceptManuscriptDrop(providers) }
        .sheet(isPresented: $app.showHistory) {
            if let id = store.selectedChapterID {
                HistorySheet(store: store, chapterID: id)
            } else {
                Text("未选择章节").padding(40)
            }
        }
        .sheet(isPresented: $app.showNewBook) {
            NameSheet(title: "新建书", placeholder: "书名", initial: "", action: "创建") { app.newBook(title: $0) }
        }
        .sheet(isPresented: $app.showRenameBook) {
            NameSheet(title: "重命名这本书", placeholder: "书名", initial: store.manifest.title, action: "确定") { app.renameBook($0) }
        }
    }

    private func acceptManuscriptDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            guard let url, Importer.supportedExtensions.contains(url.pathExtension.lowercased()) else { return }
            DispatchQueue.main.async {
                app.pendingImportURL = url
                app.showImport = true
            }
        }
        return true
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Menu {
                ForEach(app.books, id: \.self) { url in
                    Button {
                        app.open(url)
                    } label: {
                        if url == store.folder { Label(app.title(of: url), systemImage: "checkmark") } else { Text(app.title(of: url)) }
                    }
                }
                Divider()
                Button("书架管理…") { app.showBookshelf = true }
                Button("新建书…") { app.showNewBook = true }
                Button("导入书稿（TXT / Word）…") { app.showImport = true }
                Button("重命名这本书…") { app.showRenameBook = true }
            } label: {
                Label("书架", systemImage: "books.vertical")
            }
            .help("切换、新建或管理书架")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { store.addChapter() } label: { Label("新章节", systemImage: "square.and.pencil") }
                .help("新建章节 ⌘N")
            Button { app.showQuickSwitcher = true } label: { Label("快跳", systemImage: "bolt") }
                .help("快速跳转章节/设定/书 ⌘P")
            Button { app.prefilledSearchQuery = ""; app.showSearch = true } label: { Label("搜索替换", systemImage: "magnifyingglass") }
                .help("全书搜索替换 ⇧⌘F")
            Button { app.toggleReferencePane() } label: { Label("对照", systemImage: "rectangle.split.2x1") }
                .help("打开/关闭参考章节分屏 ⌥⌘\\")
            Button { app.showRelationGraph = true } label: { Label("关系图", systemImage: "point.3.connected.trianglepath.dotted") }
                .help("人物与势力关系图（思维导图） ⌥⌘G")
            Button { showSprint.toggle() } label: { Label("冲刺", systemImage: "timer") }
                .help("码字冲刺计时 / 定字")
                .popover(isPresented: $showSprint, arrowEdge: .bottom) {
                    SprintPopover(sprint: app.sprint, stats: store.stats)
                }
            Button { showFormat.toggle() } label: { Label("排版", systemImage: "textformat.size") }
                .help("字体、字号、行距、背景")
                .popover(isPresented: $showFormat, arrowEdge: .bottom) {
                    FormatControls().padding(16).frame(width: FormatControls.panelWidth)
                }
            Button { app.toggleFocus() } label: {
                Label("专注", systemImage: app.focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
            .help("专注模式 ⇧⌘↩")
            Menu {
                Button("本章历史版本…") { app.showHistory = true }
                Button("回收站…") { app.showTrash = true }
                Button("书稿体检…") { app.showBookCheck = true }
                Divider()
                Button(app.speech.isSpeaking ? "停止朗读校对" : "从光标处朗读校对") { app.speakFromCurrentEditor() }
                Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb() }
                Button("导出…") { app.showExport = true }
                Divider()
                Toggle("打字机滚动", isOn: $typewriter)
                Toggle("段落聚光灯", isOn: $spotlight)
                Toggle("中文引号自动补全", isOn: $autoPair)
                Button("立即备份") { app.backup(silent: false) }
            } label: {
                Label("更多", systemImage: "ellipsis.circle")
            }
            Button { showInspector.toggle() } label: { Label("资料栏", systemImage: "sidebar.right") }
                .help("设定库、大纲、统计 ⌥⌘0")
        }
    }
}

// MARK: - 编辑器一栏（含参考章节分屏与外部修改冲突提示）

private struct EditorColumn: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    let format: EditorFormat
    let typewriter: Bool
    let spotlight: Bool
    let autoPair: Bool
    let focusMode: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let conflict = store.externalConflict {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("「\(conflict.chapterTitle)」在磁盘上被其他设备或程序修改了。").font(.callout)
                    Spacer()
                    Button("加载磁盘版（本地进历史）") { store.resolveExternalConflict(useDisk: true) }
                        .controlSize(.small)
                    Button("保留我的版本（磁盘版进历史）") { store.resolveExternalConflict(useDisk: false) }
                        .controlSize(.small)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Color.orange.opacity(0.14))
                Divider()
            }

            HStack(spacing: 0) {
                EditorView(store: store,
                           chapterID: store.selectedChapterID,
                           reloadToken: store.reloadToken,
                           format: format,
                           typewriter: typewriter,
                           spotlight: spotlight,
                           autoPair: autoPair) { action in
                    handleEditorAction(action)
                }
                if let refID = store.referenceChapterID, !focusMode {
                    Divider()
                    ReferencePane(store: store, chapterID: refID, theme: format.theme)
                }
            }

            if !focusMode {
                StatusBar(stats: store.stats, sprint: app.sprint, speech: app.speech,
                          buffered: store.bufferedSummary, theme: format.theme)
            }
        }
        .navigationTitle(store.selectedChapterID.flatMap { store.chapter($0)?.title } ?? store.manifest.title)
        .navigationSubtitle(store.manifest.title)
        .onReceive(store.stats.$total) { total in app.sprint.updateProgress(currentTotalWords: total) }
    }

    private func handleEditorAction(_ action: EditorView.EditorContextAction) {
        switch action {
        case .lookupCodex(let entry):
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
            UserDefaults.standard.set(true, forKey: Pref.showInspector)
            store.notes.revealEntryID = entry.id
        case .addCodex(let name, let kind):
            var e = CodexEntry(kind: kind, name: name)
            if kind == .foreshadow { e.plantedChapter = store.selectedChapterID }
            store.notes.data.codex.append(e)
            store.notes.scheduleSave()
            UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
            UserDefaults.standard.set(true, forKey: Pref.showInspector)
            store.notes.revealEntryID = e.id
        case .searchBook(let q):
            app.prefilledSearchQuery = q
            app.showSearch = true
        case .speakFrom(let loc, let text):
            app.speech.speak(text, baseOffset: loc) { [weak app] r in app?.highlightSpeechRange(r) }
        case .stopSpeaking:
            app.speech.stop()
        }
    }
}

// MARK: - 底部状态栏

struct StatusBar: View {
    @ObservedObject var stats: StatsStore
    @ObservedObject var sprint: WritingSprint
    @ObservedObject var speech: SpeechProofreader
    let buffered: (chapters: Int, words: Int)
    let theme: EditorTheme
    @AppStorage(Pref.dailyGoal) private var goal = 3000

    var body: some View {
        HStack(spacing: 14) {
            Text("本章 \(stats.currentChapter.formatted()) 字")
            if stats.selectedWords > 0 {
                Text("选中 \(stats.selectedWords.formatted()) 字")
                    .foregroundStyle(Color.accentColor)
            }
            Text("全书 \(stats.total.formatted()) 字")
            if buffered.chapters > 0 {
                Text("存稿 \(buffered.chapters) 章 · \(SidebarFormat.volumeWords(buffered.words))")
                    .help("标记为“存稿”的章节合计")
            }
            if let err = stats.saveError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .help("正文仍在编辑器里，没有丢。请检查磁盘空间或书稿文件夹权限，修好后继续打字会自动重试。")
            } else if let saved = stats.lastSaved {
                Text("已保存 \(saved.formatted(date: .omitted, time: .shortened))")
                    .help("停笔约 1 秒自动保存；切换章节、切到其他应用、退出时也会保存。")
            }
            Spacer()
            if speech.isSpeaking {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor)
                    Button(speech.isPaused ? "继续" : "暂停") { speech.togglePause() }.buttonStyle(.borderless)
                    Button("停止") { speech.stop() }.buttonStyle(.borderless)
                }
            }
            if sprint.active {
                let w = sprint.written(currentTotalWords: stats.total)
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill").foregroundStyle(.orange)
                    Text(sprint.mode == .timed ? "\(sprint.formattedRemaining) · +\(w)字" : "冲刺 \(w)/\(sprint.targetWords)字")
                    Button("结束") { sprint.stop() }.buttonStyle(.borderless)
                }
            } else if let msg = sprint.finishedBanner {
                HStack(spacing: 4) {
                    Text(msg).foregroundStyle(.green)
                    Button("×") { sprint.finishedBanner = nil }.buttonStyle(.borderless)
                }
            }
            Text("今日 \(max(0, stats.today).formatted()) / \(goal.formatted())")
            ProgressView(value: min(1, Double(max(0, stats.today)) / Double(max(1, goal))))
                .frame(width: 80)
                .tint(stats.today >= goal ? .green : .accentColor)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Color(nsColor: theme.text).opacity(0.65))
        .padding(.horizontal, 16)
        .frame(height: 26)
        .background(Color(nsColor: theme.background))
    }
}

private struct SprintPopover: View {
    @ObservedObject var sprint: WritingSprint
    @ObservedObject var stats: StatsStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("码字冲刺").font(.headline)
            Picker("方式", selection: $sprint.mode) {
                ForEach(WritingSprint.Mode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)
            if sprint.mode == .timed {
                Stepper("时长：\(sprint.targetMinutes) 分钟", value: $sprint.targetMinutes, in: 5...180, step: 5)
            } else {
                Stepper("目标：\(sprint.targetWords) 字", value: $sprint.targetWords, in: 200...20000, step: 200)
            }
            HStack {
                if sprint.active {
                    Text("已写 \(sprint.written(currentTotalWords: stats.total)) 字").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("停止") { sprint.stop() }
                } else {
                    Spacer()
                    Button("开始冲刺") { sprint.start(currentTotalWords: stats.total) }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .frame(width: 260)
    }
}

// MARK: - 导出（支持全书 / 当前章 / 按卷 / 起止章范围 / 按章节状态）

struct ExportSheet: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format: ExportFormat = .webTxt
    @AppStorage("exportIncludeVolumes") private var includeVolumes = true
    @AppStorage("webBlankLine") private var webBlankLine = true

    enum ScopeMode: String, CaseIterable, Identifiable {
        case all = "全书"
        case current = "仅当前章"
        case volumes = "按卷选择"
        case range = "按章节范围"
        case buffered = "仅存稿章节"
        var id: String { rawValue }
    }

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
            Picker("格式", selection: $format) {
                ForEach(ExportFormat.allCases) { f in Text(f.label).tag(f) }
            }
            .pickerStyle(.radioGroup)
            TextField("作者署名（可不填）", text: Binding(get: { store.manifest.author ?? "" },
                                                 set: { store.manifest.author = $0.isEmpty ? nil : $0; store.saveManifest() }))
                .textFieldStyle(.roundedBorder)
            if format == .webTxt || format == .chapterFiles {
                Toggle("段与段之间空一行（关掉则只换行，“复制本章”也按这个来）", isOn: $webBlankLine)
            }
            Toggle("包含卷名", isOn: $includeVolumes)

            Picker("范围", selection: $scopeMode) {
                ForEach(ScopeMode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)

            if scopeMode == .volumes {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(store.manifest.volumes) { v in
                            Toggle(v.title, isOn: Binding(get: { chosen.contains(v.id) },
                                                          set: { if $0 { chosen.insert(v.id) } else { chosen.remove(v.id) } }))
                        }
                    }
                }
                .frame(maxHeight: 120)
            } else if scopeMode == .range {
                HStack(spacing: 12) {
                    Stepper("从第 \(rangeFrom) 章", value: $rangeFrom, in: 1...totalChapters)
                    Stepper("到第 \(rangeTo) 章", value: $rangeTo, in: rangeFrom...totalChapters)
                }
                .font(.callout)
            } else if scopeMode == .buffered {
                let buf = store.bufferedSummary
                Text("当前标记为“存稿”的章节：\(buf.chapters) 章，共 \(buf.words.formatted()) 字。")
                    .font(.callout).foregroundStyle(.secondary)
            }

            if !issueSummary.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    Text("书稿体检：\(issueSummary)").font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("查看") {
                        dismiss()
                        DispatchQueue.main.async { app.showBookCheck = true }
                    }
                    .controlSize(.small)
                }
            }
            if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary) }
            HStack {
                Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb(); message = "已复制到剪贴板，可直接粘贴到作者后台。" }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导出…") { runExport() }
                    .keyboardShortcut(.defaultAction)
                    .disabled((scopeMode == .volumes && chosen.isEmpty)
                              || (scopeMode == .current && store.selectedChapterID == nil)
                              || (scopeMode == .buffered && store.bufferedSummary.chapters == 0))
            }
        }
        .padding(20)
        .frame(width: 520)
        .task {
            rangeFrom = 1
            rangeTo = totalChapters
            let min = UserDefaults.standard.object(forKey: "bookCheckMinWords") as? Int ?? 1000
            let issues = await BookCheck.runAsync(store, minWords: min)
            issueSummary = BookIssue.Kind.allCases.compactMap { k in
                let n = issues.filter { $0.kind == k }.count
                return n == 0 ? nil : "\(k.rawValue) \(n)"
            }.joined(separator: "、")
        }
    }

    private func runExport() {
        let panel = NSSavePanel()
        let current = scopeMode == .current ? store.selectedChapterID.flatMap { store.chapter($0) } : nil
        let suffix: String
        switch scopeMode {
        case .current: suffix = current.map { " " + $0.title } ?? ""
        case .range: suffix = " 第\(rangeFrom)-\(rangeTo)章"
        case .buffered: suffix = " 存稿"
        default: suffix = ""
        }
        let base = store.manifest.title + suffix
        panel.nameFieldStringValue = format == .chapterFiles ? base + " 分章" : base + "." + format.ext
        if format == .chapterFiles {
            panel.message = "将新建这个文件夹，每章一个 TXT"
        } else if let type = UTType(filenameExtension: format.ext) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let book: ExportBook
        switch scopeMode {
        case .all:
            book = Exporter.makeBook(store, includeVolumeTitles: includeVolumes)
        case .current:
            book = Exporter.makeBook(store, chapterIDs: current.map { Set([$0.id]) }, includeVolumeTitles: includeVolumes)
        case .volumes:
            book = Exporter.makeBook(store, volumeIDs: chosen, includeVolumeTitles: includeVolumes)
        case .range:
            book = Exporter.makeBook(store, chapterRange: (rangeFrom - 1)...(rangeTo - 1), includeVolumeTitles: includeVolumes)
        case .buffered:
            book = Exporter.makeBook(store, statusFilter: [.buffered], includeVolumeTitles: includeVolumes)
        }
        do {
            if format == .chapterFiles {
                let dir = try Exporter.chapterFiles(book, to: url)
                message = "已导出 \(book.parts.reduce(0) { $0 + $1.chapters.count }) 个文件到：\(dir.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([dir])
            } else {
                try Exporter.export(book, format: format, to: url)
                message = "已导出：\(url.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        } catch {
            message = "导出失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 输入名称

struct NameSheet: View {
    let title: String
    let placeholder: String
    let initial: String
    let action: String
    let commit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            TextField(placeholder, text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action, action: submit).keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { text = initial }
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        commit(text)
        dismiss()
    }
}
