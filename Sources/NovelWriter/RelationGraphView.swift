import SwiftUI

// MARK: - 关系图谱引擎（纯函数：子图过滤 + 确定性思维导图/力导向布局）

enum GraphMode: String, CaseIterable, Identifiable {
    case characters = "人物图"
    case factions = "势力图"
    case all = "全景图"
    var id: String { rawValue }
}

struct GraphEdge: Identifiable, Hashable, Sendable {
    let id: String
    let relationID: UUID?   // nil 表示从 [[条目名]] 自动推断的隐式关联
    let fromID: UUID
    let toID: UUID
    let label: String
    let tone: RelationTone
    let directed: Bool
    let chapterID: UUID?
    let note: String?
    var isImplicit: Bool { relationID == nil }
}

struct GraphSubgraph: Equatable {
    let nodes: [CodexEntry]
    let edges: [GraphEdge]
    /// 当前章正文里直接出现过的条目 ID（用于高亮提醒）
    let activeChapterIDs: Set<UUID>
}

enum RelationGraphEngine {
    /// 根据视图模式（人物图 / 势力图 / 全景图）、本章筛选、焦点节点与标签，构建封闭无悬空边的子图
    static func build(codex: [CodexEntry],
                      relations: [CodexRelation],
                      mode: GraphMode,
                      chapterText: String? = nil,
                      onlyChapter: Bool = false,
                      focusNodeID: UUID? = nil,
                      tagFilter: String? = nil,
                      includeImplicitLinks: Bool = true) -> GraphSubgraph {
        // 1. 先按模式确定基础候选节点集合
        let allowedKinds: Set<CodexKind>
        switch mode {
        case .characters: allowedKinds = [.character]
        case .factions: allowedKinds = [.faction]
        case .all: allowedKinds = [.character, .faction]
        }

        let byID = Dictionary(codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var nameLookup: [String: UUID] = [:]
        for e in codex where e.kind == .character || e.kind == .faction {
            for n in CodexMentions.names(of: e) {
                let k = n.lowercased()
                if nameLookup[k] == nil { nameLookup[k] = e.id }
            }
        }

        // 2. 收集全部合法关系边（显式 + 可选 [[互链]] 隐式边），绝不含自环或悬空边
        var allEdges: [GraphEdge] = []
        var explicitPairs = Set<String>()
        func pairKey(_ a: UUID, _ b: UUID) -> String {
            a.uuidString < b.uuidString ? a.uuidString + "|" + b.uuidString : b.uuidString + "|" + a.uuidString
        }

        for r in relations where r.fromID != r.toID && byID[r.fromID] != nil && byID[r.toID] != nil {
            explicitPairs.insert(pairKey(r.fromID, r.toID))
            allEdges.append(GraphEdge(id: "r:\(r.id.uuidString)", relationID: r.id,
                                      fromID: r.fromID, toID: r.toID, label: r.label,
                                      tone: r.tone, directed: r.directed,
                                      chapterID: r.chapterID, note: r.note))
        }
        if includeImplicitLinks {
            var seenImplicit = Set<String>()
            for e in codex where e.kind == .character || e.kind == .faction {
                for linkedName in CodexMentions.links(in: e.detail) {
                    guard let targetID = nameLookup[linkedName.lowercased()], targetID != e.id else { continue }
                    let pk = pairKey(e.id, targetID)
                    if explicitPairs.contains(pk) || !seenImplicit.insert(pk).inserted { continue }
                    allEdges.append(GraphEdge(id: "imp:\(e.id.uuidString):\(targetID.uuidString)",
                                              relationID: nil, fromID: e.id, toID: targetID,
                                              label: "提及", tone: .neutral, directed: true,
                                              chapterID: nil, note: nil))
                }
            }
        }

        // 3. 按模式过滤基础节点：势力图模式下若某人物连着势力且处于全景/势力展开时不丢核心，人物图只看人物，势力图只看势力
        var candidateNodes = codex.filter { e in
            guard allowedKinds.contains(e.kind) else { return false }
            if let tag = tagFilter { return (e.tags ?? []).contains(tag) }
            return true
        }
        var nodeSet = Set(candidateNodes.map(\.id))

        // 4. 识别当前章出现的条目（用于高亮与“仅看本章相关”提醒）
        var activeIDs = Set<UUID>()
        if let text = chapterText, !text.isEmpty {
            for e in candidateNodes where CodexMentions.appears(e, in: text) {
                activeIDs.insert(e.id)
            }
        }

        // 5. 若开启“仅看本章相关”：保留本章出场节点 + 它们的 1-hop 直接关系邻居
        if onlyChapter, chapterText != nil {
            var expanded = activeIDs
            for edge in allEdges where nodeSet.contains(edge.fromID) && nodeSet.contains(edge.toID) {
                if activeIDs.contains(edge.fromID) { expanded.insert(edge.toID) }
                if activeIDs.contains(edge.toID) { expanded.insert(edge.fromID) }
            }
            nodeSet = expanded
            candidateNodes = candidateNodes.filter { nodeSet.contains($0.id) }
        }

        // 6. 若聚焦某个节点：保留焦点节点 + 1-hop 直接邻居
        if let focus = focusNodeID, nodeSet.contains(focus) {
            var ego = Set([focus])
            for edge in allEdges where nodeSet.contains(edge.fromID) && nodeSet.contains(edge.toID) {
                if edge.fromID == focus { ego.insert(edge.toID) }
                if edge.toID == focus { ego.insert(edge.fromID) }
            }
            nodeSet = ego
            candidateNodes = candidateNodes.filter { nodeSet.contains($0.id) }
        }

        // 7. 封闭性保证：只保留两端都在最终节点集合内的边
        let finalEdges = allEdges.filter { nodeSet.contains($0.fromID) && nodeSet.contains($0.toID) }
        return GraphSubgraph(nodes: candidateNodes, edges: finalEdges, activeChapterIDs: activeIDs)
    }
}

/// 确定性思维导图 / 力导向自动布局：
/// 中心枢纽放度数最高的节点（或势力节点），邻居按放射状排布，再跑确定性排斥-弹簧迭代，
/// 保证零 NaN/Inf、零节点重合、相同输入结果完全一致。
enum GraphLayout {
    static func compute(nodeIDs: [UUID],
                        edges: [GraphEdge],
                        canvasSize: CGSize,
                        saved: [UUID: GraphPoint] = [:],
                        respectSaved: Bool = true) -> [UUID: GraphPoint] {
        guard !nodeIDs.isEmpty else { return [:] }
        let w = max(280.0, Double(canvasSize.width))
        let h = max(220.0, Double(canvasSize.height))
        let cx = w / 2, cy = h / 2

        if nodeIDs.count == 1 {
            let id = nodeIDs[0]
            if respectSaved, let p = saved[id], p.x.isFinite && p.y.isFinite { return [id: p] }
            return [id: GraphPoint(x: cx, y: cy)]
        }

        // 统计度数并按 (度数降序, uuidString 升序) 确定性排序，中心枢纽放在圆心
        var degree: [UUID: Int] = [:]
        var adj: [UUID: [UUID]] = [:]
        let idSet = Set(nodeIDs)
        for e in edges where idSet.contains(e.fromID) && idSet.contains(e.toID) && e.fromID != e.toID {
            degree[e.fromID, default: 0] += 1
            degree[e.toID, default: 0] += 1
            adj[e.fromID, default: []].append(e.toID)
            adj[e.toID, default: []].append(e.fromID)
        }
        let ordered = nodeIDs.sorted { a, b in
            let da = degree[a] ?? 0, db = degree[b] ?? 0
            return da != db ? da > db : a.uuidString < b.uuidString
        }

        // 1. 径向思维导图初始摆放（BFS 分层，避免随机初始导致抖动）
        var pos: [UUID: GraphPoint] = [:]
        var visited = Set<UUID>()
        var ring = 0
        let baseRadius = min(w, h) * 0.28

        for root in ordered where !visited.contains(root) {
            var queue: [(UUID, Int)] = [(root, ring)]
            visited.insert(root)
            var levelNodes: [Int: [UUID]] = [:]
            while !queue.isEmpty {
                let (cur, lv) = queue.removeFirst()
                levelNodes[lv, default: []].append(cur)
                let neighbors = (adj[cur] ?? []).sorted { $0.uuidString < $1.uuidString }
                for nb in neighbors where visited.insert(nb).inserted {
                    queue.append((nb, lv + 1))
                }
            }
            for (lv, group) in levelNodes.sorted(by: { $0.key < $1.key }) {
                if lv == 0 && group.count == 1 && pos.isEmpty {
                    pos[group[0]] = GraphPoint(x: cx, y: cy)
                } else {
                    let r = baseRadius * Double(max(1, lv)) * 0.85
                    for (idx, id) in group.enumerated() {
                        let angle = (2.0 * .pi * Double(idx) / Double(max(1, group.count))) - .pi / 2 + Double(lv) * 0.35
                        pos[id] = GraphPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
                    }
                }
            }
            ring += 1
        }

        // 保留用户已拖拽的节点坐标
        var fixed = Set<UUID>()
        if respectSaved {
            for id in nodeIDs {
                if let sp = saved[id], sp.x.isFinite && sp.y.isFinite {
                    pos[id] = sp
                    fixed.insert(id)
                }
            }
        }

        // 2. 确定性力导向微调（仅移动未固定节点）
        let idealLen = max(115.0, min(190.0, sqrt((w * h) / Double(max(2, nodeIDs.count))) * 0.72))
        let kRepel = idealLen * idealLen * 0.85
        let iterations = min(70, max(25, 180 / max(1, nodeIDs.count / 10 + 1)))
        var step = min(w, h) * 0.12

        for _ in 0..<iterations {
            var dx: [UUID: Double] = [:]
            var dy: [UUID: Double] = [:]
            // 节点间排斥力
            for i in 0..<ordered.count {
                let a = ordered[i]
                let pa = pos[a]!
                for j in (i + 1)..<ordered.count {
                    let b = ordered[j]
                    let pb = pos[b]!
                    var vx = pa.x - pb.x
                    var vy = pa.y - pb.y
                    var d2 = vx * vx + vy * vy
                    if d2 < 1.0 {
                        // 确定性微小扰动打破完全重合
                        let ang = Double((i * 31 + j * 17) % 360) * .pi / 180.0
                        vx = cos(ang); vy = sin(ang); d2 = 1.0
                    }
                    let d = sqrt(d2)
                    let f = kRepel / max(d2, 400.0)
                    let fx = (vx / d) * f, fy = (vy / d) * f
                    dx[a, default: 0] += fx; dy[a, default: 0] += fy
                    dx[b, default: 0] -= fx; dy[b, default: 0] -= fy
                }
            }
            // 连线弹簧引力
            for e in edges where idSet.contains(e.fromID) && idSet.contains(e.toID) && e.fromID != e.toID {
                let pa = pos[e.fromID]!, pb = pos[e.toID]!
                let vx = pb.x - pa.x, vy = pb.y - pa.y
                let d = max(1.0, sqrt(vx * vx + vy * vy))
                let f = (d - idealLen) * 0.18
                let fx = (vx / d) * f, fy = (vy / d) * f
                dx[e.fromID, default: 0] += fx; dy[e.fromID, default: 0] += fy
                dx[e.toID, default: 0] -= fx; dy[e.toID, default: 0] -= fy
            }
            // 轻柔向心重力，防止孤立节点飘远
            for id in ordered where !fixed.contains(id) {
                let p = pos[id]!
                dx[id, default: 0] += (cx - p.x) * 0.04
                dy[id, default: 0] += (cy - p.y) * 0.04
                let mx = dx[id] ?? 0, my = dy[id] ?? 0
                let mag = sqrt(mx * mx + my * my)
                if mag > 0.001 {
                    let scale = min(step, mag) / mag
                    pos[id] = GraphPoint(x: p.x + mx * scale, y: p.y + my * scale)
                }
            }
            step *= 0.93
        }

        // 3. 最终最小间距消重（确保任何两个自动排布的节点都不重叠）
        let minGap = 72.0
        for _ in 0..<6 {
            for i in 0..<ordered.count {
                let a = ordered[i]
                for j in (i + 1)..<ordered.count {
                    let b = ordered[j]
                    if fixed.contains(a) && fixed.contains(b) { continue }
                    let pa = pos[a]!, pb = pos[b]!
                    var vx = pb.x - pa.x, vy = pb.y - pa.y
                    var d = sqrt(vx * vx + vy * vy)
                    if d < minGap {
                        if d < 0.01 {
                            let ang = Double((i * 53 + j * 29) % 360) * .pi / 180.0
                            vx = cos(ang); vy = sin(ang); d = 1.0
                        }
                        let push = (minGap - d) * 0.55
                        let ux = vx / d * push, uy = vy / d * push
                        if !fixed.contains(a) { pos[a] = GraphPoint(x: pa.x - ux, y: pa.y - uy) }
                        if !fixed.contains(b) { pos[b] = GraphPoint(x: pb.x + ux, y: pb.y + uy) }
                    }
                }
            }
        }
        return pos
    }
}

// MARK: - 颜色与常用关系预设

extension RelationTone {
    var color: Color {
        switch self {
        case .ally: return .green
        case .hostile: return .red
        case .secret: return .purple
        case .neutral: return .secondary
        }
    }
}

private enum RelationPresets {
    static let character: [(String, RelationTone, Bool)] = [
        ("师徒", .ally, true), ("亲友", .ally, false), ("恋人", .ally, false),
        ("结盟", .ally, false), ("死敌", .hostile, false), ("追杀", .hostile, true),
        ("背叛", .hostile, true), ("暗线", .secret, true), ("交易", .neutral, false),
    ]
    static let faction: [(String, RelationTone, Bool)] = [
        ("隶属", .ally, true), ("结盟", .ally, false), ("敌对", .hostile, false),
        ("附庸", .neutral, true), ("贸易", .neutral, false), ("渗透/卧底", .secret, true),
    ]
}

// MARK: - 资料栏内嵌关系图面板（边写边看，自动提醒本章人物/势力关系）

struct RelationInspectorPanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    let onExpand: () -> Void

