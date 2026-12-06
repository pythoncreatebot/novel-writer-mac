import XCTest
@testable import NovelWriter

/// 自动识别人物：识别准确、增量更新、忽略和已有条目不重复提示、50 万字的速度
final class PeopleDetectorTests: XCTestCase {
    static let chapters: [String] = [
"""
　　雨下了一整夜，林晚晴醒来的时候，窗外的芭蕉叶还在滴水。
　　“小姐，该起了。”小七端着铜盆进来，脚步轻得像猫。
　　林晚晴应了一声，披衣坐起。镜子里的人眉眼淡淡，看不出昨夜哭过。
　　“沈公子在前厅等了半个时辰了。”小七压低声音道，“说是有要紧的事。”
　　晚晴手一顿，梳子停在发间。沈砚很少这样等人。
　　前厅里，沈砚负手站在窗前，听见脚步声才转过身来。他穿一件青色长衫，金色的阳光落在他肩上。
　　“晚晴。”沈砚道，“顾长风回来了。”
　　林晚晴怔住。三年了，她以为顾长风早就死在北边了。
　　“他在哪里？”
　　“城南的客栈。”沈砚看着她，“欧阳青的人也在找他。”
　　金色的晨光里，林晚晴觉得浑身发冷。欧阳青是什么人，她比谁都清楚。
　　方才还晴着的天，忽然又阴了下来。
　　她换了男装，跟着沈砚出了门。江边的风很大，吹得人睁不开眼。
""",
"""
　　客栈的掌柜拨着算盘，头也不抬地说：“客官，小店今日客满了。”
　　沈砚把一锭银子放在柜上。掌柜抬起头，笑道：“二位楼上请。”
　　顾长风坐在窗边喝酒，看见林晚晴，手里的酒杯晃了一下。
　　“你来做什么？”顾长风道。
　　“来看看你死了没有。”林晚晴冷冷道。
　　顾长风笑了，笑着笑着，眼眶就红了。
　　沈砚默默退到门外。小七在楼梯口张望，被他一把拉住。
　　“别看了。”沈砚说。
　　小七吐了吐舌头：“沈公子，你就不难过吗？”
　　沈砚没有说话。
　　良久，屋里传来林晚晴的声音：“沈砚，你进来。”
　　沈砚推门进去。顾长风已经站起来了，脸上的笑容收得干干净净。
　　“欧阳青三天后到京城。”顾长风道，“他要的东西，在晚晴手里。”
""",
"""
　　林晚晴摸了摸袖子里的那枚铜钱，没有说话。那是师父临终前给她的。
　　“师父说过，这枚铜钱，日后自有用处。”她低声道。
　　东方渐渐泛白，三个人在客栈里坐了一夜。
　　天亮时，小七端来了早饭。顾长风吃得很少，沈砚一口没动，只有林晚晴把一碗粥喝得干干净净。
　　“吃饱了才有力气。”林晚晴说，“欧阳青不会等我们。”
　　白衣少年从楼下经过，抬头看了一眼，又匆匆走开。
　　掌柜道：“客官，有人找。”
　　来的是欧阳青的副手，姓高，叫高远。高远拱了拱手，笑道：“林姑娘，久仰。”
　　林晚晴没有起身。高远也不恼，自顾自坐下，倒了一杯茶。
　　“我家主人说了，东西交出来，前尘一笔勾销。”高远说。
　　顾长风冷笑道：“欧阳青的话，你也信？”
　　高远看着顾长风，叹了口气：“顾兄，你还是老样子。”
"""
    ]

    private func sources() -> [ChapterSource] {
        Self.chapters.enumerated().map { i, t in ChapterSource(id: UUID(), title: "第\(ChineseNumber.from(i + 1))章", text: t) }
    }

