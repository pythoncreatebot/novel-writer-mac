import Foundation

// MARK: - 书稿结构（book.json）

enum ChapterStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case draft, revise, buffered, published
    var id: String { rawValue }
    var label: String {
        switch self {
        case .draft: return "草稿"
        case .revise: return "待修"
        case .buffered: return "存稿"
        case .published: return "已发"
        }
    }
    var symbol: String {
        switch self {
        case .draft: return "pencil.circle"
        case .revise: return "exclamationmark.circle"
        case .buffered: return "tray.full"
        case .published: return "checkmark.circle.fill"
        }
    }
}

struct ChapterMeta: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    /// 章节进度：草稿 / 待修 / 存稿 / 已发（可选，兼容旧 book.json）
    var status: ChapterStatus? = nil
    /// 故事内时间、地点、视角人物（POV）（可选，长篇防吃书用）
    var storyTime: String? = nil
    var storyPlace: String? = nil
    var pov: String? = nil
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
    /// 书稿简介（书架展示与导出用）
    var synopsis: String? = nil
    /// 自定义封面文件名（存于书稿文件夹内，如 cover.png）
    var coverImage: String? = nil
    /// 归档标记（书架默认折叠已归档旧书）
    var archived: Bool? = nil
}

// MARK: - 设定库与大纲（notes.json）

enum CodexKind: String, Codable, CaseIterable, Identifiable {
    case character, faction, place, foreshadow, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .character: return "人物"
        case .faction: return "势力"
        case .place: return "地点"
        case .foreshadow: return "伏笔"
        case .other: return "其他"
        }
    }
    var symbol: String {
        switch self {
        case .character: return "person"
        case .faction: return "flag.2.crossed"
        case .place: return "map"
        case .foreshadow: return "sparkle"
        case .other: return "note.text"
        }
    }
}

/// 关系性质（用于关系图连线颜色与语义区分）
enum RelationTone: String, Codable, CaseIterable, Identifiable, Hashable {
    case ally, hostile, neutral, secret
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ally: return "盟友/亲友"
        case .hostile: return "敌对/仇敌"
        case .neutral: return "中立/关联"
        case .secret: return "暗线/隐秘"
        }
    }
}

/// 人物/势力之间的结构化关系边（支持有向/双向、颜色性质、建立章节与备注）
struct CodexRelation: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var fromID: UUID
    var toID: UUID
    var label: String
    var tone: RelationTone = .neutral
    var directed: Bool = true
    var chapterID: UUID? = nil
    var note: String? = nil
}

enum CodexStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case active, inactive, deceased
    var id: String { rawValue }
    var label: String {
        switch self {
        case .active: return "活跃"
        case .inactive: return "退场"
        case .deceased: return "已故/损毁"
        }
    }
}

/// 设定/角色在某一章发生的阶段演变（如突破、断臂、叛变、改名）
struct CodexEvent: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var chapterID: UUID? = nil
    var note: String
}

struct CodexEntry: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var kind: CodexKind
    var name: String
    var detail: String = ""
    /// 别名、外号、简称（逗号或空格分隔）；可选，旧数据没有这个字段也能读
    var aliases: String? = nil
    /// 分组/标签（如 主角团、反派、第一卷、势力）；可选
    var tags: [String]? = nil
    /// 角色/物品当前状态（活跃 / 退场 / 已故）；可选
    var status: CodexStatus? = nil
    /// 按章节记录的演变时间线；可选
    var events: [CodexEvent]? = nil
    /// 伏笔：是否已回收
    var resolved: Bool = false
    /// 伏笔：埋下的章节
    var plantedChapter: UUID? = nil
    /// 伏笔：中间推进/露角章节；可选
    var progressChapters: [UUID]? = nil
    /// 伏笔：回收的章节
    var resolvedChapter: UUID? = nil
}

struct BookNotes: Codable {
    var outline: String = ""
    /// 分卷大纲：volumeID -> 本卷大纲（可选，兼容旧 notes.json）
    var volumeOutlines: [UUID: String]? = nil
    var synopses: [UUID: String] = [:]
    var codex: [CodexEntry] = []
    /// 自动识别人物时点了“忽略”的名字；可选，旧数据没有这个字段也能读
    var ignoredNames: [String]? = nil
    /// 自定义敏感词/自查词表；可选
    var customSensitiveWords: [String]? = nil
    /// 人物与势力关系边（思维导图/关系图）；可选，兼容旧 notes.json
    var relations: [CodexRelation]? = nil
}

