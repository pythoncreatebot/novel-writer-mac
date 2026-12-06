import SwiftUI

enum GraphMode: String, CaseIterable, Identifiable { case characters = "人物图", factions = "势力图", all = "全景图"; var id: String { rawValue } }
struct GraphEdge: Identifiable, Hashable, Sendable {
    let id: String, relationID: UUID?, fromID: UUID, toID: UUID, label: String, tone: RelationTone, directed: Bool, chapterID: UUID?, note: String?
    var isImplicit: Bool { relationID == nil }
}
struct GraphSubgraph: Equatable { let nodes: [CodexEntry], edges: [GraphEdge], activeChapterIDs: Set<UUID> }
extension RelationTone {
    var color: Color { switch self { case .ally: .green; case .hostile: .red; case .secret: .purple; case .neutral: .secondary } }
}

enum RelationGraphEngine {
    static func build(codex: [CodexEntry], relations: [CodexRelation], mode: GraphMode, chapterText: String? = nil,
                      onlyChapter: Bool = false, focusNodeID: UUID? = nil, tagFilter: String? = nil, includeImplicitLinks: Bool = true) -> GraphSubgraph {
        let allowed: Set<CodexKind> = mode == .characters ? [.character] : (mode == .factions ? [.faction] : [.character, .faction])
        let byID = Dictionary(codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var nameLookup: [String: UUID] = [:]
        for e in codex where e.kind == .character || e.kind == .faction {
            for n in CodexMentions.names(of: e) { let k = n.lowercased(); if nameLookup[k] == nil { nameLookup[k] = e.id } }
        }
        func pk(_ a: UUID, _ b: UUID) -> String { a.uuidString < b.uuidString ? a.uuidString + "|" + b.uuidString : b.uuidString + "|" + a.uuidString }
        var allEdges: [GraphEdge] = [], explicit = Set<String>()
        for r in relations where r.fromID != r.toID && byID[r.fromID] != nil && byID[r.toID] != nil {
            explicit.insert(pk(r.fromID, r.toID))
            allEdges.append(GraphEdge(id: "r:\(r.id)", relationID: r.id, fromID: r.fromID, toID: r.toID, label: r.label, tone: r.tone, directed: r.directed, chapterID: r.chapterID, note: r.note))
        }
        if includeImplicitLinks {
            var seen = Set<String>()
            for e in codex where e.kind == .character || e.kind == .faction {
                for name in CodexMentions.links(in: e.detail) {
                    guard let tid = nameLookup[name.lowercased()], tid != e.id else { continue }
                    let k = pk(e.id, tid); if explicit.contains(k) || !seen.insert(k).inserted { continue }
                    allEdges.append(GraphEdge(id: "imp:\(e.id):\(tid)", relationID: nil, fromID: e.id, toID: tid, label: "提及", tone: .neutral, directed: true, chapterID: nil, note: nil))
                }
            }
        }
        var nodes = codex.filter { allowed.contains($0.kind) && (tagFilter == nil || ($0.tags ?? []).contains(tagFilter!)) }, nodeSet = Set(nodes.map(\.id))
        let activeIDs: Set<UUID> = chapterText.map { t in t.isEmpty ? [] : Set(nodes.filter { CodexMentions.appears($0, in: t) }.map(\.id)) } ?? []
        func expandOneHop(_ seeds: Set<UUID>) {
            var s = seeds
            for e in allEdges where nodeSet.contains(e.fromID) && nodeSet.contains(e.toID) {
                if seeds.contains(e.fromID) { s.insert(e.toID) }; if seeds.contains(e.toID) { s.insert(e.fromID) }
            }
            nodeSet = s; nodes = nodes.filter { nodeSet.contains($0.id) }
        }
        if onlyChapter, chapterText != nil { expandOneHop(activeIDs) }
        if let focus = focusNodeID, nodeSet.contains(focus) { expandOneHop([focus]) }
        return GraphSubgraph(nodes: nodes, edges: allEdges.filter { nodeSet.contains($0.fromID) && nodeSet.contains($0.toID) }, activeChapterIDs: activeIDs)
    }
}

enum GraphLayout {
    static func compute(nodeIDs: [UUID], edges: [GraphEdge], canvasSize: CGSize, saved: [UUID: GraphPoint] = [:], respectSaved: Bool = true) -> [UUID: GraphPoint] {
        guard !nodeIDs.isEmpty else { return [:] }
        let w = max(280.0, Double(canvasSize.width)), h = max(220.0, Double(canvasSize.height)), cx = w / 2, cy = h / 2
        if nodeIDs.count == 1 {
            let id = nodeIDs[0]; return [id: (respectSaved ? saved[id].flatMap { $0.x.isFinite && $0.y.isFinite ? $0 : nil } : nil) ?? GraphPoint(x: cx, y: cy)]
        }
        var deg: [UUID: Int] = [:], adj: [UUID: [UUID]] = [:]; let idSet = Set(nodeIDs)
        for e in edges where idSet.contains(e.fromID) && idSet.contains(e.toID) && e.fromID != e.toID {
            deg[e.fromID, default: 0] += 1; deg[e.toID, default: 0] += 1
            adj[e.fromID, default: []].append(e.toID); adj[e.toID, default: []].append(e.fromID)
        }
        let ordered = nodeIDs.sorted { (deg[$0] ?? 0) != (deg[$1] ?? 0) ? (deg[$0] ?? 0) > (deg[$1] ?? 0) : $0.uuidString < $1.uuidString }
        var pos: [UUID: GraphPoint] = [:], vis = Set<UUID>(), ring = 0
        for root in ordered where !vis.contains(root) {
            var q: [(UUID, Int)] = [(root, ring)], levels: [Int: [UUID]] = [:]; vis.insert(root)
            while !q.isEmpty {
                let (cur, lv) = q.removeFirst(); levels[lv, default: []].append(cur)
                for nb in (adj[cur] ?? []).sorted(by: { $0.uuidString < $1.uuidString }) where vis.insert(nb).inserted { q.append((nb, lv + 1)) }
            }
            for (lv, grp) in levels.sorted(by: { $0.key < $1.key }) {
                if lv == 0 && grp.count == 1 && pos.isEmpty { pos[grp[0]] = GraphPoint(x: cx, y: cy) }
                else {
                    let r = min(w, h) * 0.28 * Double(max(1, lv)) * 0.85
                    for (i, id) in grp.enumerated() {
                        let a = 2.0 * .pi * Double(i) / Double(max(1, grp.count)) - .pi / 2 + Double(lv) * 0.35
                        pos[id] = GraphPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
                    }
                }
            }
            ring += 1
        }
        var fixed = Set<UUID>()
        if respectSaved { for id in nodeIDs { if let sp = saved[id], sp.x.isFinite && sp.y.isFinite { pos[id] = sp; fixed.insert(id) } } }

        let idealLen = max(115.0, min(190.0, sqrt((w * h) / Double(max(2, nodeIDs.count))) * 0.72)), kRepel = idealLen * idealLen * 0.85
        var step = min(w, h) * 0.12
        for _ in 0..<min(70, max(25, 180 / max(1, nodeIDs.count / 10 + 1))) {
            var dx: [UUID: Double] = [:], dy: [UUID: Double] = [:]
            for i in 0..<ordered.count {
                let a = ordered[i], pa = pos[a]!
                for j in (i + 1)..<ordered.count {
                    let b = ordered[j], pb = pos[b]!; var vx = pa.x - pb.x, vy = pa.y - pb.y, d2 = vx * vx + vy * vy
                    if d2 < 1 { let ang = Double((i * 31 + j * 17) % 360) * .pi / 180; vx = cos(ang); vy = sin(ang); d2 = 1 }
                    let d = sqrt(d2), f = kRepel / max(d2, 400.0), fx = vx / d * f, fy = vy / d * f
                    dx[a, default: 0] += fx; dy[a, default: 0] += fy; dx[b, default: 0] -= fx; dy[b, default: 0] -= fy
                }
            }
            for e in edges where idSet.contains(e.fromID) && idSet.contains(e.toID) && e.fromID != e.toID {
                let pa = pos[e.fromID]!, pb = pos[e.toID]!, vx = pb.x - pa.x, vy = pb.y - pa.y
                let d = max(1.0, sqrt(vx * vx + vy * vy)), f = (d - idealLen) * 0.18, fx = vx / d * f, fy = vy / d * f
                dx[e.fromID, default: 0] += fx; dy[e.fromID, default: 0] += fy; dx[e.toID, default: 0] -= fx; dy[e.toID, default: 0] -= fy
            }
            for id in ordered where !fixed.contains(id) {
                let p = pos[id]!, mx = (dx[id] ?? 0) + (cx - p.x) * 0.04, my = (dy[id] ?? 0) + (cy - p.y) * 0.04, mag = sqrt(mx * mx + my * my)
                if mag > 0.001 { let sc = min(step, mag) / mag; pos[id] = GraphPoint(x: p.x + mx * sc, y: p.y + my * sc) }
            }
            step *= 0.93
        }
        for _ in 0..<6 {
            for i in 0..<ordered.count {
                let a = ordered[i]
                for j in (i + 1)..<ordered.count {
                    let b = ordered[j]; if fixed.contains(a) && fixed.contains(b) { continue }
                    let pa = pos[a]!, pb = pos[b]!; var vx = pb.x - pa.x, vy = pb.y - pa.y, d = sqrt(vx * vx + vy * vy)
                    if d < 72 {
                        if d < 0.01 { let ang = Double((i * 53 + j * 29) % 360) * .pi / 180; vx = cos(ang); vy = sin(ang); d = 1 }
                        let push = (72 - d) * 0.55, ux = vx / d * push, uy = vy / d * push
                        if !fixed.contains(a) { pos[a] = GraphPoint(x: pa.x - ux, y: pa.y - uy) }
                        if !fixed.contains(b) { pos[b] = GraphPoint(x: pb.x + ux, y: pb.y + uy) }
                    }
                }
            }
        }
        return pos
    }
}

private let relationPresets: [(String, RelationTone, Bool)] = [
    ("师徒", .ally, true), ("亲友", .ally, false), ("恋人", .ally, false), ("结盟", .ally, false), ("隶属", .ally, true),
    ("死敌", .hostile, false), ("追杀", .hostile, true), ("背叛", .hostile, true), ("敌对", .hostile, false),
    ("暗线", .secret, true), ("卧底", .secret, true), ("交易", .neutral, false),
]

struct RelationInspectorPanel: View {
    @ObservedObject var store: BookStore
    @ObservedObject var notes: NotesStore
    let onExpand: () -> Void
    @State private var mode: GraphMode = .all
    @State private var onlyChapter = true
    @State private var selectedNodeID: UUID?
    @State private var showAddRelation = false
    @State private var showQuickAddNode: CodexKind? = nil
    @State private var chapterText = ""

