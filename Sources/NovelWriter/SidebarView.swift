import SwiftUI
import UniformTypeIdentifiers

/// 左侧卷/章列表：书稿的主结构
struct SidebarView: View {
    @ObservedObject var store: BookStore
    @State private var confirmDeleteVolume: Volume?
    @State private var dropTargetVolume: UUID?
    /// 按章名筛选（章节多时快速跳转）
    @State private var filter = ""
    /// 当前在列表可视区里的章节行（只记录，不触发重画）
    @State private var visibleRows = VisibleRows()
    /// 每次写盘后加一：章节、卷的字数跟着刷新（不跟每次按键刷新）
    @State private var savedVersion = 0

    private var filteredChapters: [(ChapterMeta, String)] {
        let q = filter.trimmingCharacters(in: .whitespaces)
        return store.manifest.volumes.flatMap { v in
            v.chapters.filter { $0.title.localizedCaseInsensitiveContains(q) }.map { ($0, v.title) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !filter.trimmingCharacters(in: .whitespaces).isEmpty {
                List(selection: $store.selectedChapterID) {
                    ForEach(filteredChapters, id: \.0.id) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.0.title).lineLimit(1)
                            Text(item.1).font(.caption2).foregroundStyle(.secondary)
                        }
                        .tag(item.0.id)
                    }
                }
                .listStyle(.sidebar)
                .overlay { if filteredChapters.isEmpty { Text("没有匹配的章节").foregroundStyle(.secondary) } }
            } else {
            let targets = store.manifest.volumes.map { VolumeRef(id: $0.id, title: $0.title) }
            let _ = savedVersion   // 读一下：写盘后整列表重新取字数
            ScrollViewReader { proxy in
            List(selection: $store.selectedChapterID) {
                ForEach(store.manifest.volumes) { volume in
                    Section {
                        // 每行只拿自己需要的值，并且可比较：切章、保存时没变的行整行跳过，
                        // 连右键菜单都不重建（200 多章时这是切章最大的开销）
                        ForEach(Array(volume.chapters.enumerated()), id: \.element.id) { ci, ch in
                            ChapterRow(store: store, chapter: ch,
                                       isRenaming: store.renamingID == ch.id,
                                       count: store.stats.counts[ch.id] ?? 0,
                                       canMerge: ci + 1 < volume.chapters.count,
                                       volumeID: volume.id,
                                       moveTargets: targets)
                                .equatable()
                                .tag(ch.id)
                                .id(ch.id)
                                .onAppear { visibleRows.ids.insert(ch.id) }
                                .onDisappear { visibleRows.ids.remove(ch.id) }
                        }
                        .onInsert(of: [UTType.plainText]) { index, providers in
                            acceptDrop(providers, volume: volume.id, index: index)
                        }
                    } header: {
                        VolumeHeader(store: store, volume: volume,
                                     words: volume.chapters.reduce(0) { $0 + (store.stats.counts[$1.id] ?? 0) })
                            .contextMenu { volumeMenu(volume) }
                            .onDrop(of: [UTType.plainText], isTargeted: nil) { providers in
                                acceptDrop(providers, volume: volume.id, index: volume.chapters.count)
                                return true
                            }
                    }
                }
            }
            .listStyle(.sidebar)
            // 用快捷键、搜索结果、伏笔线切章时，选中的章不在可视区就滚过去（看得见就不动）
            .onChange(of: store.selectedChapterID) { id in
                // macOS 的 List 会提前给屏幕外的行发 onAppear，可见行记录不可靠；
                // 不带 anchor 的 scrollTo 只做最小滚动，选中行已在可视区时不会动
                guard let id else { return }
                proxy.scrollTo(id)
            }
            // 打开书时上次停在后面的章节，也要让它出现在列表可视区
            .onAppear {
                guard let id = store.selectedChapterID else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { proxy.scrollTo(id, anchor: .center) }
            }
            }
            }

