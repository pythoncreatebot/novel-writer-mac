import AppKit
import UniformTypeIdentifiers

/// 把设定库、全书大纲、分卷大纲、章节梗概与时间线导出成一份 Markdown（设定集）。
enum NotesExport {
    struct ChapterRef {
        let id: UUID
        let title: String
        let volume: String
        var volumeID: UUID? = nil
        var storyTime: String? = nil
        var storyPlace: String? = nil
        var pov: String? = nil
    }

    static func markdown(title: String, notes: BookNotes, chapters: [ChapterRef]) -> String {
        var out = "# \(title) · 设定集\n"
        let titleOf = Dictionary(chapters.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })

        let outline = notes.outline.trimmingCharacters(in: .whitespacesAndNewlines)
        if !outline.isEmpty { out += "\n## 全书大纲\n\n" + outline + "\n" }

        if let vOutlines = notes.volumeOutlines, !vOutlines.isEmpty {
            var seenVol = Set<UUID>()
            var volLines: [String] = []
            for c in chapters {
                guard let vid = c.volumeID, seenVol.insert(vid).inserted else { continue }
                let s = (vOutlines[vid] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { volLines.append("\n### \(c.volume)\n\n" + s + "\n") }
            }
            if !volLines.isEmpty { out += "\n## 分卷大纲\n" + volLines.joined() }
        }

        let synopses = chapters.compactMap { c -> (ChapterRef, String)? in
            let s = (notes.synopses[c.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let meta = [c.storyTime, c.storyPlace, c.pov].compactMap { $0 }.joined(separator: " · ")
            if s.isEmpty && meta.isEmpty { return nil }
            let combined = meta.isEmpty ? s : (s.isEmpty ? "[\(meta)]" : "[\(meta)] " + s)
            return (c, combined)
        }
        if !synopses.isEmpty {
            out += "\n## 章节梗概\n"
            var lastVolume: String?
            for (c, s) in synopses {
                if c.volume != lastVolume { out += "\n### \(c.volume)\n"; lastVolume = c.volume }
                out += "\n**\(c.title)**　\(s.replacingOccurrences(of: "\n", with: "  \n"))\n"
            }
        }

        for kind in CodexKind.allCases {
            let entries = notes.codex.filter { $0.kind == kind }
            guard !entries.isEmpty else { continue }
            out += "\n## \(kind.label)（\(entries.count)）\n"
            for e in entries {
                out += "\n### \(e.name.isEmpty ? "（未命名）" : e.name)\n"
                var hasMeta = false
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty { out += "\n- 别名：\(a)"; hasMeta = true }
                if let tags = e.tags, !tags.isEmpty { out += "\n- 标签：\(tags.joined(separator: "、"))"; hasMeta = true }
                if let st = e.status, st != .active { out += "\n- 状态：\(st.label)"; hasMeta = true }
                if kind == .foreshadow {
                    out += "\n- 状态：\(e.resolved ? "已回收" : "未回收")"; hasMeta = true
                    if let p = e.plantedChapter, let t = titleOf[p] { out += "\n- 埋于：\(t)" }
                    let progs = (e.progressChapters ?? []).compactMap { titleOf[$0] }
                    if !progs.isEmpty { out += "\n- 推进：\(progs.joined(separator: " → "))" }
                    if let r = e.resolvedChapter, let t = titleOf[r] { out += "\n- 回收于：\(t)" }
                }
                if hasMeta { out += "\n" }
                let d = e.detail.trimmingCharacters(in: .whitespacesAndNewlines)
                if !d.isEmpty { out += "\n" + d + "\n" }
                if let events = e.events, !events.isEmpty {
                    out += "\n**阶段演变：**\n"
                    for ev in events {
                        let prefix = ev.chapterID.flatMap { titleOf[$0] }.map { "\($0)：" } ?? ""
                        out += "- \(prefix)\(ev.note)\n"
                    }
                }
            }
        }
        if let rels = notes.relations, !rels.isEmpty {
            let nameOf = Dictionary(notes.codex.map { ($0.id, $0.name.isEmpty ? "（未命名）" : $0.name) }, uniquingKeysWith: { a, _ in a })
            let valid = rels.filter { nameOf[$0.fromID] != nil && nameOf[$0.toID] != nil }
            if !valid.isEmpty {
                out += "\n## 人物与势力关系图谱（\(valid.count)）\n\n"
                for r in valid {
                    let a = nameOf[r.fromID]!, b = nameOf[r.toID]!
                    let arrow = r.directed ? "→" : "↔"
                    let extra = r.note.map { "（\($0)）" } ?? ""
                    out += "- **\(a)** \(arrow) **\(b)**：\(r.label) [\(r.tone.label)]\(extra)\n"
                }
            }
        }
        if outline.isEmpty && (notes.volumeOutlines ?? [:]).isEmpty && synopses.isEmpty && notes.codex.isEmpty {
            out += "\n（还没有设定、大纲或梗概）\n"
        }
        return out
    }

    @MainActor
    static func chapterRefs(_ store: BookStore) -> [ChapterRef] {
        store.manifest.volumes.flatMap { v in
            v.chapters.map { ChapterRef(id: $0.id, title: $0.title, volume: v.title, volumeID: v.id,
                                        storyTime: $0.storyTime, storyPlace: $0.storyPlace, pov: $0.pov) }
        }
    }

    @MainActor
    static func run(_ store: BookStore) {
        store.notes.saveNow()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = store.manifest.title + " 设定集.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = markdown(title: store.manifest.title, notes: store.notes.data, chapters: chapterRefs(store))
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}