    private var subgraph: GraphSubgraph {
        RelationGraphEngine.build(codex: notes.data.codex, relations: notes.data.relations ?? [], mode: mode, chapterText: chapterText, onlyChapter: onlyChapter)
    }

    var body: some View {
        let g = subgraph
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                SubTabBar(items: GraphMode.allCases.map { ($0, $0.rawValue) }, selection: $mode)
                Button { showAddRelation = true } label: { Image(systemName: "plus") }.buttonStyle(.borderless).help("新增关系")
                Button(action: onExpand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.buttonStyle(.borderless).help("大画布 ⌥⌘G")
            }.padding(.horizontal, 10).padding(.vertical, 6)
            HStack {
                Toggle("仅看本章相关", isOn: $onlyChapter).font(.caption); Spacer()
                Text("\(g.nodes.count) 节点 · \(g.edges.count) 关系").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }.padding(.horizontal, 10).padding(.bottom, 6)
            Divider()
            if g.nodes.isEmpty {
                VStack(spacing: 10) {
                    Spacer(); Image(systemName: "point.3.connected.trianglepath.dotted").font(.largeTitle).foregroundStyle(.tertiary)
                    Text(onlyChapter ? "本章正文里还没有出现已建的人物或势力" : "人物与势力关系图还是空的").font(.callout.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Text("两步上手：① 先建人物/势力 → ② 点右上角 + 连线（师徒/死敌/结盟），写正文时会自动亮出本章出场人物的关系网。")
                        .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    HStack(spacing: 6) {
                        Button("+ 人物") { showQuickAddNode = .character }.controlSize(.small)
                        Button("+ 势力") { showQuickAddNode = .faction }.controlSize(.small)
                        if onlyChapter { Button("看全书") { onlyChapter = false }.controlSize(.small) }
                        Button("大画布", action: onExpand).controlSize(.small)
                    }
                    Spacer()
                }.padding(16)
            } else {
                RelationGraphCanvas(store: store, subgraph: g, selectedNodeID: $selectedNodeID, compact: true, fitTrigger: mode.rawValue + "\(onlyChapter)") {
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab); notes.revealEntryID = $0
                }
                Divider(); compactSummary(g)
            }
        }
        .onAppear { refreshChapterText() }
        .onReceive(store.$selectedChapterID.dropFirst()) { refreshChapterText(.some($0)) }
        .onReceive(store.$reloadToken.dropFirst()) { _ in DispatchQueue.main.async { refreshChapterText() } }
        .onReceive(store.stats.$lastSaved.dropFirst()) { _ in DispatchQueue.main.async { refreshChapterText() } }
        .sheet(isPresented: $showAddRelation) { RelationEditorSheet(store: store, notes: notes, initialFromID: selectedNodeID) }
        .sheet(item: $showQuickAddNode) { kind in
            NameSheet(title: "新建\(kind.label)", placeholder: "\(kind.label)名称", initial: "", action: "创建") { name in
                let e = CodexEntry(kind: kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                notes.data.codex.append(e); notes.scheduleSave(); onlyChapter = false; selectedNodeID = e.id
            }
        }
    }

