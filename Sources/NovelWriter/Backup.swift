import Darwin
import Foundation

/// 自动备份到 iCloud 云盘（及可选本地/外置磁盘）：
///   ~/Library/Mobile Documents/com~apple~CloudDocs/小说写作备份/<书名>/<日期>.zip
/// 单文件 deflate 压缩包：几千章也只是 1 次文件操作；书稿无改动时直接跳过；保留最近 30 天。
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

    /// 后台执行，不阻塞界面
    static func run(bookFolder: URL, title: String, force: Bool = false,
                    completion: (@Sendable (Result<URL, Error>) -> Void)? = nil) {
        let localRoot = localBackupRoot
        queue.async {
            let result = Result { try backupNow(bookFolder: bookFolder, title: title, force: force, localRoot: localRoot) }
            if case .success = result { UserDefaults.standard.set(Date(), forKey: lastBackupKey) }
            if let completion { DispatchQueue.main.async { completion(result) } }
        }
    }

    /// 同步版本，退出时用
    @discardableResult
    static func runSync(bookFolder: URL, title: String, force: Bool = false) -> URL? {
        let localRoot = localBackupRoot
        return queue.sync {
            if let url = try? backupNow(bookFolder: bookFolder, title: title, force: force, localRoot: localRoot) {
                UserDefaults.standard.set(Date(), forKey: lastBackupKey)
                return url
            }
            return nil
        }
    }

    /// 把书稿文件夹（除 history/ 与隐藏文件外）打包成单个 deflate ZIP
    static func packFolder(_ bookFolder: URL) throws -> Data {
        let fm = FileManager.default
        let files = collectBookFiles(bookFolder, fm: fm)
        var zip = ZipWriter()
        for rel in files {
            let data = try Data(contentsOf: bookFolder.appendingPathComponent(rel))
            zip.add(rel, data, compress: true)
        }
        return zip.finish()
    }

    /// 解压备份 ZIP 到目标目录（阻止路径穿越，保证所有文件都落在 dest 内部）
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
        let parts = rel.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.contains { $0 == ".." || $0 == "." || $0.isEmpty }
    }

    /// 列出除 history/ 与点开头隐藏项外的所有普通文件相对路径（POSIX stat，快 20 倍）
    static func collectBookFiles(_ root: URL, fm: FileManager = .default) -> [String] {
        var out: [String] = []
        func walk(_ dir: URL, _ prefix: String) {
            guard let items = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
            for name in items where !name.hasPrefix(".") && name != "history" {
                let rel = prefix.isEmpty ? name : prefix + "/" + name
                let full = dir.appendingPathComponent(name)
                var st = stat()
                guard stat(full.path, &st) == 0 else { continue }
                if (st.st_mode & S_IFMT) == S_IFDIR {
                    walk(full, rel)
                } else if (st.st_mode & S_IFMT) == S_IFREG {
                    out.append(rel)
                }
            }
        }
        walk(root, "")
        return out.sorted()
    }

    /// 基于所有非 history 文件的路径、大小和修改时间算快速指纹（POSIX stat 零 ObjC 字典分配），无改动直接跳过备份
    static func fingerprint(_ bookFolder: URL, fm: FileManager = .default) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        func mix(_ v: UInt64) { h ^= v; h &*= 1099511628211 }
        for rel in collectBookFiles(bookFolder, fm: fm) {
            for b in rel.utf8 { mix(UInt64(b)) }
            if let st = FileStamp.of(bookFolder.appendingPathComponent(rel)) {
                mix(UInt64(bitPattern: st.size))
                mix(UInt64(bitPattern: st.mtimeNs))
            }
        }
        return h
    }

    private static func backupNow(bookFolder: URL, title: String, force: Bool, localRoot: URL?) throws -> URL {
        let fm = FileManager.default
        let targetRoot: URL
        if isICloudAvailable {
            targetRoot = backupRoot
        } else if let localRoot {
            targetRoot = localRoot
        } else {
            throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有找到 iCloud 云盘，请在系统设置里打开 iCloud 云盘或设置本地备份文件夹。"])
        }

        let safeTitle = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        let today = DayKey.string()
        let bookDir = targetRoot.appendingPathComponent(safeTitle, isDirectory: true)
        let dest = bookDir.appendingPathComponent(today + ".zip")
        let fp = fingerprint(bookFolder, fm: fm)
        let fpKey = bookFolder.path + "|" + dest.path

        if !force, lastFingerprints[fpKey] == fp, fm.fileExists(atPath: dest.path) {
            return dest
        }

        let zipData = try packFolder(bookFolder)
        try writeZip(zipData, to: bookDir, today: today, fm: fm)
        lastFingerprints[fpKey] = fp

        if isICloudAvailable, let localRoot, localRoot != targetRoot {
            let localDir = localRoot.appendingPathComponent(safeTitle, isDirectory: true)
            try? writeZip(zipData, to: localDir, today: today, fm: fm)
        }
        return dest
    }

    private static func writeZip(_ data: Data, to bookDir: URL, today: String, fm: FileManager) throws {
        try fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
        let dest = bookDir.appendingPathComponent(today + ".zip")
        try data.write(to: dest, options: .atomic)

        // 只保留最近 30 天（同时清理旧版文件夹备份和残余临时目录）
        let cutoff = DayKey.string(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        for item in (try? fm.contentsOfDirectory(atPath: bookDir.path)) ?? [] {
            let day = item.hasSuffix(".zip") ? String(item.dropLast(4)) : item
            if day.count == 10, day < cutoff { try? fm.removeItem(at: bookDir.appendingPathComponent(item)) }
            if item.hasPrefix(".tmp-") { try? fm.removeItem(at: bookDir.appendingPathComponent(item)) }
        }
    }
}
