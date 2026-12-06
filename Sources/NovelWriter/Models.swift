import Foundation

// MARK: - 通用 JSON 读写（统一编解码格式，减少重复样板）

enum JSONIO {
    static func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.app.decode(T.self, from: $0) }
    }
    static func save<T: Encodable>(_ value: T, to url: URL) {
        if let data = try? JSONEncoder.app.encode(value) { try? data.write(to: url, options: .atomic) }
    }
}

extension JSONEncoder {
    static var app: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var app: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// MARK: - 书稿结构（book.json）

enum ChapterStatus: String, Codable, CaseIterable, Identifiable, Hashable {
    case draft, revise, buffered, published
    var id: String { rawValue }
    var label: String {
        switch self { case .draft: "草稿"; case .revise: "待修"; case .buffered: "存稿"; case .published: "已发" }
    }
    var symbol: String {
        switch self {
        case .draft: "pencil.circle"; case .revise: "exclamationmark.circle"
        case .buffered: "tray.full"; case .published: "checkmark.circle.fill"
        }
    }
}

struct ChapterMeta: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String
    var status: ChapterStatus? = nil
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
    var author: String? = nil
    var synopsis: String? = nil
    var coverImage: String? = nil
    var archived: Bool? = nil
}

// MARK: - 设定库、关系图与大纲（notes.json）

enum CodexKind: String, Codable, CaseIterable, Identifiable {
    case character, faction, place, foreshadow, other
    var id: String { rawValue }
    var label: String {
        switch self {
        case .character: "人物"; case .faction: "势力"; case .place: "地点"
        case .foreshadow: "伏笔"; case .other: "其他"
        }
    }
    var symbol: String {
        switch self {
        case .character: "person"; case .faction: "flag.2.crossed"; case .place: "map"
        case .foreshadow: "sparkle"; case .other: "note.text"
        }
    }
}

enum RelationTone: String, Codable, CaseIterable, Identifiable, Hashable {
    case ally, hostile, neutral, secret
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ally: "盟友/亲友"; case .hostile: "敌对/仇敌"; case .neutral: "中立/关联"; case .secret: "暗线/隐秘"
        }
    }
}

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
        switch self { case .active: "活跃"; case .inactive: "退场"; case .deceased: "已故/损毁" }
    }
}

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
    var aliases: String? = nil
    var tags: [String]? = nil
    var status: CodexStatus? = nil
    var events: [CodexEvent]? = nil
    var resolved: Bool = false
    var plantedChapter: UUID? = nil
    var progressChapters: [UUID]? = nil
    var resolvedChapter: UUID? = nil
}

struct StoryScrap: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var title: String = ""
    var body: String
    var createdAt: Date = Date()
    var pinned: Bool = false
    var used: Bool = false
}

struct BookNotes: Codable {
    var outline: String = ""
    var volumeOutlines: [UUID: String]? = nil
    var synopses: [UUID: String] = [:]
    var codex: [CodexEntry] = []
    var ignoredNames: [String]? = nil
    var customSensitiveWords: [String]? = nil
    var relations: [CodexRelation]? = nil
    var scraps: [StoryScrap]? = nil
}

// MARK: - 界面状态（state.json）、统计（stats.json）、回收站（trash.json）

struct GraphPoint: Codable, Equatable, Hashable, Sendable { var x: Double; var y: Double }

struct BookState: Codable, Equatable {
    struct Pos: Codable, Equatable { var location: Int; var length: Int; var topChar: Int }
    var positions: [UUID: Pos] = [:]
    var collapsedVolumes: [UUID] = []
    var pinnedSnapshots: [String: String] = [:]
    var graphPositions: [UUID: GraphPoint]? = nil
}

struct BookStats: Codable {
    var chapterCounts: [UUID: Int] = [:]
    var daily: [String: Int] = [:]
    var dailySeconds: [String: Double]? = nil
}