// MARK: - 书稿本地界面状态（state.json：阅读位置、卷折叠、锁定里程碑、关系图布局）

struct GraphPoint: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
}

struct BookState: Codable, Equatable {
    struct Pos: Codable, Equatable {
        var location: Int
        var length: Int
        var topChar: Int
    }
    var positions: [UUID: Pos] = [:]
    var collapsedVolumes: [UUID] = []
    /// 锁定的里程碑快照："<chapterID>/<filename>" -> 备注名称（不被自动清理）
    var pinnedSnapshots: [String: String] = [:]
    /// 关系图用户手动拖拽后的节点坐标（可选，兼容旧 state.json）
    var graphPositions: [UUID: GraphPoint]? = nil
}

// MARK: - 统计（stats.json）

struct BookStats: Codable {
    /// 每章字数缓存
    var chapterCounts: [UUID: Int] = [:]
    /// yyyy-MM-dd -> 当日净增字数
    var daily: [String: Int] = [:]
    /// yyyy-MM-dd -> 当日实际写作秒数（两次输入间隔不超过 2 分钟才算在写）
    var dailySeconds: [String: Double]? = nil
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
    /// 口径与 CharacterSet.whitespacesAndNewlines 一致，但用查表代替集合查询，几十万字也只要几毫秒。
    static func count(_ s: String) -> Int {
        var n = 0
        for scalar in s.unicodeScalars where !isSpace(scalar.value) { n += 1 }
        return n
    }

    /// 编辑器用：直接数 NSString 的 UTF-16，不复制正文。range 为 nil 时数全部。
    static func count(_ ns: NSString, range: NSRange? = nil) -> Int {
        let r = range ?? NSRange(location: 0, length: ns.length)
        guard r.length > 0 else { return 0 }
        var n = 0
        let chunk = 8192
        var buf = [unichar](repeating: 0, count: chunk)
        var loc = r.location
        let end = r.location + r.length
        while loc < end {
            let len = min(chunk, end - loc)
            buf.withUnsafeMutableBufferPointer { p in
                ns.getCharacters(p.baseAddress!, range: NSRange(location: loc, length: len))
                for i in 0..<len {
                    let u = p[i]
                    // 代理对的后半个不重复计数
                    if u >= 0xDC00 && u <= 0xDFFF { continue }
                    if !isSpace(UInt32(u)) { n += 1 }
                }
            }
            loc += len
        }
        return n
    }

    @inline(__always)
    static func isSpace(_ v: UInt32) -> Bool {
        if v > 0x20 && v < 0x85 { return false }   // 最常见的 ASCII 可见字符
        if v >= 0x4E00 && v <= 0x9FFF { return false } // 常用汉字
        switch v {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200B, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000:
            return true
        default:
            return false
        }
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

    /// “一百零五”“十二”“两千”→ 数字
    static func parse(_ s: String) -> Int? {
        let d: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
                                   "壹": 1, "贰": 2, "叁": 3, "肆": 4, "伍": 5, "陆": 6, "柒": 7, "捌": 8, "玖": 9]
        let u: [Character: Int] = ["十": 10, "拾": 10, "百": 100, "佰": 100, "千": 1000, "仟": 1000]
        guard !s.isEmpty else { return nil }
        var yi = 0, wan = 0, section = 0, num = 0
        for c in s {
            if let v = d[c] { num = v }
            else if let v = u[c] { section += (num == 0 ? 1 : num) * v; num = 0 }
            else if c == "万" { wan += (section + num) * 10000; section = 0; num = 0 }
            else if c == "亿" { yi += (wan + section + num) * 100_000_000; wan = 0; section = 0; num = 0 }
            else { return nil }
        }
        return yi + wan + section + num
    }

    static func from(_ n: Int) -> String {
        guard n > 0 else { return digits[0] }
        if n >= 100_000_000 {
            let high = n / 100_000_000, low = n % 100_000_000
            var s = from(high) + "亿"
            if low > 0 { s += (low < 10_000_000 ? "零" : "") + from(low) }
            return s
        }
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
