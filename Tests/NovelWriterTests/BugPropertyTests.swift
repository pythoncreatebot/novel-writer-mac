import AppKit
import XCTest
@testable import NovelWriter

/// 修过的每个 bug 都写成一条属性：随机生成大量输入，验证那一类问题不再出现。
/// 每个测试的注释写明对应的提交或 PR。完整清单见 docs/INVARIANTS.md。
@MainActor
final class BugPropertyTests: XCTestCase {

    // MARK: #2 新章节接着上一章编号（以前按总章数算，有楔子或在中间插入时编错）

    func testNewChapterContinuesNearestNumbering() throws {
        let (store, f) = try TempBook.store([("第一卷", [("第一章", "")])])
        defer { try? FileManager.default.removeItem(at: f) }
        Prop.forAll("新章接着前面最近的“第X章”编号，写法不变（#2）") { r, size in
            var vols: [Volume] = []
            var n = r.int(0...50)
            for vi in 0..<r.int(1...3) {
                var v = Volume(title: "卷\(vi)")
                for _ in 0..<r.int(0...size) {
                    if r.chance(0.25) {
                        v.chapters.append(ChapterMeta(title: r.pick(["楔子", "番外", "尾声", "间章 雨夜", "后记"])))
                    } else {
                        n += r.int(1...2)
                        v.chapters.append(ChapterMeta(title: Gen.numberedTitle(n, &r)))
                    }
                }
                vols.append(v)
            }
            store.manifest.volumes = vols
            let all = store.allChapters
            store.selectedChapterID = all.isEmpty || r.chance(0.2) ? nil : r.pick(all).id
            let id = store.addChapter()
            let flat = store.allChapters
            guard let at = flat.firstIndex(where: { $0.id == id }) else { return "新章不在目录里" }
            var expected = "第一章"
            for prev in flat[..<at].reversed() {
                if let p = BookStore.chapterNumber(prev.title) { expected = "第" + BookStore.format(p.0 + 1, p.1) + "章"; break }
            }
            return diff(flat[at].title, expected, "插在 \(flat[..<at].map(\.title)) 之后的新章名")
        }
    }

    /// 穷举证明：1…99,999 三种写法的“第N章”都能解析回同一个数和写法（编号、体检、重新编号的基础）
    func testChapterNumberFormatRoundTripExhaustive() {
        for style in [BookStore.NumberStyle.chinese, .arabic, .fullWidth] {
            var bad: [String] = []
            for n in 1...99_999 {
                let t = "第" + BookStore.format(n, style) + "章"
                if let p = BookStore.chapterNumber(t), p.0 == n, p.1 == style { continue }
                bad.append(t)
                if bad.count > 5 { break }
            }
            XCTAssertEqual(bad, [], "\(style) 写法解析不回来")
        }
    }

    // MARK: #2 #6 重新编号、书稿体检的跳号检查

    func testRenumberIsIdempotentAndCheckFindsNoGaps() throws {
        let (store, f) = try TempBook.store([("第一卷", [("第一章", "正文")])])
        defer { try? FileManager.default.removeItem(at: f) }
        Prop.forAll("重新编号后：编号是 1…k、再编一次没有变化、书稿体检不报跳号（#2 #6）") { r, size in
            var vols: [Volume] = []
            for _ in 0..<r.int(1...3) {
                var v = Volume(title: "卷")
                for _ in 0..<r.int(0...size) {
                    v.chapters.append(ChapterMeta(title: r.chance(0.2) ? r.pick(["楔子", "番外 一", "尾声"])
                                                                        : Gen.numberedTitle(r.int(1...300), &r)))
                }
                vols.append(v)
            }
            store.manifest.volumes = vols
            store.applyRenumber(store.renumberPreview())
            if let c = store.renumberPreview().first { return "第二次编号还要改：\(c.old) → \(c.new)" }
            let nums = store.allChapters.compactMap { BookStore.chapterNumber($0.title)?.0 }
            if let d = diff(nums, Array(stride(from: 1, through: nums.count, by: 1)), "编号") { return d }
            if let i = BookCheck.run(store, minWords: 0).first(where: { $0.kind == .numbering }) {
                return "体检仍报跳号：\(i.chapterTitle) \(i.detail)"
            }
            return nil
        }
    }

    // MARK: #10 导入认【第一章】带括号章名和“1. 风起”数字章名

