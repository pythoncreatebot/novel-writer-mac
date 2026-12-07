import XCTest
@testable import NovelWriter

final class ChapterBriefTests: XCTestCase {
    func testPeopleCountedByLongestNameAndAliases() {
        let ch = UUID()
        var shen = CodexEntry(kind: .character, name: "沈砚"); shen.aliases = "砚哥"
        let yan = CodexEntry(kind: .character, name: "砚")  // 短名不应吃掉“沈砚”
        let city = CodexEntry(kind: .place, name: "黑风城")
        let text = "沈砚走进黑风城。砚哥！有人喊。沈砚回头。砚台在桌上。"
        let b = ChapterBrief.scan(text: text, codex: [yan, shen, city], chapterID: ch)
        XCTAssertEqual(b.people.map(\.entry.name), ["沈砚", "砚"])
        XCTAssertEqual(b.people.first?.count, 3)
        XCTAssertEqual(b.people.last?.count, 1)
        XCTAssertEqual(b.others.map(\.entry.name), ["黑风城"])
    }

    func testForeshadowRoles() {
        let ch = UUID(), other = UUID()
        var a = CodexEntry(kind: .foreshadow, name: "灯笼暗号"); a.plantedChapter = ch
        var b = CodexEntry(kind: .foreshadow, name: "旧伤"); b.plantedChapter = other; b.resolvedChapter = ch; b.resolved = true
        var c = CodexEntry(kind: .foreshadow, name: "玉佩"); c.plantedChapter = other; c.progressChapters = [ch]
        var d = CodexEntry(kind: .foreshadow, name: "铜钱"); d.plantedChapter = other
        var e = CodexEntry(kind: .foreshadow, name: "无关"); e.plantedChapter = other
        let r = ChapterBrief.scan(text: "他摸了摸怀里的铜钱。", codex: [e, d, c, b, a], chapterID: ch)
        XCTAssertEqual(r.foreshadows.map(\.entry.name), ["灯笼暗号", "玉佩", "旧伤", "铜钱"])
        XCTAssertEqual(r.foreshadows.map(\.role), [.planted, .progressed, .resolved, .mentioned])
    }

    func testBigChapterScanIsFast() {
        let codex = (0..<300).map { CodexEntry(kind: .character, name: "人物\($0)号") }
        let text = String(repeating: "夜色渐深，人物12号推门进来，长街上只剩下打更人的梆子声。", count: 4000) // 约 12 万字
        var b = ChapterBrief()
        let ms = Perf.ms { b = ChapterBrief.scan(text: text, codex: codex, chapterID: UUID()) }
        Perf.report("资料栏本章页·12 万字章扫 300 个条目（后台）", ms: ms)
        XCTAssertEqual(b.people.first?.count, 4000)
        XCTAssertLessThan(ms, 2000)
    }
}