struct TrashItem: Codable, Identifiable, Hashable {
    var id: UUID { chapter.id }
    var chapter: ChapterMeta
    var volumeID: UUID
    var volumeTitle: String
    var deletedAt: Date
    var synopsis: String = ""
}

// MARK: - 设定库出场与 [[互链]]

struct CodexMention: Identifiable, Hashable {
    var id: UUID { chapterID }
    let chapterID: UUID
    let chapterTitle: String
    let count: Int
    let firstRange: NSRange
    let context: String
}

struct ChapterSource: Sendable { let id: UUID; let title: String; let text: String }

enum CodexMentions {
    private static let sep = CharacterSet(charactersIn: ",，、;；/／|｜").union(.whitespacesAndNewlines)
    private static let linkRegex = try! NSRegularExpression(pattern: "\\[\\[([^\\[\\]\\n]{1,30})\\]\\]")

    /// 名字加别名：去重并按长度降序，保证“沈砚”优先于“砚”匹配
    static func names(of e: CodexEntry) -> [String] {
        var all = [e.name.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let a = e.aliases, !a.isEmpty { all += a.components(separatedBy: sep) }
        var seen = Set<String>()
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    static func regex(for names: [String]) -> NSRegularExpression? {
        guard !names.isEmpty else { return nil }
        return try? NSRegularExpression(pattern: names.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|"),
                                        options: [.caseInsensitive])
    }

    static func appears(_ e: CodexEntry, in text: String) -> Bool {
        names(of: e).contains { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    static func links(in detail: String) -> [String] {
        guard detail.contains("[[") else { return [] }
        let ns = detail as NSString
        var seen = Set<String>(), out: [String] = []
        for m in linkRegex.matches(in: detail, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, seen.insert(name).inserted { out.append(name) }
        }
        return out
    }

    static func find(names: [String], in chapters: [ChapterSource]) -> [CodexMention] {
        guard let re = regex(for: names) else { return [] }
        return chapters.compactMap { ch in
            let ns = ch.text as NSString
            let matches = re.matches(in: ch.text, range: NSRange(location: 0, length: ns.length))
            guard let first = matches.first else { return nil }
            let start = max(0, first.range.location - 14), end = min(ns.length, first.range.location + first.range.length + 14)
            let ctx = ns.substring(with: NSRange(location: start, length: end - start))
                .replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
            return CodexMention(chapterID: ch.id, chapterTitle: ch.title, count: matches.count, firstRange: first.range, context: ctx)
        }
    }
}

/// 正文光标/选区极速查设定（按最长名/别名优先，用于写正文时零打断浮窗速查）
enum CodexQuickLookup {
    static func match(in text: String, selection: NSRange, codex: [CodexEntry]) -> CodexEntry? {
        guard !codex.isEmpty else { return nil }
        let ns = text as NSString, len = ns.length
        guard len > 0 else { return nil }
        let loc = max(0, min(selection.location, len))
        if selection.length > 0 && NSMaxRange(selection) <= len {
            let sel = ns.substring(with: selection).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sel.isEmpty {
                let low = sel.lowercased()
                if let hit = codex.first(where: { CodexMentions.names(of: $0).contains { $0.lowercased() == low } }) { return hit }
            }
        }
        let winStart = max(0, loc - 16), winEnd = min(len, loc + max(selection.length, 1) + 16)
        let win = ns.substring(with: NSRange(location: winStart, length: winEnd - winStart)) as NSString
        let cursor = loc - winStart
        var best: (entry: CodexEntry, nameLen: Int, dist: Int)?
        for e in codex {
            for name in CodexMentions.names(of: e) where !name.isEmpty {
                var pos = 0
                while pos < win.length {
                    let r = win.range(of: name, options: [.caseInsensitive, .literal], range: NSRange(location: pos, length: win.length - pos))
                    if r.location == NSNotFound { break }
                    let end = NSMaxRange(r)
                    if cursor >= r.location && cursor <= end {
                        if best == nil || best!.dist > 0 || name.count > best!.nameLen { best = (e, name.count, 0) }
                    } else if selection.length == 0 {
                        let d = cursor < r.location ? (r.location - cursor) : (cursor - end)
                        if d <= 2 && (best == nil || (best!.dist > 0 && (d < best!.dist || (d == best!.dist && name.count > best!.nameLen)))) {
                            best = (e, name.count, d)
                        }
                    }
                    pos = end
                }
            }
        }
        return best?.entry
    }
}

// MARK: - 字数统计、日期键与中文数字

enum WordCounter {
    /// 网文常用口径：不计空白字符，标点计入。
    static func count(_ s: String) -> Int {
        var n = 0
        for u in s.unicodeScalars where !isSpace(u.value) { n += 1 }
        return n
    }

    static func count(_ ns: NSString, range: NSRange? = nil) -> Int {
        let r = range ?? NSRange(location: 0, length: ns.length)
        guard r.length > 0 else { return 0 }
        var n = 0, loc = r.location, buf = [unichar](repeating: 0, count: 8192)
        let end = r.location + r.length
        while loc < end {
            let len = min(8192, end - loc)
            buf.withUnsafeMutableBufferPointer { p in
                ns.getCharacters(p.baseAddress!, range: NSRange(location: loc, length: len))
                for i in 0..<len {
                    let u = p[i]
                    if (u < 0xDC00 || u > 0xDFFF) && !isSpace(UInt32(u)) { n += 1 }
                }
            }
            loc += len
        }
        return n
    }

    @inline(__always)
    static func isSpace(_ v: UInt32) -> Bool {
        if (v > 0x20 && v < 0x85) || (v >= 0x4E00 && v <= 0x9FFF) { return false }
        switch v {
        case 0x09...0x0D, 0x20, 0x85, 0xA0, 0x1680, 0x2000...0x200B, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000: return true
        default: return false
        }
    }
}

enum DayKey {
    private static let fmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func string(_ d: Date = Date()) -> String { fmt.string(from: d) }
}

enum ChineseNumber {
    private static let digits = ["零", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
    private static let units = ["", "十", "百", "千"]
    private static let digitMap: [Character: Int] = [
        "零": 0, "〇": 0, "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
        "壹": 1, "贰": 2, "叁": 3, "肆": 4, "伍": 5, "陆": 6, "柒": 7, "捌": 8, "玖": 9,
    ]
    private static let unitMap: [Character: Int] = ["十": 10, "拾": 10, "百": 100, "佰": 100, "千": 1000, "仟": 1000]

    static func parse(_ s: String) -> Int? {
        guard !s.isEmpty else { return nil }
        var yi = 0, wan = 0, sec = 0, num = 0
        for c in s {
            if let v = digitMap[c] { num = v }
            else if let v = unitMap[c] { sec += (num == 0 ? 1 : num) * v; num = 0 }
            else if c == "万" { wan += (sec + num) * 10000; sec = 0; num = 0 }
            else if c == "亿" { yi += (wan + sec + num) * 100_000_000; wan = 0; sec = 0; num = 0 }
            else { return nil }
        }
        return yi + wan + sec + num
    }

    static func from(_ n: Int) -> String {
        guard n > 0 else { return digits[0] }
        if n >= 100_000_000 {
            let h = n / 100_000_000, l = n % 100_000_000
            return from(h) + "亿" + (l > 0 ? (l < 10_000_000 ? "零" : "") + from(l) : "")
        }
        if n >= 10000 {
            let h = n / 10000, l = n % 10000
            return from(h) + "万" + (l > 0 ? (l < 1000 ? "零" : "") + from(l) : "")
        }
        var res = "", zero = false
        let cs = Array(String(n)).map { Int(String($0))! }
        for (i, d) in cs.enumerated() {
            if d == 0 { zero = true; continue }
            if zero && !res.isEmpty { res += "零" }
            zero = false
            res += digits[d] + units[cs.count - 1 - i]
        }
        if res.hasPrefix("一十") { res.removeFirst() }
        return res
    }
}