    func testBracketedChapterTitles() {
        Prop.forAll("【第X章】这类带括号的章名去掉括号后认作章名（#10）") { r, _ in
            let t = Gen.numberedTitle(r.int(1...500), &r)
            let (o, c) = r.pick([("【", "】"), ("[", "]"), ("〖", "〗"), ("［", "］"), ("《", "》")])
            let line = r.pick(["", " ", "\u{3000}"]) + o + t + c + r.pick(["", " "])
            if let d = diff(Importer.clean(line), t, "清理「\(line)」") { return d }
            return Importer.isChapterTitle(Importer.clean(line)) ? nil : "「\(line)」没认成章名"
        }
    }

    func testNumericChapterTitles() {
        Prop.forAll("“1. 风起”这类编号章名：连续 3 个以上就按它分章，正文一字不丢（#10）") { r, size in
            let k = r.int(3...(3 + size))
            let start = r.int(1...20)
            var lines: [SourceLine] = []
            var expected: [ImportedBook.Chapter] = []
            for i in 0..<k {
                let title = "\(start + i)" + r.pick([". ", "、", "．", " ", "："]) + Gen.string(&r, from: Gen.han, len: 1...8)
                var body: [String] = []
                for _ in 0..<r.int(1...3) { body.append(Gen.bodyParagraph(&r)) }
                lines.append(SourceLine(text: title))
                for p in body { lines.append(SourceLine(text: p)) }
                expected.append(.init(title: title, text: body.joined(separator: "\n")))
            }
            let book = Importer.split(lines, title: "书")
            return Ref.firstDifference(book.volumes, [ImportedBook.Volume(title: "第一卷", chapters: expected)])
        }
    }

    // MARK: #11 导入到空书时替换默认空章节

    func testImportIntoEmptyBookReplacesPlaceholder() throws {
        try Prop.forAll("导入到空书不留空的默认章节；导入到有内容的书接在后面；字数缓存与正文一致（#11）", iterations: 40) { r, size in
            let f = TempBook.folder()
            defer { try? FileManager.default.removeItem(at: f) }
            let store = BookStore(folder: f, defaultTitle: "空书")
            let wasEmpty = r.chance(0.6)
            if !wasEmpty { store.writeChapter(store.allChapters[0].id, Gen.bodyParagraph(&r)); store.drainIO() }
            let before = store.allChapters.map(\.title)
            var vols: [ImportedBook.Volume] = []
            for v in 0..<r.int(1...3) {
                var chs: [ImportedBook.Chapter] = []
                for c in 0..<r.int(1...max(1, size / 3)) {
                    chs.append(.init(title: "第\(v)-\(c)章", text: r.chance(0.2) ? "" : Gen.text(&r, lines: 3, maxLen: 20)))
                }
                vols.append(.init(title: "卷\(v)", chapters: chs))
            }
            store.appendImported(ImportedBook(title: "导入", volumes: vols))
            store.drainIO()
            let expect = (wasEmpty ? [] : before) + vols.flatMap { $0.chapters.map(\.title) }
            if let d = diff(store.allChapters.map(\.title), expect, "导入后的章节") { return d }
            let real = store.allChapters.reduce(0) { $0 + WordCounter.count(store.readChapter($1.id)) }
            if let d = diff(store.stats.total, real, "总字数缓存") { return d }
            let firstImported = store.allChapters[wasEmpty ? 0 : before.count].id
            if let d = diff(store.selectedChapterID, firstImported, "导入后选中的章") { return d }
            let files = Set(((try? FileManager.default.contentsOfDirectory(atPath: store.chaptersDir.path)) ?? []))
            return diff(files, Set(store.allChapters.map { $0.id.uuidString + ".txt" }), "chapters/ 里的文件")
        }
    }

    // MARK: #8 全书替换只在当前章真被改了才重载编辑器（以前每次都打断正在写的章）

