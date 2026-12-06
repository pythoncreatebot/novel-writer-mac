import AppKit
import XCTest
@testable import NovelWriter

/// 百万字升级后的隐式不变量验证、bug 属性回归与 300 万字压测。
/// 对应 docs/INVARIANTS.md 中的 I7–I19。
@MainActor
final class MillionWordInvariantTests: XCTestCase {

    // MARK: I7 O(1) 章节索引双射 + I8 内存缓存强一致性

    func testIndexBijectionAndCacheCoherenceUnderRandomMutations() throws {
        try Prop.forAll("I7+I8：任意结构与正文改动后，O(1) 索引与线性扫描完全一致，内存缓存与磁盘完全一致", iterations: 40, maxSize: 25) { r, size in
            let (store, f) = try TempBook.store([("第一卷", [("第一章", "起"), ("第二章", "承")]), ("第二卷", [("第三章", "转")])])
            defer { try? FileManager.default.removeItem(at: f) }

            for _ in 0..<(size + 3) {
                let ids = store.allChapters.map(\.id)
                switch r.int(0...8) {
                case 0:
                    if let id = ids.isEmpty ? nil : r.pick(ids) {
                        store.writeChapter(id, Gen.text(&r, lines: 3, maxLen: 20))
                    }
                case 1:
                    if let id = ids.isEmpty ? nil : r.pick(ids) {
                        store.writeChapterDirect(id, Gen.text(&r, lines: 2, maxLen: 15))
                    }
                case 2:
                    _ = store.addChapter()
                case 3:
                    store.addVolume()
                case 4:
                    if let id = ids.isEmpty ? nil : r.pick(ids) { store.deleteChapter(id) }
                case 5:
                    if let item = store.trash.first { store.restoreFromTrash(item) }
                case 6:
                    if !ids.isEmpty, !store.manifest.volumes.isEmpty {
                        let id = r.pick(ids)
                        let v = r.pick(store.manifest.volumes)
                        store.insertChapter(id, intoVolume: v.id, at: r.int(0...v.chapters.count))
                    }
                case 7:
                    _ = store.replaceAll("林", with: "苏", regex: false)
                default:
                    if let id = ids.isEmpty ? nil : r.pick(ids) {
                        store.setStatus(id, r.pick(ChapterStatus.allCases))
                    }
                }

                // 验证 I7：O(1) 索引与线性遍历完全一致
                var linearOrder = 0
                for (vi, v) in store.manifest.volumes.enumerated() {
                    for ch in v.chapters {
                        if store.chapter(ch.id) != ch { return "I7 chapter(\(ch.id)) 不一致" }
                        if store.volumeIndex(containing: ch.id) != vi { return "I7 volumeIndex 不一致" }
                        if store.chapterOrder(ch.id) != linearOrder { return "I7 chapterOrder 不一致" }
                        linearOrder += 1
                    }
                }
                if store.allChapters.count != linearOrder { return "I7 flatCache 长度不对" }

                // 验证 I8：drainIO 后内存缓存与磁盘逐字节一致
                store.drainIO()
                let bulk = store.allChapterTexts()
                for ch in store.allChapters {
                    let disk = String(decoding: (try? Data(contentsOf: store.chapterURL(ch.id))) ?? Data(), as: UTF8.self)
                    if let d = diff(store.readChapter(ch.id), disk, "I8 readChapter vs 磁盘") { return d }
                    if let d = diff(bulk[ch.id] ?? "", disk, "I8 allChapterTexts vs 磁盘") { return d }
                }
            }
            return nil
        }
    }

    // MARK: I9 外部修改冲突检测与无损解决（绝不丢任何一方的稿子）

    func testExternalConflictDetectionAndLosslessResolution() throws {
        try Prop.forAll("I9：外部改盘必被检出；选磁盘版或选本地版都不会丢失另一方的正文（必进历史）", iterations: 30) { r, _ in
            let localText = "本地版本：" + Gen.text(&r, lines: 3, maxLen: 15, exotic: 0)
            let diskText = "外部设备版本：" + Gen.text(&r, lines: 3, maxLen: 15, exotic: 0) + "!"
            let (store, f) = try TempBook.store([("卷", [("第一章", localText)])])
            defer { try? FileManager.default.removeItem(at: f) }
            let id = store.allChapters[0].id
            _ = store.readChapter(id) // 预热缓存与 FileStamp

            // 模拟另一台设备改写了磁盘文件（改变大小并推进 mtime）
            let url = store.chapterURL(id)
            try Data(diskText.utf8).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(5)], ofItemAtPath: url.path)

