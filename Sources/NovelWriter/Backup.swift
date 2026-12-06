import AppKit
import Darwin
import Foundation
import UniformTypeIdentifiers

/// 自动备份与恢复：单文件 deflate ZIP（多核并行压缩 + 并行单遍 POSIX stat 指纹跳过 + Zip Slip 防护），保留 30 天。
enum Backup {
    static var iCloudRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["NOVELWRITER_ICLOUD_ROOT"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }
    static var isICloudAvailable: Bool { FileManager.default.fileExists(atPath: iCloudRoot.path) }
    static var backupRoot: URL { iCloudRoot.appendingPathComponent("小说写作备份", isDirectory: true) }
    static var localBackupRoot: URL? {
        guard let p = UserDefaults.standard.string(forKey: Pref.localBackupPath), !p.isEmpty else { return nil }
        return URL(fileURLWithPath: p, isDirectory: true)
    }

    private static let queue = DispatchQueue(label: "backup", qos: .utility)
    static let lastBackupKey = "lastBackupAt"
    private static var lastFingerprints: [String: UInt64] = [:]

    static func run(bookFolder: URL, title: String, force: Bool = false,
                    completion: (@Sendable (Result<URL, Error>) -> Void)? = nil) {
        let localRoot = localBackupRoot
        queue.async {
            let res = Result { try backupNow(bookFolder: bookFolder, title: title, force: force, localRoot: localRoot) }
            if case .success = res { UserDefaults.standard.set(Date(), forKey: lastBackupKey) }
            if let completion { DispatchQueue.main.async { completion(res) } }
        }
    }

    @discardableResult
    static func runSync(bookFolder: URL, title: String, force: Bool = false) -> URL? {
        let localRoot = localBackupRoot
        return queue.sync {
            guard let url = try? backupNow(bookFolder: bookFolder, title: title, force: force, localRoot: localRoot) else { return nil }
            UserDefaults.standard.set(Date(), forKey: lastBackupKey)
            return url
        }
    }

