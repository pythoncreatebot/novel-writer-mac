import SwiftUI

struct BookIssue: Identifiable, Hashable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        case empty = "空章节", short = "字数偏少", duplicate = "章名重复", numbering = "编号不连续"
        case todo = "待办标记", punctuation = "半角标点", nameTypo = "疑似人名错字", sensitive = "敏感词", cliche = "高频口头禅"
        case continuity = "人物状态冲突", forgottenForeshadow = "长期未收伏笔"
    }
    let id = UUID()
    let kind: Kind, chapterID: UUID, chapterTitle: String, detail: String
    var range: NSRange? = nil
}

/// 栈/L1 缓存级开放寻址计数表（消除高频 n-gram 统计里的百万次 Swift Dictionary SipHash）
private struct FlatCounter<K: FixedWidthInteger> {
    static var cap: Int { 4096 }
    var keys = [K](repeating: 0, count: cap), vals = [Int32](repeating: 0, count: cap)
    var overflow: [K: Int] = [:], hot: [K] = []

    @inline(__always) private static func slot(_ k: K) -> Int {
        if K.bitWidth == 32 { return Int((UInt32(truncatingIfNeeded: k) &* 2654435761) >> 20) & 4095 }
        let x = UInt64(truncatingIfNeeded: k)
        return Int(((x ^ (x >> 33)) &* 0xff51afd7ed558ccd) >> 52) & 4095
    }

    @inline(__always) mutating func inc(_ k: K, threshold: Int) {
        var idx = Self.slot(k)
        for _ in 0..<16 {
            let cur = keys[idx]
            if cur == k {
                let nv = vals[idx] &+ 1; vals[idx] = nv
                if Int(nv) == threshold { hot.append(k) }
                return
            }
            if cur == 0 {
                keys[idx] = k; vals[idx] = 1
                if threshold <= 1 { hot.append(k) }
                return
            }
            idx = (idx + 1) & 4095
        }
        let nv = (overflow[k] ?? 0) + 1; overflow[k] = nv
        if nv == threshold { hot.append(k) }
    }

    @inline(__always) func count(_ k: K) -> Int {
        var idx = Self.slot(k)
        for _ in 0..<16 {
            let cur = keys[idx]
            if cur == k { return Int(vals[idx]) }
            if cur == 0 { return 0 }
            idx = (idx + 1) & 4095
        }
        return overflow[k] ?? 0
    }
}

enum BookCheck {
    static let todoRegex = try! NSRegularExpression(pattern: "TODO|待补|待写|待修改|待定|XXX|？{3,}|\\?{3,}|【\\s*】")
    static let halfPunct = try! NSRegularExpression(pattern: "(?<=\\p{Han})[,;:!?]")

    static let clicheStopKeys: Set<UInt64> = Set([
        "自己", "什么", "没有", "已经", "因为", "所以", "但是", "虽然", "如果", "就是", "不是", "还是", "或者", "然后",
        "这个", "那个", "这些", "那些", "这样", "那样", "这里", "那里", "他们", "她们", "我们", "你们", "大家", "众人",
        "一个", "一声", "一下", "一点", "一丝", "一阵", "一眼", "一直", "一切", "一边", "一面", "一时", "时候", "地方",
        "可以", "可能", "应该", "需要", "开始", "出来", "进来", "下去", "起来", "过来", "过去", "回去", "回来", "看着",
        "说道", "问道", "笑道", "听见", "看见", "觉得", "知道", "明白", "发现", "感觉", "声音", "目光", "脸色", "眉头",
    ].compactMap { PeopleDetector.key($0) })
    static let fillerUTF16: Set<unichar> = Set("的了着是在不也都就又却便和与这那他她它我你把被给对从向到得地".utf16)

    struct TypoIndex: Sendable {
        let lengths: [Int]
        let byFirst: [Int: [unichar: [(String, [unichar])]]]
        let byLast: [Int: [unichar: [(String, [unichar])]]]
        let skipKeys: Set<UInt64>