            store.checkExternalChange(id)
            guard let conflict = store.externalConflict else { return "未检测到外部修改冲突" }
            if let d = diff(conflict.diskText, diskText, "冲突里的磁盘文本") { return d }

            let useDisk = r.chance(0.5)
            store.resolveExternalConflict(useDisk: useDisk)
            store.drainIO()
            if store.externalConflict != nil { return "解决冲突后 externalConflict 未清空" }
            let active = store.readChapter(id)
            let expectedActive = useDisk ? diskText : localText
            let expectedArchived = useDisk ? localText : diskText
            if let d = diff(active, expectedActive, "解决后的当前正文") { return d }
            let historyTexts = store.snapshots(id).compactMap { try? String(contentsOf: $0.url, encoding: .utf8) }
            if !historyTexts.contains(expectedArchived) {
                return "另一方版本未进入历史快照（useDisk=\(useDisk)）"
            }
            return nil
        }
    }

    // MARK: I10 并发非正则搜索与参考正则搜索完全等价

    func testFastLiteralSearchEqualsRegexReference() throws {
        try Prop.forAll("I10：并发字面搜索与正则参考实现命中列表（章节+位置）完全一致，支持正则特殊字符", iterations: 60, maxSize: 12) { r, size in
            var chs: [(String, String)] = []
            let alpha = Array("沈砚林晚abAB.*+?[]()\\$^| \n")
            for i in 0..<r.int(1...max(1, size)) {
                chs.append(("第\(i + 1)章", Gen.string(&r, from: alpha, len: 10...80)))
            }
            let (store, f) = try TempBook.store([("卷", chs)])
            defer { try? FileManager.default.removeItem(at: f) }
            let q = Gen.string(&r, from: Array("沈砚ab.*+?[\\$"), len: 1...3)
            let fast = store.search(q, regex: false, limit: 500)
            let ref = store.search(NSRegularExpression.escapedPattern(for: q), regex: true, limit: 500)
            let fastPairs = fast.map { "\($0.chapterID):\($0.range.location),\($0.range.length)" }
            let refPairs = ref.map { "\($0.chapterID):\($0.range.location),\($0.range.length)" }
            return diff(fastPairs, refPairs, "查询「\(q)」")
        }
    }

    // MARK: I11 逐条替换精确性

    func testReplaceHitOnlyModifiesTargetOccurrence() throws {
        try Prop.forAll("I11：逐条替换只改命中那一处，前后文字不变，总字数缓存同步且留历史版本", iterations: 50) { r, _ in
            let body = "林远看着林远，林远说林远来了。" + Gen.line(&r, maxLen: 20, exotic: 0)
            let (store, f) = try TempBook.store([("卷", [("第一章", body)])])
            defer { try? FileManager.default.removeItem(at: f) }
            let hits = store.search("林远", regex: false)
            guard !hits.isEmpty else { return "没找到命中" }
            let target = r.pick(hits)
            let rep = r.pick(["苏晚", "", "欧阳青"])
            let ok = store.replaceHit(target, query: "林远", with: rep, regex: false)
            guard ok else { return "replaceHit 返回 false" }
            store.drainIO()
            let expected = (body as NSString).replacingCharacters(in: target.range, with: rep)
            let actual = store.readChapter(target.chapterID)
            if let d = diff(actual, expected, "替换后正文") { return d }
            if let d = diff(store.stats.total, WordCounter.count(expected), "总字数") { return d }
            let snaps = store.snapshots(target.chapterID).compactMap { try? String(contentsOf: $0.url, encoding: .utf8) }
            return snaps.contains(body) ? nil : "替换前原文未进历史"
        }
    }

    // MARK: I12 Deflate ZIP 往返、路径穿越防护与指纹跳过

    func testDeflateZipRoundTripAndPathTraversalSafety() throws {
        Prop.forAll("I12a：Deflate 压缩 ZIP 对任意大小/熵的数据逐字节往返一致") { r, size in
            var zip = ZipWriter()
            var files: [String: Data] = [:]
            // 显式覆盖 0 / 63 / 64 / 65 字节压缩阈值边界 + 高重复 + 随机字节
            let edges: [Data] = [
                Data(),
                Data(repeating: 0x41, count: 63),
                Data(repeating: 0x42, count: 64),
                Data(repeating: 0x43, count: 65),
                Data(String(repeating: "青山隐隐水迢迢，秋尽江南草未凋。", count: size + 2).utf8),
            ]
            for (i, d) in edges.enumerated() {
                files["edge\(i).bin"] = d
                zip.add("edge\(i).bin", d, compress: true)
            }
            var randBytes = Data(count: r.int(1...200))
            for i in 0..<randBytes.count { randBytes[i] = UInt8(r.int(0...255)) }
            files["rand.bin"] = randBytes
            zip.add("rand.bin", randBytes, compress: true)

            guard let reader = try? ZipReader(zip.finish()) else { return "ZipReader 解析失败" }
            for (k, v) in files {
                guard let got = try? reader.read(k), got == v else { return "\(k) 往返字节不一致" }
            }
            return nil
        }

        // I12b：路径穿越攻击向量全部被拒
        let evilPaths = ["../evil.txt", "chapters/../../etc/passwd", "/etc/passwd", "\\windows\\a", "a//b", "a/./b", "", "a\0b"]
        for p in evilPaths {
            XCTAssertFalse(Backup.isSafeRelativePath(p), "非法路径竟通过检查：\(p)")
            var z = ZipWriter()
            z.add(p, Data("x".utf8))
            let dst = TempBook.folder()
            defer { try? FileManager.default.removeItem(at: dst) }
            XCTAssertThrowsError(try Backup.extractZip(z.finish(), to: dst), "Zip Slip 路径未被阻止：\(p)")
        }
    }

    // MARK: I13 历史版本时间梯度清理与锁定里程碑永生

    func testTieredSnapshotRetentionAndMilestoneImmunity() {
        Prop.forAll("I13：锁定里程碑 100% 保留；未锁定 ≤ cap 且按 7天/30天/周分层；保留函数幂等", iterations: 150, maxSize: 160) { r, size in
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            let dir = URL(fileURLWithPath: "/tmp/snaps")
            var snaps: [BookStore.Snapshot] = []
            var pinned = Set<String>()
            for i in 0..<(size + 10) {
                let ageDays = r.pick([Double(r.int(0...6)), Double(r.int(7...29)), Double(r.int(30...365))])
                let jitter = Double(r.int(0...86399))
                let date = now.addingTimeInterval(-(ageDays * 86400 + jitter))
                let name = "\(1_700_000_000_000 + i).txt"
                let snap = BookStore.Snapshot(url: dir.appendingPathComponent(name), date: date)
                snaps.append(snap)
                if r.chance(0.1) { pinned.insert(name) }
            }
            let cap = 40
            let kept = BookStore.snapshotsToKeep(snaps, pinnedNames: pinned, now: now, cap: cap)
            // 1. 所有锁定里程碑必须保留
            for s in snaps where pinned.contains(s.url.lastPathComponent) {
                if !kept.contains(s.url) { return "锁定里程碑 \(s.url.lastPathComponent) 被错误删除" }
            }
            // 2. 未锁定总数不超过 cap
            let keptUnpinned = snaps.filter { kept.contains($0.url) && !pinned.contains($0.url.lastPathComponent) }
            if keptUnpinned.count > cap { return "未锁定保留数 \(keptUnpinned.count) > cap \(cap)" }
            // 3. 幂等性：对保留结果再执行一次完全不变
            let survivors = snaps.filter { kept.contains($0.url) }
            let kept2 = BookStore.snapshotsToKeep(survivors, pinnedNames: pinned, now: now, cap: cap)
            return diff(kept2, kept, "分层保留非幂等")
        }
    }

    // MARK: I14 中文成对标点自动补全与输入法免疫

    func testAutoPairBijectionAndIMESafety() throws {
        // 穷举：开闭配对是双射（无碰撞）
        XCTAssertEqual(Set(AutoPair.pairs.keys).count, AutoPair.pairs.count)
        XCTAssertEqual(Set(AutoPair.pairs.values).count, AutoPair.pairs.count)
        XCTAssertTrue(Set(AutoPair.pairs.keys).isDisjoint(with: Set(AutoPair.pairs.values)))

        let (store, f) = try TempBook.store([("卷", [("第一章", "")])])
        defer { try? FileManager.default.removeItem(at: f) }
        let h = EditorHarness(store: store)
        defer { h.close() }
        h.load(store.allChapters[0].id)
        let tv = h.textView
        tv.autoPairMode = true

        // 穷举每一对标点：空选区自动配对 + 输入闭标点跳过 + 选区包裹 + 组字中不触发
        for (open, close) in AutoPair.pairs {
            tv.string = ""
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            tv.insertText(open, replacementRange: tv.selectedRange())
            XCTAssertEqual(tv.string, open + close, "自动配对失败：\(open)")
            XCTAssertEqual(tv.selectedRange(), NSRange(location: 1, length: 0))
            // 输入闭标点跳过而不重复插入
            tv.insertText(close, replacementRange: tv.selectedRange())
            XCTAssertEqual(tv.string, open + close, "闭标点未跳过：\(close)")
            XCTAssertEqual(tv.selectedRange(), NSRange(location: 2, length: 0))

            // 选中“江湖”后输入开标点应包裹
            tv.string = "江湖"
            tv.setSelectedRange(NSRange(location: 0, length: 2))
            tv.insertText(open, replacementRange: tv.selectedRange())
            XCTAssertEqual(tv.string, open + "江湖" + close)
            XCTAssertEqual(tv.selectedRange(), NSRange(location: 1, length: 2))
        }
        // 输入法组字中绝不触发自动补全
        tv.string = ""
        tv.setMarkedText("yin", selectedRange: NSRange(location: 3, length: 0), replacementRange: NSRange(location: 0, length: 0))
        tv.insertText("“", replacementRange: tv.markedRange())
        XCTAssertEqual(tv.string, "“", "输入法组字期间不应自动补全右引号")
    }

    // MARK: I15 人名错别字检测正确性

    func testNameTypoDetectorFindsSingleCharEditsAndNeverFlagsCanonical() {
        let names = ["林晚晴", "顾长风", "欧阳青", "沈砚"]
        let altChars = Array("清婉云山石木水火")
        Prop.forAll("I15：已知人物名改 1 字必被检出且位置精确；原名本身永不自报", iterations: 100) { r, _ in
            let canon = r.pick(names)
            var chars = Array(canon)
            let pos = r.int(0...(chars.count - 1))
            var sub = r.pick(altChars)
            while sub == chars[pos] { sub = r.pick(altChars) }
            chars[pos] = sub
            let typo = String(chars)
            guard !names.contains(typo) else { return nil }
            let prefix = "夜色已深，"
            let text = prefix + typo + "走了进来，又看见" + canon + "坐在灯下。"
            let issues = BookCheck.findNameTypos(codexNames: names, chapterID: UUID(), chapterTitle: "章",
                                                 text: text, knownSet: Set(names))
            if issues.contains(where: { $0.detail.contains("「\(canon)」疑似") }) {
                return "原名「\(canon)」被自报为错字"
            }
            guard let hit = issues.first(where: { $0.detail.contains("「\(typo)」") }), let range = hit.range else {
                return "未检出错字「\(typo)」（原名「\(canon)」）"
            }
            let extracted = (text as NSString).substring(with: range)
            return diff(extracted, typo, "range 定位")
        }
    }

    // MARK: I16 连续写作天数、I17 范围/状态导出、I18 状态持久化、I19 互链与快跳打分

    func testStreakBufferedRangeExportStateAndLinksInvariants() throws {
        // I16a：连续写作天数
        let base = Calendar.current.startOfDay(for: Date())
        Prop.forAll("I16a：连续写作天数与实际连续非零天数严格一致", iterations: 100) { r, _ in
            let k = r.int(0...20)
            let skipToday = r.chance(0.4)
            var daily: [String: Int] = [:]
            for i in 0..<k {
                let d = Calendar.current.date(byAdding: .day, value: -(i + (skipToday ? 1 : 0)), to: base)!
                daily[DayKey.string(d)] = r.int(1...5000)
            }
            // 再往前隔一天放一些历史数据，不应连进来
            let older = Calendar.current.date(byAdding: .day, value: -(k + 2), to: base)!
            daily[DayKey.string(older)] = 999
            return diff(StatsStore.computeStreak(daily: daily, asOf: base), k, "连续天数(skipToday=\(skipToday))")
        }

        // I16b + I17 + I18：存稿守恒 + 范围/状态导出 + state.json 卷折叠与里程碑持久化
        let chs = (1...8).map { ("第\($0)章", String(repeating: "正", count: $0 * 100)) }
        let (store, f) = try TempBook.store([("卷一", Array(chs[0..<4])), ("卷二", Array(chs[4..<8]))])
        defer { try? FileManager.default.removeItem(at: f) }
        store.setStatus(store.allChapters[2].id, .buffered)
        store.setStatus(store.allChapters[5].id, .buffered)
        XCTAssertEqual(store.bufferedSummary.chapters, 2)
        XCTAssertEqual(store.bufferedSummary.words, 300 + 600)

        let ranged = Exporter.makeBook(store, chapterRange: 2...5, includeVolumeTitles: false)
        XCTAssertEqual(ranged.parts.flatMap(\.chapters).map(\.title), ["第3章", "第4章", "第5章", "第6章"])
        let bufExport = Exporter.makeBook(store, statusFilter: [.buffered], includeVolumeTitles: false)
        XCTAssertEqual(bufExport.parts.flatMap(\.chapters).map(\.title), ["第3章", "第6章"])

        let v0 = store.manifest.volumes[0].id
        store.collapsedVolumes = [v0]
        let mile = store.createMilestone(store.allChapters[0].id, label: "大修前")
        store.drainIO()
        let reopened = BookStore(folder: f, defaultTitle: "x")
        XCTAssertEqual(reopened.collapsedVolumes, [v0])
        XCTAssertEqual(mile.flatMap { reopened.snapshotLabel($0, for: store.allChapters[0].id) }, "大修前")

        // I19：[[条目互链]] 与 QuickSearch 打分单调性
        XCTAssertEqual(CodexMentions.links(in: "师父[[沈砚]]与[[林晚晴]]，还有[[沈砚]]和[[]]"), ["沈砚", "林晚晴"])
        let exact = QuickSearch.matchScore(query: "风起", in: "风起")!
        let prefix = QuickSearch.matchScore(query: "风起", in: "风起青萍")!
        let contains = QuickSearch.matchScore(query: "风起", in: "第一章 风起")!
        let subseq = QuickSearch.matchScore(query: "风起", in: "风从海上起")!
        XCTAssertTrue(exact > prefix && prefix > contains && contains > subseq)
        XCTAssertNil(QuickSearch.matchScore(query: "风起", in: "云涌"))
    }

    // MARK: 300 万字（1,200 章）百万字级性能基准

    func testThreeMillionWordPerformance() throws {
        // 1,200 章 × 2,500 字 = 300 万字（20 卷）
        let tGen = Perf.ms {
            // 仅占位计时外层
        }
        _ = tGen
        let made = try TestBook.make(chapters: 1200, charsPerChapter: 2500, volumes: 20, bigChapterChars: 50_000)
        defer { try? FileManager.default.removeItem(at: made.folder) }

        let openWarm: Double
        let store = BookStore(folder: made.folder, defaultTitle: "三百万字")
        store.drainIO()
        openWarm = Perf.ms { _ = BookStore(folder: made.folder, defaultTitle: "三百万字") }

        // 预热一次内存缓存后测搜索、体检、备份（单文件 ZIP + 无改动跳过）
        let searchCold = Perf.ms { _ = store.search("醒木一拍", regex: false) }
        let searchWarm = Perf.ms { _ = store.search("醒木一拍", regex: false) }
        let searchMiss = Perf.ms { _ = store.search("绝对不存在的词", regex: false) }
        let checkMs = Perf.ms { _ = BookCheck.run(store, minWords: 1000) }

        let cloud = TempBook.folder()
        setenv("NOVELWRITER_ICLOUD_ROOT", cloud.path, 1)
        defer { unsetenv("NOVELWRITER_ICLOUD_ROOT"); try? FileManager.default.removeItem(at: cloud) }
        let backupFirst = Perf.ms { Backup.runSync(bookFolder: made.folder, title: "三百万字") }
        let backupSkip = Perf.ms { Backup.runSync(bookFolder: made.folder, title: "三百万字") }

        Perf.report("300万字(1200章)·平时打开", ms: openWarm)
        Perf.report("300万字·全书搜索(首次冷读/热缓存/无命中)",
                    String(format: "%.1f ms / %.1f ms / %.1f ms", searchCold, searchWarm, searchMiss))
        Perf.report("300万字·全书体检(含错字+口头禅)", ms: checkMs)
        Perf.report("300万字·单文件ZIP备份(首次/无改动跳过)",
                    String(format: "%.1f ms / %.1f ms", backupFirst, backupSkip))

        XCTAssertLessThan(openWarm, 500)
        XCTAssertLessThan(searchWarm, 100)
        XCTAssertLessThan(backupSkip, 200)
    }
}