    private func refreshChapterText(_ id: UUID?? = nil) {
        let next = (id ?? store.selectedChapterID).map { store.readChapter($0) } ?? ""
        if next != chapterText { chapterText = next }
    }

    @ViewBuilder private func compactSummary(_ g: GraphSubgraph) -> some View {
        let byID = Dictionary(g.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let list = selectedNodeID.map { sel in g.edges.filter { $0.fromID == sel || $0.toID == sel } } ?? Array(g.edges.prefix(8))
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(selectedNodeID.flatMap { byID[$0]?.name }.map { "「\($0)」的关系（\(list.count)）" } ?? "当前关系提醒（\(g.edges.count)）").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                if let sel = selectedNodeID { Button("看设定") { UserDefaults.standard.set(0, forKey: Pref.inspectorTab); notes.revealEntryID = sel }.buttonStyle(.borderless).font(.caption) }
            }
            if list.isEmpty { Text("点右上角 + 添加关系，或在描述里写 [[名字]] 自动连线。").font(.caption2).foregroundStyle(.tertiary) }
            else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(list) { e in
                            HStack(spacing: 4) {
                                Circle().fill(e.tone.color).frame(width: 6, height: 6)
                                Text("\(byID[e.fromID]?.name ?? "?") \(e.directed ? "→" : "↔") \(byID[e.toID]?.name ?? "?")").font(.caption).lineLimit(1)
                                Text(e.label).font(.caption2).foregroundStyle(e.tone.color).padding(.horizontal, 4).padding(.vertical, 1).background(e.tone.color.opacity(0.12), in: Capsule())
                                Spacer()
                                if e.isImplicit { Button("存为正式") { _ = notes.addRelation(from: e.fromID, to: e.toID, label: "关联") }.buttonStyle(.borderless).font(.caption2) }
                            }
                        }
                    }
                }.frame(maxHeight: 108)
            }
        }.padding(8)
    }
}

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

    private var allTags: [String] { Set(notes.data.codex.filter { $0.kind == .character || $0.kind == .faction }.flatMap { $0.tags ?? [] }.filter { !$0.isEmpty }).sorted() }
    private var subgraph: GraphSubgraph {
        RelationGraphEngine.build(codex: notes.data.codex, relations: notes.data.relations ?? [], mode: mode,
                                  chapterText: store.selectedChapterID.map { store.readChapter($0) } ?? "", onlyChapter: onlyChapter, focusNodeID: focusNodeID, tagFilter: tagFilter)
    }

    var body: some View {
        let g = subgraph
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("人物 & 势力关系图").font(.headline)
                Picker("", selection: $mode) { ForEach(GraphMode.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).labelsHidden().frame(width: 210)
                Toggle("仅看本章", isOn: $onlyChapter).font(.callout)
                if !allTags.isEmpty { Picker("标签", selection: $tagFilter) { Text("全部标签").tag(String?.none); ForEach(allTags, id: \.self) { Text("#\($0)").tag(String?.some($0)) } }.labelsHidden().frame(width: 110) }
                if focusNodeID != nil { Button("退出聚焦") { focusNodeID = nil }.controlSize(.small) }
                Spacer()
                Button("+ 人物") { showQuickAddNode = .character }.controlSize(.small)
                Button("+ 势力") { showQuickAddNode = .faction }.controlSize(.small)
                Button("+ 关系") { showAddRelation = true }.controlSize(.small)
                Button("自动整理") { layoutTrigger += 1 }.controlSize(.small)
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                RelationGraphCanvas(store: store, subgraph: g, selectedNodeID: $selectedNodeID, compact: false,
                                    relayoutToken: layoutTrigger, fitTrigger: "\(mode.rawValue)-\(onlyChapter)-\(focusNodeID?.uuidString ?? "")") { id in
                    UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); notes.revealEntryID = id; dismiss()
                }
                Divider(); sideDetail(g).frame(width: 260)
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .sheet(isPresented: $showAddRelation) { RelationEditorSheet(store: store, notes: notes, initialFromID: selectedNodeID) }
        .sheet(item: $editingRelation) { RelationEditorSheet(store: store, notes: notes, editing: $0) }
        .sheet(item: $showQuickAddNode) { kind in
            NameSheet(title: "新建\(kind.label)", placeholder: "\(kind.label)名称", initial: "", action: "创建") { name in
                let e = CodexEntry(kind: kind, name: name.trimmingCharacters(in: .whitespacesAndNewlines))
                notes.data.codex.append(e); notes.scheduleSave(); selectedNodeID = e.id
            }
        }
    }

    @ViewBuilder private func sideDetail(_ g: GraphSubgraph) -> some View {
        let byID = Dictionary(notes.data.codex.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) { ForEach(RelationTone.allCases) { t in HStack(spacing: 3) { Circle().fill(t.color).frame(width: 7, height: 7); Text(t.label.prefix(2)).font(.caption2).foregroundStyle(.secondary) } } }
            Divider()
            if let sel = selectedNodeID, let entry = byID[sel] {
                HStack { Image(systemName: entry.kind.symbol).foregroundStyle(entry.kind == .faction ? .orange : Color.accentColor); Text(entry.name.isEmpty ? "（未命名）" : entry.name).font(.headline); Spacer() }
                if !entry.detail.isEmpty { Text(entry.detail).font(.caption).foregroundStyle(.secondary).lineLimit(4) }
                HStack(spacing: 6) {
                    Button("加关系") { showAddRelation = true }.controlSize(.small)
                    Button(focusNodeID == sel ? "看全图" : "只看TA的关系") { focusNodeID = focusNodeID == sel ? nil : sel }.controlSize(.small)
                    Button("开设定卡") { UserDefaults.standard.set(0, forKey: Pref.inspectorTab); UserDefaults.standard.set(true, forKey: Pref.showInspector); notes.revealEntryID = sel; dismiss() }.controlSize(.small)
                }
                Divider()
                let rels = g.edges.filter { $0.fromID == sel || $0.toID == sel }
                Text("关联关系（\(rels.count)）").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                List(rels) { e in
                    let oid = e.fromID == sel ? e.toID : e.fromID, arrow = !e.directed ? "↔" : (e.fromID == sel ? "→" : "←")
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Circle().fill(e.tone.color).frame(width: 7, height: 7); Text("\(arrow) \(byID[oid]?.name ?? "?")").font(.callout.weight(.medium)); Spacer(); Text(e.label).font(.caption).foregroundStyle(e.tone.color) }
                        if let cid = e.chapterID, let ch = store.chapter(cid) { Text("始于 \(ch.title)").font(.caption2).foregroundStyle(.secondary) }
                        if let note = e.note, !note.isEmpty { Text(note).font(.caption2).foregroundStyle(.secondary) }
                        HStack(spacing: 8) {
                            Button("选中对方") { selectedNodeID = oid }.buttonStyle(.borderless).font(.caption2)
                            if let rid = e.relationID, let raw = (notes.data.relations ?? []).first(where: { $0.id == rid }) {
                                Button("编辑") { editingRelation = raw }.buttonStyle(.borderless).font(.caption2)
                                Button("删", role: .destructive) { notes.removeRelation(rid) }.buttonStyle(.borderless).font(.caption2)
                            } else if e.isImplicit { Button("存为正式") { _ = notes.addRelation(from: e.fromID, to: e.toID, label: "关联") }.buttonStyle(.borderless).font(.caption2) }
                        }
                    }.padding(.vertical, 2)
                }.listStyle(.plain)
            } else {
                Text("拖拽节点自由摆位（自动保存）；触控板双指捏合缩放。\n单击只看该节点的关系连线，双击打开详细设定卡。").font(.callout).foregroundStyle(.secondary)
                Spacer(); Text("共 \(g.nodes.count) 个节点 · \(g.edges.count) 条关系").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(12).background(.background)
    }
}