    @State private var mode: GraphMode = .all
    @State private var onlyChapter = true
    @State private var selectedNodeID: UUID?
    @State private var showAddRelation = false
    @State private var chapterText = ""

    private var subgraph: GraphSubgraph {
        RelationGraphEngine.build(codex: notes.data.codex,
                                  relations: notes.data.relations ?? [],
                                  mode: mode,
                                  chapterText: chapterText,
                                  onlyChapter: onlyChapter)
    }

    var body: some View {
        let g = subgraph
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Picker("", selection: $mode) {
                    ForEach(GraphMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Button { showAddRelation = true } label: { Image(systemName: "plus") }
                    .buttonStyle(.borderless).help("新增人物/势力关系")
                Button(action: onExpand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(.borderless).help("打开大画布关系图 ⌥⌘G")
            }
            .padding(.horizontal, 10).padding(.top, 8)

            HStack(spacing: 8) {
                Toggle("仅看本章相关", isOn: $onlyChapter)
                    .font(.caption)
                    .help("自动高亮本章出场的人物/势力及其直接关系网，边写边提醒不吃书")
                Spacer()
                Text("\(g.nodes.count) 节点 · \(g.edges.count) 关系")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            Divider()

            if g.nodes.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "point.3.connected.trianglepath.dotted")
                        .font(.largeTitle).foregroundStyle(.tertiary)
                    Text(onlyChapter ? "本章正文里还没有出现设定库中的人物或势力" : "还没有人物或势力条目")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    HStack(spacing: 8) {
                        if onlyChapter {
                            Button("查看全书关系图") { onlyChapter = false }.controlSize(.small)
                        }
                        Button("打开大画布") { onExpand() }.controlSize(.small)
                    }
                    Spacer()
                }
                .padding(16)
            } else {
                RelationGraphCanvas(store: store, notes: notes, subgraph: g,
                                    selectedNodeID: $selectedNodeID, compact: true) { entryID in
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
                    notes.revealEntryID = entryID
                }
                Divider()
                compactRelationSummary(g)
            }
        }
        .onAppear { refreshChapterText() }
        .onReceive(store.$selectedChapterID.dropFirst()) { id in refreshChapterText(.some(id)) }
        .onReceive(store.$reloadToken.dropFirst()) { _ in DispatchQueue.main.async { refreshChapterText() } }
        .onReceive(store.stats.$lastSaved.dropFirst()) { _ in DispatchQueue.main.async { refreshChapterText() } }
        .sheet(isPresented: $showAddRelation) {
            RelationEditorSheet(store: store, notes: notes, initialFromID: selectedNodeID)
        }
    }

    private func refreshChapterText(_ id: UUID?? = nil) {
        let cur = id ?? store.selectedChapterID
        guard let cur else { chapterText = ""; return }
        chapterText = store.readChapter(cur)
    }

    @ViewBuilder
    private func compactRelationSummary(_ g: GraphSubgraph) -> some View {
        let byID = Dictionary(g.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list: [GraphEdge] = {
            if let sel = selectedNodeID { return g.edges.filter { $0.fromID == sel || $0.toID == sel } }
            return Array(g.edges.prefix(8))
        }()
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(selectedNodeID.flatMap { byID[$0]?.name }.map { "「\($0)」的关系（\(list.count)）" } ?? "当前关系提醒（\(g.edges.count)）")
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if let sel = selectedNodeID {
                    Button("看设定") {
                        UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
                        notes.revealEntryID = sel
                    }
                    .buttonStyle(.borderless).font(.caption)
                }
            }
            if list.isEmpty {
                Text("点击右上角 + 添加人物或势力关系，或在描述里写 [[名字]] 自动连线。")
                    .font(.caption2).foregroundStyle(.tertiary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(list) { e in
                            let a = byID[e.fromID]?.name ?? "?", b = byID[e.toID]?.name ?? "?"
                            HStack(spacing: 4) {
                                Circle().fill(e.tone.color).frame(width: 6, height: 6)
                                Text("\(a) \(e.directed ? "→" : "↔") \(b)")
                                    .font(.caption).lineLimit(1)
                                Text(e.label)
                                    .font(.caption2).foregroundStyle(e.tone.color)
                                    .padding(.horizontal, 4).padding(.vertical, 1)
                                    .background(e.tone.color.opacity(0.12), in: Capsule())
                                Spacer()
                                if e.isImplicit {
                                    Button("转正式") {
                                        _ = notes.addRelation(from: e.fromID, to: e.toID, label: "关联", tone: .neutral, directed: true)
                                    }
                                    .buttonStyle(.borderless).font(.caption2)
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: 110)
            }
        }
        .padding(8)
    }
}

// MARK: - 独立大画布思维导图关系窗口（⌥⌘G）

struct RelationGraphSheet: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    @Environment(\.dismiss) private var dismiss

    @State private var mode: GraphMode = .all
    @State private var onlyChapter = false
    @State private var tagFilter: String? = nil
    @State private var focusNodeID: UUID? = nil
    @State private var selectedNodeID: UUID? = nil
    @State private var showAddRelation = false
    @State private var editingRelation: CodexRelation? = nil
    @State private var showQuickAddNode: CodexKind? = nil
    @State private var layoutTrigger = 0

    private var allTags: [String] {
        var s = Set<String>()
        for e in notes.data.codex where e.kind == .character || e.kind == .faction {
            for t in (e.tags ?? []) where !t.isEmpty { s.insert(t) }
        }
        return s.sorted()
    }

    private var chapterText: String {
        store.selectedChapterID.map { store.readChapter($0) } ?? ""
    }

    private var subgraph: GraphSubgraph {
        RelationGraphEngine.build(codex: notes.data.codex,
                                  relations: notes.data.relations ?? [],
                                  mode: mode,
                                  chapterText: chapterText,
                                  onlyChapter: onlyChapter,
                                  focusNodeID: focusNodeID,
                                  tagFilter: tagFilter)
    }

    var body: some View {
        let g = subgraph
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("人物 & 势力关系图").font(.headline)
                Picker("", selection: $mode) {
                    ForEach(GraphMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 210)
                Toggle("仅看本章", isOn: $onlyChapter).font(.callout)
                if !allTags.isEmpty {
                    Picker("标签", selection: $tagFilter) {
                        Text("全部标签").tag(String?.none)
                        ForEach(allTags, id: \.self) { t in Text("#\(t)").tag(String?.some(t)) }
                    }
                    .labelsHidden().frame(width: 110)
                }
                if focusNodeID != nil {
                    Button("退出聚焦") { focusNodeID = nil }.controlSize(.small)
                }
                Spacer()
                Button("+ 人物") { showQuickAddNode = .character }.controlSize(.small)
                Button("+ 势力") { showQuickAddNode = .faction }.controlSize(.small)
                Button("+ 关系") { showAddRelation = true }.controlSize(.small)
                Button("自动整理") { layoutTrigger += 1 }.controlSize(.small)
                    .help("按思维导图放射状自动排布所有节点")
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()

            HStack(spacing: 0) {
                RelationGraphCanvas(store: store, notes: notes, subgraph: g,
                                    selectedNodeID: $selectedNodeID, compact: false,
                                    relayoutToken: layoutTrigger) { entryID in
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
                    UserDefaults.standard.set(true, forKey: Pref.showInspector)
                    notes.revealEntryID = entryID
                    dismiss()
                }
                Divider()
                sideDetail(g)
                    .frame(width: 260)
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .sheet(isPresented: $showAddRelation) {
            RelationEditorSheet(store: store, notes: notes, initialFromID: selectedNodeID)
        }
        .sheet(item: $editingRelation) { rel in
            RelationEditorSheet(store: store, notes: notes, editing: rel)
        }
        .sheet(item: $showQuickAddNode) { kind in
            NameSheet(title: "新建\(kind.label)", placeholder: "\(kind.label)名称", initial: "", action: "创建") { name in
                let e = CodexEntry(kind: kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                notes.data.codex.append(e)
                notes.scheduleSave()
                selectedNodeID = e.id
            }
        }
    }

    @ViewBuilder
    private func sideDetail(_ g: GraphSubgraph) -> some View {
        let byID = Dictionary(notes.data.codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 10) {
            // 图例
            HStack(spacing: 8) {
                ForEach(RelationTone.allCases) { t in
                    HStack(spacing: 3) {
                        Circle().fill(t.color).frame(width: 7, height: 7)
                        Text(t.label.prefix(2)).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Divider()
            if let sel = selectedNodeID, let entry = byID[sel] {
                HStack {
                    Image(systemName: entry.kind.symbol).foregroundStyle(entry.kind == .faction ? .orange : Color.accentColor)
                    Text(entry.name.isEmpty ? "（未命名）" : entry.name).font(.headline)
                    Spacer()
                    if let st = entry.status, st != .active {
                        Text(st.label).font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                            .background((st == .deceased ? Color.red : Color.secondary).opacity(0.18), in: Capsule())
                    }
                }
                if !entry.detail.isEmpty {
                    Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                }
                HStack(spacing: 6) {
                    Button("加关系") { showAddRelation = true }.controlSize(.small)
                    Button(focusNodeID == sel ? "看全图" : "只看一度网") {
                        focusNodeID = focusNodeID == sel ? nil : sel
                    }.controlSize(.small)
                    Button("开设定卡") {
                        UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
                        UserDefaults.standard.set(true, forKey: Pref.showInspector)
                        notes.revealEntryID = sel
                        dismiss()
                    }.controlSize(.small)
                }
                Divider()
                let rels = g.edges.filter { $0.fromID == sel || $0.toID == sel }
                Text("关联关系（\(rels.count)）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                List {
                    ForEach(rels) { e in
                        let otherID = e.fromID == sel ? e.toID : e.fromID
                        let otherName = byID[otherID]?.name ?? "?"
                        let arrow = !e.directed ? "↔" : (e.fromID == sel ? "→" : "←")
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Circle().fill(e.tone.color).frame(width: 7, height: 7)
                                Text("\(arrow) \(otherName)").font(.callout.weight(.medium))
                                Spacer()
                                Text(e.label).font(.caption).foregroundStyle(e.tone.color)
                            }
                            if let cid = e.chapterID, let ch = store.chapter(cid) {
                                Text("始于 \(ch.title)").font(.caption2).foregroundStyle(.secondary)
                            }
                            if let note = e.note, !note.isEmpty {
                                Text(note).font(.caption2).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 8) {
                                Button("选中对方") { selectedNodeID = otherID }.buttonStyle(.borderless).font(.caption2)
                                if let rid = e.relationID, let raw = (notes.data.relations ?? []).first(where: { $0.id == rid }) {
                                    Button("编辑") { editingRelation = raw }.buttonStyle(.borderless).font(.caption2)
                                    Button("删", role: .destructive) { notes.removeRelation(rid) }
                                        .buttonStyle(.borderless).font(.caption2)
                                } else if e.isImplicit {
                                    Button("转为正式关系") {
                                        _ = notes.addRelation(from: e.fromID, to: e.toID, label: "关联", tone: .neutral, directed: true)
                                    }.buttonStyle(.borderless).font(.caption2)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .listStyle(.plain)
            } else {
                Text("拖拽节点可自由摆位（自动保存）。\n点击任意节点查看并聚焦它的一度关系网；双击跳到设定卡。")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Text("共 \(g.nodes.count) 个节点 · \(g.edges.count) 条关系").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.background)
    }
}

// MARK: - 交互式思维导图画布（SwiftUI Canvas 60fps 曲线连线 + 可拖拽胶囊节点）

private struct RelationGraphCanvas: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    let subgraph: GraphSubgraph
    @Binding var selectedNodeID: UUID?
    let compact: Bool
    var relayoutToken: Int = 0
    let onOpenCodex: (UUID) -> Void

    @State private var positions: [UUID: GraphPoint] = [:]
    @State private var zoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var dragPanStart: CGSize = .zero
    @State private var draggingNodeID: UUID? = nil
    @State private var dragNodeOrigin: GraphPoint = GraphPoint(x: 0, y: 0)
    @State private var canvasSize: CGSize = CGSize(width: 600, height: 420)

    private var connectedToSelection: Set<UUID> {
        guard let sel = selectedNodeID else { return [] }
        var s = Set([sel])
        for e in subgraph.edges where e.fromID == sel || e.toID == sel {
            s.insert(e.fromID); s.insert(e.toID)
        }
        return s
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .bottomTrailing) {
                // 空白背景拖拽平移 + 点空白取消选中
                Color(nsColor: .controlBackgroundColor)
                    .contentShape(Rectangle())
                    .onTapGesture { selectedNodeID = nil }
                    .gesture(
                        DragGesture()
                            .onChanged { v in
                                pan = CGSize(width: dragPanStart.width + v.translation.width,
                                             height: dragPanStart.height + v.translation.height)
                            }
                            .onEnded { _ in dragPanStart = pan }
                    )

                // 曲线连线、箭头与关系标签层（Canvas 高帧率绘制）
                Canvas { ctx, _ in
                    drawEdges(ctx: ctx)
                }
                .allowsHitTesting(false)

                // 思维导图胶囊节点层（支持拖拽摆位、单击聚焦、双击开设定卡）
                ForEach(subgraph.nodes) { node in
                    if let pt = positions[node.id] {
                        let screen = toScreen(pt)
                        let isSelected = selectedNodeID == node.id
                        let dimmed = selectedNodeID != nil && !connectedToSelection.contains(node.id)
                        let inChapter = subgraph.activeChapterIDs.contains(node.id)
                        nodePill(node, selected: isSelected, inChapter: inChapter)
                            .opacity(dimmed ? 0.28 : (node.status == .inactive ? 0.65 : 1.0))
                            .position(screen)
                            .gesture(
                                DragGesture(minimumDistance: 2)
                                    .onChanged { v in
                                        if draggingNodeID != node.id {
                                            draggingNodeID = node.id
                                            dragNodeOrigin = positions[node.id] ?? pt
                                        }
                                        let nx = dragNodeOrigin.x + Double(v.translation.width / zoom)
                                        let ny = dragNodeOrigin.y + Double(v.translation.height / zoom)
                                        positions[node.id] = GraphPoint(x: nx, y: ny)
                                    }
                                    .onEnded { _ in
                                        if let finalPt = positions[node.id] {
                                            store.setGraphPosition(finalPt, for: node.id)
                                        }
                                        draggingNodeID = nil
                                    }
                            )
                            .onTapGesture(count: 2) { onOpenCodex(node.id) }
                            .onTapGesture { selectedNodeID = (selectedNodeID == node.id ? nil : node.id) }
                    }
                }

                // 右下角缩放与居中控件
                HStack(spacing: 4) {
                    Button { zoom = max(0.4, zoom - 0.15) } label: { Image(systemName: "minus") }
                    Button("\(Int(zoom * 100))%") { fitToCanvas(size) }.font(.caption2.monospacedDigit())
                    Button { zoom = min(2.2, zoom + 0.15) } label: { Image(systemName: "plus") }
                }
                .buttonStyle(.bordered).controlSize(.mini)
                .padding(8)
            }
            .clipped()
            .onAppear {
                canvasSize = size
                recomputeLayout(size: size, respectSaved: true)
            }
            .onChange(of: size) { newSize in
                canvasSize = newSize
                if positions.isEmpty { recomputeLayout(size: newSize, respectSaved: true) }
            }
            .onChange(of: subgraph.nodes.map(\.id)) { _ in
                recomputeLayout(size: canvasSize, respectSaved: true)
            }
            .onChange(of: relayoutToken) { _ in
                recomputeLayout(size: canvasSize, respectSaved: false)
                store.setGraphPositions(positions)
                fitToCanvas(canvasSize)
            }
        }
    }

    private func toScreen(_ pt: GraphPoint) -> CGPoint {
        CGPoint(x: CGFloat(pt.x) * zoom + pan.width, y: CGFloat(pt.y) * zoom + pan.height)
    }

    private func recomputeLayout(size: CGSize, respectSaved: Bool) {
        let ids = subgraph.nodes.map(\.id)
        positions = GraphLayout.compute(nodeIDs: ids, edges: subgraph.edges, canvasSize: size,
                                        saved: store.graphPositions, respectSaved: respectSaved)
        fitToCanvas(size)
    }

    private func fitToCanvas(_ size: CGSize) {
        guard !positions.isEmpty, size.width > 40, size.height > 40 else { zoom = 1; pan = .zero; dragPanStart = .zero; return }
        let xs = positions.values.map(\.x), ys = positions.values.map(\.y)
        let minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        let spanX = max(120, maxX - minX + 140)
        let spanY = max(100, maxY - minY + 100)
        let z = min(compact ? 0.95 : 1.15, max(0.45, min(Double(size.width) / spanX, Double(size.height) / spanY)))
        let midX = (minX + maxX) / 2, midY = (minY + maxY) / 2
        zoom = CGFloat(z)
        pan = CGSize(width: size.width / 2 - CGFloat(midX) * zoom, height: size.height / 2 - CGFloat(midY) * zoom)
        dragPanStart = pan
    }

    private func nodePill(_ node: CodexEntry, selected: Bool, inChapter: Bool) -> some View {
        let isFaction = node.kind == .faction
        let accent: Color = isFaction ? .orange : .accentColor
        let border: Color = selected ? accent : (node.status == .deceased ? .red.opacity(0.6) : accent.opacity(0.45))
        return HStack(spacing: 4) {
            if inChapter {
                Circle().fill(Color.green).frame(width: 6, height: 6)
            }
            Image(systemName: node.kind.symbol)
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(accent)
            Text(node.name.isEmpty ? "（未命名）" : node.name)
                .font(compact ? .caption.weight(.medium) : .callout.weight(.medium))
                .strikethrough(node.status == .deceased)
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 11)
        .padding(.vertical, compact ? 4 : 6)
        .background(
            RoundedRectangle(cornerRadius: isFaction ? 6 : 16)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(selected ? 0.2 : 0.08), radius: selected ? 5 : 2, y: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: isFaction ? 6 : 16)
                .strokeBorder(border, lineWidth: selected ? 2.2 : (isFaction ? 1.5 : 1.0))
        )
    }

    private func drawEdges(ctx: GraphicsContext) {
        // 对同一对节点之间的多条平行边分配对称弧度偏移，避免文字重叠
        var pairCounts: [String: Int] = [:]
        var pairSeen: [String: Int] = [:]
        func pk(_ a: UUID, _ b: UUID) -> String { a.uuidString < b.uuidString ? a.uuidString + b.uuidString : b.uuidString + a.uuidString }
        for e in subgraph.edges { pairCounts[pk(e.fromID, e.toID), default: 0] += 1 }

        for e in subgraph.edges {
            guard let pA = positions[e.fromID], let pB = positions[e.toID] else { continue }
            let a = toScreen(pA), b = toScreen(pB)
            let dx = b.x - a.x, dy = b.y - a.y
            let dist = max(1, hypot(dx, dy))
            let nx = -dy / dist, ny = dx / dist

            let key = pk(e.fromID, e.toID)
            let idx = pairSeen[key, default: 0]
            pairSeen[key] = idx + 1
            let total = pairCounts[key] ?? 1
            let curveStep: CGFloat = 28 * zoom
            let offset = (CGFloat(idx) - CGFloat(total - 1) / 2.0) * curveStep + (total == 1 ? 10 * zoom : 0)
            let ctrl = CGPoint(x: (a.x + b.x) / 2 + nx * offset, y: (a.y + b.y) / 2 + ny * offset)

            let highlighted = selectedNodeID == nil || e.fromID == selectedNodeID || e.toID == selectedNodeID
            let strokeColor = e.tone.color.opacity(highlighted ? (e.isImplicit ? 0.45 : 0.85) : 0.14)

            var path = Path()
            path.move(to: a)
            path.addQuadCurve(to: b, control: ctrl)
            let style = StrokeStyle(lineWidth: highlighted ? (e.isImplicit ? 1.2 : 1.8) : 1.0,
                                    dash: (e.isImplicit || e.tone == .secret) ? [5, 4] : [])
            ctx.stroke(path, with: .color(strokeColor), style: style)

            // 方向箭头（放在靠近目标节点边缘处）
            if e.directed && dist > 36 {
                let t: CGFloat = max(0.55, 1.0 - (compact ? 26 : 36) / dist)
                let tip = quadPoint(a, ctrl, b, t)
                let tan = quadTangent(a, ctrl, b, t)
                let ang = atan2(tan.y, tan.x)
                let alen: CGFloat = compact ? 6 : 8
                var arrow = Path()
                arrow.move(to: tip)
                arrow.addLine(to: CGPoint(x: tip.x - alen * cos(ang - 0.42), y: tip.y - alen * sin(ang - 0.42)))
                arrow.move(to: tip)
                arrow.addLine(to: CGPoint(x: tip.x - alen * cos(ang + 0.42), y: tip.y - alen * sin(ang + 0.42)))
                ctx.stroke(arrow, with: .color(strokeColor), lineWidth: 1.6)
            }

            // 曲线中点关系文字标签
            if highlighted && (!compact || total <= 2) {
                let mid = quadPoint(a, ctrl, b, 0.5)
                let txt = Text(e.label).font(.system(size: compact ? 9 : 11, weight: .medium)).foregroundColor(e.tone.color)
                let resolved = ctx.resolve(txt)
                let ts = resolved.measure(in: CGSize(width: 120, height: 20))
                let bg = CGRect(x: mid.x - ts.width / 2 - 4, y: mid.y - ts.height / 2 - 1, width: ts.width + 8, height: ts.height + 2)
                ctx.fill(Path(roundedRect: bg, cornerRadius: 4), with: .color(Color(nsColor: .controlBackgroundColor).opacity(0.88)))
                ctx.draw(resolved, at: mid, anchor: .center)
            }
        }
    }

    private func quadPoint(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ t: CGFloat) -> CGPoint {
        let u = 1 - t
        return CGPoint(x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x,
                       y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y)
    }

    private func quadTangent(_ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: 2 * (1 - t) * (p1.x - p0.x) + 2 * t * (p2.x - p1.x),
                y: 2 * (1 - t) * (p1.y - p0.y) + 2 * t * (p2.y - p1.y))
    }
}

// MARK: - 新建/编辑关系弹窗

struct RelationEditorSheet: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    var initialFromID: UUID? = nil
    var editing: CodexRelation? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var fromID: UUID? = nil
    @State private var toID: UUID? = nil
    @State private var label = ""
    @State private var tone: RelationTone = .ally
    @State private var directed = true
    @State private var chapterID: UUID? = nil
    @State private var note = ""

    private var entries: [CodexEntry] {
        notes.data.codex.filter { $0.kind == .character || $0.kind == .faction }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editing == nil ? "新建人物 / 势力关系" : "编辑关系").font(.headline)
            if entries.count < 2 {
                Text("请先在设定库里建立至少 2 个人物或势力条目。").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    entryPicker("起点", selection: $fromID)
                    Text(directed ? "→" : "↔").font(.title3)
                    entryPicker("终点", selection: $toID)
                }
                TextField("关系名（如：师徒、死敌、隶属、结盟）", text: $label).textFieldStyle(.roundedBorder)

                // 常用关系一键预设
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(RelationPresets.character + RelationPresets.faction, id: \.0) { p in
                            Button(p.0) { label = p.0; tone = p.1; directed = p.2 }
                                .controlSize(.small)
                        }
                    }
                }

                HStack(spacing: 12) {
                    Picker("性质", selection: $tone) {
                        ForEach(RelationTone.allCases) { t in Text(t.label).tag(t) }
                    }
                    .frame(width: 170)
                    Toggle("有方向（A → B）", isOn: $directed)
                }

                Picker("起始/变化章节（可选）", selection: $chapterID) {
                    Text("未指定").tag(UUID?.none)
                    ForEach(store.manifest.volumes) { v in
                        Section(v.title) { ForEach(v.chapters) { c in Text(c.title).tag(UUID?.some(c.id)) } }
                    }
                }
                TextField("备注（可选，如：第三卷因秘宝反目）", text: $note).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "添加" : "保存") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(fromID == nil || toID == nil || fromID == toID || label.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if let ed = editing {
                fromID = ed.fromID; toID = ed.toID; label = ed.label; tone = ed.tone
                directed = ed.directed; chapterID = ed.chapterID; note = ed.note ?? ""
            } else {
                fromID = initialFromID ?? entries.first?.id
                toID = entries.first { $0.id != fromID }?.id
                chapterID = store.selectedChapterID
            }
        }
    }

    private func entryPicker(_ title: String, selection: Binding<UUID?>) -> some View {
        Picker(title, selection: selection) {
            Text("选择…").tag(UUID?.none)
            let chars = entries.filter { $0.kind == .character }
            let facs = entries.filter { $0.kind == .faction }
            if !chars.isEmpty { Section("人物") { ForEach(chars) { e in Text(e.name.isEmpty ? "（未命名）" : e.name).tag(UUID?.some(e.id)) } } }
            if !facs.isEmpty { Section("势力") { ForEach(facs) { e in Text(e.name.isEmpty ? "（未命名）" : e.name).tag(UUID?.some(e.id)) } } }
        }
        .labelsHidden()
    }

    private func save() {
        guard let f = fromID, let t = toID, f != t else { return }
        if var ed = editing {
            ed.fromID = f; ed.toID = t
            ed.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
            ed.tone = tone; ed.directed = directed; ed.chapterID = chapterID
            ed.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
            notes.updateRelation(ed)
        } else {
            _ = notes.addRelation(from: f, to: t, label: label, tone: tone, directed: directed, chapterID: chapterID, note: note)
        }
        dismiss()
    }
}
