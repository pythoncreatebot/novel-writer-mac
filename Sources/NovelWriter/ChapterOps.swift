import AppKit
import Foundation

/// 章节拆分与合并：导入后自动分章不理想时手动调整
extension BookStore {
    /// 与同卷的下一章合并。下一章移到回收站（可恢复），合并前两章都留历史版本。
    func mergeWithNext(_ id: UUID) {
        flushHandler?()
        guard let vi = volumeIndex(containing: id),
              let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == id }),
              ci + 1 < manifest.volumes[vi].chapters.count else { return }
        let next = manifest.volumes[vi].chapters[ci + 1]
        let a = readChapter(id), b = readChapter(next.id)
        snapshot(id, a)
        snapshot(next.id, b)
        // 下一章的标题保留成正文里的一行，免得丢信息
        let merged = [a, next.title, b].filter { !$0.isEmpty }.joined(separator: "\n")
        try? Data(merged.utf8).write(to: chapterURL(id), options: .atomic)
        stats.setCount(id, WordCounter.count(merged), countTowardToday: false)
        if notes.data.synopses[next.id] != nil, notes.data.synopses[id] == nil {
            notes.data.synopses[id] = notes.data.synopses[next.id]
            notes.scheduleSave()
        }
        deleteChapter(next.id)
        selectedChapterID = id
        reloadToken += 1
    }

    func canMergeWithNext(_ id: UUID?) -> Bool {
        guard let id, let vi = volumeIndex(containing: id),
              let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == id }) else { return false }
        return ci + 1 < manifest.volumes[vi].chapters.count
    }

    /// 在 location（UTF-16 偏移）处把本章拆成两章。
    /// 光标后第一行像章节名（“第X章 …”）就用它当新章标题。
    @discardableResult
    func splitChapter(_ id: UUID, at location: Int) -> UUID? {
        flushHandler?()
        let text = readChapter(id) as NSString
        // 光标若落在表情（代理对）或组合字符中间，挪到这个字的开头，免得切出半个字变成乱码
        var location = location
        if location > 0, location < text.length {
            let r = text.rangeOfComposedCharacterSequence(at: location)
            if r.location != location { location = r.location > 0 ? r.location : NSMaxRange(r) }
        }
        guard location > 0, location < text.length,
              let vi = volumeIndex(containing: id),
              let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == id }) else { return nil }
        snapshot(id, text as String)
        let head = (text.substring(to: location) as String).trimmingCharacters(in: .newlines)
        var tail = (text.substring(from: location) as String).trimmingCharacters(in: .newlines)
        var title = "新章节"
        let firstLine = tail.components(separatedBy: "\n").first ?? ""
        if Importer.isChapterTitle(Importer.clean(firstLine)) {
            title = Importer.clean(firstLine)
            tail = String(tail.dropFirst(firstLine.count)).trimmingCharacters(in: .newlines)
        }
        let ch = ChapterMeta(title: title)
        try? Data(head.utf8).write(to: chapterURL(id), options: .atomic)
        try? Data(tail.utf8).write(to: chapterURL(ch.id), options: .atomic)
        stats.setCount(id, WordCounter.count(head), countTowardToday: false)
        stats.setCount(ch.id, WordCounter.count(tail), countTowardToday: false)
        stats.persist()
        manifest.volumes[vi].chapters.insert(ch, at: ci + 1)
        if title == "新章节" { manifest.volumes[vi].chapters[ci + 1].title = suggestedTitle(for: ch.id) }
        saveManifest()
        reloadToken += 1
        selectedChapterID = ch.id
        renamingID = ch.id
        return ch.id
    }
}

extension AppModel {
    /// 当前窗口里正文编辑器的光标位置
    func editorCaretLocation() -> Int? {
        func find(_ v: NSView) -> NovelTextView? {
            if let tv = v as? NovelTextView { return tv }
            for s in v.subviews { if let tv = find(s) { return tv } }
            return nil
        }
        for w in NSApp.windows where w.isVisible {
            if let content = w.contentView, let tv = find(content) { return tv.selectedRange().location }
        }
        return nil
    }

    func splitCurrentChapterAtCaret() {
        guard let id = store.selectedChapterID, let loc = editorCaretLocation() else { NSSound.beep(); return }
        if store.splitChapter(id, at: loc) == nil { NSSound.beep() }
    }
}

// MARK: - 章节重新编号

extension BookStore {
    struct RenumberChange: Identifiable {
        var id: UUID
        var old: String
        var new: String
    }

    private static let numberedTitle = try! NSRegularExpression(
        pattern: "^第([0-9０-９零〇一二两三四五六七八九十百千万]+)章(.*)$")

    /// 把“第X章”按全书顺序重新编号（跨卷连续）；保留章名后半部分，阿拉伯/中文数字沿用原来的写法。
    /// 不以“第X章”开头的（楔子、番外等）不参与编号。
    func renumberPreview() -> [RenumberChange] {
        var n = 0
        var changes: [RenumberChange] = []
        for ch in allChapters {
            let ns = ch.title as NSString
            guard let m = Self.numberedTitle.firstMatch(in: ch.title, range: NSRange(location: 0, length: ns.length)) else { continue }
            n += 1
            let rest = ns.substring(with: m.range(at: 2))
            let style = Self.chapterNumber(ch.title)?.1 ?? .chinese
            let title = "第" + Self.format(n, style) + "章" + rest
            if title != ch.title { changes.append(RenumberChange(id: ch.id, old: ch.title, new: title)) }
        }
        return changes
    }

    /// “第X章”里的数字和写法
    enum NumberStyle { case chinese, arabic, fullWidth }
    static func chapterNumber(_ title: String) -> (Int, NumberStyle)? {
        let ns = title as NSString
        guard let m = numberedTitle.firstMatch(in: title, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let num = ns.substring(with: m.range(at: 1))
        if num.allSatisfy({ $0.isASCII && $0.isNumber }) { return Int(num).map { ($0, .arabic) } }
        if num.unicodeScalars.allSatisfy({ (0xFF10...0xFF19).contains($0.value) }) {
            return Int(String(num.unicodeScalars.map { Character(UnicodeScalar($0.value - 0xFEE0)!) })).map { ($0, .fullWidth) }
        }
        return ChineseNumber.parse(num).map { ($0, .chinese) }
    }

    static func format(_ n: Int, _ style: NumberStyle) -> String {
        switch style {
        case .arabic: return String(n)
        case .fullWidth: return String(String(n).unicodeScalars.map { Character(UnicodeScalar($0.value + 0xFEE0)!) })
        case .chinese: return ChineseNumber.from(n)
        }
    }

    /// 新章节的默认标题：接着前面最近一个“第X章”往下编，写法也一样
    func suggestedTitle(for id: UUID) -> String {
        let all = allChapters
        guard let i = all.firstIndex(where: { $0.id == id }) else { return "第" + ChineseNumber.from(all.count) + "章" }
        for prev in all[..<i].reversed() {
            if let r = Self.chapterNumber(prev.title) { return "第" + Self.format(r.0 + 1, r.1) + "章" }
        }
        return "第一章"
    }

    func applyRenumber(_ changes: [RenumberChange]) {
        for c in changes {
            for vi in manifest.volumes.indices {
                if let ci = manifest.volumes[vi].chapters.firstIndex(where: { $0.id == c.id }) {
                    manifest.volumes[vi].chapters[ci].title = c.new
                }
            }
        }
        saveManifest()
    }
}