    func testReplaceAllMatchesReferenceAndReloadsOnlyWhenNeeded() throws {
        let alphabet = Array("abAB林远，$\\1 ")
        try Prop.forAll("全书替换：结果等于逐字参考实现、次数等于搜索命中数、只有当前章被改才重载（#8）", iterations: 120) { r, size in
            var vols: [(String, [(String, String)])] = []
            for v in 0..<r.int(1...2) {
                var chs: [(String, String)] = []
                for c in 0..<r.int(1...3) { chs.append(("第\(v)\(c)章", Gen.string(&r, from: alphabet, len: 0...(size * 3)))) }
                vols.append(("卷\(v)", chs))
            }
            let (store, f) = try TempBook.store(vols)
            defer { try? FileManager.default.removeItem(at: f) }
            store.selectedChapterID = r.pick(store.allChapters).id
            let q = Gen.string(&r, from: Array("abAB林$\\1"), len: 1...2)
            let rep = Gen.string(&r, from: alphabet, len: 0...3)
            let only: UUID? = r.chance(0.3) ? r.pick(store.allChapters).id : nil
            var before: [UUID: String] = [:]
            for ch in store.allChapters { before[ch.id] = store.readChapter(ch.id) }
            let hits = only == nil ? store.search(q, regex: false, limit: .max).count : nil
            let token = store.reloadToken
            let n = store.replaceAll(q, with: rep, regex: false, onlyChapter: only)
            var total = 0
            var touchedCurrent = false
            for ch in store.allChapters {
                let old = before[ch.id]!
                let (exp, k) = (only == nil || only == ch.id) ? Ref.literalReplace(old, q, rep) : (old, 0)
                total += k
                if k > 0 && ch.id == store.selectedChapterID { touchedCurrent = true }
                if let d = diff(store.readChapter(ch.id), exp, "「\(old)」里把「\(q)」换成「\(rep)」") { return d }
            }
            if let d = diff(n, total, "替换次数") { return d }
            if let h = hits, let d = diff(h, n, "搜索命中数与替换次数") { return d }
            if let d = diff(store.reloadToken - token, touchedCurrent ? 1 : 0, "编辑器重载次数") { return d }
            let real = store.allChapters.reduce(0) { $0 + WordCounter.count(store.readChapter($1.id)) }
            return diff(store.stats.total, real, "替换后的总字数缓存")
        }
    }

    // MARK: #13 切章、重开应用回到上次位置

    func testChapterPositionsSurviveReopen() throws {
        try Prop.forAll("每章的光标和滚动位置在重开后原样恢复（#13）", iterations: 30) { r, size in
            var chs: [(String, String)] = []
            for i in 0..<r.int(1...size) { chs.append(("第\(i + 1)章", "正文")) }
            let (store, f) = try TempBook.store([("卷", chs)])
            defer {
                try? FileManager.default.removeItem(at: f)
                UserDefaults.standard.removeObject(forKey: "positions:" + f.path)
            }
            var expected: [UUID: BookStore.ChapterPosition] = [:]
            for _ in 0..<r.int(1...(size * 2)) {
                let id = r.pick(store.allChapters).id
                let p = BookStore.ChapterPosition(selection: NSRange(location: r.int(0...100_000), length: r.int(0...50)),
                                                  topChar: r.int(0...100_000))
                store.setPosition(p, for: id)
                expected[id] = p
            }
            let reopened = BookStore(folder: f, defaultTitle: "x")
            for ch in reopened.allChapters {
                if let d = diff(reopened.position(ch.id), expected[ch.id], "「\(ch.title)」的位置") { return d }
            }
            return nil
        }
    }

    // MARK: #16 设定库别名、出场统计（以及“本章”筛选）

    func testCodexNamesAndMentionCounts() {
        let nameAlpha = Array("沈砚台林远苏晚ABab")
        let filler = Array("的了是在，。")
        Prop.forAll("名字+别名不空不重、长的在前；出场次数等于真正写进去的次数；“本章”判断与出场统计一致（#16）") { r, size in
            let name = Gen.string(&r, from: nameAlpha, len: 1...3)
            var aliasParts: [String] = []
            for _ in 0..<r.int(0...3) { aliasParts.append(Gen.string(&r, from: nameAlpha, len: 1...3)) }
            var aliases = ""
            for (i, a) in aliasParts.enumerated() { aliases += (i > 0 ? r.pick([",", "，", "、", " ", "/", "；"]) : "") + a }
            let e = CodexEntry(kind: .character, name: r.chance(0.2) ? " \(name) " : name, aliases: aliases.isEmpty ? nil : aliases)
            let names = CodexMentions.names(of: e)
            if names.contains(where: \.isEmpty) || Set(names).count != names.count { return "名字表有空或重复：\(names)" }
            for x in [name] + aliasParts where !names.contains(x) { return "「\(x)」不在名字表 \(names) 里" }
            for (x, y) in zip(names, names.dropFirst()) where x.count < y.count { return "名字表没按长短排序：\(names)" }

            var text = Gen.string(&r, from: filler, len: 0...3)
            var placed = 0
            for _ in 0..<r.int(0...size) {
                let n = r.pick(names)
                text += r.chance(0.3) ? n.uppercased() : (r.chance(0.3) ? n.lowercased() : n) // 英文名大小写不一
                placed += 1
                text += Gen.string(&r, from: filler, len: 1...3)
            }
            let found = CodexMentions.find(names: names, in: [ChapterSource(id: UUID(), title: "章", text: text)]).first?.count ?? 0
            if let d = diff(found, placed, "「\(text)」里 \(names) 的出场次数") { return d }
            let appears = CodexMentions.appears(e, in: text)
            if appears != (found > 0) { return "“本章”判断（\(appears)）与出场统计（\(found) 次）不一致：名字 \(names)，正文「\(text)」" }
            return nil
        }
    }

