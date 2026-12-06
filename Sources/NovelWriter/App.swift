import AppKit
import SwiftUI

@main
struct NovelWriterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var app = AppModel()

    var body: some Scene {
        Window("小说写作", id: "main") {
            RootView(app: app)
                .frame(minWidth: 900, minHeight: 560)
        }
        .defaultSize(width: 1360, height: 860)
        .commands { AppCommands(app: app) }

        Settings {
            SettingsView(app: app)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        Pref.registerDefaults()
        AppAppearance.apply()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // CI 自检：NovelWriter --check-io <输出目录>
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--check-io") {
            let dir = args.indices.contains(i + 1) ? args[i + 1] : NSTemporaryDirectory() + "novelwriter-check"
            let docx = args.firstIndex(of: "--docx").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
            exit(IOCheck.run(outputDir: URL(fileURLWithPath: dir, isDirectory: true), sampleDocx: docx.map { URL(fileURLWithPath: $0) }))
        }
    }

    /// 在访达里“打开方式 → 小说写作”或把文件拖到程序坞图标上：打开导入面板
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first(where: { Importer.supportedExtensions.contains($0.pathExtension.lowercased()) }) else { return }
        // 启动时 AppModel 可能还没建好，稍等再处理
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let app = AppModel.shared else { return }
            app.pendingImportURL = url
            app.showImport = true
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared?.prepareForQuit()
    }
}

/// 全局状态：当前打开的书、各个弹窗、专注模式
@MainActor
final class AppModel: ObservableObject {
    static weak var shared: AppModel?

    @Published var store: BookStore
    @Published var books: [URL] = []
    @Published var showSearch = false
    @Published var showHistory = false
    @Published var showTrash = false
    @Published var showExport = false
    @Published var showNewBook = false
    @Published var showRenameBook = false
    @Published var showImport = false
    @Published var showCleanup = false
    @Published var showRenumber = false
    @Published var showBookCheck = false
    @Published var showWelcome = false
    @Published var showQuickSwitcher = false
    @Published var showBookshelf = false
    @Published var showRelationGraph = false
    /// 从编辑器右键唤起全书搜索时预填的关键词
    @Published var prefilledSearchQuery = ""
    /// 拖到窗口上的书稿文件，导入面板打开时读取
    var pendingImportURL: URL?
    @Published var focusMode = false
    @Published var backupStatus = ""
    let speech = SpeechProofreader()
    let sprint = WritingSprint()

    private var enteredFullScreenForFocus = false
    private var backupLoop: Task<Void, Never>?

    static var libraryRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["NOVELWRITER_LIBRARY"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("小说写作", isDirectory: true)
    }

    private static let currentBookKey = "currentBookPath"

