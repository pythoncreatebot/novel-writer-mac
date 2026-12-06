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
    /// 不订阅整个 store：切章、改卷章结构时只有编辑器那一栏（EditorColumn）重算，
    /// 不用把整个窗口（分栏、工具栏、资料栏、十几个弹窗）的 body 再算一遍
    let store: BookStore

    @AppStorage(Pref.fontFamily) private var fontFamily = "Songti SC"
    @AppStorage(Pref.fontSize) private var fontSize = 18.0
    @AppStorage(Pref.lineHeight) private var lineHeight = 1.8
    @AppStorage(Pref.paragraphSpacing) private var paragraphSpacing = 10.0
    @AppStorage(Pref.indentChars) private var indentChars = 2.0
    @AppStorage(Pref.theme) private var theme = EditorTheme.autoRaw
    @AppStorage(Pref.columnWidth) private var columnWidth = 760.0
    @AppStorage(Pref.typewriter) private var typewriter = false
    @AppStorage(Pref.showInspector) private var showInspector = true

    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var showFormat = false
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
                EditorColumn(store: store, format: format, typewriter: typewriter || app.focusMode, focusMode: app.focusMode)
                if showInspector && !app.focusMode {
                    Divider()
                    InspectorView(store: store, notes: store.notes)
                        .frame(width: 300)
                }
            }
            .background(Color(nsColor: format.theme.background))
        }
        .toolbar { toolbar }
        .onChange(of: app.focusMode) { focus in
            withAnimation(.easeInOut(duration: 0.2)) { columns = focus ? .detailOnly : .all }
        }
        .sheet(isPresented: $app.showSearch) { SearchSheet(store: store) }
        .sheet(isPresented: $app.showCleanup) { CleanupSheet(store: store) }
        .sheet(isPresented: $app.showTrash) { TrashSheet(store: store) }
        .sheet(isPresented: $app.showExport) { ExportSheet(app: app, store: store) }
        .sheet(isPresented: $app.showImport) { ImportSheet(app: app) }
        .sheet(isPresented: $app.showRenumber) { RenumberSheet(store: store) }
        .sheet(isPresented: $app.showBookCheck) { BookCheckSheet(store: store) }
        .sheet(isPresented: $app.showWelcome) { WelcomeSheet(app: app) }
        .onAppear {
            // 第一次打开、书架上只有一本空书时显示欢迎页；已经在写的人不打扰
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

    /// 把 TXT/DOCX 拖到窗口上：打开导入面板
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
                Button("新建书…") { app.showNewBook = true }
                Button("导入书稿（TXT / Word）…") { app.showImport = true }
                Button("重命名这本书…") { app.showRenameBook = true }
            } label: {
                Label("书架", systemImage: "books.vertical")
            }
            .help("切换或新建书")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { store.addChapter() } label: { Label("新章节", systemImage: "square.and.pencil") }
                .help("新建章节 ⌘N")
            Button { app.showSearch = true } label: { Label("搜索替换", systemImage: "magnifyingglass") }
                .help("全书搜索替换 ⇧⌘F")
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
                Divider()
                Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb() }
                Button("导出…") { app.showExport = true }
                Divider()
                Toggle("打字机滚动", isOn: $typewriter)
                Button("立即备份到 iCloud 云盘") { app.backup(silent: false) }
            } label: {
                Label("更多", systemImage: "ellipsis.circle")
            }
            Button { showInspector.toggle() } label: { Label("资料栏", systemImage: "sidebar.right") }
                .help("设定库、大纲、统计 ⌥⌘0")
        }
    }
}

// MARK: - 编辑器一栏

/// 编辑器 + 状态栏 + 窗口标题：切章时只有这一栏跟着 store 重算
private struct EditorColumn: View {
    @ObservedObject var store: BookStore
    let format: EditorFormat
    let typewriter: Bool
    let focusMode: Bool

