import AppKit
import XCTest
@testable import NovelWriter

/// 书稿状态机的模型检查：随机做一长串操作（写、加章、加卷、删章、删卷、恢复、彻底删除、合并、拆分、拖动、
/// 换卷顺序、改名、全书替换、重开），每一步之后比对真实书稿与一个简单模型，并检查磁盘上的不变量：
///   M1 目录里的章、顺序、标题与模型一致；章 id、卷 id 不重复
///   M2 chapters/ 里的文件恰好是目录里的章（不多不少）；每章正文与模型一致
///   M3 回收站条目与模型一致、与目录不相交，每条都有文件、正文与删除前相同
///   M4 总字数缓存 = 各章实际字数之和
///   M5 选中的章要么在目录里，要么目录为空时为空
///   M6 book.json、trash.json 写盘的内容与内存一致；重开后一切照旧
@MainActor
final class BookStoreModelTests: XCTestCase {
    struct TrashEntry: Equatable { var id: UUID; var volumeID: UUID; var volumeTitle: String }

    struct Model {
        var volumes: [(id: UUID, title: String, chapters: [UUID])] = []
        var titles: [UUID: String] = [:]
        var texts: [UUID: String] = [:]
        var trash: [TrashEntry] = []

        var chapterIDs: [UUID] { volumes.flatMap(\.chapters) }

        func locate(_ id: UUID) -> (Int, Int)? {
            for (vi, v) in volumes.enumerated() { if let ci = v.chapters.firstIndex(of: id) { return (vi, ci) } }
            return nil
        }

        mutating func delete(_ id: UUID) {
            guard let (vi, ci) = locate(id) else { return }
            volumes[vi].chapters.remove(at: ci)
            trash.insert(TrashEntry(id: id, volumeID: volumes[vi].id, volumeTitle: volumes[vi].title), at: 0)
        }
    }