    init() {
        Pref.registerDefaults()
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.libraryRoot, withIntermediateDirectories: true)
        let saved = UserDefaults.standard.string(forKey: Self.currentBookKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        let folder: URL
        if let saved, fm.fileExists(atPath: saved.appendingPathComponent("book.json").path) {
            folder = saved
        } else if let first = Self.listBooks().first {
            folder = first
        } else {
            folder = Self.libraryRoot.appendingPathComponent("我的小说", isDirectory: true)
        }
        store = BookStore(folder: folder, defaultTitle: folder.lastPathComponent)
        UserDefaults.standard.set(folder.path, forKey: Self.currentBookKey)
        books = Self.listBooks()
        Self.shared = self
        if SelfTest.isActive {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await SelfTest.run(app: self)
            }
        } else {
            startBackupLoop()
        }
    }

    static func listBooks() -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: libraryRoot, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items.filter { fm.fileExists(atPath: $0.appendingPathComponent("book.json").path) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    func title(of folder: URL) -> String {
        if folder == store.folder { return store.manifest.title }
        if let d = try? Data(contentsOf: folder.appendingPathComponent("book.json")),
           let m = try? JSONDecoder.app.decode(BookManifest.self, from: d) { return m.title }
        return folder.lastPathComponent
    }

    // MARK: 书架

    func open(_ folder: URL) {
        guard folder != store.folder else { return }
        speech.stop()
        store.flushHandler?()
        backup(silent: true)
        if focusMode { toggleFocus() }
        store = BookStore(folder: folder, defaultTitle: folder.lastPathComponent)
        UserDefaults.standard.set(folder.path, forKey: Self.currentBookKey)
        books = Self.listBooks()
    }

    func newBook(title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var name = t.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var i = 2
        while FileManager.default.fileExists(atPath: Self.libraryRoot.appendingPathComponent(name).path) {
            name = t + " \(i)"; i += 1
        }
        let folder = Self.libraryRoot.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = BookStore(folder: folder, defaultTitle: t)
        tmp.manifest.title = t
        tmp.saveManifest()
        open(folder)
    }

    func renameBook(_ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        store.manifest.title = t
        store.saveManifest()
        objectWillChange.send()
    }

    // MARK: 专注模式

    func toggleFocus() {
        focusMode.toggle()
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) else { return }
        let isFull = window.styleMask.contains(.fullScreen)
        if focusMode && !isFull {
            enteredFullScreenForFocus = true
            window.toggleFullScreen(nil)
        } else if !focusMode && isFull && enteredFullScreenForFocus {
            enteredFullScreenForFocus = false
            window.toggleFullScreen(nil)
        }
    }

    // MARK: 章节导航

    func selectAdjacentChapter(_ offset: Int) {
        let all = store.allChapters
        guard let cur = store.selectedChapterID, let i = all.firstIndex(where: { $0.id == cur }) else {
            store.selectedChapterID = all.first?.id; return
        }
        let j = i + offset
        if all.indices.contains(j) { store.selectedChapterID = all[j].id }
    }

    func jumpToLatestChapter() {
        if let last = store.allChapters.last { store.selectedChapterID = last.id }
    }

    func toggleReferencePane() {
        if store.referenceChapterID != nil {
            store.referenceChapterID = nil
        } else {
            let all = store.allChapters
            if let cur = store.selectedChapterID, let i = all.firstIndex(where: { $0.id == cur }), i > 0 {
                store.referenceChapterID = all[i - 1].id
            } else {
                store.referenceChapterID = all.first?.id
            }
        }
    }

    func speakFromCurrentEditor() {
        if speech.isSpeaking { speech.stop(); return }
        guard let id = store.selectedChapterID else { return }
        store.flushHandler?()
        let text = store.readChapter(id)
        let ns = text as NSString
        let loc = min(editorCaretLocation() ?? 0, ns.length)
        let slice = ns.substring(from: loc)
        speech.speak(slice, baseOffset: loc) { [weak self] r in
            self?.highlightSpeechRange(r)
        }
    }

    static func findTextView(in view: NSView?) -> NovelTextView? {
        guard let view else { return nil }
        if let tv = view as? NovelTextView { return tv }
        for s in view.subviews { if let tv = findTextView(in: s) { return tv } }
        return nil
    }

    static var activeTextView: NovelTextView? {
        for w in NSApp.windows where w.isVisible {
            if let tv = findTextView(in: w.contentView) { return tv }
        }
        return nil
    }

    func highlightSpeechRange(_ range: NSRange) {
        guard let tv = Self.activeTextView, let len = tv.textStorage?.length,
              range.location >= 0, NSMaxRange(range) <= len else { return }
        tv.setSelectedRange(range)
        tv.scrollRangeToVisible(range)
    }

    func copyCurrentChapterForWeb() {
        guard let id = store.selectedChapterID, let ch = store.chapter(id) else { return }
        store.flushHandler?()
        let text = Exporter.webChapter(.init(title: ch.title, paragraphs: ExportBook.paragraphs(store.readChapter(id))))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: 备份

    private func startBackupLoop() {
        backupLoop = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            while !Task.isCancelled {
                self?.backup(silent: true)
                try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            }
        }
    }

    func backup(silent: Bool) {
        guard UserDefaults.standard.bool(forKey: Pref.backupEnabled) || !silent else { return }
        store.flushHandler?()
        store.notes.saveNow()
        let title = store.manifest.title
        Backup.run(bookFolder: store.folder, title: title, force: !silent) { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success(let url): self?.backupStatus = "已备份：\(url.deletingLastPathComponent().lastPathComponent)/\(url.lastPathComponent)"
                case .failure(let e): self?.backupStatus = "备份失败：\(e.localizedDescription)"
                }
            }
        }
    }

    func prepareForQuit() {
        store.flushHandler?()
        store.notes.saveNow()
        store.stats.persist()
        store.rememberSelection()
        if UserDefaults.standard.bool(forKey: Pref.backupEnabled) {
            Backup.runSync(bookFolder: store.folder, title: store.manifest.title)
        }
    }
}

