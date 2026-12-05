import AppKit
import UniformTypeIdentifiers

/// 把设定库、全书大纲、各章梗概导出成一份 Markdown（设定集），方便打印、发给自己或另存备份。
enum NotesExport {
    struct ChapterRef { let id: UUID; let title: String; let volume: String }

    static func markdown(title: String, notes: BookNotes, chapters: [ChapterRef]) -> String {
        var out = "# \(title) · 设定集\n"
        let titleOf = Dictionary(chapters.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })

        let outline = notes.outline.trimmingCharacters(in: .whitespacesAndNewlines)
        if !outline.isEmpty {
            out += "\n## 全书大纲\n\n" + outline + "\n"
        }

        let synopses = chapters.compactMap { c -> (ChapterRef, String)? in
            let s = (notes.synopses[c.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : (c, s)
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
                if let a = e.aliases?.trimmingCharacters(in: .whitespaces), !a.isEmpty { out += "\n- 别名：\(a)" }
                if kind == .foreshadow {
                    out += "\n- 状态：\(e.resolved ? "已回收" : "未回收")"
                    if let p = e.plantedChapter, let t = titleOf[p] { out += "\n- 埋于：\(t)" }
                    if let r = e.resolvedChapter, let t = titleOf[r] { out += "\n- 回收于：\(t)" }
                }
                if e.aliases?.isEmpty == false || kind == .foreshadow { out += "\n" }
                let d = e.detail.trimmingCharacters(in: .whitespacesAndNewlines)
                if !d.isEmpty { out += "\n" + d + "\n" }
            }
        }
        if outline.isEmpty && synopses.isEmpty && notes.codex.isEmpty {
            out += "\n（还没有设定、大纲或梗概）\n"
        }
        return out
    }

    @MainActor
    static func chapterRefs(_ store: BookStore) -> [ChapterRef] {
        store.manifest.volumes.flatMap { v in v.chapters.map { ChapterRef(id: $0.id, title: $0.title, volume: v.title) } }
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