private struct RelationGraphCanvas: View {
    @ObservedObject var store: BookStore
    let subgraph: GraphSubgraph
    @Binding var selectedNodeID: UUID?
    let compact: Bool
    var relayoutToken: Int = 0
    var fitTrigger: String = ""
    let onOpenCodex: (UUID) -> Void

    @State private var positions: [UUID: GraphPoint] = [:]
    @State private var zoom: CGFloat = 1.0
    @State private var pinchBaseZoom: CGFloat? = nil
    @State private var pan: CGSize = .zero
    @State private var dragPanStart: CGSize = .zero
    @State private var draggingNodeID: UUID? = nil
    @State private var hoveredNodeID: UUID? = nil
    @State private var dragNodeOrigin = GraphPoint(x: 0, y: 0)
    @State private var canvasSize = CGSize(width: 600, height: 420)
    @State private var didInitialFit = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var connected: Set<UUID> {
        guard let sel = selectedNodeID else { return [] }
        var s = Set([sel]); for e in subgraph.edges where e.fromID == sel || e.toID == sel { s.insert(e.fromID); s.insert(e.toID) }; return s
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .bottomTrailing) {
                Color(nsColor: .controlBackgroundColor).contentShape(Rectangle())
                    .onTapGesture { selectedNodeID = nil }
                    .gesture(DragGesture().onChanged { pan = CGSize(width: dragPanStart.width + $0.translation.width, height: dragPanStart.height + $0.translation.height) }.onEnded { _ in dragPanStart = pan })
                    .simultaneousGesture(MagnificationGesture().onChanged { if pinchBaseZoom == nil { pinchBaseZoom = zoom }; zoom = min(2.4, max(0.35, (pinchBaseZoom ?? 1) * $0)) }.onEnded { _ in pinchBaseZoom = nil })

                Canvas { ctx, _ in drawEdges(ctx: ctx) }.allowsHitTesting(false)

                ForEach(subgraph.nodes) { node in
                    if let pt = positions[node.id] {
                        let isSel = selectedNodeID == node.id, isHov = hoveredNodeID == node.id
                        let dim = selectedNodeID != nil && !connected.contains(node.id)
                        nodePill(node, selected: isSel, hovered: isHov, inChapter: subgraph.activeChapterIDs.contains(node.id))
                            .scaleEffect(isHov && !reduceMotion && draggingNodeID != node.id ? 1.05 : 1.0)
                            .opacity(dim ? 0.28 : (node.status == .inactive ? 0.65 : 1.0))
                            .position(toScreen(pt))
                            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: isHov)
                            .animation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion), value: dim)
                            .onHover { h in hoveredNodeID = h ? node.id : (hoveredNodeID == node.id ? nil : hoveredNodeID) }
                            .gesture(DragGesture(minimumDistance: 2).onChanged { v in
                                if draggingNodeID != node.id { draggingNodeID = node.id; dragNodeOrigin = positions[node.id] ?? pt }
                                positions[node.id] = GraphPoint(x: dragNodeOrigin.x + Double(v.translation.width / zoom), y: dragNodeOrigin.y + Double(v.translation.height / zoom))
                            }.onEnded { _ in if let f = positions[node.id] { store.setGraphPosition(f, for: node.id) }; draggingNodeID = nil })
                            .onTapGesture(count: 2) { onOpenCodex(node.id) }
                            .onTapGesture {
                                withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) {
                                    selectedNodeID = (selectedNodeID == node.id ? nil : node.id)
                                }
                            }
                    }
                }
                HStack(spacing: 4) {
                    Button { withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { zoom = max(0.35, zoom - 0.15) } } label: { Image(systemName: "minus").frame(width: 20, height: 18) }
                    Button("\(Int(zoom * 100))%") { withAnimation(Motion.resolve(Motion.graph, reduceMotion: reduceMotion)) { fitToCanvas(size) } }.font(.caption2.monospacedDigit()).contentTransition(.numericText()).help("适应画布居中")
                    Button { withAnimation(Motion.resolve(Motion.snappy, reduceMotion: reduceMotion)) { zoom = min(2.4, zoom + 0.15) } } label: { Image(systemName: "plus").frame(width: 20, height: 18) }
                }
                .buttonStyle(.borderless).controlSize(.small)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .adaptiveGlass(in: Capsule())
                .padding(10)
            }
            .clipped()
            .onAppear { canvasSize = size; recomputeLayout(size: size, respectSaved: true, fit: true, animate: false) }
            .onChange(of: size) { s in canvasSize = s; if positions.isEmpty { recomputeLayout(size: s, respectSaved: true, fit: true, animate: false) } }
            .onChange(of: subgraph.nodes.map(\.id)) { _ in recomputeLayout(size: canvasSize, respectSaved: true, fit: !didInitialFit, animate: didInitialFit) }
            .onChange(of: fitTrigger) { _ in recomputeLayout(size: canvasSize, respectSaved: true, fit: true, animate: true) }
            .onChange(of: relayoutToken) { _ in recomputeLayout(size: canvasSize, respectSaved: false, fit: true, animate: true); store.setGraphPositions(positions) }
        }
    }

    private func toScreen(_ pt: GraphPoint) -> CGPoint { CGPoint(x: CGFloat(pt.x) * zoom + pan.width, y: CGFloat(pt.y) * zoom + pan.height) }
    private func recomputeLayout(size: CGSize, respectSaved: Bool, fit: Bool, animate: Bool) {
        var base = store.graphPositions; if respectSaved { for (k, v) in positions where base[k] == nil { base[k] = v } }
        let next = GraphLayout.compute(nodeIDs: subgraph.nodes.map(\.id), edges: subgraph.edges, canvasSize: size, saved: base, respectSaved: respectSaved)
        let apply = {
            positions = next
            if fit { fitToCanvas(size); didInitialFit = true }
        }
        if animate { withAnimation(Motion.resolve(Motion.graph, reduceMotion: reduceMotion), apply) } else { apply() }
    }
    private func fitToCanvas(_ size: CGSize) {
        guard !positions.isEmpty, size.width > 40, size.height > 40 else { zoom = 1; pan = .zero; dragPanStart = .zero; return }
        let xs = positions.values.map(\.x), ys = positions.values.map(\.y), minX = xs.min()!, maxX = xs.max()!, minY = ys.min()!, maxY = ys.max()!
        zoom = CGFloat(min(compact ? 0.95 : 1.15, max(0.45, min(Double(size.width) / max(120, maxX - minX + 140), Double(size.height) / max(100, maxY - minY + 100)))))
        pan = CGSize(width: size.width / 2 - CGFloat((minX + maxX) / 2) * zoom, height: size.height / 2 - CGFloat((minY + maxY) / 2) * zoom); dragPanStart = pan
    }
    private func nodePill(_ node: CodexEntry, selected: Bool, hovered: Bool, inChapter: Bool) -> some View {
        let isFac = node.kind == .faction, accent: Color = isFac ? .orange : .accentColor
        let border: Color = selected ? accent : (node.status == .deceased ? .red.opacity(0.6) : accent.opacity(hovered ? 0.78 : 0.45))
        return HStack(spacing: 4) {
            if inChapter { Circle().fill(Color.green).frame(width: 6, height: 6) }
            Image(systemName: node.kind.symbol).font(compact ? .caption2 : .caption).foregroundStyle(accent)
            Text(node.name.isEmpty ? "（未命名）" : node.name).font(compact ? .caption.weight(.medium) : .callout.weight(.medium)).strikethrough(node.status == .deceased).lineLimit(1)
        }
        .padding(.horizontal, compact ? 8 : 11).padding(.vertical, compact ? 4 : 6)
        .background(RoundedRectangle(cornerRadius: isFac ? 6 : 16).fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(selected ? 0.22 : (hovered ? 0.16 : 0.08)), radius: selected ? 6 : (hovered ? 5 : 2), y: hovered ? 2 : 1))
        .overlay(RoundedRectangle(cornerRadius: isFac ? 6 : 16).strokeBorder(border, lineWidth: selected ? 2.2 : (isFac ? 1.5 : 1.0)))
    }
    private func drawEdges(ctx: GraphicsContext) {
        var counts: [String: Int] = [:], seen: [String: Int] = [:]
        func pk(_ a: UUID, _ b: UUID) -> String { a.uuidString < b.uuidString ? a.uuidString + b.uuidString : b.uuidString + a.uuidString }
        for e in subgraph.edges { counts[pk(e.fromID, e.toID), default: 0] += 1 }
        for e in subgraph.edges {
            guard let pA = positions[e.fromID], let pB = positions[e.toID] else { continue }
            let a = toScreen(pA), b = toScreen(pB), dx = b.x - a.x, dy = b.y - a.y, dist = max(1, hypot(dx, dy))
            let k = pk(e.fromID, e.toID), idx = seen[k, default: 0]; seen[k] = idx + 1; let total = counts[k] ?? 1
            let off = (CGFloat(idx) - CGFloat(total - 1) / 2) * 28 * zoom + (total == 1 ? 10 * zoom : 0)
            let ctrl = CGPoint(x: (a.x + b.x) / 2 - dy / dist * off, y: (a.y + b.y) / 2 + dx / dist * off)
            let hi = selectedNodeID == nil || e.fromID == selectedNodeID || e.toID == selectedNodeID
            let col = e.tone.color.opacity(hi ? (e.isImplicit ? 0.45 : 0.85) : 0.14)
            var path = Path(); path.move(to: a); path.addQuadCurve(to: b, control: ctrl)
            ctx.stroke(path, with: .color(col), style: StrokeStyle(lineWidth: hi ? (e.isImplicit ? 1.2 : 1.8) : 1.0, dash: (e.isImplicit || e.tone == .secret) ? [5, 4] : []))
            if e.directed && dist > 36 {
                let t = max(0.55, 1.0 - (compact ? 26 : 36) / dist), u = 1 - t, al: CGFloat = compact ? 6 : 8
                let tip = CGPoint(x: u * u * a.x + 2 * u * t * ctrl.x + t * t * b.x, y: u * u * a.y + 2 * u * t * ctrl.y + t * t * b.y)
                let ang = atan2(2 * u * (ctrl.y - a.y) + 2 * t * (b.y - ctrl.y), 2 * u * (ctrl.x - a.x) + 2 * t * (b.x - ctrl.x))
                var arr = Path()
                arr.move(to: tip); arr.addLine(to: CGPoint(x: tip.x - al * cos(ang - 0.42), y: tip.y - al * sin(ang - 0.42)))
                arr.move(to: tip); arr.addLine(to: CGPoint(x: tip.x - al * cos(ang + 0.42), y: tip.y - al * sin(ang + 0.42)))
                ctx.stroke(arr, with: .color(col), lineWidth: 1.6)
            }
            if hi && (!compact || total <= 2) {
                let mid = CGPoint(x: 0.25 * a.x + 0.5 * ctrl.x + 0.25 * b.x, y: 0.25 * a.y + 0.5 * ctrl.y + 0.25 * b.y)
                let res = ctx.resolve(Text(e.label).font(.system(size: compact ? 9 : 11, weight: .medium)).foregroundColor(e.tone.color))
                let ts = res.measure(in: CGSize(width: 120, height: 20))
                ctx.fill(Path(roundedRect: CGRect(x: mid.x - ts.width / 2 - 4, y: mid.y - ts.height / 2 - 1, width: ts.width + 8, height: ts.height + 2), cornerRadius: 4),
                         with: .color(Color(nsColor: .controlBackgroundColor).opacity(0.88)))
                ctx.draw(res, at: mid, anchor: .center)
            }
        }
    }
}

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
    private var entries: [CodexEntry] { notes.data.codex.filter { $0.kind == .character || $0.kind == .faction } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editing == nil ? "新建人物 / 势力关系" : "编辑关系").font(.headline)
            if entries.count < 2 { Text("请先在设定库里建立至少 2 个人物或势力条目。").foregroundStyle(.secondary) }
            else {
                HStack(spacing: 8) { entryPicker("起点", $fromID); Text(directed ? "→" : "↔").font(.title3); entryPicker("终点", $toID) }
                TextField("关系名（如：师徒、死敌、隶属、结盟）", text: $label).textFieldStyle(.roundedBorder)
                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 6) { ForEach(relationPresets, id: \.0) { p in Button(p.0) { label = p.0; tone = p.1; directed = p.2 }.controlSize(.small) } } }
                HStack(spacing: 12) { Picker("性质", selection: $tone) { ForEach(RelationTone.allCases) { Text($0.label).tag($0) } }.frame(width: 170); Toggle("有方向（A → B）", isOn: $directed) }
                ChapterPicker(title: "起始/变化章节（可选）", store: store, selection: $chapterID)
                TextField("备注（可选）", text: $note).textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer(); Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "添加" : "保存", action: save).keyboardShortcut(.defaultAction)
                    .disabled(fromID == nil || toID == nil || fromID == toID || label.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20).frame(width: 480)
        .onAppear {
            if let ed = editing { fromID = ed.fromID; toID = ed.toID; label = ed.label; tone = ed.tone; directed = ed.directed; chapterID = ed.chapterID; note = ed.note ?? "" }
            else { fromID = initialFromID ?? entries.first?.id; toID = entries.first { $0.id != fromID }?.id; chapterID = store.selectedChapterID }
        }
    }
    private func entryPicker(_ title: String, _ sel: Binding<UUID?>) -> some View {
        Picker(title, selection: sel) {
            Text("选择…").tag(UUID?.none)
            let chars = entries.filter { $0.kind == .character }, facs = entries.filter { $0.kind == .faction }
            if !chars.isEmpty { Section("人物") { ForEach(chars) { Text($0.name.isEmpty ? "（未命名）" : $0.name).tag(UUID?.some($0.id)) } } }
            if !facs.isEmpty { Section("势力") { ForEach(facs) { Text($0.name.isEmpty ? "（未命名）" : $0.name).tag(UUID?.some($0.id)) } } }
        }.labelsHidden()
    }
    private func save() {
        guard let f = fromID, let t = toID, f != t else { return }
        if var ed = editing {
            ed.fromID = f; ed.toID = t; ed.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
            ed.tone = tone; ed.directed = directed; ed.chapterID = chapterID; ed.note = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
            notes.updateRelation(ed)
        } else { _ = notes.addRelation(from: f, to: t, label: label, tone: tone, directed: directed, chapterID: chapterID, note: note) }
        dismiss()
    }
}