    /// 保存往返不丢字：设定库、大纲、梗概、卷章名里有表情、BOM、控制字符也原样读回
    func testNotesAndManifestJSONRoundTrip() throws {
        try Prop.forAll("notes.json、book.json 写出再读回，所有文字原样（保存往返）") { r, _ in
            var notes = BookNotes()
            notes.outline = Gen.text(&r, lines: 3, maxLen: 10, exotic: 0.3)
            notes.synopses = [UUID(): Gen.line(&r, maxLen: 8, exotic: 0.3)]
            var e = CodexEntry(kind: .character, name: Gen.line(&r, maxLen: 6, exotic: 0.3))
            e.detail = Gen.line(&r, maxLen: 10, exotic: 0.3)
            e.aliases = Gen.line(&r, maxLen: 4, exotic: 0.3)
            notes.codex = [e]
            let n2 = try JSONDecoder.app.decode(BookNotes.self, from: JSONEncoder.app.encode(notes))
            if let d = diff(n2.codex, notes.codex, "设定条目") { return d }
            if let d = diff(n2.outline, notes.outline, "大纲") { return d }
            if let d = diff(n2.synopses, notes.synopses, "梗概") { return d }
            let m = BookManifest(title: Gen.line(&r, maxLen: 6, exotic: 0.3),
                                 volumes: [Volume(title: Gen.line(&r, maxLen: 6, exotic: 0.3),
                                                  chapters: [ChapterMeta(title: Gen.line(&r, maxLen: 6, exotic: 0.3))])])
            let m2 = try JSONDecoder.app.decode(BookManifest.self, from: JSONEncoder.app.encode(m))
            if let d = diff(m2.title, m.title, "书名") { return d }
            return diff(m2.volumes, m.volumes, "卷章")
        }
    }

    /// 后加的字段必须是可选的：缺了这些字段的旧文件照样能读，多出不认识字段的新文件也能读
    func testOldAndNewerJSONStillDecode() throws {
        try Prop.forAll("缺少后加字段（别名、伏笔章节、作者、写作时长）的旧 JSON 能读；多出未知字段的新 JSON 也能读（#16 等）") { r, _ in
            var e = CodexEntry(kind: r.pick(CodexKind.allCases), name: Gen.line(&r, maxLen: 6, exotic: 0))
            e.detail = Gen.line(&r, maxLen: 10, exotic: 0)
            e.aliases = r.chance(0.5) ? Gen.line(&r, maxLen: 4, exotic: 0) : nil
            e.resolved = r.chance(0.5)
            e.plantedChapter = r.chance(0.5) ? UUID() : nil
            e.resolvedChapter = r.chance(0.5) ? UUID() : nil
            var notes = BookNotes()
            notes.outline = Gen.text(&r, lines: 3, maxLen: 10, exotic: 0)
            notes.synopses = [UUID(): Gen.line(&r, maxLen: 8, exotic: 0)]
            notes.codex = [e]
            func strip(_ data: Data, _ path: [String], _ keys: [String]) throws -> Data {
                var obj = try JSONSerialization.jsonObject(with: data) as! [String: Any]
                func drop(_ o: Any, _ path: ArraySlice<String>) -> Any {
                    if let arr = o as? [Any] { return arr.map { drop($0, path) } }
                    guard var d = o as? [String: Any] else { return o }
                    if let k = path.first { if let sub = d[k] { d[k] = drop(sub, path.dropFirst()) } } else {
                        for k in keys { d[k] = nil }
                        d["未来的新字段"] = ["x": 1]
                    }
                    return d
                }
                obj = drop(obj, path[...]) as! [String: Any]
                return try JSONSerialization.data(withJSONObject: obj)
            }
            let n2 = try JSONDecoder.app.decode(BookNotes.self, from: strip(JSONEncoder.app.encode(notes), ["codex"],
                                                                                ["aliases", "plantedChapter", "resolvedChapter"]))
            var old = e
            old.aliases = nil; old.plantedChapter = nil; old.resolvedChapter = nil
            if let d = diff(n2.codex, [old], "设定条目") { return d }
            if let d = diff(n2.outline, notes.outline, "大纲") { return d }

            var m = BookManifest(title: Gen.line(&r, maxLen: 6), volumes: [Volume(title: "卷", chapters: [ChapterMeta(title: "章")])])
            m.author = Gen.line(&r, maxLen: 4)
            let m2 = try JSONDecoder.app.decode(BookManifest.self, from: strip(JSONEncoder.app.encode(m), [], ["author"]))
            if let d = diff(m2.volumes, m.volumes, "卷章") { return d }
            if m2.author != nil { return "去掉 author 后还读出了作者" }

            let s = BookStats(chapterCounts: [UUID(): r.int(0...999)], daily: ["2026-12-06": 3], dailySeconds: ["2026-12-06": 60])
            let s2 = try JSONDecoder.app.decode(BookStats.self, from: strip(JSONEncoder.app.encode(s), [], ["dailySeconds"]))
            return diff(s2.chapterCounts, s.chapterCounts, "字数缓存")
        }
        // 第一版（fb5d043）写出的文件，原样留作样本
        let ch = "8C6A2D1E-0000-4000-8000-000000000001"
        let v1Book = #"{"created":"2026-12-05T08:00:00Z","formatVersion":1,"title":"旧书","volumes":[{"chapters":[{"id":"\#(ch)","title":"第一章"}],"id":"8C6A2D1E-0000-4000-8000-000000000002","title":"第一卷"}]}"#
        let v1Notes = #"{"codex":[{"detail":"","id":"8C6A2D1E-0000-4000-8000-000000000003","kind":"foreshadow","name":"玉佩","resolved":false}],"outline":"大纲","synopses":["\#(ch)","梗概"]}"#
        let v1Stats = #"{"chapterCounts":["\#(ch)",12],"daily":{"2026-12-05":12}}"#
        XCTAssertEqual(try JSONDecoder.app.decode(BookManifest.self, from: Data(v1Book.utf8)).volumes.first?.chapters.first?.title, "第一章")
        XCTAssertEqual(try JSONDecoder.app.decode(BookNotes.self, from: Data(v1Notes.utf8)).codex.first?.name, "玉佩")
        XCTAssertEqual(try JSONDecoder.app.decode(BookStats.self, from: Data(v1Stats.utf8)).chapterCounts.values.first, 12)
    }