        init(codexNames: [String], knownSet: Set<String>) {
            var bf: [Int: [unichar: [(String, [unichar])]]] = [:], bl: [Int: [unichar: [(String, [unichar])]]] = [:]
            for name in Set(codexNames.filter { (2...4).contains($0.count) && $0.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) } }).sorted() {
                let u = Array(name.utf16), len = u.count
                bf[len, default: [:]][u[0], default: []].append((name, u))
                bl[len, default: [:]][u[len - 1], default: []].append((name, u))
            }
            lengths = bf.keys.sorted(); byFirst = bf; byLast = bl
            skipKeys = clicheStopKeys.union(PeopleDetector.stopKeys).union(knownSet.compactMap { PeopleDetector.key($0) })
        }
    }

    nonisolated static func findNameTypos(codexNames: [String], chapterID: UUID, chapterTitle: String, text: String, knownSet: Set<String>) -> [BookIssue] {
        guard !codexNames.isEmpty, !text.isEmpty else { return [] }
        let idx = TypoIndex(codexNames: codexNames, knownSet: knownSet)
        return idx.lengths.isEmpty ? [] : findNameTypos(index: idx, chars: Array(text.utf16), chapterID: chapterID, chapterTitle: chapterTitle)
    }

    nonisolated static func findNameTypos(index: TypoIndex, chars: [unichar], chapterID: UUID, chapterTitle: String) -> [BookIssue] {
        let n = chars.count
        var reported: [UInt64: (canon: String, firstPos: Int, count: Int)] = [:]
        func firstDiff1(in bucket: [(String, [unichar])]?, at i: Int, len: Int) -> String? {
            guard let bucket else { return nil }
            for (canon, cu) in bucket {
                var diffs = 0
                for k in 0..<len where chars[i + k] != cu[k] { diffs += 1; if diffs > 1 { break } }
                if diffs == 1 { return canon }
            }
            return nil
        }
        for len in index.lengths where n >= len {
            guard let fm = index.byFirst[len], let lm = index.byLast[len] else { continue }
            for i in 0...(n - len) {
                let bA = fm[chars[i]], bB = lm[chars[i + len - 1]]
                guard bA != nil || bB != nil else { continue }
                var allHan = true, key: UInt64 = 0
                for k in 0..<len {
                    let c = chars[i + k]; if c < 0x4E00 || c > 0x9FFF { allHan = false; break }
                    key = (key << 16) | UInt64(c)
                }
                guard allHan, !index.skipKeys.contains(key),
                      let canon = firstDiff1(in: bA, at: i, len: len) ?? firstDiff1(in: bB, at: i, len: len) else { continue }
                if let cur = reported[key] { reported[key] = (cur.canon, cur.firstPos, cur.count + 1) }
                else { reported[key] = (canon, i, 1) }
            }
        }
        return reported.sorted { $0.value.firstPos < $1.value.firstPos }.compactMap { key, info in
            guard info.count <= 3 else { return nil }
            return BookIssue(kind: .nameTypo, chapterID: chapterID, chapterTitle: chapterTitle,
                             detail: "「\(PeopleDetector.string(key))」疑似「\(info.canon)」手误（\(info.count) 处）",
                             range: NSRange(location: info.firstPos, length: PeopleDetector.length(key)))
        }
    }

    nonisolated static func findCliches(in text: String, excluding: Set<String>, threshold: Int = 8) -> [(String, Int)] {
        guard text.utf16.count >= 400 else { return [] }
        return findCliches(chars: Array(text.utf16), exclKeys: Set(excluding.compactMap { PeopleDetector.key($0) }), threshold: threshold)
    }

    /// Apriori 两遍零分配 L1 缓存口头禅检测（全程 UInt64 排序/去重，只对最终 <=5 词转 String）
    nonisolated static func findCliches(chars u: [unichar], exclKeys: Set<UInt64>, threshold: Int = 8) -> [(String, Int)] {
        let n = u.count; guard n >= 400 else { return [] }
        var c2 = FlatCounter<UInt32>()
        var i = 0
        while i + 1 < n {
            if u[i] >= 0x4E00 && u[i] <= 0x9FFF {
                if u[i + 1] >= 0x4E00 && u[i + 1] <= 0x9FFF { c2.inc((UInt32(u[i]) << 16) | UInt32(u[i + 1]), threshold: threshold); i += 1 }
                else { i += 2 }
            } else { i += 1 }
        }
        guard !c2.hot.isEmpty else { return [] }

        var cExt = FlatCounter<UInt64>()
        for j in 0..<(n - 2) {
            let a = u[j], b = u[j + 1], c = u[j + 2]
            guard a >= 0x4E00 && a <= 0x9FFF && b >= 0x4E00 && b <= 0x9FFF && c >= 0x4E00 && c <= 0x9FFF else { continue }
            let bi = (UInt32(a) << 16) | UInt32(b)
            guard c2.count(bi) >= threshold else { continue }
            let tri = (UInt64(bi) << 16) | UInt64(c)
            cExt.inc(tri, threshold: threshold)
            if j + 3 < n && u[j + 3] >= 0x4E00 && u[j + 3] <= 0x9FFF { cExt.inc((tri << 16) | UInt64(u[j + 3]), threshold: threshold) }
        }

        func keyContains(_ outer: UInt64, _ oLen: Int, _ inner: UInt64, _ iLen: Int) -> Bool {
            guard oLen >= iLen else { return false }
            let mask: UInt64 = iLen == 2 ? 0xFFFF_FFFF : (iLen == 3 ? 0xFFFF_FFFF_FFFF : UInt64.max)
            for s in 0...(oLen - iLen) where ((outer >> (s * 16)) & mask) == inner { return true }
            return false
        }
        var frequent: [(key: UInt64, len: Int, count: Int)] = []
        func maybeAdd(_ key: UInt64, _ len: Int, _ c: Int) {
            guard c >= threshold && !clicheStopKeys.contains(key) && !exclKeys.contains(key) else { return }
            var tmp = key; while tmp > 0 { if !fillerUTF16.contains(unichar(tmp & 0xFFFF)) { frequent.append((key, len, c)); return }; tmp >>= 16 }
        }
        for k in c2.hot { maybeAdd(UInt64(k), 2, c2.count(k)) }
        for k in cExt.hot { maybeAdd(k, k > 0xFFFF_FFFF_FFFF ? 4 : 3, cExt.count(k)) }

        var kept: [(key: UInt64, len: Int, count: Int)] = []
        for item in frequent.sorted(by: { $0.len != $1.len ? $0.len > $1.len : ($0.count != $1.count ? $0.count > $1.count : $0.key < $1.key) }) {
            if kept.contains(where: { keyContains($0.key, $0.len, item.key, item.len) && $0.count >= item.count - 1 }) { continue }
            kept.append(item); if kept.count >= 5 { break }
        }
        return kept.map { (PeopleDetector.string($0.key), $0.count) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    nonisolated static func runSnapshot(chapters: [ChapterMeta], texts: [String], codex: [CodexEntry], sensitiveWords: [String], minWords: Int) -> [BookIssue] {
        var structural: [BookIssue] = [], seen: [String: Int] = [:], prevNumber: (Int, String)?
        for ch in chapters {
            seen[ch.title, default: 0] += 1
            if seen[ch.title] == 2 { structural.append(BookIssue(kind: .duplicate, chapterID: ch.id, chapterTitle: ch.title, detail: "和前面的章节同名")) }
            if let num = BookStore.chapterNumber(ch.title)?.0 {
                if let p = prevNumber, num != p.0 + 1 {
                    let w = num == p.0 ? "和「\(p.1)」编号相同" : (num > p.0 ? "上一章是「\(p.1)」，中间跳过了 \(num - p.0 - 1) 章" : "上一章是「\(p.1)」，编号倒退")
                    structural.append(BookIssue(kind: .numbering, chapterID: ch.id, chapterTitle: ch.title, detail: w))
                }
                prevNumber = (num, ch.title)
            }
        }
        let allNames = Set(codex.flatMap { CodexMentions.names(of: $0) }), exclKeys = Set(allNames.compactMap { PeopleDetector.key($0) })
        let charNames = codex.filter { $0.kind == .character }.flatMap { CodexMentions.names(of: $0) }
        let typoIndex = charNames.isEmpty ? nil : TypoIndex(codexNames: charNames, knownSet: allNames)
        let sensRE = CodexMentions.regex(for: sensitiveWords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })

        // 防吃书检查预处理：长期未收伏笔 + 已故/退场角色规则
        let orderByID = Dictionary(uniqueKeysWithValues: chapters.enumerated().map { ($0.element.id, $0.offset) })
        let chByID = Dictionary(uniqueKeysWithValues: chapters.map { ($0.id, $0) })
        for e in codex where e.kind == .foreshadow && !e.resolved {
            guard let pid = e.plantedChapter, let pOrd = orderByID[pid], let ch = chByID[pid] else { continue }
            let lastOrd = (e.progressChapters ?? []).compactMap { orderByID[$0] }.max().map { max(pOrd, $0) } ?? pOrd
            let gap = chapters.count - 1 - lastOrd
            if gap >= 30 {
                let nm = e.name.isEmpty ? "（未命名伏笔）" : e.name
                structural.append(BookIssue(kind: .forgottenForeshadow, chapterID: ch.id, chapterTitle: ch.title,
                                            detail: "伏笔「\(nm)」距最新章已有 \(gap) 章未推进/回收"))
            }
        }
        let retiredChecks: [(name: String, statusLabel: String, cutoffOrder: Int, re: NSRegularExpression)] = codex.compactMap { e in
            guard e.kind == .character, let st = e.status, st != .active, let re = CodexMentions.regex(for: CodexMentions.names(of: e)) else { return nil }
            let cutoff = (e.events ?? []).compactMap { $0.chapterID.flatMap { orderByID[$0] } }.max() ?? -1
            return (e.name.isEmpty ? "（未命名）" : e.name, st.label, cutoff, re)
        }

        let perChapter = LockedArray<[BookIssue]>(repeating: [], count: chapters.count)
        DispatchQueue.concurrentPerform(iterations: chapters.count) { i in
            let ch = chapters[i], text = texts[i], chars = Array(text.utf16), cn = chars.count
            var local: [BookIssue] = [], wordCount = 0, halfCount = 0, maybeTodo = false, prevHan = false, qRun = 0
            for idx in 0..<cn {
                let u = chars[idx]
                if u >= 0x4E00 && u <= 0x9FFF {
                    wordCount += 1; prevHan = true; qRun = 0
                    if u == 0x5F85 && idx + 1 < cn {
                        let nx = chars[idx + 1]
                        if nx == 0x8865 || nx == 0x5199 || nx == 0x4FEE || nx == 0x5B9A { maybeTodo = true }
                    }
                } else {
                    if prevHan && (u == 0x2C || u == 0x3B || u == 0x3A || u == 0x21 || u == 0x3F) { halfCount += 1 }
                    prevHan = false
                    if (u < 0xDC00 || u > 0xDFFF) && !WordCounter.isSpace(UInt32(u)) { wordCount += 1 }
                    if u == 0x3F || u == 0xFF1F { qRun += 1; if qRun >= 3 { maybeTodo = true } } else { qRun = 0 }
                    if !maybeTodo && ((u == 0x54 && idx + 3 < cn && chars[idx + 1] == 0x4F && chars[idx + 2] == 0x44 && chars[idx + 3] == 0x4F)
                                      || (u == 0x58 && idx + 2 < cn && chars[idx + 1] == 0x58 && chars[idx + 2] == 0x58) || u == 0x3010) { maybeTodo = true }
                }
            }
            if wordCount == 0 { perChapter.storage[i] = [BookIssue(kind: .empty, chapterID: ch.id, chapterTitle: ch.title, detail: "没有正文")]; return }
            if wordCount < minWords { local.append(BookIssue(kind: .short, chapterID: ch.id, chapterTitle: ch.title, detail: "只有 \(wordCount) 字")) }
            if maybeTodo {
                let ns = text as NSString, todos = todoRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                if let f = todos.first {
                    let s = max(0, f.range.location - 10), ctx = ns.substring(with: NSRange(location: s, length: min(ns.length - s, f.range.length + 20))).replacingOccurrences(of: "\n", with: " ")
                    local.append(BookIssue(kind: .todo, chapterID: ch.id, chapterTitle: ch.title, detail: "\(todos.count) 处，如「\(ctx)」", range: f.range))
                }
            }
            if halfCount > 0 { local.append(BookIssue(kind: .punctuation, chapterID: ch.id, chapterTitle: ch.title, detail: "\(halfCount) 处汉字后的半角标点，可用“排版整理”一键改")) }
            if let ti = typoIndex, !ti.lengths.isEmpty { local.append(contentsOf: findNameTypos(index: ti, chars: chars, chapterID: ch.id, chapterTitle: ch.title)) }
            if !retiredChecks.isEmpty {
                let nsLen = (text as NSString).length
                for rc in retiredChecks where i > rc.cutoffOrder {
                    let ms = rc.re.matches(in: text, range: NSRange(location: 0, length: nsLen))
                    if ms.count >= 2, let first = ms.first {
                        local.append(BookIssue(kind: .continuity, chapterID: ch.id, chapterTitle: ch.title,
                                               detail: "「\(rc.name)」已标为\(rc.statusLabel)，本章却出现 \(ms.count) 次（请核对是否吃书或回忆）", range: first.range))
                    }
                }
            }
            if let sre = sensRE {
                let ns = text as NSString, ms = sre.matches(in: text, range: NSRange(location: 0, length: ns.length))
                if let f = ms.first { local.append(BookIssue(kind: .sensitive, chapterID: ch.id, chapterTitle: ch.title, detail: "\(ms.count) 处，如「\(ns.substring(with: f.range))」", range: f.range)) }
            }
            let cliches = findCliches(chars: chars, exclKeys: exclKeys)
            if !cliches.isEmpty { local.append(BookIssue(kind: .cliche, chapterID: ch.id, chapterTitle: ch.title, detail: cliches.prefix(3).map { "「\($0.0)」\($0.1)次" }.joined(separator: "、"))) }
            perChapter.storage[i] = local
        }
        return structural + perChapter.storage.flatMap { $0 }
    }

    @MainActor static func run(_ store: BookStore, minWords: Int) -> [BookIssue] {
        let chs = store.allChapters
        return runSnapshot(chapters: chs, texts: store.chapterTextsArray(chs), codex: store.notes.data.codex, sensitiveWords: store.notes.data.customSensitiveWords ?? [], minWords: minWords)
    }

    @MainActor static func runAsync(_ store: BookStore, minWords: Int) async -> [BookIssue] {
        let chs = store.allChapters, texts = store.chapterTextsArray(chs), codex = store.notes.data.codex, sens = store.notes.data.customSensitiveWords ?? []
        return await Task.detached(priority: .userInitiated) { runSnapshot(chapters: chs, texts: texts, codex: codex, sensitiveWords: sens, minWords: minWords) }.value
    }
}