    var body: some View {
        VStack(spacing: 0) {
            EditorView(store: store,
                       chapterID: store.selectedChapterID,
                       reloadToken: store.reloadToken,
                       format: format,
                       typewriter: typewriter)
            if !focusMode {
                StatusBar(stats: store.stats, theme: format.theme)
            }
        }
        .navigationTitle(store.selectedChapterID.flatMap { store.chapter($0)?.title } ?? store.manifest.title)
        .navigationSubtitle(store.manifest.title)
    }
}

// MARK: - 底部状态栏

struct StatusBar: View {
    @ObservedObject var stats: StatsStore
    let theme: EditorTheme
    @AppStorage(Pref.dailyGoal) private var goal = 3000

    var body: some View {
        HStack(spacing: 16) {
            Text("本章 \(stats.currentChapter.formatted()) 字")
            Text("全书 \(stats.total.formatted()) 字")
            if let err = stats.saveError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .help("正文仍在编辑器里，没有丢。请检查磁盘空间或书稿文件夹权限，修好后继续打字会自动重试。")
            } else if let saved = stats.lastSaved {
                Text("已保存 \(saved.formatted(date: .omitted, time: .shortened))")
                    .help("停笔约 1 秒自动保存；切换章节、切到其他应用、退出时也会保存。")
            }
            Spacer()
            Text("今日 \(max(0, stats.today).formatted()) / \(goal.formatted())")
            ProgressView(value: min(1, Double(max(0, stats.today)) / Double(max(1, goal))))
                .frame(width: 90)
                .tint(stats.today >= goal ? .green : .accentColor)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(Color(nsColor: theme.text).opacity(0.6))
        .padding(.horizontal, 16)
        .frame(height: 26)
        .background(Color(nsColor: theme.background))
    }
}

// MARK: - 导出

struct ExportSheet: View {
    @ObservedObject var app: AppModel
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    // 记住上次的导出选项
    @AppStorage("exportFormat") private var format: ExportFormat = .webTxt
    @AppStorage("exportIncludeVolumes") private var includeVolumes = true
    @AppStorage("webBlankLine") private var webBlankLine = true
    @State private var allVolumes = true
    @State private var onlyCurrentChapter = false
    @State private var chosen: Set<UUID> = []
    @State private var message = ""
    @State private var issueSummary = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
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
            Toggle("只导出当前章节", isOn: $onlyCurrentChapter)
                .disabled(store.selectedChapterID == nil)
            Toggle("导出全书", isOn: $allVolumes)
                .disabled(onlyCurrentChapter)
            if !allVolumes && !onlyCurrentChapter {
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(store.manifest.volumes) { v in
                            Toggle(v.title, isOn: Binding(get: { chosen.contains(v.id) },
                                                          set: { if $0 { chosen.insert(v.id) } else { chosen.remove(v.id) } }))
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
            if !issueSummary.isEmpty {
                // 导出前顺手体检一下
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
                    .disabled(!onlyCurrentChapter && !allVolumes && chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            let min = UserDefaults.standard.object(forKey: "bookCheckMinWords") as? Int ?? 1000
            let issues = BookCheck.run(store, minWords: min)
            issueSummary = BookIssue.Kind.allCases.compactMap { k in
                let n = issues.filter { $0.kind == k }.count
                return n == 0 ? nil : "\(k.rawValue) \(n)"
            }.joined(separator: "、")
        }
    }

    private func runExport() {
        let panel = NSSavePanel()
        let current = onlyCurrentChapter ? store.selectedChapterID.flatMap { store.chapter($0) } : nil
        let base = store.manifest.title + (current.map { " " + $0.title } ?? "")
        panel.nameFieldStringValue = format == .chapterFiles ? base + " 分章" : base + "." + format.ext
        if format == .chapterFiles {
            panel.message = "将新建这个文件夹，每章一个 TXT"
        } else if let type = UTType(filenameExtension: format.ext) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let book = Exporter.makeBook(store, volumeIDs: allVolumes || current != nil ? nil : chosen,
                                     chapterIDs: current.map { Set([$0.id]) }, includeVolumeTitles: includeVolumes)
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
