import Combine
import SwiftUI

/// 资料栏「本章」页的数据：本章出场的人物（按出现次数）、本章相关的伏笔。
/// 纯函数，后台线程算；一次正则扫完整章，几十个条目也只扫一遍正文。
struct ChapterBrief: Equatable {
    struct Mention: Equatable { var entry: CodexEntry; var count: Int }
    enum ForeshadowRole: Int, Comparable {
        case planted, progressed, resolved, mentioned
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        var label: String { switch self { case .planted: "本章埋下"; case .progressed: "本章推进"; case .resolved: "本章回收"; case .mentioned: "本章提到" } }
    }
    struct Thread: Equatable { var entry: CodexEntry; var role: ForeshadowRole }

    var people: [Mention] = []
    var others: [Mention] = []      // 地点、势力、其他
    var foreshadows: [Thread] = []

    static func scan(text: String, codex: [CodexEntry], chapterID: UUID) -> ChapterBrief {
        var owner: [String: Int] = [:]
        for (i, e) in codex.enumerated() {
            for n in CodexMentions.names(of: e) where owner[n.lowercased()] == nil { owner[n.lowercased()] = i }
        }
        var counts: [Int: Int] = [:]
        // 长名字排前面：“沈砚”先于“砚”匹配
        let names = owner.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        if !text.isEmpty, let re = CodexMentions.regex(for: names) {
            let ns = text as NSString
            re.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
                guard let r = m?.range, let i = owner[ns.substring(with: r).lowercased()] else { return }
                counts[i, default: 0] += 1
            }
        }
        var b = ChapterBrief()
        for (i, e) in codex.enumerated() {
            let c = counts[i] ?? 0
            if e.kind == .foreshadow {
                let role: ForeshadowRole? = e.plantedChapter == chapterID ? .planted
                    : e.resolvedChapter == chapterID ? .resolved
                    : (e.progressChapters ?? []).contains(chapterID) ? .progressed
                    : c > 0 ? .mentioned : nil
                if let role { b.foreshadows.append(Thread(entry: e, role: role)) }
            } else if c > 0, !e.name.isEmpty {
                if e.kind == .character { b.people.append(Mention(entry: e, count: c)) } else { b.others.append(Mention(entry: e, count: c)) }
            }
        }
        b.people.sort { $0.count != $1.count ? $0.count > $1.count : $0.entry.name < $1.entry.name }
        b.others.sort { $0.count != $1.count ? $0.count > $1.count : $0.entry.name < $1.entry.name }
        b.foreshadows.sort { $0.role != $1.role ? $0.role < $1.role : $0.entry.name < $1.entry.name }
        return b
    }
}