    func testFindsNamesInSample() {
        let src = sources()
        let found = PeopleDetector.detect(src)
        let names = found.map(\.name)
        print("识别结果：", found.map { "\($0.name)×\($0.count)" }.joined(separator: " "))
        for n in ["沈砚", "林晚晴", "顾长风", "欧阳青", "小七", "高远"] {
            XCTAssertTrue(names.contains(n), "应识别出 \(n)，实际：\(names)")
        }
        for n in ["林晚", "顾长", "沈公", "金色", "方才", "东方", "江边", "白衣", "小店", "客官", "良久"] {
            XCTAssertFalse(names.contains(n), "不应把 \(n) 当人名，实际：\(names)")
        }
        let shen = found.first { $0.name == "沈砚" }
        XCTAssertEqual(shen?.count, 12)
        XCTAssertEqual(shen?.chapterCount, 3)
        XCTAssertEqual(shen?.firstChapterID, src[0].id)
        if let s = shen {
            XCTAssertEqual((src[0].text as NSString).substring(with: s.firstRange), "沈砚")
            XCTAssertTrue(s.context.contains("沈砚"))
        }
        XCTAssertEqual(found.first { $0.name == "林晚晴" }?.count, 11)
        XCTAssertEqual(found.first?.name, "沈砚", "按出现次数排序")
    }

    func testTestBookNames() {
        let src = (0..<20).map { ChapterSource(id: UUID(), title: "第\($0)章", text: TestBook.chapterText(chars: 2500, seed: UInt64($0))) }
        let names = PeopleDetector.detect(src).map(\.name)
        print("测试书识别结果：", names)
        XCTAssertTrue(names.contains("林远"))
        XCTAssertTrue(names.contains("苏晚"))
        for n in ["云海", "安静", "石板", "燕子", "方向", "钱攥"] { XCTAssertFalse(names.contains(n), n) }
    }

    func testDialogueNamesWithoutSurname() {
        // 不是常见姓氏的称呼，靠“XX道/说”识别
        let text = """
        “走吧。”阿九道。路上积着雪。
        “去哪？”闰土问。
        “城里。”阿九说。闰土笑道：“好。”
        闰土挑起担子，阿九跟在后面。
        """
        let names = PeopleDetector.detect([ChapterSource(id: UUID(), title: "一", text: text)]).map(\.name)
        XCTAssertTrue(names.contains("闰土"), "\(names)")
        XCTAssertTrue(names.contains("阿九"), "\(names)")
    }

    func testIncrementalUpdate() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("people-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var chapters: [(id: UUID, title: String, url: URL)] = []
        for (i, t) in Self.chapters.enumerated() {
            let url = dir.appendingPathComponent("\(i).txt")
            try Data(t.utf8).write(to: url)
            chapters.append((UUID(), "第\(i + 1)章", url))
        }
        func list() -> [PeopleIndex.Chapter] {
            chapters.map { c in (id: c.id, title: c.title, stamp: PeopleIndex.stamp(c.url),
                                 load: { (try? String(contentsOf: c.url, encoding: .utf8)) ?? "" }) }
        }
        let index = PeopleIndex()
        var names = index.update(list()).map(\.name)
        XCTAssertEqual(index.lastRescanned, 3)
        XCTAssertFalse(names.contains("叶知秋"))
        // 没改动：一章都不重扫
        _ = index.update(list())
        XCTAssertEqual(index.lastRescanned, 0)
        // 第二章加了新人物：只重扫这一章
        Thread.sleep(forTimeInterval: 0.05)
        try Data((Self.chapters[1] + "\n叶知秋来了。“好久不见。”叶知秋说。沈砚看着叶知秋，没有说话。").utf8).write(to: chapters[1].url, options: .atomic)
        names = index.update(list()).map(\.name)
        XCTAssertEqual(index.lastRescanned, 1)
        XCTAssertTrue(names.contains("叶知秋"), "\(names)")
        // 删掉第二章：它的人物和次数跟着去掉
        chapters.remove(at: 1)
        let after = index.update(list())
        XCTAssertFalse(after.map(\.name).contains("叶知秋"))
        let direct = PeopleDetector.detect([Self.chapters[0], Self.chapters[2]].map { ChapterSource(id: UUID(), title: "x", text: $0) })
        XCTAssertEqual(after.first { $0.name == "沈砚" }?.count, direct.first { $0.name == "沈砚" }?.count)
    }