struct BookCheckSheet: View {
    @ObservedObject var store: BookStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("bookCheckMinWords") private var minWords = 1000
    @State private var issues: [BookIssue] = []
    @State private var running = false
    @State private var showSensitive = false
    @State private var sensitiveDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("书稿体检").font(.headline)
                if running { ProgressView().controlSize(.small) }
                Spacer()
                Button("敏感词表（\(store.notes.data.customSensitiveWords?.count ?? 0)）") {
                    sensitiveDraft = (store.notes.data.customSensitiveWords ?? []).joined(separator: "\n"); showSensitive = true
                }.controlSize(.small)
                Stepper("少于 \(minWords) 字提醒", value: $minWords, in: 0...10000, step: 500).font(.callout)
            }
            Text("自动排查防吃书（已故/退场角色再出场、超过 30 章未收伏笔）、人名错别字、章节跳号、待办标记、半角标点、口头禅与敏感词。").font(.caption).foregroundStyle(.secondary)
            if issues.isEmpty && !running {
                Spacer(); Label("没有发现问题，可以放心导出或上传。", systemImage: "checkmark.seal").foregroundStyle(.secondary).frame(maxWidth: .infinity); Spacer()
            } else {
                Text("共 \(issues.count) 条。点一条跳到对应章节。").font(.callout).foregroundStyle(.secondary)
                List {
                    let grouped = Dictionary(grouping: issues, by: \.kind)
                    ForEach(BookIssue.Kind.allCases, id: \.self) { kind in
                        if let group = grouped[kind], !group.isEmpty {
                            Section("\(kind.rawValue)（\(group.count)）") {
                                ForEach(group) { issue in
                                    Button {
                                        if let r = issue.range { store.jump(to: .init(chapterID: issue.chapterID, chapterTitle: issue.chapterTitle, range: r, context: issue.detail)) }
                                        else { store.selectedChapterID = issue.chapterID }
                                    } label: {
                                        HStack { Text(issue.chapterTitle).lineLimit(1); Spacer(); Text(issue.detail).lineLimit(1).foregroundStyle(.secondary).font(.callout) }.contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }.listStyle(.inset)
            }
            HStack {
                Text("检查：空章、短章、重名、跳号、待办、半角标点、人名错字、敏感词、口头禅。").font(.caption).foregroundStyle(.secondary)
                Spacer(); Button("重新检查") { Task { await refresh() } }; Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(16).frame(minWidth: 680, minHeight: 500)
        .task { await refresh() }.onChange(of: minWords) { _ in Task { await refresh() } }
        .sheet(isPresented: $showSensitive) {
            VStack(alignment: .leading, spacing: 10) {
                Text("自定义敏感词 / 自查词表").font(.headline)
                NoteTextEditor(text: $sensitiveDraft, placeholder: "每行一个敏感词或自查词…", documentID: "sensitive").frame(height: 220).noteCardStyle()
                HStack {
                    Spacer(); Button("取消") { showSensitive = false }
                    Button("保存并重新体检") {
                        let w = sensitiveDraft.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        store.notes.data.customSensitiveWords = w.isEmpty ? nil : Array(Set(w)).sorted()
                        store.notes.scheduleSave(); showSensitive = false; Task { await refresh() }
                    }.keyboardShortcut(.defaultAction)
                }
            }.padding(18).frame(width: 400)
        }
    }
    private func refresh() async { running = true; issues = await BookCheck.runAsync(store, minWords: minWords); running = false }
}

// MARK: - 一键排版整理

struct CleanupOptions: Equatable {
    var trimLines = true, removeBlankLines = true, punctuation = true, ellipsisDash = true, quotes = true, cjkSpaces = true
}

enum TextCleanup {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let trimSet = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\r"))
    private static let ellipsis = re("(?:\\.{3,}|。{3,}|…+|·{3,}|．{3,})+"), dash = re("(?:-{2,}|—+|―+|－{2,})+")
    private static let spaceBetweenCJK = re("(?<=[\\p{Han}，。！？；：、“”…—])[ \\t\\u3000]+(?=[\\p{Han}，。！？；：、“”…—])")
    private static let halfPunct = re("(?<=[\\p{Han}”’）》])\\s*([,;:!?])"), halfPeriod = re("(?<=\\p{Han})\\.(?=$|[\\p{Han}“”\"])")
    private static let fullMap = [",": "，", ";": "；", ":": "：", "!": "！", "?": "？"]
    private static func replace(_ re: NSRegularExpression, in s: String, with t: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: t)
    }

    static func clean(_ text: String, _ o: CleanupOptions) -> String {
        var lines = text.components(separatedBy: "\n").map { line -> String in
            var l = o.trimLines ? line.trimmingCharacters(in: trimSet) : line
            if o.ellipsisDash { l = replace(ellipsis, in: l, with: "……"); l = replace(dash, in: l, with: "——") }
            if o.quotes && l.contains("\"") {
                var open = true
                l = String(l.map { c -> Character in guard c == "\"" else { return c }; defer { open.toggle() }; return open ? "“" : "”" })
            }
            if o.punctuation {
                let ns = NSMutableString(string: l)
                for m in halfPunct.matches(in: l, range: NSRange(location: 0, length: ns.length)).reversed() {
                    ns.replaceCharacters(in: m.range, with: fullMap[ns.substring(with: m.range(at: 1))] ?? "")
                }
                l = replace(halfPeriod, in: ns as String, with: "。")
            }
            if o.cjkSpaces {
                l = replace(spaceBetweenCJK, in: l, with: "")
                if o.ellipsisDash { l = replace(ellipsis, in: l, with: "……"); l = replace(dash, in: l, with: "——") }
            }
            return l
        }
        if o.removeBlankLines { lines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        return lines.joined(separator: "\n")
    }
}

extension BookStore {
    func cleanupPreview(_ o: CleanupOptions, only: UUID?) -> [(ChapterMeta, String)] {
        flushHandler?()
        let targets = only.flatMap { chapter($0).map { [$0] } } ?? allChapters, texts = chapterTextsArray(targets)
        let box = LockedArray<(ChapterMeta, String)?>(repeating: nil, count: targets.count)
        DispatchQueue.concurrentPerform(iterations: targets.count) { i in
            let new = TextCleanup.clean(texts[i], o); if new != texts[i] { box.storage[i] = (targets[i], new) }
        }
        return box.storage.compactMap { $0 }
    }

    func applyCleanup(_ results: [(ChapterMeta, String)]) {
        flushHandler?()
        for (ch, text) in results { snapshot(ch.id, readChapter(ch.id)); writeChapterDirect(ch.id, text); stats.setCount(ch.id, WordCounter.count(text), countTowardToday: false) }
        stats.persist(); if !results.isEmpty { reloadToken += 1 }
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
            Toggle("去掉段首段尾空格", isOn: $o.trimLines); Toggle("删除空行", isOn: $o.removeBlankLines)
            Toggle("汉字后半角标点 , ; : ! ? . 改全角", isOn: $o.punctuation); Toggle("省略号“……”/破折号“——”统一", isOn: $o.ellipsisDash)
            Toggle("直引号 \"…\" 改弯引号 “…”", isOn: $o.quotes); Toggle("去掉汉字之间多余空格", isOn: $o.cjkSpaces)
            Picker("范围", selection: $wholeBook) { Text("当前章节").tag(false); Text("全书").tag(true) }.pickerStyle(.radioGroup)
            Text(done.isEmpty ? (results.isEmpty ? "没有需要整理的地方。" : "将修改 \(results.count) 章（整理前自动留历史版本）。") : done).font(.callout).foregroundStyle(.secondary)
            HStack {
                Spacer(); Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("整理") { store.applyCleanup(results); done = "已整理 \(results.count) 章。"; results = [] }.keyboardShortcut(.defaultAction).disabled(results.isEmpty)
            }
        }
        .padding(20).frame(width: 440)
        .onAppear(perform: refresh).onChange(of: o) { _ in refresh() }.onChange(of: wholeBook) { _ in refresh() }
    }
    private func refresh() { done = ""; results = store.cleanupPreview(o, only: wholeBook ? nil : store.selectedChapterID) }
}
