import AppKit
import SwiftUI

/// 自检模式：`NovelWriter --selftest`（CI 真机验证界面、功能、截图与 50 万字性能）
@MainActor
enum SelfTest {
    static var isActive: Bool { CommandLine.arguments.contains("--selftest") }
    static var outDir: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["NOVELWRITER_SELFTEST_OUT"] ?? NSTemporaryDirectory() + "novelwriter-selftest", isDirectory: true) }

    private struct Check: Codable { var name: String; var ok: Bool; var detail: String }
    private static var checks: [Check] = [], timings: [String: Double] = [:]

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        checks.append(Check(name: name, ok: ok, detail: detail)); NSLog("[selftest] \(ok ? "PASS" : "FAIL") \(name) \(detail)")
    }
    private static func sleep(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
    private static func ms(_ b: () -> Void) -> Double { let t = CFAbsoluteTimeGetCurrent(); b(); return (CFAbsoluteTimeGetCurrent() - t) * 1000 }

    static func run(app: AppModel) async {
        let fm = FileManager.default
        try? fm.removeItem(at: outDir)
        for sub in ["screenshots", "export"] { try? fm.createDirectory(at: outDir.appendingPathComponent(sub), withIntermediateDirectories: true) }
        UserDefaults.standard.set(false, forKey: Pref.backupEnabled)
        UserDefaults.standard.set(EditorTheme.paper.rawValue, forKey: Pref.theme)
        UserDefaults.standard.set(true, forKey: Pref.showInspector)

        await sleep(2); NSApp.activate(ignoringOtherApps: true)
        window?.setFrame(NSRect(x: 40, y: 40, width: 1360, height: 860), display: true); await sleep(1)
        check("窗口已显示", window != nil); check("编辑器已加载", textView != nil); await shot("01-启动")

        app.newBook(title: "自检测试书"); await sleep(1)
        let store = app.store; check("新书已打开", store.manifest.title == "自检测试书", store.folder.path)
        guard let firstID = store.selectedChapterID, let tv = textView else { check("找到第一章和编辑器", false); return finish() }
        store.rename(firstID, to: "第一章 雨夜"); store.renamingID = nil; await sleep(0.5); window?.makeFirstResponder(tv)

        let para1 = "雨下了一整夜，青石板路上积着浅浅的水。", para2 = "沈砚推开客栈的门，檐下的灯笼被风吹得摇摇晃晃。"
        var lats: [Double] = []
        for ch in para1 + "\n" + para2 { lats.append(ms { tv.insertText(String(ch), replacementRange: tv.selectedRange()); tv.displayIfNeeded() }) }
        let sorted = lats.sorted()
        timings["打字单字平均(ms)"] = lats.reduce(0, +) / Double(max(1, lats.count))
        timings["打字单字P95(ms)"] = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        check("打字进入编辑器", tv.string.contains(para2))

        tv.setMarkedText("shen yan", selectedRange: NSRange(location: 8, length: 0), replacementRange: tv.selectedRange()); await sleep(1.6)
        check("组字期间标记文本保留", tv.hasMarkedText())
        check("组字中的拼音不写盘", !store.readChapter(firstID).contains("shen yan"))
        tv.insertText("沈砚", replacementRange: tv.markedRange())
        check("组字上屏", !tv.hasMarkedText() && tv.string.hasSuffix("沈砚")); await sleep(1.5)
        let saved = store.readChapter(firstID)
        check("自动保存写盘", saved.contains(para1) && saved.hasSuffix("沈砚"), "\(saved.count) 字符")
        check("状态栏显示已保存", store.stats.lastSaved != nil && store.stats.saveError == nil)
        check("本章字数统计", store.stats.currentChapter == WordCounter.count(tv.string), "\(store.stats.currentChapter)")
        await shot("02-打字")

        let secondID = store.addChapter(); store.renamingID = nil; await sleep(0.8)
        if let tv2 = textView { window?.makeFirstResponder(tv2); tv2.insertText("第二章的开头。测试测试。", replacementRange: tv2.selectedRange()) }
        await sleep(1.2); check("第二章写盘", store.readChapter(secondID).contains("第二章的开头"))
        store.selectedChapterID = firstID; await sleep(0.8); check("切回第一章内容正确", textView?.string.contains(para1) == true)
        store.selectedChapterID = secondID; await sleep(0.8); check("切到第二章内容正确", textView?.string.contains("第二章的开头") == true)

        store.addVolume(); store.renamingID = nil; await sleep(0.5); check("新建卷", store.manifest.volumes.count == 2)
        store.notes.data.codex.append(CodexEntry(kind: .character, name: "沈砚", detail: "二十出头的说书人，左手有旧伤。"))
        store.notes.data.codex.append(CodexEntry(kind: .foreshadow, name: "客栈门口的灯笼", detail: "第一章出现，后文揭示是暗号。", plantedChapter: firstID))
        store.notes.data.synopses[firstID] = "雨夜，沈砚来到客栈。"; store.notes.saveNow()
        UserDefaults.standard.set(4, forKey: Pref.inspectorTab)
        store.selectedChapterID = firstID; await sleep(1); await shot("03-章节与资料栏")
        let fq = QuickSearch.items(query: "灯笼", store: store, books: [], scope: .foreshadow)
        check("⌘P 找到伏笔", fq.first?.title == "客栈门口的灯笼" && fq.first?.subtitle.contains("埋于") == true, fq.first.map { "\($0.title)（\($0.subtitle)）" } ?? "无")
        let fb = QuickSearch.bodyItems(store.search("青石板", regex: false, limit: QuickSearch.bodyLimit))
        check("⌘P 搜到正文", fb.first?.subtitle.contains("第一章") == true, fb.first?.title ?? "无")
        let brief = ChapterBrief.scan(text: store.readChapter(firstID), codex: store.notes.data.codex, chapterID: firstID)
        check("资料栏本章页", brief.people.first?.entry.name == "沈砚" && brief.foreshadows.first?.role == .planted,
              "人物 \(brief.people.map { "\($0.entry.name)×\($0.count)" }.joined(separator: "、"))；伏笔 \(brief.foreshadows.map { "\($0.entry.name)·\($0.role.label)" }.joined(separator: "、"))")
        var road = CodexEntry(kind: .place, name: "青石板路", detail: "客栈门前的老街。"); road.aliases = "石板路、老街"
        store.notes.data.codex.append(road); UserDefaults.standard.set(0, forKey: Pref.inspectorTab); store.notes.revealEntryID = road.id
        await sleep(1.5); check("设定库打开指定条目", store.notes.revealEntryID == nil); await shot("03b-设定库条目出场")

        store.writeChapter(secondID, store.readChapter(secondID) + "\n顾长风推门进来，林晚晴抬起头。“你来了。”林晚晴说。顾长风点点头：“欧阳青的人到了城南。”林晚晴皱眉道：“这么快？”顾长风笑道：“比我们想的快。”沈砚没有说话。")
        store.people.activate(); store.people.refresh(); await store.people.waitUntilIdle()
        let pNames = PeopleScanner.pending(store.people.candidates, codex: store.notes.data.codex, ignored: store.notes.data.ignoredNames ?? []).map(\.name)
        check("自动识别人物", pNames.contains("顾长风") && pNames.contains("林晚晴") && !pNames.contains("沈砚"), pNames.joined(separator: "、"))
        store.people.revealToken += 1; await sleep(1.2); await shot("03c-自动识别人物")

        store.flushHandler?(); store.snapshot(firstID, store.readChapter(firstID) + "（历史版本测试）")
        check("历史版本", !store.snapshots(firstID).isEmpty, "\(store.snapshots(firstID).count) 个")
        let hits = store.search("测试", regex: false); check("全书搜索", hits.count >= 2, "\(hits.count) 处")
        check("全书替换", store.replaceAll("测试测试", with: "试试", regex: false) == 1 && store.readChapter(secondID).contains("试试")); await sleep(0.5)

        let third = store.addChapter(); store.renamingID = nil; await sleep(0.3)
        store.deleteChapter(third); check("删除进回收站", store.trash.contains { $0.chapter.id == third })
        if let item = store.trash.first(where: { $0.chapter.id == third }) { store.restoreFromTrash(item) }
        check("从回收站恢复", store.chapter(third) != nil)
        store.deleteChapter(third); store.selectedChapterID = firstID; await sleep(0.5)

        let book = Exporter.makeBook(store, includeVolumeTitles: true)
        for f in ExportFormat.allCases {
            let url = outDir.appendingPathComponent("export/自检测试书-\(f.rawValue).\(f.ext)"); var err = ""
            let t = ms { do { try Exporter.export(book, format: f, to: url) } catch { err = "\(error)" } }
            let sz = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            check("导出 \(f.rawValue)", err.isEmpty && sz > 0, "\(sz) 字节 \(Int(t))ms \(err)")
        }
        let web = (try? String(contentsOf: outDir.appendingPathComponent("export/自检测试书-webTxt.txt"), encoding: .utf8)) ?? ""
        check("网文格式段首全角空格", web.contains("\u{3000}\u{3000}雨下了一整夜"))
        renderPDF(outDir.appendingPathComponent("export/自检测试书-pdf.pdf"), name: "10-PDF导出")

        app.activeSheet = .search; await sleep(1.2); await shotSheet("07-全书搜索替换"); app.activeSheet = nil; await sleep(0.8)
        app.activeSheet = .history; await sleep(1.2); await shotSheet("08-历史版本"); app.activeSheet = nil; await sleep(0.8)
        app.activeSheet = .export; await sleep(1.2); await shotSheet("09-导出"); app.activeSheet = nil; await sleep(0.8)
        app.activeSheet = .quickSwitcher; await sleep(1.2); await shotSheet("12-快速跳转"); app.activeSheet = nil; await sleep(0.8)
        await shotFormatPanel("11-排版面板-浅色", dark: false); await shotFormatPanel("11b-排版面板-深色", dark: true)

        UserDefaults.standard.set(EditorTheme.night.rawValue, forKey: Pref.theme); await sleep(2.5); await shot("04-夜间主题")
        UserDefaults.standard.set(EditorTheme.paper.rawValue, forKey: Pref.theme)
        app.toggleFocus(); await sleep(2.5); await shot("05-专注模式"); app.toggleFocus(); await sleep(2.5)

        if ProcessInfo.processInfo.environment["NOVELWRITER_ICLOUD_ROOT"] != nil {
            store.flushHandler?()
            let u = Backup.runSync(bookFolder: store.folder, title: store.manifest.title, force: true)
            let ok = u.flatMap { try? Data(contentsOf: $0) }.flatMap { try? ZipReader($0) }.map { zr in
                zr.entries["book.json"] != nil && zr.entries.keys.filter { $0.hasPrefix("chapters/") }.count >= 2 && !zr.entries.keys.contains { $0.hasPrefix("history/") }
            } ?? false
            check("备份到 iCloud 单文件 ZIP（不含历史版本）", ok, u?.path ?? "nil")
        }

        let fakeZip = outDir.appendingPathComponent("backup-sim/自检测试书/2026-12-05.zip")
        try? fm.createDirectory(at: fakeZip.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let packed = try? Backup.packFolder(store.folder), (try? packed.write(to: fakeZip)) != nil, let restored = try? AppModel.copyBookIntoLibrary(fakeZip) {
            let cf = (try? fm.contentsOfDirectory(atPath: restored.appendingPathComponent("chapters").path)) ?? []
            check("从 ZIP 备份恢复成新书", restored.lastPathComponent.contains("恢复") && !cf.isEmpty, restored.lastPathComponent)
            try? fm.removeItem(at: outDir.appendingPathComponent("backup-sim"))
        } else { check("从 ZIP 备份恢复成新书", false) }

        await perf(app: app); await shot("06-五十万字书"); finish()
    }

    private static func perf(app: AppModel) async {
        let folder = AppModel.libraryRoot.appendingPathComponent("五十万字测试书", isDirectory: true), fm = FileManager.default
        try? fm.removeItem(at: folder); try? fm.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
        let sent = "夜色渐深，长街上只剩下打更人的梆子声，一声一声敲在青石板上。"
        let body = (0..<50).map { String(repeating: sent, count: 1 + ($0 % 3)) }.joined(separator: "\n")
        let bodyData = Data(body.utf8)
        let volumes: [Volume] = (0..<5).map { v in
            Volume(title: "第" + ChineseNumber.from(v + 1) + "卷", chapters: (0..<40).map { c in
                let ch = ChapterMeta(title: "第" + ChineseNumber.from(v * 40 + c + 1) + "章")
                try? bodyData.write(to: folder.appendingPathComponent("chapters/\(ch.id.uuidString).txt"))
                return ch
            })
        }
        JSONIO.save(BookManifest(title: "五十万字测试书", volumes: volumes), to: folder.appendingPathComponent("book.json"))
        app.books = AppModel.listBooks()

        let t0 = CFAbsoluteTimeGetCurrent(); app.open(folder); await sleep(0.05)
        timings["打开50万字书(首次，含统计)(ms)"] = (CFAbsoluteTimeGetCurrent() - t0) * 1000; await sleep(1.5)
        let store = app.store; check("大书字数", store.stats.total > 400_000, "\(store.stats.total) 字")

        let chapters = store.allChapters; var switches: [Double] = []
        for i in stride(from: 0, to: min(chapters.count, 40), by: 4) {
            let t = CFAbsoluteTimeGetCurrent(); store.selectedChapterID = chapters[i].id; await Task.yield(); textView?.displayIfNeeded()
            switches.append((CFAbsoluteTimeGetCurrent() - t) * 1000); await sleep(0.15)
        }
        timings["切章平均(ms)"] = switches.reduce(0, +) / Double(max(1, switches.count)); timings["切章最慢(ms)"] = switches.max() ?? 0
        if let tv = textView {
            window?.makeFirstResponder(tv); tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            let lat = "大书里继续打字测试一二三四五六七八九十".map { ch in ms { tv.insertText(String(ch), replacementRange: tv.selectedRange()); tv.displayIfNeeded() } }
            timings["大书打字单字最慢(ms)"] = lat.max() ?? 0
            if let sc = tv.enclosingScrollView, let lm = tv.layoutManager, let tc = tv.textContainer {
                lm.ensureLayout(for: tc); let right = lm.usedRect(for: tc).maxX + tv.textContainerOrigin.x
                check("正文不超出可见宽度", tv.frame.width <= sc.contentSize.width + 1 && right <= sc.contentSize.width + 1, "\(Int(tv.frame.width))/\(Int(sc.contentSize.width))")
            }
        }
        timings["全书搜索(ms)"] = ms { _ = store.search("打更人", regex: false) }
        var quick: [QuickItem] = []
        timings["⌘P 章节设定伏笔列表(ms)"] = ms { quick = QuickSearch.items(query: "第一百", store: store, books: []) }
        var quickBody: [BookStore.SearchHit] = []
        timings["⌘P 正文搜索前30处·高频词(ms)"] = ms { quickBody = store.search("梆子", regex: false, limit: QuickSearch.bodyLimit) }
        timings["⌘P 正文搜索·无命中扫全书(ms)"] = ms { _ = store.search("不存在的句子", regex: false, limit: QuickSearch.bodyLimit) }
        check("⌘P 大书正文搜索限条数", quickBody.count == QuickSearch.bodyLimit && !quick.isEmpty, "\(quickBody.count) 处，列表 \(quick.count) 条")
        let hits = store.search("梆子", regex: false, limit: 100_000); check("大书搜索命中", hits.count > 1000, "\(hits.count) 处")
        timings["导出50万字EPUB(ms)"] = ms { try? Exporter.export(Exporter.makeBook(store, includeVolumeTitles: true), format: .epub, to: outDir.appendingPathComponent("export/五十万字.epub")) }
        let t2 = CFAbsoluteTimeGetCurrent()
        app.open(folder.deletingLastPathComponent().appendingPathComponent("自检测试书")); app.open(folder)
        timings["再次打开50万字书(ms)"] = (CFAbsoluteTimeGetCurrent() - t2) * 1000 / 2; await sleep(1)
    }

    private static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && AppModel.findTextView(in: $0.contentView) != nil } ?? NSApp.windows.first { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }
    }
    private static var textView: NovelTextView? { NSApp.windows.compactMap { AppModel.findTextView(in: $0.contentView) }.first }

    private static func shot(_ name: String) async {
        await sleep(0.3); guard let v = window?.contentView?.superview ?? window?.contentView else { return }
        v.layoutSubtreeIfNeeded()
        // 先用系统截屏拍真实合成后的窗口（Liquid Glass 侧栏、浮层只有这样才拍得到），不行再退回视图自绘
        if let w = window, captureWindow(w, name) { return }
        savePNG(v, name)
    }
    private static func captureWindow(_ w: NSWindow, _ name: String) -> Bool {
        let url = outDir.appendingPathComponent("screenshots/\(name).png")
        try? FileManager.default.removeItem(at: url)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-o", "-l\(w.windowNumber)", url.path]
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        return p.terminationStatus == 0 && size > 20_000
    }
    private static func savePNG(_ view: NSView, _ name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent("screenshots/\(name).png"))
    }
    private static func shotSheet(_ name: String) async {
        guard let v = window?.attachedSheet?.contentView?.superview ?? window?.attachedSheet?.contentView else { check("弹窗 \(name)", false, "没有弹出"); return }
        check("弹窗 \(name)", true); savePNG(v, name)
    }
    private static func shotFormatPanel(_ name: String, dark: Bool) async {
        let need = NSHostingView(rootView: FormatControls().padding(16).fixedSize()).fittingSize.width
        check("排版面板放得下 \(dark ? "深色" : "浅色")", need <= FormatControls.panelWidth + 0.5, "\(Int(need))/\(Int(FormatControls.panelWidth))")
        let host = NSHostingView(rootView: FormatControls().padding(16).frame(width: FormatControls.panelWidth).background(Color(nsColor: .windowBackgroundColor)))
        let panel = NSPanel(contentRect: NSRect(origin: NSPoint(x: 60, y: 60), size: host.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua); panel.backgroundColor = .windowBackgroundColor; panel.contentView = host
        panel.orderFrontRegardless(); await sleep(0.8); host.layoutSubtreeIfNeeded(); savePNG(host, name); panel.orderOut(nil)
    }
    private static func renderPDF(_ url: URL, name: String) {
        guard let d = try? Data(contentsOf: url), let rep = NSPDFImageRep(data: d) else { check("PDF 可读", false); return }
        check("PDF 可读、按章分页", rep.pageCount >= 4, "\(rep.pageCount) 页"); rep.currentPage = min(1, rep.pageCount - 1)
        let sz = NSSize(width: rep.bounds.width * 1.5, height: rep.bounds.height * 1.5)
        guard let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(sz.width), pixelsHigh: Int(sz.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
        NSColor.white.setFill(); NSRect(origin: .zero, size: sz).fill(); rep.draw(in: NSRect(origin: .zero, size: sz))
        NSGraphicsContext.restoreGraphicsState()
        try? bmp.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent("screenshots/\(name).png"))
    }
    private static func finish() {
        let failed = checks.filter { !$0.ok }
        var md = "# 自检报告\n\n" + (failed.isEmpty ? "**全部通过**（\(checks.count) 项）\n\n" : "**\(failed.count) 项失败** / 共 \(checks.count) 项\n\n")
        md += "| 检查 | 结果 | 说明 |\n|---|---|---|\n" + checks.map { "| \($0.name) | \($0.ok ? "✅" : "❌") | \($0.detail.replacingOccurrences(of: "|", with: "/")) |" }.joined(separator: "\n")
        md += "\n\n## 耗时\n\n| 项目 | 数值 |\n|---|---|\n" + timings.sorted { $0.key < $1.key }.map { "| \($0.key) | \(String(format: "%.1f", $0.value)) |" }.joined(separator: "\n") + "\n"
        try? Data(md.utf8).write(to: outDir.appendingPathComponent("report.md"))
        let json: [String: Any] = ["passed": failed.isEmpty, "checks": checks.map { ["name": $0.name, "ok": $0.ok, "detail": $0.detail] }, "timings": timings]
        if let d = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) { try? d.write(to: outDir.appendingPathComponent("report.json")) }
        NSLog("[selftest] done, \(failed.count) failed"); exit(failed.isEmpty ? 0 : 1)
    }
}