    // MARK: #17 PDF 书签：PDFKit 提取的中文常是康熙部首，要 NFKC 后再比

    /// 穷举证明：214 个康熙部首（U+2F00–U+2FD5）经 NFKC 都变成恰好一个常用汉字
    func testKangxiRadicalsNormalizeToHanExhaustive() {
        var bad: [String] = []
        for v in UInt32(0x2F00)...0x2FD5 {
            let s = String(Character(Unicode.Scalar(v)!))
            let n = Exporter.outlineNorm(s).unicodeScalars
            if n.count != 1 || !(0x4E00...0x9FFF).contains(n.first!.value) { bad.append("U+\(String(v, radix: 16)) → \(String(n))") }
        }
        XCTAssertEqual(bad, [])
    }

    func testPDFOutlineTitlesMatchDespiteKangxiAndSpaces() {
        var radicalOf: [Character: Character] = [:]
        for v in UInt32(0x2F00)...0x2FD5 {
            let rad = Character(Unicode.Scalar(v)!)
            if let h = String(rad).precomposedStringWithCompatibilityMapping.first { radicalOf[h] = rad }
        }
        let hanWithRadicals = Array("一人大天日月山水火心手口目女子金木土石田力刀言马鸟")
        Prop.forAll("章名里的字被换成康熙部首、加了空格后，归一化结果与原章名相同（#17）") { r, _ in
            let t = Gen.string(&r, from: hanWithRadicals + Gen.han, len: 1...12)
            var pdf = ""
            for c in t {
                if let rad = radicalOf[c], r.chance(0.5) { pdf.append(rad) } else { pdf.append(c) }
                if r.chance(0.1) { pdf.append(r.pick([" ", "\u{3000}", "\n"])) }
            }
            return diff(Exporter.outlineNorm(pdf), Exporter.outlineNorm(t), "「\(t)」在 PDF 里是「\(pdf)」")
        }
    }

