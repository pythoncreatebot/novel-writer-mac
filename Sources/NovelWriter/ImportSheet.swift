import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 把导入结果写成书稿

extension BookStore {
    /// 新建一本书：直接写 book.json 和各章文件（不经过界面，可在后台调用）
    nonisolated static func createBook(_ book: ImportedBook, in folder: URL) throws {
        let fm = FileManager.default
        let chapters = folder.appendingPathComponent("chapters", isDirectory: true)
        try fm.createDirectory(at: chapters, withIntermediateDirectories: true)
        var volumes: [Volume] = []
        for v in book.volumes {
            var vol = Volume(title: v.title)
            for ch in v.chapters {
                let meta = ChapterMeta(title: ch.title)
                try Data(ch.text.utf8).write(to: chapters.appendingPathComponent(meta.id.uuidString + ".txt"), options: .atomic)
                vol.chapters.append(meta)
            }
            volumes.append(vol)
        }
        var manifest = BookManifest(title: book.title, volumes: volumes)
        manifest.author = book.author.isEmpty ? nil : book.author
        try JSONEncoder.app.encode(manifest).write(to: folder.appendingPathComponent("book.json"), options: .atomic)
    }

    /// 追加到当前书末尾（每个导入的卷成为新卷）
    func appendImported(_ book: ImportedBook) {
        flushHandler?()
        // 当前书还是空的（只有一个空章节）：导入的内容直接替换它，不留空的“第一章”
        if allChapters.count == 1, let only = allChapters.first, readChapter(only.id).isEmpty {
            manifest.volumes.removeAll()
            textCache.remove(only.id)
            try? FileManager.default.removeItem(at: chapterURL(only.id))
            stats.remove(only.id)
            stats.recalcTotal(validIDs: [])
        }
        var first: UUID?
        for v in book.volumes {
            var vol = Volume(title: v.title)
            for ch in v.chapters {
                let meta = ChapterMeta(title: ch.title)
                writeChapterDirect(meta.id, ch.text)
                stats.setCount(meta.id, WordCounter.count(ch.text), countTowardToday: false)
                vol.chapters.append(meta)
                if first == nil { first = meta.id }
            }
            manifest.volumes.append(vol)
        }
        saveManifest()
        stats.persist()
        if let first { selectedChapterID = first }
    }
}

extension AppModel {
    /// 书名对应的、还不存在的文件夹
    static func uniqueBookFolder(_ title: String) -> URL {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = (t.isEmpty ? "导入的书" : t).replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var name = base
        var i = 2
        while FileManager.default.fileExists(atPath: libraryRoot.appendingPathComponent(name).path) {
            name = base + " \(i)"; i += 1
        }
        return libraryRoot.appendingPathComponent(name, isDirectory: true)
    }

    func importAsNewBook(_ book: ImportedBook) throws {
        let folder = Self.uniqueBookFolder(book.title)
        try BookStore.createBook(book, in: folder)
        showImport = false
        // 等面板收起再换书，避免界面重建时面板还在
        DispatchQueue.main.async { self.open(folder) }
    }
}

// MARK: - 导入面板

struct ImportSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var url: URL?
    @State private var book: ImportedBook?
    @State private var title = ""
    @State private var intoCurrent = false
    @State private var loading = false
    @State private var error = ""
    @State private var didAutoPick = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导入书稿").font(.headline)
            if loading {
                Spacer()
                ProgressView("正在读取并分章…").frame(maxWidth: .infinity)
                Spacer()
            } else if let book {
                preview(book)
            } else {
                Spacer()
                VStack(spacing: 8) {
                    Image(systemName: "doc.text").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text("选择 TXT、Word、RTF 书稿，或一章一个文件的文件夹；也可以直接拖进来").foregroundStyle(.secondary)
                    if !error.isEmpty { Text(error).foregroundStyle(.red).multilineTextAlignment(.center) }
                }
                .frame(maxWidth: .infinity)
                Spacer()
            }
            HStack {
                Button(book == nil ? "选择文件…" : "换个文件…", action: pick)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("导入", action: commit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(book == nil || loading)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            // 可以一次拖进多个文件或一个文件夹
            var urls: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: URL.self) { u, _ in
                    DispatchQueue.main.async { if let u { urls.append(u) }; group.leave() }
                }
            }
            group.notify(queue: .main) { if !urls.isEmpty { load(urls) } }
            return !providers.isEmpty
        }
        .onAppear {
            if let pending = app.pendingImportURL {
                app.pendingImportURL = nil
                load(pending)
            } else if !didAutoPick {
                didAutoPick = true
                DispatchQueue.main.async { pick() }
            }
        }
    }

    @ViewBuilder
    private func preview(_ book: ImportedBook) -> some View {
        TextField("书名", text: $title).textFieldStyle(.roundedBorder).disabled(intoCurrent && !currentIsEmpty)
        Text("识别出 \(book.volumes.count) 卷、\(book.chapterCount) 章，共 \(book.wordCount.formatted()) 字"
             + (book.author.isEmpty ? "" : "，作者：\(book.author)"))
            .font(.callout)
        List {
            ForEach(Array(book.volumes.enumerated()), id: \.offset) { _, v in
                Section(v.title) {
                    ForEach(Array(v.chapters.enumerated()), id: \.offset) { _, ch in
                        HStack {
                            Text(ch.title).lineLimit(1)
                            Spacer()
                            Text("\(WordCounter.count(ch.text).formatted()) 字")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        Picker("导入到", selection: $intoCurrent) {
            Text("新建一本书").tag(false)
            Text(currentIsEmpty ? "放进当前这本空书（《\(app.store.manifest.title)》，用上面的书名）"
                                : "追加到《\(app.store.manifest.title)》末尾").tag(true)
        }
        .pickerStyle(.radioGroup)
        Text("按“第X章”“第X卷”“序章、楔子、番外”等标题自动分章；Word 里的“标题”样式也会识别。文件开头的目录会自动去掉。导入后可以在左侧拖动和重命名。")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = Importer.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "选择一个书稿文件；也可以多选“一章一个文件”的文件，或选整个文件夹（子文件夹各成一卷）"
        guard panel.runModal() == .OK, !panel.urls.isEmpty else {
            if book == nil && !loading { dismiss() }
            return
        }
        load(panel.urls)
    }

    private func load(_ u: URL) { load([u]) }

    private func load(_ us: [URL]) {
        url = us.first
        loading = true
        error = ""
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<ImportedBook, Error> in
                Result { try Importer.load(us) }
            }.value
            loading = false
            switch result {
            case .success(let b):
                book = b
                title = b.title
                // 刚装好应用、书架里只有一本空书时，默认直接放进去，免得多出一本空书
                intoCurrent = currentIsEmpty
            case .failure(let e):
                book = nil
                error = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            }
        }
    }

    /// 当前书只有一个空章节
    private var currentIsEmpty: Bool {
        app.store.allChapters.count <= 1 && app.store.stats.total == 0
    }

    private func commit() {
        guard var b = book else { return }
        if intoCurrent {
            let wasEmpty = currentIsEmpty
            app.store.appendImported(b)
            let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if wasEmpty, !t.isEmpty {
                app.store.manifest.title = t
                if b.author.isEmpty == false { app.store.manifest.author = b.author }
                app.store.saveManifest()
                app.objectWillChange.send()
            }
            dismiss()
            return
        }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { b.title = t }
        do {
            try app.importAsNewBook(b)
        } catch {
            self.error = "导入失败：\(error.localizedDescription)"
            book = nil
        }
    }
}