    func testRandomOperationSequencesKeepBookConsistent() throws {
        try Prop.forAll("书稿状态机：任意操作序列后目录、文件、回收站、字数、选中章都一致，重开不变", iterations: 60, maxSize: 40) { r, size in
            let f = TempBook.folder()
            defer {
                try? FileManager.default.removeItem(at: f)
                UserDefaults.standard.removeObject(forKey: "lastChapter:" + f.path)
            }
            var store = BookStore(folder: f, defaultTitle: "模型")
            var m = Model()
            for v in store.manifest.volumes {
                m.volumes.append((v.id, v.title, v.chapters.map(\.id)))
                for c in v.chapters { m.titles[c.id] = c.title; m.texts[c.id] = "" }
            }
            var log: [String] = []
            let textAlpha = Gen.han + Gen.punct + Array("abAB \n")

            for _ in 0..<(size + 1) {
                let ids = m.chapterIDs
                switch r.int(0...14) {
                case 0, 1: // 写正文
                    guard let id = ids.isEmpty ? nil : r.pick(ids) else { continue }
                    var t = Gen.string(&r, from: textAlpha, len: 0...30)
                    if r.chance(0.2) { t += "\n" + Gen.numberedTitle(r.int(1...50), &r) + "\n" + Gen.bodyParagraph(&r) }
                    store.writeChapter(id, t)
                    m.texts[id] = t
                    log.append("写「\(m.titles[id]!)」")
                case 2: // 加章（插在选中章后面，否则末卷末尾）
                    let sel = store.selectedChapterID
                    let before = Set(store.allChapters.map(\.id))
                    let id = store.addChapter()
                    guard !before.contains(id) else { return "加章返回了已有的 id" }
                    if let s = sel, let (vi, ci) = m.locate(s) {
                        m.volumes[vi].chapters.insert(id, at: ci + 1)
                    } else if m.volumes.isEmpty {
                        let v = store.manifest.volumes[0]
                        m.volumes.append((v.id, v.title, [id]))
                    } else {
                        m.volumes[m.volumes.count - 1].chapters.append(id)
                    }
                    m.titles[id] = store.chapter(id)?.title
                    m.texts[id] = ""
                    log.append("加章")
                case 3: // 加卷
                    store.addVolume()
                    guard let v = store.manifest.volumes.last, v.chapters.count == 1 else { return "加卷后末卷不是恰好一章" }
                    m.volumes.append((v.id, v.title, [v.chapters[0].id]))
                    m.titles[v.chapters[0].id] = v.chapters[0].title
                    m.texts[v.chapters[0].id] = ""
                    log.append("加卷")
                case 4: // 删章
                    guard let id = ids.isEmpty ? nil : r.pick(ids) else { continue }
                    store.deleteChapter(id)
                    m.delete(id)
                    log.append("删「\(m.titles[id]!)」")
                case 5: // 删卷
                    guard !m.volumes.isEmpty else { continue }
                    let vi = r.int(0...(m.volumes.count - 1))
                    let v = m.volumes[vi]
                    store.deleteVolume(v.id)
                    for id in v.chapters { m.delete(id) }
                    m.volumes.removeAll { $0.id == v.id }
                    log.append("删卷「\(v.title)」")
                case 6: // 从回收站恢复
                    guard !m.trash.isEmpty else { continue }
                    let e = r.pick(m.trash)
                    guard let item = store.trash.first(where: { $0.id == e.id }) else { return "回收站里找不到「\(m.titles[e.id]!)」" }
                    store.restoreFromTrash(item)
                    m.trash.removeAll { $0.id == e.id }
                    if let vi = m.volumes.firstIndex(where: { $0.id == e.volumeID }) {
                        m.volumes[vi].chapters.append(e.id)
                    } else {
                        m.volumes.append((e.volumeID, e.volumeTitle, [e.id]))
                    }
                    log.append("恢复「\(m.titles[e.id]!)」")
                case 7: // 彻底删除
                    guard !m.trash.isEmpty else { continue }
                    let e = r.pick(m.trash)
                    guard let item = store.trash.first(where: { $0.id == e.id }) else { return "回收站里找不到「\(m.titles[e.id]!)」" }
                    store.purge(item)
                    m.trash.removeAll { $0.id == e.id }
                    m.texts[e.id] = nil
                    log.append("彻底删除「\(m.titles[e.id]!)」")
                case 8: // 与下一章合并
                    let candidates = m.volumes.flatMap { v in v.chapters.dropLast() }
                    guard let id = candidates.isEmpty ? nil : r.pick(candidates), let (vi, ci) = m.locate(id) else { continue }
                    let next = m.volumes[vi].chapters[ci + 1]
                    store.mergeWithNext(id)
                    m.texts[id] = [m.texts[id]!, m.titles[next]!, m.texts[next]!].filter { !$0.isEmpty }.joined(separator: "\n")
                    m.delete(next)
                    log.append("合并「\(m.titles[id]!)」+「\(m.titles[next]!)」")
                case 9: // 在随机位置拆分
                    guard let id = ids.isEmpty ? nil : r.pick(ids) else { continue }
                    let len = (m.texts[id]! as NSString).length
                    guard len >= 2 else { continue }
                    let loc = r.int(1...(len - 1))
                    guard let newID = store.splitChapter(id, at: loc) else { return "拆分失败：「\(m.texts[id]!)」@\(loc)" }
                    let (vi, ci) = m.locate(id)!
                    m.volumes[vi].chapters.insert(newID, at: ci + 1)
                    let old = m.texts[id]!
                    m.texts[id] = store.readChapter(id)
                    m.texts[newID] = store.readChapter(newID)
                    m.titles[newID] = store.chapter(newID)?.title
                    let parts = WordCounter.count(m.texts[id]!) + WordCounter.count(m.texts[newID]!)
                    if parts != WordCounter.count(old) && parts + WordCounter.count(m.titles[newID]!) != WordCounter.count(old) {
                        return "拆分丢字：「\(old)」@\(loc) →「\(m.texts[id]!)」|「\(m.titles[newID]!)」|「\(m.texts[newID]!)」"
                    }
                    log.append("拆分「\(m.titles[id]!)」@\(loc)")
                case 10: // 拖动到某卷某位置
                    guard !ids.isEmpty, !m.volumes.isEmpty else { continue }
                    let id = r.pick(ids)
                    let tv = r.int(0...(m.volumes.count - 1))
                    let gap = r.int(0...m.volumes[tv].chapters.count)
                    let anchor: UUID? = gap < m.volumes[tv].chapters.count ? m.volumes[tv].chapters[gap] : nil
                    store.insertChapter(id, intoVolume: m.volumes[tv].id, at: gap)
                    if anchor != id {
                        let (fv, fc) = m.locate(id)!
                        m.volumes[fv].chapters.remove(at: fc)
                        if let a = anchor, let (_, ai) = m.locate(a) { m.volumes[tv].chapters.insert(id, at: ai) }
                        else { m.volumes[tv].chapters.append(id) }
                    }
                    log.append("拖动「\(m.titles[id]!)」到卷\(tv)第\(gap)位")
                case 11: // 卷上移/下移
                    guard m.volumes.count >= 2 else { continue }
                    let i = r.int(0...(m.volumes.count - 1)), off = r.pick([-1, 1])
                    store.moveVolume(m.volumes[i].id, by: off)
                    if i + off >= 0 && i + off < m.volumes.count { m.volumes.swapAt(i, i + off) }
                    log.append("卷\(i) 移动 \(off)")
                case 12: // 改名
                    let t = Gen.line(&r, maxLen: 8)
                    let trimmed = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    if r.chance(0.3), !m.volumes.isEmpty {
                        let vi = r.int(0...(m.volumes.count - 1))
                        store.rename(m.volumes[vi].id, to: t)
                        if !trimmed.isEmpty { m.volumes[vi].title = trimmed }
                    } else if let id = ids.isEmpty ? nil : r.pick(ids) {
                        store.rename(id, to: t)
                        if !trimmed.isEmpty { m.titles[id] = trimmed }
                    }
                    log.append("改名为「\(t)」")
                case 13: // 全书替换
                    let q = Gen.string(&r, from: Array("林远ab"), len: 1...2)
                    let rep = Gen.string(&r, from: Array("林远ab$1"), len: 0...2)
                    _ = store.replaceAll(q, with: rep, regex: false)
                    for id in ids { m.texts[id] = Ref.literalReplace(m.texts[id]!, q, rep).0 }
                    log.append("替换「\(q)」→「\(rep)」")
                default: // 关掉重开
                    store.drainIO()
                    store = BookStore(folder: f, defaultTitle: "模型")
                    log.append("重开")
                }
                if let problem = check(store, m) { return problem + "\n操作：" + log.joined(separator: " → ") }
            }
            return nil
        }
    }