    func testPDFOutlinePointsEveryEntryToItsOwnPage() {
        Prop.forAll("PDF 书签：每卷每章都指向它开始的那一页，重名、互为前缀的章名也不串（#17）") { r, size in
            // 按导出规则模拟分页：卷名另起一页；紧跟卷名的第一章与卷名同页；其他章另起一页；长章跨多页
            var pages: [[String]] = [["测试书"]]
            var entries: [(title: String, isVolume: Bool)] = []
            var truth: [Int] = []
            let withVolumes = r.chance(0.5)
            var n = 0
            for v in 0..<r.int(1...3) {
                var sameAsVolume = false
                if withVolumes {
                    let vt = "第" + ChineseNumber.from(v + 1) + "卷"
                    pages.append([vt]); entries.append((vt, true)); truth.append(pages.count - 1)
                    sameAsVolume = true
                }
                for _ in 0..<r.int(1...max(1, size / 2)) {
                    n += 1
                    let t = r.chance(0.3) ? r.pick(["番外", "楔子", "第一章", "第一章 上", "第一章上"]) : Gen.numberedTitle(n, &r)
                    if sameAsVolume { pages[pages.count - 1].append(t) } else { pages.append([t]) }
                    sameAsVolume = false
                    entries.append((t, false)); truth.append(pages.count - 1)
                    pages[pages.count - 1].append(Gen.bodyParagraph(&r))
                    for _ in 0..<r.int(0...2) { pages.append([Gen.bodyParagraph(&r)]) }
                }
            }
            // 页脚有时被提取在最前面
            var heads: [[String]] = []
            for (i, lines) in pages.enumerated() {
                let ls = (r.chance(0.3) ? ["测试书 \(i)"] : []) + lines
                heads.append(Array(ls.map { Exporter.outlineNorm($0) }.filter { !$0.isEmpty }.prefix(3)))
            }
            let got = Exporter.outlinePages(heads: heads, entries: entries)
            for (i, e) in entries.enumerated() where got[i] != truth[i] {
                return "「\(e.title)」从第 \(truth[i]) 页开始，书签指到 \(got[i].map(String.init) ?? "无")；条目 \(entries.map(\.title))"
            }
            return nil
        }
    }

    // MARK: #3 排版整理