// MARK: - 菜单

struct AppCommands: Commands {
    @ObservedObject var app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建章节") { app.store.addChapter() }
                .keyboardShortcut("n")
            Button("新建卷") { app.store.addVolume() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("新建书…") { app.showNewBook = true }
            Button("书架管理…") { app.showBookshelf = true }
            Menu("打开书") {
                ForEach(app.books, id: \.self) { url in
                    Button(app.title(of: url)) { app.open(url) }
                }
                Divider()
                Button("打开其他位置的书稿…") { app.openOtherFolder() }
            }
            Button("从 iCloud 备份恢复…") { app.restoreFromBackup() }
            Button("导入书稿（TXT / Word）…") { app.showImport = true }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button("重命名这本书…") { app.showRenameBook = true }
            Button("在访达中显示书稿文件夹") { NSWorkspace.shared.activateFileViewerSelecting([app.store.folder]) }
            Divider()
            Button("导出…") { app.showExport = true }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("导出设定集（设定库、大纲、梗概）…") { NotesExport.run(app.store) }
            Button("立即备份到 iCloud 云盘") { app.backup(silent: false) }
        }
        CommandGroup(after: .textEditing) {
            Button("全书搜索替换…") { app.showSearch = true }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            Button("排版整理（标点、空格、空行）…") { app.showCleanup = true }
                .keyboardShortcut("l", modifiers: [.command, .option])
        }
        CommandGroup(replacing: .help) {
            Button("欢迎与快捷键") { app.showWelcome = true }
            Button("打开示例书（功能说明）") { app.openSampleBook() }
        }
        CommandMenu("章节") {
            Button("快速跳转（章 / 设定 / 书）…") { app.showQuickSwitcher = true }
                .keyboardShortcut("p", modifiers: [.command])
            Button("上一章") { app.selectAdjacentChapter(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("下一章") { app.selectAdjacentChapter(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("跳到最新一章") { app.jumpToLatestChapter() }
                .keyboardShortcut("j", modifiers: [.command])
            Divider()
            Button(app.store.referenceChapterID == nil ? "打开参考章节分屏" : "关闭参考章节分屏") { app.toggleReferencePane() }
                .keyboardShortcut("\\", modifiers: [.command, .option])
            Button(app.speech.isSpeaking ? "停止朗读校对" : "从光标处朗读校对") { app.speakFromCurrentEditor() }
                .keyboardShortcut("r", modifiers: [.command, .option])
            Divider()
            Button("重命名本章") { app.store.renamingID = app.store.selectedChapterID }
            Button("在光标处拆分本章") { app.splitCurrentChapterAtCaret() }
                .keyboardShortcut("k", modifiers: [.command, .option])
            Button("与下一章合并") { if let id = app.store.selectedChapterID { app.store.mergeWithNext(id) } }
            Button("重新编号章节…") { app.showRenumber = true }
            Button("书稿体检…") { app.showBookCheck = true }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Button("本章历史版本…") { app.showHistory = true }
                .keyboardShortcut("y", modifiers: [.command, .option])
            Button("复制本章（网文格式）") { app.copyCurrentChapterForWeb() }
                .keyboardShortcut("c", modifiers: [.command, .option, .shift])
            Divider()
            Button("回收站…") { app.showTrash = true }
        }
        CommandGroup(after: .sidebar) {
            Button(app.focusMode ? "退出专注模式" : "专注模式") { app.toggleFocus() }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
            Button("显示/隐藏资料栏") {
                let d = UserDefaults.standard
                d.set(!d.bool(forKey: Pref.showInspector), forKey: Pref.showInspector)
            }
            .keyboardShortcut("0", modifiers: [.command, .option])
            Button("人物与势力关系图…") { app.showRelationGraph = true }
                .keyboardShortcut("g", modifiers: [.command, .option])
            Menu("资料栏") {
                ForEach(0..<4, id: \.self) { i in
                    Button(["设定库", "大纲", "关系图", "统计"][i]) {
                        let d = UserDefaults.standard
                        d.set(i, forKey: Pref.inspectorTab)
                        d.set(true, forKey: Pref.showInspector)
                    }
                    .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: [.command, .control])
                }
            }
            Button("打字机滚动") {
                let d = UserDefaults.standard
                d.set(!d.bool(forKey: Pref.typewriter), forKey: Pref.typewriter)
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
        }
    }
}

// MARK: - 设置窗口

struct SettingsView: View {
    @ObservedObject var app: AppModel
    @AppStorage(Pref.dailyGoal) private var goal = 3000
    @AppStorage(Pref.backupEnabled) private var backupEnabled = true
    @AppStorage(Pref.typewriter) private var typewriter = false
    @AppStorage(Pref.spotlight) private var spotlight = false
    @AppStorage(Pref.autoPair) private var autoPair = false
    @AppStorage(Pref.localBackupPath) private var localBackupPath = ""

    var body: some View {
        TabView {
            FormatControls()
                .padding(20)
                .tabItem { Label("排版", systemImage: "textformat") }
            Form {
                Stepper(value: $goal, in: 500...30000, step: 500) { Text("每日目标：\(goal) 字") }
                Toggle("打字机滚动（光标行保持在屏幕中间）", isOn: $typewriter)
                Toggle("段落聚光灯（淡化非当前段，专注正在写的段落）", isOn: $spotlight)
                Toggle("中文引号/括号自动成对补全（“” 「」 （） 【】 《》）", isOn: $autoPair)
                LabeledContent("书稿位置") {
                    Text(app.store.folder.path).textSelection(.enabled).font(.caption)
                }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.store.folder]) }
            }
            .padding(20)
            .tabItem { Label("写作", systemImage: "pencil") }
            Form {
                Toggle("自动备份（启动后、每 15 分钟、退出时，打包为单文件 .zip，无改动跳过）", isOn: $backupEnabled)
                Text(Backup.isICloudAvailable ? "iCloud 备份：iCloud 云盘 / 小说写作备份 / 书名 / 日期.zip，保留 30 天。"
                                              : "没有检测到 iCloud 云盘，请在 系统设置 → Apple ID → iCloud 里打开，或下方指定本地/外置盘备份。")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    LabeledContent("额外本地/外置盘备份") {
                        Text(localBackupPath.isEmpty ? "未设置" : localBackupPath)
                            .font(.caption).lineLimit(1).truncationMode(.middle)
                    }
                    Button("选择…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
                        if p.runModal() == .OK, let u = p.url { localBackupPath = u.path }
                    }
                    if !localBackupPath.isEmpty { Button("清除") { localBackupPath = "" } }
                }
                if let last = UserDefaults.standard.object(forKey: Backup.lastBackupKey) as? Date {
                    Text("上次备份：\(last.formatted(date: .abbreviated, time: .shortened))").font(.callout)
                }
                if !app.backupStatus.isEmpty { Text(app.backupStatus).font(.callout) }
                HStack {
                    Button("立即备份") { app.backup(silent: false) }
                    Button("打开备份文件夹") {
                        try? FileManager.default.createDirectory(at: Backup.backupRoot, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(Backup.backupRoot)
                    }
                    .disabled(!Backup.isICloudAvailable)
                }
            }
            .padding(20)
            .tabItem { Label("备份", systemImage: "icloud") }
        }
        .frame(width: 540, height: 420)
    }
}