    private func check(_ store: BookStore, _ m: Model) -> String? {
        let fm = FileManager.default
        store.drainIO()
        // M1
        let got = store.manifest.volumes.map { v in "\(v.id)|\(v.title)|" + v.chapters.map { "\($0.id)=\($0.title)" }.joined(separator: ",") }
        let want = m.volumes.map { v in "\(v.id)|\(v.title)|" + v.chapters.map { "\($0)=\(m.titles[$0]!)" }.joined(separator: ",") }
        if got != want {
            return "M1 目录与模型不同：\n实际 \(store.manifest.volumes.map { "\($0.title)\($0.chapters.map(\.title))" })\n期望 \(m.volumes.map { "\($0.title)\($0.chapters.map { m.titles[$0]! })" })"
        }
        let ids = store.allChapters.map(\.id)
        if Set(ids).count != ids.count || Set(store.manifest.volumes.map(\.id)).count != store.manifest.volumes.count { return "M1 id 重复" }
        // M2
        let files = Set((try? fm.contentsOfDirectory(atPath: store.chaptersDir.path)) ?? [])
        if let d = diff(files, Set(ids.map { $0.uuidString + ".txt" }), "M2 chapters/ 里的文件") { return d }
        for id in ids where store.readChapter(id) != m.texts[id] {
            return "M2「\(m.titles[id]!)」正文「\(store.readChapter(id))」≠ 模型「\(m.texts[id]!)」"
        }
        // M3
        if let d = diff(store.trash.map(\.id), m.trash.map(\.id), "M3 回收站") { return d }
        for (item, e) in zip(store.trash, m.trash) {
            if item.volumeID != e.volumeID || item.volumeTitle != e.volumeTitle { return "M3「\(item.chapter.title)」记的原卷不对" }
            if Set(ids).contains(item.id) { return "M3「\(item.chapter.title)」既在目录又在回收站" }
            if store.trashText(item) != m.texts[item.id] { return "M3 回收站里「\(item.chapter.title)」正文变了" }
        }
        // M4
        let real = ids.reduce(0) { $0 + WordCounter.count(m.texts[$1]!) }
        if let d = diff(store.stats.total, real, "M4 总字数缓存") { return d }
        // M5
        if let s = store.selectedChapterID, !ids.contains(s) { return "M5 选中的章不在目录里" }
        if store.selectedChapterID == nil && !ids.isEmpty { return "M5 有章节却没有选中任何章" }
        // M6
        guard let d = try? Data(contentsOf: store.folder.appendingPathComponent("book.json")),
              let disk = try? JSONDecoder.app.decode(BookManifest.self, from: d) else { return "M6 book.json 读不出" }
        if disk.volumes != store.manifest.volumes { return "M6 book.json 与内存不一致" }
        let trashOnDisk = (try? Data(contentsOf: store.trashDir.appendingPathComponent("trash.json")))
            .flatMap { try? JSONDecoder.app.decode([TrashItem].self, from: $0) } ?? []
        if let d = diff(trashOnDisk.map(\.id), store.trash.map(\.id), "M6 trash.json") { return d }
        return nil
    }
}