    func testCleanupIsIdempotentAndNeverTouchesHan() {
        let tokens = ["...", ".", "。。。", "…", "……", "--", "—", "-", "\"", " ", "\u{3000}", ",", "!", "?", ":", ";",
                      "林", "远", "说", "，", "。", "”", "“", "a", "\n", "·", "·", "．", "－", "\u{00A0}", "（", "）"]
        Prop.forAll("排版整理：整理两次与一次结果相同；不增删改任何汉字；全关时原样不动（#3）") { r, size in
            var text = ""
            for _ in 0..<r.int(0...(size * 3)) { text += r.pick(tokens) }
            var o = CleanupOptions()
            o.trimLines = r.chance(0.7); o.removeBlankLines = r.chance(0.7); o.punctuation = r.chance(0.7)
            o.ellipsisDash = r.chance(0.7); o.quotes = r.chance(0.7); o.cjkSpaces = r.chance(0.7)
            let once = TextCleanup.clean(text, o)
            let twice = TextCleanup.clean(once, o)
            if once != twice { return "整理两次结果不同：「\(text)」→「\(once)」→「\(twice)」，选项 \(o)" }
            let han: (String) -> String = { $0.filter { c in c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) } } }
            if han(once) != han(text) { return "汉字被改动：「\(text)」→「\(once)」" }
            if o.quotes && once.contains("\"") { return "还有直引号：「\(once)」" }
            let off = CleanupOptions(trimLines: false, removeBlankLines: false, punctuation: false,
                                     ellipsisDash: false, quotes: false, cjkSpaces: false)
            return diff(TextCleanup.clean(text, off), text, "全关时")
        }
    }

    // MARK: #9 导出“每章一个 TXT”

    func testChapterFilesOneFilePerChapterInOrder() throws {
        try Prop.forAll("每章一个 TXT：文件数等于章数、按文件名排序就是章节顺序、内容就是网文格式的该章（#9）", iterations: 40) { r, size in
            var chs: [ExportBook.Chapter] = []
            for _ in 0..<r.int(1...(size + 1)) {
                var t = Gen.line(&r, maxLen: size * 3, exotic: 0.02).trimmingCharacters(in: .whitespacesAndNewlines)
                if t.isEmpty { t = "无题" }
                chs.append(.init(title: t, paragraphs: [Gen.bodyParagraph(&r)]))
            }
            let book = ExportBook(title: "书", parts: [.init(title: "卷", chapters: chs)], includeVolumeTitles: false)
            let base = TempBook.folder()
            defer { try? FileManager.default.removeItem(at: base) }
            let out: URL
            do { out = try Exporter.chapterFiles(book, to: base.appendingPathComponent("导出")) } catch {
                return "导出失败：\(error.localizedDescription)；章名 \(chs.map(\.title))"
            }
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: out.path)) ?? []).sorted()
            if files.count != chs.count { return "文件数 \(files.count) ≠ 章数 \(chs.count)" }
            for (file, ch) in zip(files, chs) {
                let text = String(decoding: try Data(contentsOf: out.appendingPathComponent(file)), as: UTF8.self)
                if let d = diff(text, Exporter.webChapter(ch), "文件 \(file)") { return d }
            }
            return nil
        }
    }

    // MARK: 4f67a41 拖放章节

    func testDragChapterLandsBeforeDropTarget() throws {
        let (store, f) = try TempBook.store([("卷", [("第一章", "")])])
        defer { try? FileManager.default.removeItem(at: f) }
        Prop.forAll("拖动章节：落在放下处那一章前面（或卷末），其他章顺序不变，不丢不重（4f67a41）") { r, size in
            var vols: [Volume] = []
            for vi in 0..<r.int(1...3) {
                var v = Volume(title: "卷\(vi)")
                for ci in 0..<r.int(0...size) { v.chapters.append(ChapterMeta(title: "\(vi)-\(ci)")) }
                vols.append(v)
            }
            let all = vols.flatMap(\.chapters).map(\.id)
            guard !all.isEmpty else { return nil }
            store.manifest.volumes = vols
            let moving = r.pick(all)
            let tv = r.int(0...(vols.count - 1))
            let gap = r.int(0...vols[tv].chapters.count)
            let anchor: UUID? = gap < vols[tv].chapters.count ? vols[tv].chapters[gap].id : nil
            store.insertChapter(moving, intoVolume: vols[tv].id, at: gap)
            let after = store.manifest.volumes.flatMap(\.chapters).map(\.id)
            if after.count != all.count || Set(after) != Set(all) { return "章节丢了或重复了" }
            if let d = diff(after.filter { $0 != moving }, all.filter { $0 != moving }, "其他章的顺序") { return d }
            let target = store.manifest.volumes[tv].chapters.map(\.id)
            guard let pos = target.firstIndex(of: moving) else { return "没落到目标卷" }
            if let a = anchor, a != moving {
                if pos + 1 >= target.count || target[pos + 1] != a { return "放在第 \(gap) 个位置，应落在那一章前面，实际在 \(pos)" }
            } else if anchor == nil {
                if pos != target.count - 1 { return "放在卷末，实际在 \(pos)/\(target.count)" }
            } else if pos != gap {
                return "放回原处却移动了：\(gap) → \(pos)"
            }
            return nil
        }
    }

    // MARK: bb9f655 iCloud 备份不复制历史版本；单文件 ZIP 备份与恢复（并兼容旧版文件夹恢复）

    func testBackupSkipsHistoryAndRestoresIdentically() throws {
        let cloud = TempBook.folder(), lib = TempBook.folder()
        setenv("NOVELWRITER_ICLOUD_ROOT", cloud.path, 1)
        setenv("NOVELWRITER_LIBRARY", lib.path, 1)
        defer {
            unsetenv("NOVELWRITER_ICLOUD_ROOT"); unsetenv("NOVELWRITER_LIBRARY")
            try? FileManager.default.removeItem(at: cloud); try? FileManager.default.removeItem(at: lib)
        }
        try Prop.forAll("单文件 ZIP 备份：除历史版本外逐字节一致；从 ZIP 备份恢复出的书与原书逐章相同（bb9f655）", iterations: 12) { r, size in
            var chs: [(String, String)] = []
            for i in 0..<r.int(1...size) { chs.append(("第\(i + 1)章", Gen.text(&r, lines: 3, maxLen: 20))) }
            let (store, f) = try TempBook.store([("卷", chs)])
            defer { try? FileManager.default.removeItem(at: f) }
            for _ in 0..<r.int(0...5) { store.writeChapter(r.pick(store.allChapters).id, Gen.text(&r, lines: 2, maxLen: 10)) }
            store.drainIO()
            store.notes.data.outline = Gen.line(&r, maxLen: 10)
            store.notes.saveNow()
            let title = Gen.string(&r, from: Gen.han + Array("/:"), len: 1...6)
            Backup.runSync(bookFolder: f, title: title, force: true)
            let safe = title.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
            let dest = Backup.backupRoot.appendingPathComponent(safe, isDirectory: true).appendingPathComponent(DayKey.string() + ".zip")
            let zipData = try Data(contentsOf: dest)
            let reader = try ZipReader(zipData)
            let src = Ref.files(in: f) { $0 == "history" || $0.hasPrefix("history/") || $0.split(separator: "/").contains { $0.hasPrefix(".") } }
            if reader.entries.keys.contains(where: { $0.hasPrefix("history") }) { return "备份里有历史版本" }
            if let d = diff(Set(reader.entries.keys), Set(src.keys), "备份 ZIP 里的文件") { return d }
            for (k, v) in src where (try? reader.read(k)) != v { return "\(k) 内容不同" }

            let restored = try AppModel.copyBookIntoLibrary(dest)
            let s2 = BookStore(folder: restored, defaultTitle: "x")
            if let d = diff(s2.manifest.volumes, store.manifest.volumes, "恢复后的卷章") { return d }
            for ch in store.allChapters {
                if let d = diff(s2.readChapter(ch.id), store.readChapter(ch.id), "「\(ch.title)」正文") { return d }
            }
            return diff(s2.stats.total, store.stats.total, "总字数")
        }
    }

    // MARK: #8 后台写盘（读必须排在已提交的写之后）

    func testReadAfterBackgroundWriteSeesLatest() throws {
        let (store, f) = try TempBook.store([("卷", [("第一章", "")])])
        defer { try? FileManager.default.removeItem(at: f) }
        let id = store.allChapters[0].id
        Prop.forAll("后台写盘后立刻读，总是读到最后一次写入的内容（#8）", iterations: 100) { r, size in
            var last = store.readChapter(id)
            for _ in 0..<r.int(1...size) {
                if r.chance(0.6) {
                    last = Gen.text(&r, lines: 3, maxLen: 20)
                    store.writeChapter(id, last)
                } else if let d = diff(store.readChapter(id), last, "读到的正文") { return d }
            }
            return diff(store.readChapter(id), last, "最后读到的正文")
        }
    }

    // MARK: 历史版本（同一毫秒不互相覆盖、内容相同不重复存）

    func testSnapshotsKeepEveryDistinctVersion() throws {
        try Prop.forAll("历史版本：连续相同只存一份、同一毫秒不互相覆盖、最多 100 份、新的在前", iterations: 25, maxSize: 130) { r, size in
            let (store, f) = try TempBook.store([("卷", [("第一章", "")])])
            defer { try? FileManager.default.removeItem(at: f) }
            let id = store.allChapters[0].id
            var model: [String] = []
            for _ in 0..<size {
                let t = r.chance(0.5) ? r.pick(["", "甲", "乙", "丙丁"]) : Gen.line(&r, maxLen: 5, exotic: 0)
                store.snapshot(id, t)
                if model.last == t || (t.isEmpty && model.isEmpty) { continue }
                model.append(t)
            }
            store.drainIO()
            let got = try store.snapshots(id).map { try String(contentsOf: $0.url, encoding: .utf8) }
            return diff(got, Array(model.suffix(100).reversed()), "历史版本（新→旧）")
        }
    }

    // MARK: 拆分 / 合并章节

    func testSplitAnywhereThenMergeKeepsText() throws {
        try Prop.forAll("拆分章节：切在任意位置（包括表情中间）都不产生乱码、不丢字；再合并回去与原文一致", iterations: 100) { r, size in
            var paras: [String] = []
            for _ in 0..<r.int(1...size) {
                paras.append(r.chance(0.15) ? Gen.numberedTitle(r.int(2...99), &r) : Gen.line(&r, maxLen: 20, exotic: 0.15))
            }
            let text = paras.joined(separator: "\n")
            let ns = text as NSString
            guard ns.length >= 2 else { return nil }
            let (store, f) = try TempBook.store([("卷", [("第一章", text)])])
            defer { try? FileManager.default.removeItem(at: f) }
            let id = store.allChapters[0].id
            let loc = r.int(1...(ns.length - 1))
            guard let newID = store.splitChapter(id, at: loc) else { return nil } // 切出空的一半时允许不拆
            let head = store.readChapter(id), tail = store.readChapter(newID)
            let title = store.chapter(newID)?.title ?? ""
            if (head + tail).contains("\u{FFFD}") && !text.contains("\u{FFFD}") { return "在 \(loc) 处拆分产生乱码：「\(text)」" }
            let whole = WordCounter.count(text), parts = WordCounter.count(head) + WordCounter.count(tail)
            if parts != whole && parts + WordCounter.count(title) != whole {
                return "拆分后字数 \(parts)（+章名 \(WordCounter.count(title))）≠ 原来 \(whole)：在 \(loc) 处拆「\(text)」"
            }
            let squash: (String) -> String = { $0.filter { !$0.isWhitespace } }
            // 拆分只在切口处去掉空行；章名若取自正文第一行，原文 = 前半 + 章名 + 后半
            if squash(head + tail) != squash(text) && squash(head + title + tail) != squash(text) {
                return "拆分后内容对不上：「\(text)」在 \(loc) 处 →「\(head)」|「\(title)」|「\(tail)」"
            }
            store.mergeWithNext(id)
            let merged = store.readChapter(id)
            return diff(squash(merged), squash(head + title + tail), "合并（前半 + 后一章章名 + 后半）")
        }
    }
}