/// 冷启动实测：`NovelWriter --launch-probe`。从进程创建（内核记录的启动时刻）到当前书的正文画进窗口，
/// 再在这一章末尾打 40 个字量每键延迟，结果追加到 NOVELWRITER_SELFTEST_OUT/launch.md 后退出。
/// CI 在自检之后用 50 万字测试书跑三次（自检最后打开的就是这本书）。
@MainActor
enum LaunchProbe {
    static var isActive: Bool { CommandLine.arguments.contains("--launch-probe") }

    static func processStart() -> Date? {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0 else { return nil }
        let tv = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000)
    }

    static func run(app: AppModel) {
        let start = processStart() ?? Date(), deadline = Date().addingTimeInterval(30)
        func poll() {
            let tv = NSApp.windows.lazy.filter { $0.isVisible }.compactMap { AppModel.findTextView(in: $0.contentView) }.first
            guard let tv, tv.window != nil, !tv.string.isEmpty else {
                if Date() > deadline { write("| 超时 | 30 秒内正文没出现 | | | |"); exit(1) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.004, execute: poll); return
            }
            tv.window?.displayIfNeeded()
            let launchMs = Date().timeIntervalSince(start) * 1000
            // 正文出现后再给主循环一点时间把剩下的首屏工作做完，再量打字
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                tv.window?.makeFirstResponder(tv)
                tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
                var lat: [Double] = []
                for ch in "冷启动之后马上接着往下写，看看每个字上屏要多久。一二三四五六七八九十" {
                    let t = CFAbsoluteTimeGetCurrent()
                    tv.insertText(String(ch), replacementRange: tv.selectedRange()); tv.displayIfNeeded()
                    lat.append((CFAbsoluteTimeGetCurrent() - t) * 1000)
                }
                tv.undoManager?.removeAllActions()
                let s = lat.sorted(), p95 = s[min(s.count - 1, Int(Double(s.count) * 0.95))]
                write(String(format: "| %.0f ms | %@ 字 | %.2f ms | %.2f ms | %.2f ms |", launchMs,
                             app.store.stats.total.formatted(), lat.reduce(0, +) / Double(lat.count), p95, s.last ?? 0))
                exit(0)
            }
        }
        poll()
    }

    private static func write(_ row: String) {
        let dir = SelfTest.outDir, url = dir.appendingPathComponent("launch.md")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? (old + row + "\n").write(to: url, atomically: true, encoding: .utf8)
        NSLog("[launch-probe] \(row)")
    }
}
