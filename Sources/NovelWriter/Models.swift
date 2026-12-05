import Foundation

// MARK: - 书稿结构（book.json）

struct ChapterMeta: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
}

struct Volume: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var chapters: [ChapterMeta] = []
}

struct BookManifest: Codable {
    var title: String
    var volumes: [Volume]
    var created: Date = Date()
    var formatVersion: Int = 1
    /// 作者署名（导出 EPUB/DOCX 元数据、TXT 开头用）
    var author: String? = nil
}

// MARK: - 设定库与大纲（notes.json）

enum CodexKind: String, Codable, CaseIterable, Identifiable {
    case character, place, foreshadow, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .character: return "人物"
        case .place: return "地点"
        case .foreshadow: return "伏笔"
        case .other: return "其他"
        }
    }
    var symbol: String {
        switch self {
        case .character: return "person"
        case .place: return "map"
        case .foreshadow: return "sparkle"
        case .other: return "note.text"
        }
    }
}

struct CodexEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var kind: CodexKind
    var name: String
    var detail: String = ""
    /// 伏笔：是否已回收
    var resolved: Bool = false
    /// 伏笔：埋下的章节
    var plantedChapter: UUID? = nil
    /// 伏笔：回收的章节
    var resolvedChapter: UUID? = nil
}

struct BookNotes: Codable {
    var outline: String = ""
    var synopses: [UUID: String] = [:]
    var codex: [CodexEntry] = []
}

// MARK: - 统计（stats.json）

struct BookStats: Codable {
    /// 每章字数缓存
    var chapterCounts: [UUID: Int] = [:]
    /// yyyy-MM-dd -> 当日净增字数
    var daily: [String: Int] = [:]
}

// MARK: - 回收站（trash/trash.json）

struct TrashItem: Codable, Identifiable, Hashable {
    var id: UUID { chapter.id }
    var chapter: ChapterMeta
    var volumeID: UUID
    var volumeTitle: String
    var deletedAt: Date
    var synopsis: String = ""
}

// MARK: - 工具

enum WordCounter {
    /// 网文常用口径：不计空白字符，标点计入。
    static func count(_ s: String) -> Int {
        var n = 0
        for scalar in s.unicodeScalars where !CharacterSet.whitespacesAndNewlines.contains(scalar) {
            n += 1
        }
        return n
    }
}

enum DayKey {
    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func string(_ d: Date = Date()) -> String { fmt.string(from: d) }
}

enum ChineseNumber {
    private static let digits = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    private static let units = ["", "十", "百", "千"]

    static func from(_ n: Int) -> String {
        guard n > 0 else { return digits[0] }
        if n >= 10000 {
            let high = n / 10000, low = n % 10000
            var s = from(high) + "万"
            if low > 0 { s += (low < 1000 ? "零" : "") + from(low) }
            return s
        }
        var result = ""
        var zero = false
        let chars = Array(String(n)).map { Int(String($0))! }
        for (i, d) in chars.enumerated() {
            let unit = units[chars.count - 1 - i]
            if d == 0 { zero = true; continue }
            if zero && !result.isEmpty { result += "零" }
            zero = false
            result += digits[d] + unit
        }
        if result.hasPrefix("一十") { result.removeFirst() }
        return result
    }
}
