import Foundation

/// 设定库条目在正文里的出场：哪些章出现了名字或别名、出现几次、第一次出现的位置。
struct CodexMention: Identifiable, Hashable {
    var id: UUID { chapterID }
    let chapterID: UUID
    let chapterTitle: String
    let count: Int
    let firstRange: NSRange
    let context: String
}

struct ChapterSource: Sendable {
    let id: UUID
    let title: String
    let text: String
}

enum CodexMentions {
    /// 名字加别名。别名可用逗号、顿号、分号、斜杠或空格分开；去重，按长度从长到短，
    /// 这样“沈砚”和别名“砚”同时出现时，正文里的“沈砚”只算一次。
    static func names(of e: CodexEntry) -> [String] {
        var all = [e.name.trimmingCharacters(in: .whitespacesAndNewlines)]
        let separators = CharacterSet(charactersIn: ",，、;；/／|｜").union(.whitespacesAndNewlines)
        all += (e.aliases ?? "").components(separatedBy: separators)
        var seen = Set<String>()
        return all.filter { !$0.isEmpty && seen.insert($0).inserted }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    static func regex(for names: [String]) -> NSRegularExpression? {
        guard !names.isEmpty else { return nil }
        let pattern = names.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// 文本里是否出现任一名字（“本章”筛选用）。和出场统计一样不分英文大小写。
    static func appears(_ e: CodexEntry, in text: String) -> Bool {
        names(of: e).contains { text.range(of: $0, options: .caseInsensitive) != nil }
    }

    /// 提取描述里的 [[条目名]] 互链（去重、保序）
    private static let linkRegex = try! NSRegularExpression(pattern: "\\[\\[([^\\[\\]\\n]{1,30})\\]\\]")
    static func links(in detail: String) -> [String] {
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
        var out: [CodexMention] = []
        for ch in chapters {
            let ns = ch.text as NSString
            let matches = re.matches(in: ch.text, range: NSRange(location: 0, length: ns.length))
            guard let first = matches.first else { continue }
            let start = max(0, first.range.location - 14)
            let end = min(ns.length, first.range.location + first.range.length + 14)
            let ctx = ns.substring(with: NSRange(location: start, length: end - start))
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            out.append(CodexMention(chapterID: ch.id, chapterTitle: ch.title, count: matches.count,
                                    firstRange: first.range, context: ctx))
        }
        return out
    }
}