            Divider()
            HStack(spacing: 12) {
                Button { store.addChapter() } label: { Label("新章节", systemImage: "doc.badge.plus") }
                    .help("新建章节 ⌘N")
                Button { store.addVolume() } label: { Label("新卷", systemImage: "folder.badge.plus") }
                    .help("新建卷 ⇧⌘N")
                Spacer()
            }
            .buttonStyle(.borderless)
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .onReceive(store.stats.$lastSaved.dropFirst()) { _ in savedVersion &+= 1 }
        .searchable(text: $filter, placement: .sidebar, prompt: "查找章节")
        .alert("删除整卷？", isPresented: Binding(get: { confirmDeleteVolume != nil }, set: { if !$0 { confirmDeleteVolume = nil } }),
               presenting: confirmDeleteVolume) { v in
            Button("移到回收站", role: .destructive) { store.deleteVolume(v.id) }
            Button("取消", role: .cancel) {}
        } message: { v in
            Text("「\(v.title)」中的 \(v.chapters.count) 个章节会移到回收站，可以恢复。")
        }
    }

    private func acceptDrop(_ providers: [NSItemProvider], volume: UUID, index: Int) {
        for p in providers {
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in
                guard let ns = obj as? NSString else { return }
                let s = ns as String
                guard s.hasPrefix("chapter:"),
                      let id = UUID(uuidString: String(s.dropFirst(8))) else { return }
                Task { @MainActor in store.insertChapter(id, intoVolume: volume, at: index) }
            }
        }
    }

    @ViewBuilder
    private func volumeMenu(_ v: Volume) -> some View {
        Button("重命名卷") { store.renamingID = v.id }
        Button("在此卷新建章节") { store.addChapter(inVolume: v.id) }
        Button("上移") { store.moveVolume(v.id, by: -1) }
        Button("下移") { store.moveVolume(v.id, by: 1) }
        Divider()
        Button("删除整卷…", role: .destructive) { confirmDeleteVolume = v }
    }
}

final class VisibleRows {
    var ids = Set<UUID>()
}

struct VolumeRef: Hashable {
    let id: UUID
    let title: String
}

/// 章节行：不订阅整个 store，只比较自己的输入。没变的行 SwiftUI 直接跳过。
private struct ChapterRow: View, Equatable {
    let store: BookStore
    let chapter: ChapterMeta
    let isRenaming: Bool
    let count: Int
    let canMerge: Bool
    let volumeID: UUID
    let moveTargets: [VolumeRef]

    static func == (a: ChapterRow, b: ChapterRow) -> Bool {
        a.chapter == b.chapter && a.isRenaming == b.isRenaming && a.count == b.count
            && a.canMerge == b.canMerge && a.volumeID == b.volumeID && a.moveTargets == b.moveTargets
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onDrag { NSItemProvider(object: ("chapter:" + chapter.id.uuidString) as NSString) }
            .contextMenu { menu }
            // 读屏时整行读作“第一章 雨夜，3200 字”，而不是分开的两段
            .accessibilityElement(children: isRenaming ? .contain : .combine)
            .accessibilityLabel(isRenaming ? Text("重命名章节") : Text(count > 0 ? "\(chapter.title)，\(count) 字" : chapter.title))
    }

    @ViewBuilder
    private var content: some View {
        if isRenaming {
            RenameField(initial: chapter.title) { store.rename(chapter.id, to: $0); store.renamingID = nil }
        } else {
            HStack(spacing: 4) {
                Text(chapter.title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                // 每章字数（网文章节常卡 2000～4000 字）；正在写的这章看底部状态栏的实时字数
                if count > 0 {
                    Text(count >= 10000 ? String(format: "%.1f万", Double(count) / 10000) : "\(count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    @ViewBuilder
    private var menu: some View {
        let id = chapter.id
        Button("重命名") { store.renamingID = id }
        Button("在下方新建章节") { store.selectedChapterID = id; store.addChapter() }
        Menu("移动到") {
            ForEach(moveTargets.filter { $0.id != volumeID }, id: \.id) { v in
                Button(v.title) { store.moveChapter(id, toVolume: v.id) }
            }
        }
        Button("与下一章合并") { store.mergeWithNext(id) }
            .disabled(!canMerge)
        Divider()
        Button("删除（移到回收站）", role: .destructive) { store.deleteChapter(id) }
    }
}

private struct VolumeHeader: View {
    @ObservedObject var store: BookStore
    let volume: Volume
    /// 本卷字数（由列表传入，写盘后跟着刷新）
    let words: Int

    static func short(_ n: Int) -> String {
        n >= 10000 ? String(format: "%.1f万字", Double(n) / 10000) : "\(n)字"
    }

    var body: some View {
        if store.renamingID == volume.id {
            RenameField(initial: volume.title) { store.rename(volume.id, to: $0); store.renamingID = nil }
        } else {
            HStack(spacing: 4) {
                Text(volume.title)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 4)
                // 本卷章数和字数
                Text("\(volume.chapters.count) 章 · \(Self.short(words))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { store.renamingID = volume.id }
        }
    }
}

private struct RenameField: View {
    let initial: String
    let commit: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("名称", text: $text)
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear {
                text = initial
                DispatchQueue.main.async { focused = true }
            }
            .onSubmit { commit(text) }
            .onExitCommand { commit(initial) }
            .onChange(of: focused) { f in if !f { commit(text) } }
    }
}
