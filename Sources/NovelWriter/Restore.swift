import AppKit
import Foundation

/// 从备份恢复：选一个备份里的书稿文件夹，复制成书库里的一本新书再打开，不会覆盖现有书稿。
extension AppModel {
    func restoreFromBackup() {
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的备份"
        panel.message = "选 iCloud 云盘 › 小说写作备份 › 书名 › 日期 这一层文件夹（里面有 book.json）。恢复出来的是一本新书，现有书稿不会被覆盖。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "恢复"
        if Backup.isICloudAvailable { panel.directoryURL = Backup.backupRoot }
        guard panel.runModal() == .OK, let src = panel.url else { return }
        do {
            let folder = try Self.copyBookIntoLibrary(src)
            books = Self.listBooks()
            open(folder)
        } catch {
            let alert = NSAlert()
            alert.messageText = "恢复失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    /// 打开书库以外位置的书稿（直接在原位置编辑）
    func openOtherFolder() {
        let panel = NSOpenPanel()
        panel.title = "打开书稿文件夹"
        panel.message = "选一个包含 book.json 的书稿文件夹。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "打开"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("book.json").path) else {
            let alert = NSAlert()
            alert.messageText = "这不是书稿文件夹"
            alert.informativeText = "文件夹里没有 book.json。要导入 TXT 或 Word 书稿，请用“导入书稿”。"
            alert.runModal()
            return
        }
        open(url)
    }

    static func copyBookIntoLibrary(_ src: URL) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: src.appendingPathComponent("book.json").path) else {
            throw NSError(domain: "Restore", code: 1, userInfo: [NSLocalizedDescriptionKey: "选中的文件夹里没有 book.json，请选到“日期”那一层。"])
        }
        var title = src.deletingLastPathComponent().lastPathComponent
        if let d = try? Data(contentsOf: src.appendingPathComponent("book.json")),
           let m = try? JSONDecoder.app.decode(BookManifest.self, from: d) { title = m.title }
        let stamp = src.lastPathComponent.count == 10 ? src.lastPathComponent : DayKey.string()
        let base = "\(title)（恢复 \(stamp)）".replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var name = base
        var i = 2
        while fm.fileExists(atPath: libraryRoot.appendingPathComponent(name).path) { name = base + " \(i)"; i += 1 }
        let dest = libraryRoot.appendingPathComponent(name, isDirectory: true)
        try fm.copyItem(at: src, to: dest)
        // 改书名，避免和原书混淆
        let murl = dest.appendingPathComponent("book.json")
        if let d = try? Data(contentsOf: murl), var m = try? JSONDecoder.app.decode(BookManifest.self, from: d) {
            m.title = name
            try? JSONEncoder.app.encode(m).write(to: murl, options: .atomic)
        }
        return dest
    }
}
