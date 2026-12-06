import AppKit
import Foundation
import UniformTypeIdentifiers

/// 从备份恢复：支持新版 .zip 单文件备份，也兼容旧版“日期”文件夹备份；恢复成新书，不覆盖现有书稿。
extension AppModel {
    func restoreFromBackup() {
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的备份"
        panel.message = "选 iCloud 云盘 › 小说写作备份 › 书名 下的日期 .zip 文件（或旧版日期文件夹）。恢复出来的是一本新书，不会覆盖现有书稿。"
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.zip, .folder]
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
        let isZip = src.pathExtension.lowercased() == "zip"
        let tmpDir: URL?
        let sourceFolder: URL
        if isZip {
            let data = try Data(contentsOf: src)
            let tmp = fm.temporaryDirectory.appendingPathComponent("NWRestore-\(UUID().uuidString)", isDirectory: true)
            try Backup.extractZip(data, to: tmp)
            tmpDir = tmp
            sourceFolder = tmp
        } else {
            tmpDir = nil
            sourceFolder = src
        }
        defer { if let tmpDir { try? fm.removeItem(at: tmpDir) } }

        guard fm.fileExists(atPath: sourceFolder.appendingPathComponent("book.json").path) else {
            throw NSError(domain: "Restore", code: 1, userInfo: [NSLocalizedDescriptionKey: "选中的备份里没有 book.json。"])
        }
        var title = src.deletingLastPathComponent().lastPathComponent
        if let d = try? Data(contentsOf: sourceFolder.appendingPathComponent("book.json")),
           let m = try? JSONDecoder.app.decode(BookManifest.self, from: d) { title = m.title }
        let rawName = isZip ? src.deletingPathExtension().lastPathComponent : src.lastPathComponent
        let stamp = rawName.count == 10 ? rawName : DayKey.string()
        let base = "\(title)（恢复 \(stamp)）".replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var name = base
        var i = 2
        while fm.fileExists(atPath: libraryRoot.appendingPathComponent(name).path) { name = base + " \(i)"; i += 1 }
        let dest = libraryRoot.appendingPathComponent(name, isDirectory: true)
        try fm.copyItem(at: sourceFolder, to: dest)
        let murl = dest.appendingPathComponent("book.json")
        if let d = try? Data(contentsOf: murl), var m = try? JSONDecoder.app.decode(BookManifest.self, from: d) {
            m.title = name
            try? JSONEncoder.app.encode(m).write(to: murl, options: .atomic)
        }
        return dest
    }
}
