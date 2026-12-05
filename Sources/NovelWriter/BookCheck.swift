import SwiftUI

/// 书稿体检：上传/导出前找出空章、过短章节、重复章名、编号跳号、遗留的待办标记和半角标点
struct BookIssue: Identifiable, Hashable {
    enum Kind: String, CaseIterable {
        case empty = "空章节"
        case short = "字数偏少"
        case duplicate = "章名重复"
        case numbering = "编号不连续"
        case todo = "待办标记"
        case punctuation = "半角标点"
    }
    let id = UUID()
    let kind: Kind
    let chapterID: UUID
    let chapterTitle: String
    let detail: String
}

enum BookCheck {
    static let todoRegex = try! NSRegularExpression(pattern: "TODO|待补|待写|待修改|待定|XXX|？{3,}|\\?{3,}|【\\s*】")
    static let halfPunct = try! NSRegularExpression(pattern: "(?<=\\p{Han})[,;:!?]")

    @MainActor
    static func run(_ store: BookStore, minWords: Int) -> [BookIssue] {
        store.flushHandler?()
        var issues: [BookIssue] = []
        var seen: [String: Int] = [:]
        var prevNumber: (Int, String)?
        for ch in store.allChapters {
            let text = store.readChapter(ch.id)
            let n = WordCounter.count(text)
            func add(_ k: BookIssue.Kind, _ d: String) {
                issues.append(BookIssue(kind: k, chapterID: ch.id, chapterTitle: ch.title, detail: d))
            }
            if n == 0 { add(.empty, "没有正文") }
            else if n < minWords { add(.short, "只有 \(n) 字") }

            seen[ch.title, default: 0] += 1
            if seen[ch.title] == 2 { add(.duplicate, "和前面的章节同名") }

            if let num = BookStore.chapterNumber(ch.title)?.0 {
                if let prev = prevNumber, num != prev.0 + 1 {
                    let p = prev.0, pTitle = prev.1
                    let what = num == p ? "和「\(pTitle)」编号相同"
                        : (num > p ? "上一章是「\(pTitle)」，中间跳过了 \(num - p - 1) 章" : "上一章是「\(pTitle)」，编号倒退")
                    add(.numbering, what)
                }
                prevNumber = (num, ch.title)
            }

            let range = NSRange(location: 0, length: (text as NSString).length)
            let todos = todoRegex.matches(in: text, range: range)
            if let first = todos.first {
                let ns = text as NSString
                let start = max(0, first.range.location - 10)
                let len = min(ns.length - start, first.range.length + 20)
                let ctx = ns.substring(with: NSRange(location: start, length: len)).replacingOccurrences(of: "\n", with: " ")
                add(.todo, "\(todos.count) 处，如「\(ctx)」")
            }
            let half = halfPunct.numberOfMatches(in: text, range: range)
            if half > 0 { add(.punctuation, "\(half) 处汉字后的半角标点，可用“排版整理”一键改") }
        }
        return issues
    }
}

struct BookCheckSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bookCheckMinWords") private var minWords = 1000
    @State private var issues: [BookIssue] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("书稿体检").font(.headline)
                Spacer()
                Stepper("少于 \(minWords) 字提醒", value: $minWords, in: 0...10000, step: 500)
                    .font(.callout)
            }
            if issues.isEmpty {
                Spacer()
                Label("没有发现问题，可以放心导出或上传。", systemImage: "checkmark.seal")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                Text("共 \(issues.count) 条。点一条跳到对应章节。").font(.callout).foregroundStyle(.secondary)
                List {
                    ForEach(BookIssue.Kind.allCases, id: \.self) { kind in
                        let group = issues.filter { $0.kind == kind }
                        if !group.isEmpty {
                            Section("\(kind.rawValue)（\(group.count)）") {
                                ForEach(group) { issue in
                                    Button { store.selectedChapterID = issue.chapterID } label: {
                                        HStack {
                                            Text(issue.chapterTitle).lineLimit(1)
                                            Spacer()
                                            Text(issue.detail).lineLimit(1).foregroundStyle(.secondary).font(.callout)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
            HStack {
                Text("检查：空章节、字数偏少、章名重复、“第X章”编号跳号、TODO/待补/【】等标记、半角标点。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("重新检查", action: refresh)
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 620, minHeight: 460)
        .onAppear(perform: refresh)
        .onChange(of: minWords) { _ in refresh() }
    }

    private func refresh() { issues = BookCheck.run(store, minWords: minWords) }
}
