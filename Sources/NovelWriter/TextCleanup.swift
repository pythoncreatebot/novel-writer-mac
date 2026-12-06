import Foundation
import SwiftUI

/// 一键排版整理：网文作者常做的标点、空格、空行规范化。只改正文，不改章名。
struct CleanupOptions: Equatable {
    var trimLines = true          // 去掉段首段尾空格（缩进由编辑器排版负责）
    var removeBlankLines = true   // 删除空行（段距由排版设置负责）
    var punctuation = true        // 中文后的半角 ,;:!? 改全角
    var ellipsisDash = true       // ... / 。。。 → ……；-- → ——
    var quotes = true             // 直引号 "" → “”
    var cjkSpaces = true          // 去掉汉字之间多余的空格
}

enum TextCleanup {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    // 相邻的几段（“...。。。”“--——”）合成一个，否则整理两次结果不同
    private static let ellipsis = re("(?:\\.{3,}|。{3,}|…+|·{3,}|．{3,})+")
    private static let dash = re("(?:-{2,}|—+|―+|－{2,})+")
    private static let spaceBetweenCJK = re("(?<=[\\p{Han}，。！？；：、“”…—])[ \\t\\u3000]+(?=[\\p{Han}，。！？；：、“”…—])")
    private static let halfPunct = re("(?<=[\\p{Han}”’）》])\\s*([,;:!?])")
    private static let halfPeriod = re("(?<=\\p{Han})\\.(?=$|[\\p{Han}“”\"])")

    private static func replace(_ re: NSRegularExpression, in s: String, with t: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: t)
    }

    static func clean(_ text: String, _ o: CleanupOptions) -> String {
        var lines = text.components(separatedBy: "\n")
        lines = lines.map { line in
            var l = line
            if o.trimLines { l = l.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\r"))) }
            if o.ellipsisDash {
                l = replace(ellipsis, in: l, with: "……")
                l = replace(dash, in: l, with: "——")
            }
            // 先换引号再改标点：否则 他说"好"! 第一次留下半角 !，第二次才改成全角
            if o.quotes && l.contains("\"") {
                var open = true
                l = String(l.map { c -> Character in
                    guard c == "\"" else { return c }
                    defer { open.toggle() }
                    return open ? "“" : "”"
                })
            }
            if o.punctuation {
                let ns = NSMutableString(string: l)
                for m in halfPunct.matches(in: l, range: NSRange(location: 0, length: ns.length)).reversed() {
                    let ch = ns.substring(with: m.range(at: 1))
                    let full = ["," : "，", ";": "；", ":": "：", "!": "！", "?": "？"][ch] ?? ch
                    ns.replaceCharacters(in: m.range, with: full)
                }
                l = replace(halfPeriod, in: ns as String, with: "。")
            }
            if o.cjkSpaces {
                l = replace(spaceBetweenCJK, in: l, with: "")
                // 去掉空格后“…… ……”会挨在一起，再合一次，否则整理两次结果不同
                if o.ellipsisDash {
                    l = replace(ellipsis, in: l, with: "……")
                    l = replace(dash, in: l, with: "——")
                }
            }
            return l
        }
        if o.removeBlankLines { lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        return lines.joined(separator: "\n")
    }
}

extension BookStore {
    /// 返回会被修改的章节（不写盘，并发利用内存缓存）
    func cleanupPreview(_ o: CleanupOptions, only: UUID?) -> [(ChapterMeta, String)] {
        flushHandler?()
        let targets = allChapters.filter { only == nil || $0.id == only }
        let texts = allChapterTexts()
        let box = LockedArray<(ChapterMeta, String)?>(repeating: nil, count: targets.count)
        DispatchQueue.concurrentPerform(iterations: targets.count) { i in
            let ch = targets[i]
            let old = texts[ch.id] ?? ""
            let new = TextCleanup.clean(old, o)
            if new != old { box.storage[i] = (ch, new) }
        }
        return box.storage.compactMap { $0 }
    }

    /// 写入整理结果，每章先留历史版本
    func applyCleanup(_ results: [(ChapterMeta, String)]) {
        flushHandler?()
        for (ch, text) in results {
            snapshot(ch.id, readChapter(ch.id))
            writeChapterDirect(ch.id, text)
            stats.setCount(ch.id, WordCounter.count(text), countTowardToday: false)
        }
        stats.persist()
        if !results.isEmpty { reloadToken += 1 }
    }
}

struct CleanupSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @State private var o = CleanupOptions()
    @State private var wholeBook = false
    @State private var results: [(ChapterMeta, String)] = []
    @State private var done = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("排版整理").font(.headline)
            Toggle("去掉段首段尾的空格（缩进由排版设置统一显示）", isOn: $o.trimLines)
            Toggle("删除空行（段距由排版设置统一显示）", isOn: $o.removeBlankLines)
            Toggle("汉字后的半角标点 , ; : ! ? . 改成全角", isOn: $o.punctuation)
            Toggle("省略号统一为“……”，破折号统一为“——”", isOn: $o.ellipsisDash)
            Toggle("直引号 \"…\" 改成弯引号 “…”", isOn: $o.quotes)
            Toggle("去掉汉字之间多余的空格", isOn: $o.cjkSpaces)
            Picker("范围", selection: $wholeBook) {
                Text("当前章节").tag(false)
                Text("全书").tag(true)
            }
            .pickerStyle(.radioGroup)
            Text(done.isEmpty ? (results.isEmpty ? "按当前选项，没有需要整理的地方。" : "将修改 \(results.count) 章。整理前会给每章留历史版本，可以随时恢复。") : done)
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("整理") {
                    store.applyCleanup(results)
                    done = "已整理 \(results.count) 章。"
                    results = []
                }
                .keyboardShortcut(.defaultAction)
                .disabled(results.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear(perform: refresh)
        .onChange(of: o) { _ in refresh() }
        .onChange(of: wholeBook) { _ in refresh() }
    }

    private func refresh() {
        done = ""
        results = store.cleanupPreview(o, only: wholeBook ? nil : store.selectedChapterID)
    }
}