    /// 多核并行读取 + 硬件 CRC32 + 并行 deflate 打包成确定性单文件 ZIP（排序顺序与串行版本逐字节一致）
    static func packFolder(_ bookFolder: URL) throws -> Data {
        let files = collectBookFiles(bookFolder)
        let n = files.count
        let prepared = LockedArray<ZipWriter.PreparedEntry?>(repeating: nil, count: n)
        let firstError = LockedArray<Error?>(repeating: nil, count: n)
        let rootPath = bookFolder.path
        DispatchQueue.concurrentPerform(iterations: n) { i in
            let rel = files[i]
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: rootPath + "/" + rel))
                prepared.storage[i] = ZipWriter.prepareEntry(rel, data, compress: true)
            } catch {
                firstError.storage[i] = error
            }
        }
        if let err = firstError.storage.compactMap({ $0 }).first { throw err }
        var zip = ZipWriter()
        for entry in prepared.storage { if let e = entry { zip.appendPrepared(e) } }
        return zip.finish()
    }

    /// 解压备份 ZIP 到目标目录（阻止 Zip Slip 路径穿越，保证所有文件落在 dest 内部）
    static func extractZip(_ zipData: Data, to dest: URL) throws {
        let reader = try ZipReader(zipData)
        let fm = FileManager.default
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let canonicalDest = dest.standardizedFileURL.path
        for name in reader.entries.keys.sorted() {
            guard isSafeRelativePath(name) else {
                throw NSError(domain: "Backup", code: 2, userInfo: [NSLocalizedDescriptionKey: "备份包含非法路径：\(name)"])
            }
            let target = dest.appendingPathComponent(name).standardizedFileURL
            guard target.path.hasPrefix(canonicalDest + "/") else {
                throw NSError(domain: "Backup", code: 2, userInfo: [NSLocalizedDescriptionKey: "备份路径越界：\(name)"])
            }
            guard let content = try reader.read(name) else { continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: target, options: .atomic)
        }
    }

    static func isSafeRelativePath(_ rel: String) -> Bool {
        guard !rel.isEmpty, !rel.hasPrefix("/"), !rel.hasPrefix("\\"), !rel.contains("\0") else { return false }
        return !rel.split(separator: "/", omittingEmptySubsequences: false).contains { $0 == ".." || $0 == "." || $0.isEmpty }
    }

    /// 单遍扫描除 history/ 与隐藏项外的所有普通文件（顺带返回 FileStamp，免掉二次 stat）
    private static func scanBookFiles(_ root: URL, fm: FileManager = .default) -> [(String, FileStamp)] {
        @inline(__always) func probe(_ base: String, _ prefix: String, _ name: String) -> (String, FileStamp, Bool)? {
            guard !name.hasPrefix(".") && name != "history" else { return nil }
            var st = stat(); guard stat(base + name, &st) == 0 else { return nil }
            let mode = st.st_mode & S_IFMT, rel = prefix.isEmpty ? name : prefix + "/" + name
            if mode == S_IFDIR { return (rel, FileStamp(mtimeNs: 0, size: 0), true) }
            guard mode == S_IFREG else { return nil }
            let ns = Int64(st.st_mtimespec.tv_sec) &* 1_000_000_000 &+ Int64(st.st_mtimespec.tv_nsec)
            return (rel, FileStamp(mtimeNs: ns, size: Int64(st.st_size)), false)
        }
        var out: [(String, FileStamp)] = [], dirs: [(String, String)] = [(root.path, "")]
        while !dirs.isEmpty {
            let (dirPath, prefix) = dirs.removeLast()
            guard let items = try? fm.contentsOfDirectory(atPath: dirPath) else { continue }
            let base = dirPath + "/"
            if items.count >= 64 {
                let res = LockedArray<(String, FileStamp, Bool)?>(repeating: nil, count: items.count)
                DispatchQueue.concurrentPerform(iterations: items.count) { i in res.storage[i] = probe(base, prefix, items[i]) }
                for case let (rel, stamp, isDir)? in res.storage {
                    if isDir { dirs.append((root.path + "/" + rel, rel)) } else { out.append((rel, stamp)) }
                }
            } else {
                for name in items {
                    guard let (rel, stamp, isDir) = probe(base, prefix, name) else { continue }
                    if isDir { dirs.append((base + name, rel)) } else { out.append((rel, stamp)) }
                }
            }
        }
        return out.sorted { $0.0 < $1.0 }
    }

    static func collectBookFiles(_ root: URL, fm: FileManager = .default) -> [String] {
        scanBookFiles(root, fm: fm).map(\.0)
    }

    /// 单遍并行 POSIX stat 快速指纹，无改动毫秒级跳过备份
    static func fingerprint(_ bookFolder: URL, fm: FileManager = .default) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        func mix(_ v: UInt64) { h ^= v; h &*= 1099511628211 }
        for (rel, st) in scanBookFiles(bookFolder, fm: fm) {
            for b in rel.utf8 { mix(UInt64(b)) }
            mix(UInt64(bitPattern: st.size))
            mix(UInt64(bitPattern: st.mtimeNs))
        }
        return h
    }

    private static func backupNow(bookFolder: URL, title: String, force: Bool, localRoot: URL?) throws -> URL {
        let fm = FileManager.default
        let targetRoot: URL
        if isICloudAvailable { targetRoot = backupRoot }
        else if let localRoot { targetRoot = localRoot }
        else { throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有找到 iCloud 云盘，请在系统设置里打开 iCloud 云盘或设置本地备份文件夹。"]) }

        let safeTitle = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        let today = DayKey.string()
        let bookDir = targetRoot.appendingPathComponent(safeTitle, isDirectory: true)
        let dest = bookDir.appendingPathComponent(today + ".zip")
        let fp = fingerprint(bookFolder, fm: fm)
        let fpKey = bookFolder.path + "|" + dest.path
        if !force, lastFingerprints[fpKey] == fp, fm.fileExists(atPath: dest.path) { return dest }

        let zipData = try packFolder(bookFolder)
        try writeZip(zipData, to: bookDir, today: today, fm: fm)
        lastFingerprints[fpKey] = fp
        if isICloudAvailable, let localRoot, localRoot != targetRoot {
            try? writeZip(zipData, to: localRoot.appendingPathComponent(safeTitle, isDirectory: true), today: today, fm: fm)
        }
        return dest
    }

    private static func writeZip(_ data: Data, to bookDir: URL, today: String, fm: FileManager) throws {
        try fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
        try data.write(to: bookDir.appendingPathComponent(today + ".zip"), options: .atomic)
        let cutoff = DayKey.string(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        for item in (try? fm.contentsOfDirectory(atPath: bookDir.path)) ?? [] {
            let day = item.hasSuffix(".zip") ? String(item.dropLast(4)) : item
            if (day.count == 10 && day < cutoff) || item.hasPrefix(".tmp-") {
                try? fm.removeItem(at: bookDir.appendingPathComponent(item))
            }
        }
    }
}

// MARK: - 从备份恢复与打开外部书稿

extension AppModel {
    func restoreFromBackup() {
        let panel = NSOpenPanel()
        panel.title = "选择要恢复的备份"
        panel.message = "选 iCloud 云盘 › 小说写作备份 › 书名 下的日期 .zip 文件（或旧版日期文件夹）。恢复出来的是一本新书，不会覆盖现有书稿。"
        panel.canChooseDirectories = true; panel.canChooseFiles = true; panel.allowedContentTypes = [.zip, .folder]
        panel.allowsMultipleSelection = false; panel.prompt = "恢复"
        if Backup.isICloudAvailable { panel.directoryURL = Backup.backupRoot }
        guard panel.runModal() == .OK, let src = panel.url else { return }
        do {
            let folder = try Self.copyBookIntoLibrary(src)
            books = Self.listBooks()
            open(folder)
        } catch {
            let alert = NSAlert(); alert.messageText = "恢复失败"; alert.informativeText = error.localizedDescription; alert.runModal()
        }
    }

    func openOtherFolder() {
        let panel = NSOpenPanel()
        panel.title = "打开书稿文件夹"; panel.message = "选一个包含 book.json 的书稿文件夹。"
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = "打开"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("book.json").path) else {
            let alert = NSAlert(); alert.messageText = "这不是书稿文件夹"
            alert.informativeText = "文件夹里没有 book.json。要导入 TXT 或 Word 书稿，请用“导入书稿”。"; alert.runModal()
            return
        }
        open(url)
    }

    static func copyBookIntoLibrary(_ src: URL) throws -> URL {
        let fm = FileManager.default
        let isZip = src.pathExtension.lowercased() == "zip"
        var tmpDir: URL?
        let sourceFolder: URL
        if isZip {
            let tmp = fm.temporaryDirectory.appendingPathComponent("NWRestore-\(UUID().uuidString)", isDirectory: true)
            try Backup.extractZip(try Data(contentsOf: src), to: tmp)
            tmpDir = tmp; sourceFolder = tmp
        } else {
            sourceFolder = src
        }
        defer { if let tmpDir { try? fm.removeItem(at: tmpDir) } }
        guard fm.fileExists(atPath: sourceFolder.appendingPathComponent("book.json").path) else {
            throw NSError(domain: "Restore", code: 1, userInfo: [NSLocalizedDescriptionKey: "选中的备份里没有 book.json。"])
        }
        let title = JSONIO.load(BookManifest.self, from: sourceFolder.appendingPathComponent("book.json"))?.title
            ?? src.deletingLastPathComponent().lastPathComponent
        let rawName = isZip ? src.deletingPathExtension().lastPathComponent : src.lastPathComponent
        let stamp = rawName.count == 10 ? rawName : DayKey.string()
        let base = "\(title)（恢复 \(stamp)）".replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        var name = base, i = 2
        while fm.fileExists(atPath: libraryRoot.appendingPathComponent(name).path) { name = base + " \(i)"; i += 1 }
        let dest = libraryRoot.appendingPathComponent(name, isDirectory: true)
        try fm.copyItem(at: sourceFolder, to: dest)
        let murl = dest.appendingPathComponent("book.json")
        if var m = JSONIO.load(BookManifest.self, from: murl) { m.title = name; JSONIO.save(m, to: murl) }
        return dest
    }
}
