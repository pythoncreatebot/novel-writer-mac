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
    /// 拖到窗口上的书稿文件，导入面板打开时读取
    var pendingImportURL: URL?
    @Published var focusMode = false
    @Published var backupStatus = ""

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
        Backup.run(bookFolder: store.folder, title: title) { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success(let url): self?.backupStatus = "已备份到 iCloud 云盘：\(url.deletingLastPathComponent().lastPathComponent)/\(url.lastPathComponent)"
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
            Button("上一章") { app.selectAdjacentChapter(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("下一章") { app.selectAdjacentChapter(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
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
            Menu("资料栏") {
                ForEach(0..<3, id: \.self) { i in
                    Button(["设定库", "大纲", "统计"][i]) {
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

    var body: some View {
        TabView {
            FormatControls()
                .padding(20)
                .tabItem { Label("排版", systemImage: "textformat") }
            Form {
                Stepper(value: $goal, in: 500...30000, step: 500) { Text("每日目标：\(goal) 字") }
                Toggle("打字机滚动（光标行保持在屏幕中间）", isOn: $typewriter)
                LabeledContent("书稿位置") {
                    Text(app.store.folder.path).textSelection(.enabled).font(.caption)
                }
                Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.store.folder]) }
            }
            .padding(20)
            .tabItem { Label("写作", systemImage: "pencil") }
            Form {
                Toggle("自动备份到 iCloud 云盘（启动后、每 15 分钟、退出时）", isOn: $backupEnabled)
                Text(Backup.isICloudAvailable ? "备份位置：iCloud 云盘 / 小说写作备份 / 书名 / 日期，保留 30 天。历史版本只保存在本机。"
                                              : "没有检测到 iCloud 云盘，请在 系统设置 → Apple ID → iCloud 里打开 iCloud 云盘。")
                    .font(.callout).foregroundStyle(.secondary)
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
        .frame(width: 520, height: 400)
    }
}
