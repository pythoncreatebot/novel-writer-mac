import Foundation

/// 自动备份到 iCloud 云盘：~/Library/Mobile Documents/com~apple~CloudDocs/小说写作备份/<书名>/<日期>/
/// 每天一份（当天多次备份会覆盖当天那份），保留最近 30 天。
enum Backup {
    static var iCloudRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["NOVELWRITER_ICLOUD_ROOT"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static var isICloudAvailable: Bool {
        FileManager.default.fileExists(atPath: iCloudRoot.path)
    }

    static var backupRoot: URL { iCloudRoot.appendingPathComponent("小说写作备份", isDirectory: true) }

    private static let queue = DispatchQueue(label: "backup", qos: .utility)
    static let lastBackupKey = "lastBackupAt"

    /// 后台执行，不阻塞界面
    static func run(bookFolder: URL, title: String, completion: (@Sendable (Result<URL, Error>) -> Void)? = nil) {
        queue.async {
            let result = Result { try backupNow(bookFolder: bookFolder, title: title) }
            if case .success = result {
                UserDefaults.standard.set(Date(), forKey: lastBackupKey)
            }
            if let completion { DispatchQueue.main.async { completion(result) } }
        }
    }

    /// 同步版本，退出时用
    static func runSync(bookFolder: URL, title: String) {
        queue.sync {
            if (try? backupNow(bookFolder: bookFolder, title: title)) != nil {
                UserDefaults.standard.set(Date(), forKey: lastBackupKey)
            }
        }
    }

    private static func backupNow(bookFolder: URL, title: String) throws -> URL {
        let fm = FileManager.default
        guard isICloudAvailable else {
            throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "没有找到 iCloud 云盘，请在系统设置里打开 iCloud 云盘。"])
        }
        let safeTitle = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
        let bookDir = backupRoot.appendingPathComponent(safeTitle, isDirectory: true)
        try fm.createDirectory(at: bookDir, withIntermediateDirectories: true)
        let dest = bookDir.appendingPathComponent(DayKey.string(), isDirectory: true)
        let tmp = bookDir.appendingPathComponent(".tmp-" + UUID().uuidString, isDirectory: true)
        // 历史版本只留在本机：它会随写作不断变多，每 15 分钟整份复制到 iCloud 太重
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let items = try fm.contentsOfDirectory(atPath: bookFolder.path)
        for item in items where item != "history" && !item.hasPrefix(".") {
            try fm.copyItem(at: bookFolder.appendingPathComponent(item), to: tmp.appendingPathComponent(item))
        }
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: tmp, to: dest)

        // 只保留最近 30 天
        let cutoff = DayKey.string(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        for item in (try? fm.contentsOfDirectory(atPath: bookDir.path)) ?? [] {
            if item.count == 10, item < cutoff { try? fm.removeItem(at: bookDir.appendingPathComponent(item)) }
            if item.hasPrefix(".tmp-") && bookDir.appendingPathComponent(item) != tmp {
                try? fm.removeItem(at: bookDir.appendingPathComponent(item))
            }
        }
        return dest
    }
}