    func testPendingSkipsKnownAndIgnored() {
        let found = PeopleDetector.detect(sources())
        var lin = CodexEntry(kind: .character, name: "林晚晴")
        lin.aliases = "晚晴"
        let place = CodexEntry(kind: .place, name: "欧阳青的宅子")
        let pending = PeopleScanner.pending(found, codex: [lin, place], ignored: ["高远"]).map(\.name)
        XCTAssertFalse(pending.contains("林晚晴"))
        XCTAssertFalse(pending.contains("高远"))
        XCTAssertFalse(pending.contains("欧阳青"), "已有条目名字里包含它")
        XCTAssertTrue(pending.contains("沈砚"))
        XCTAssertTrue(pending.contains("顾长风"))
    }

    func testOldNotesStillDecode() throws {
        let old = #"{"outline":"","synopses":[],"codex":[{"id":"8C1D2A54-0D7B-4C1B-9F1E-2B1C6F0B7A11","kind":"character","name":"沈砚","detail":"","resolved":false}]}"#
        let n = try JSONDecoder.app.decode(BookNotes.self, from: Data(old.utf8))
        XCTAssertNil(n.ignoredNames)
        var m = n
        m.ignoredNames = ["高远"]
        let back = try JSONDecoder.app.decode(BookNotes.self, from: JSONEncoder.app.encode(m))
        XCTAssertEqual(back.ignoredNames, ["高远"])
    }

    /// 50 万字：首次全书识别、改一章后的增量识别
    func testPerformanceHalfMillion() throws {
        let made = try TestBook.make(chapters: 200, charsPerChapter: 2500, volumes: 10)
        defer { try? FileManager.default.removeItem(at: made.folder) }
        let chDir = made.folder.appendingPathComponent("chapters")
        let list: [PeopleIndex.Chapter] = made.chapterIDs.enumerated().map { i, id in
            let url = chDir.appendingPathComponent(id.uuidString + ".txt")
            return (id: id, title: "第\(i + 1)章", stamp: PeopleIndex.stamp(url),
                    load: { (try? String(contentsOf: url, encoding: .utf8)) ?? "" })
        }
        _ = PeopleDetector.isCommonWord("许多") // 先加载系统词库，不算进识别时间
        let index = PeopleIndex()
        var result: [PersonCandidate] = []
        let full = Perf.ms { result = index.update(list) }
        XCTAssertTrue(result.contains { $0.name == "林远" })
        // 改一章
        let url = chDir.appendingPathComponent(made.chapterIDs[57].uuidString + ".txt")
        try Data((TestBook.chapterText(chars: 2500, seed: 999) + "顾长风说：“走。”顾长风笑了。顾长风").utf8).write(to: url, options: .atomic)
        var changed = list
        changed[57] = (id: list[57].id, title: list[57].title, stamp: PeopleIndex.Stamp(modified: Date(), size: -1), load: list[57].load)
        let inc = Perf.ms { result = index.update(changed) }
        XCTAssertEqual(index.lastRescanned, 1)
        XCTAssertTrue(result.contains { $0.name == "顾长风" })
        Perf.report("人物识别：50 万字首次全书（读文件+扫描）", ms: full)
        Perf.report("人物识别：改一章后增量更新", ms: inc)
        Perf.report("人物识别：系统中文词库", PeopleDetector.hasVocabulary ? "可用" : "不可用（只用规则）")
        XCTAssertLessThan(full, 4000)
        XCTAssertLessThan(inc, 500)
    }
}