/// 资料栏「本章」页：故事时间/地点/视角、梗概、出场人物、伏笔，都用已有数据。
struct ChapterBriefPanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @State private var brief = ChapterBrief()
    @State private var scannedFor: UUID?
    @State private var scanToken = 0
    private static let queue = DispatchQueue(label: "chapter-brief", qos: .userInitiated)

    var body: some View {
        if let id = store.selectedChapterID, let ch = store.chapter(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Text(ch.title).font(.headline).lineLimit(1)
                        Spacer()
                        let st = ch.status ?? .draft
                        Text(st.label).font(.caption.weight(.medium)).padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    section("故事时间", "clock") {
                        VStack(spacing: 6) {
                            field("clock", "故事时间（如：第三夜）", Binding(get: { store.chapter(id)?.storyTime ?? "" },
                                set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: $0, storyPlace: c?.storyPlace, pov: c?.pov) }))
                            HStack(spacing: 6) {
                                field("mappin.and.ellipse", "地点", Binding(get: { store.chapter(id)?.storyPlace ?? "" },
                                    set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: c?.storyTime, storyPlace: $0, pov: c?.pov) }))
                                field("person", "视角", Binding(get: { store.chapter(id)?.pov ?? "" },
                                    set: { let c = store.chapter(id); store.setChapterMeta(id, storyTime: c?.storyTime, storyPlace: c?.storyPlace, pov: $0) }))
                            }
                        }
                    }
                    section("梗概", "text.alignleft") {
                        NoteTextEditor(text: notes.synopsisBinding(id), placeholder: "这一章讲了什么、埋了什么、收了什么…", documentID: id)
                            .frame(minHeight: 84, maxHeight: 160).noteCardStyle()
                    }
                    section("人物" + (brief.people.isEmpty ? "" : "（\(brief.people.count)）"), "person.2") {
                        if brief.people.isEmpty {
                            hint(scannedFor == id ? "本章还没写到设定库里的人物。" : "正在看本章写到了谁…")
                        } else {
                            FlowChips(items: brief.people.prefix(24).map { ($0.entry.id, $0.entry.name, "\($0.count)") }) { reveal($0) }
                        }
                        if !brief.others.isEmpty {
                            FlowChips(items: brief.others.prefix(12).map { ($0.entry.id, $0.entry.name, $0.entry.kind.label) }, muted: true) { reveal($0) }
                        }
                    }
                    section("伏笔" + (brief.foreshadows.isEmpty ? "" : "（\(brief.foreshadows.count)）"), "sparkle") {
                        if brief.foreshadows.isEmpty {
                            hint("本章没有埋下、推进或回收的伏笔。在设定库建伏笔时选“埋在本章”，这里就会列出。")
                        } else {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(brief.foreshadows.prefix(20), id: \.entry.id) { t in
                                    Button { reveal(t.entry.id) } label: {
                                        HStack(spacing: 6) {
                                            Circle().fill(t.entry.resolved ? Color.green : Color.orange).frame(width: 6, height: 6)
                                            Text(t.entry.name.isEmpty ? "（未命名伏笔）" : t.entry.name).lineLimit(1)
                                            Spacer(minLength: 4)
                                            Text(t.role.label).font(.caption2).foregroundStyle(.secondary)
                                        }.font(.callout).contentShape(Rectangle())
                                    }.buttonStyle(.plain).help(t.entry.detail.isEmpty ? "打开设定卡" : t.entry.detail)
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }
            .onAppear { rescan() }
            .onChange(of: id) { _ in rescan() }
            .onReceive(store.stats.$lastSaved.dropFirst()) { _ in rescan() }
            .onReceive(notes.$data.map(\.codex).removeDuplicates().dropFirst()) { _ in rescan() }
        } else {
            VStack { Spacer(); Text("未选择章节").foregroundStyle(.secondary); Spacer() }.frame(maxWidth: .infinity)
        }
    }

    /// 后台扫正文，只认最后一次请求的结果
    private func rescan() {
        guard let id = store.selectedChapterID else { return }
        scanToken += 1
        let token = scanToken, text = store.readChapter(id), codex = notes.data.codex
        Self.queue.async {
            let b = ChapterBrief.scan(text: text, codex: codex, chapterID: id)
            DispatchQueue.main.async {
                guard token == scanToken else { return }
                if b != brief { brief = b }
                scannedFor = id
            }
        }
    }

    private func reveal(_ id: UUID) {
        UserDefaults.standard.set(0, forKey: Pref.inspectorTab); notes.revealEntryID = id
    }

    private func section<C: View>(_ title: String, _ icon: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
    private func hint(_ s: String) -> some View { Text(s).font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true) }
    private func field(_ icon: String, _ placeholder: String, _ text: Binding<String>) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.caption2).foregroundStyle(.secondary).frame(width: 12)
            TextField(placeholder, text: text).textFieldStyle(.plain).font(.callout)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.10), lineWidth: 1))
    }
}

/// 可换行的小胶囊：名字 + 次数/类别
private struct FlowChips: View {
    let items: [(UUID, String, String)]
    var muted = false
    let action: (UUID) -> Void
    var body: some View {
        ChipFlowLayout(spacing: 6) {
            ForEach(items, id: \.0) { id, name, badge in
                Button { action(id) } label: {
                    HStack(spacing: 4) {
                        Text(name).lineLimit(1)
                        Text(badge).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .font(.callout).padding(.horizontal, 9).padding(.vertical, 3)
                    .background((muted ? Color.primary.opacity(0.05) : Color.accentColor.opacity(0.12)), in: Capsule())
                }.buttonStyle(.plain).help("打开「\(name)」的设定卡")
            }
        }
    }
}

/// 简单的换行布局（macOS 13 起有 Layout 协议）
private struct ChipFlowLayout: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 280
        return CGSize(width: w, height: rows(subviews, width: w).last.map { $0.y + $0.h } ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, r) in rows(subviews, width: bounds.width).enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + r.x, y: bounds.minY + r.y), proposal: .unspecified)
        }
    }
    /// 每个子视图的位置；h 是所在行的高度
    private func rows(_ subviews: Subviews, width: CGFloat) -> [(x: CGFloat, y: CGFloat, h: CGFloat)] {
        var out: [(x: CGFloat, y: CGFloat, h: CGFloat)] = [], x: CGFloat = 0, y: CGFloat = 0, lineH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x > 0 && x + sz.width > width { x = 0; y += lineH + spacing; lineH = 0 }
            out.append((x, y, sz.height)); x += sz.width + spacing; lineH = max(lineH, sz.height)
        }
        // 行高统一成该行最高者
        return out.map { p in (p.x, p.y, out.filter { $0.y == p.y }.map(\.h).max() ?? p.h) }
    }
}
