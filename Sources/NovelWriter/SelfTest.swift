import AppKit
import SwiftUI

/// 自检模式：`NovelWriter --selftest`
/// 在临时书库里跑一遍主要流程，截图并写报告，用于 CI 在真 Mac 上验证界面和功能。
/// 环境变量：NOVELWRITER_LIBRARY（书库目录）、NOVELWRITER_SELFTEST_OUT（输出目录）
@MainActor
enum SelfTest {
    static var isActive: Bool { CommandLine.arguments.contains("--selftest") }

    static var outDir: URL {
        let path = ProcessInfo.processInfo.environment["NOVELWRITER_SELFTEST_OUT"] ?? NSTemporaryDirectory() + "novelwriter-selftest"
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private struct Check: Codable {
        var name: String
        var ok: Bool
        var detail: String
    }

    private static var checks: [Check] = []
    private static var timings: [String: Double] = [:]

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        checks.append(Check(name: name, ok: ok, detail: detail))
        NSLog("[selftest] \(ok ? "PASS" : "FAIL") \(name) \(detail)")
    }

    private static func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func ms(_ block: () -> Void) -> Double {
        let t0 = CFAbsoluteTimeGetCurrent()
        block()
        return (CFAbsoluteTimeGetCurrent() - t0) * 1000
    }

    static func run(app: AppModel) async {
        let fm = FileManager.default
        try? fm.removeItem(at: outDir)
        try? fm.createDirectory(at: outDir.appendingPathComponent("screenshots"), withIntermediateDirectories: true)
        try? fm.createDirectory(at: outDir.appendingPathComponent("export"), withIntermediateDirectories: true)
        UserDefaults.standard.set(false, forKey: Pref.backupEnabled)
        UserDefaults.standard.set(EditorTheme.paper.rawValue, forKey: Pref.theme)
        UserDefaults.standard.set(true, forKey: Pref.showInspector)

        await sleep(2)
        NSApp.activate(ignoringOtherApps: true)
        window?.setFrame(NSRect(x: 40, y: 40, width: 1360, height: 860), display: true)
        await sleep(1)

        // 1. 启动
        check("窗口已显示", window != nil)
        check("编辑器已加载", textView != nil)
        await shot("01-启动")

        // 2. 新书、新章、打字
        app.newBook(title: "自检测试书")
        await sleep(1)
        let store = app.store
        check("新书已打开", store.manifest.title == "自检测试书", store.folder.path)
        guard let firstID = store.selectedChapterID, let tv = textView else {
            check("找到第一章和编辑器", false)
            return finish()
        }
        store.rename(firstID, to: "第一章 雨夜")
        store.renamingID = nil
        await sleep(0.5)
        window?.makeFirstResponder(tv)

        let para1 = "雨下了一整夜，青石板路上积着浅浅的水。"
        let para2 = "沈砚推开客栈的门，檐下的灯笼被风吹得摇摇晃晃。"
        var latencies: [Double] = []
        for ch in para1 + "\n" + para2 {
            latencies.append(ms {
                tv.insertText(String(ch), replacementRange: tv.selectedRange())
                tv.displayIfNeeded()
            })
        }
        let sorted = latencies.sorted()
        timings["打字单字平均(ms)"] = latencies.reduce(0, +) / Double(max(1, latencies.count))
        timings["打字单字P95(ms)"] = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        check("打字进入编辑器", tv.string.contains(para2))

        // 3. 输入法组字（标记文本）不被自动保存打断
        tv.setMarkedText("shen yan", selectedRange: NSRange(location: 8, length: 0), replacementRange: tv.selectedRange())
        await sleep(1.6) // 超过自动保存延迟
        check("组字期间标记文本保留", tv.hasMarkedText())
        let diskDuringMarked = store.readChapter(firstID)
        check("组字中的拼音不写盘", !diskDuringMarked.contains("shen yan"))
        tv.insertText("沈砚", replacementRange: tv.markedRange())
        check("组字上屏", !tv.hasMarkedText() && tv.string.hasSuffix("沈砚"))
        await sleep(1.5)
        let saved = store.readChapter(firstID)
        check("自动保存写盘", saved.contains(para1) && saved.hasSuffix("沈砚"), "\(saved.count) 字符")
        check("状态栏显示已保存", store.stats.lastSaved != nil && store.stats.saveError == nil)
        check("本章字数统计", store.stats.currentChapter == WordCounter.count(tv.string), "\(store.stats.currentChapter)")
        await shot("02-打字")

        // 4. 新章节、切换章节
        let secondID = store.addChapter()
        store.renamingID = nil
        await sleep(0.8)
        if let tv2 = textView {
            window?.makeFirstResponder(tv2)
            tv2.insertText("第二章的开头。测试测试。", replacementRange: tv2.selectedRange())
        }
        await sleep(1.2)
        check("第二章写盘", store.readChapter(secondID).contains("第二章的开头"))
        store.selectedChapterID = firstID
        await sleep(0.8)
        check("切回第一章内容正确", textView?.string.contains(para1) == true)
        store.selectedChapterID = secondID
        await sleep(0.8)
        check("切到第二章内容正确", textView?.string.contains("第二章的开头") == true)

        // 5. 卷、设定库
        store.addVolume()
        store.renamingID = nil
        await sleep(0.5)
        check("新建卷", store.manifest.volumes.count == 2)
        store.notes.data.codex.append(CodexEntry(kind: .character, name: "沈砚", detail: "二十出头的说书人，左手有旧伤。"))
        store.notes.data.codex.append(CodexEntry(kind: .foreshadow, name: "客栈门口的灯笼", detail: "第一章出现，后文揭示是暗号。", plantedChapter: firstID))
        store.notes.data.synopses[firstID] = "雨夜，沈砚来到客栈。"
        store.notes.saveNow()
        store.selectedChapterID = firstID
        await sleep(1)
        await shot("03-章节与资料栏")
        var road = CodexEntry(kind: .place, name: "青石板路", detail: "客栈门前的老街。")
        road.aliases = "石板路、老街"
        store.notes.data.codex.append(road)
        UserDefaults.standard.set(0, forKey: Pref.inspectorTab)
        store.notes.revealEntryID = road.id
        await sleep(1.5)
        check("设定库打开指定条目", store.notes.revealEntryID == nil)
        await shot("03b-设定库条目出场")

        // 5b. 自动识别人物：第二章写进几个新人物，设定库里应列出来（沈砚已有条目，不再提示）
        let cast = "\n顾长风推门进来，林晚晴抬起头。“你来了。”林晚晴说。顾长风点点头：“欧阳青的人到了城南。”林晚晴皱眉道：“这么快？”顾长风笑道：“比我们想的快。”沈砚没有说话。"
        store.writeChapter(secondID, store.readChapter(secondID) + cast)
        store.people.activate()
        store.people.refresh()
        await store.people.waitUntilIdle()
        let pendingNames = PeopleScanner.pending(store.people.candidates, codex: store.notes.data.codex,
                                                 ignored: store.notes.data.ignoredNames ?? []).map(\.name)
        check("自动识别人物", pendingNames.contains("顾长风") && pendingNames.contains("林晚晴") && !pendingNames.contains("沈砚"),
              pendingNames.joined(separator: "、"))
        store.people.revealToken += 1
        await sleep(1.2)
        await shot("03c-自动识别人物")

        // 6. 历史版本
        store.flushHandler?()
        store.snapshot(firstID, store.readChapter(firstID) + "（历史版本测试）")
        check("历史版本", !store.snapshots(firstID).isEmpty, "\(store.snapshots(firstID).count) 个")

        // 7. 搜索替换
        let hits = store.search("测试", regex: false)
        check("全书搜索", hits.count >= 2, "\(hits.count) 处")
        let n = store.replaceAll("测试测试", with: "试试", regex: false)
        check("全书替换", n == 1 && store.readChapter(secondID).contains("试试"))
        await sleep(0.5)

        // 8. 回收站
        let third = store.addChapter()
        store.renamingID = nil
        await sleep(0.3)
        store.deleteChapter(third)
        check("删除进回收站", store.trash.contains { $0.chapter.id == third })
        if let item = store.trash.first(where: { $0.chapter.id == third }) { store.restoreFromTrash(item) }
        check("从回收站恢复", store.chapter(third) != nil)
        store.deleteChapter(third)
        store.selectedChapterID = firstID
        await sleep(0.5)

        // 9. 导出
        let book = Exporter.makeBook(store, includeVolumeTitles: true)
        for f in ExportFormat.allCases {
            let url = outDir.appendingPathComponent("export/自检测试书-\(f.rawValue).\(f.ext)")
            var err = ""
            let t = ms { do { try Exporter.export(book, format: f, to: url) } catch { err = "\(error)" } }
            let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            check("导出 \(f.rawValue)", err.isEmpty && size > 0, "\(size) 字节 \(Int(t))ms \(err)")
        }
        let web = (try? String(contentsOf: outDir.appendingPathComponent("export/自检测试书-webTxt.txt"), encoding: .utf8)) ?? ""
        check("网文格式段首全角空格", web.contains("\u{3000}\u{3000}雨下了一整夜"))

        renderPDF(outDir.appendingPathComponent("export/自检测试书-pdf.pdf"), name: "10-PDF导出")

        // 弹窗截图
        app.showSearch = true; await sleep(1.2); await shotSheet("07-全书搜索替换"); app.showSearch = false; await sleep(0.8)
        app.showHistory = true; await sleep(1.2); await shotSheet("08-历史版本"); app.showHistory = false; await sleep(0.8)
        app.showExport = true; await sleep(1.2); await shotSheet("09-导出"); app.showExport = false; await sleep(0.8)
        await shotFormatPanel("11-排版面板-浅色", dark: false)
        await shotFormatPanel("11b-排版面板-深色", dark: true)

        // 10. 主题与专注模式
        UserDefaults.standard.set(EditorTheme.night.rawValue, forKey: Pref.theme)
        await sleep(0.8)
        await shot("04-夜间主题")
        UserDefaults.standard.set(EditorTheme.paper.rawValue, forKey: Pref.theme)
        app.toggleFocus()
        await sleep(2.5)
        await shot("05-专注模式")
        app.toggleFocus()
        await sleep(2.5)

        // 真实备份流程（自检时 iCloud 根目录指向临时目录）
        if ProcessInfo.processInfo.environment["NOVELWRITER_ICLOUD_ROOT"] != nil {
            store.flushHandler?()
            Backup.runSync(bookFolder: store.folder, title: store.manifest.title)
            let day = Backup.backupRoot.appendingPathComponent(store.manifest.title).appendingPathComponent(DayKey.string())
            let hasBook = fm.fileExists(atPath: day.appendingPathComponent("book.json").path)
            let hasChapters = ((try? fm.contentsOfDirectory(atPath: day.appendingPathComponent("chapters").path)) ?? []).count >= 2
            let noHistory = !fm.fileExists(atPath: day.appendingPathComponent("history").path)
            check("备份到 iCloud 目录（不含历史版本）", hasBook && hasChapters && noHistory, day.path)
        }

        // 备份与恢复：备份到临时目录的流程用 copyBookIntoLibrary 验证
        let fakeBackup = outDir.appendingPathComponent("backup-sim/自检测试书/2026-12-05", isDirectory: true)
        try? fm.createDirectory(at: fakeBackup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: store.folder, to: fakeBackup)
        if let restored = try? AppModel.copyBookIntoLibrary(fakeBackup) {
            let chapterFiles = (try? fm.contentsOfDirectory(atPath: restored.appendingPathComponent("chapters").path)) ?? []
            check("从备份恢复成新书", restored.lastPathComponent.contains("恢复") && !chapterFiles.isEmpty, restored.lastPathComponent)
            try? fm.removeItem(at: outDir.appendingPathComponent("backup-sim"))
        } else {
            check("从备份恢复成新书", false)
        }

        // 11. 大书性能：50 万字
        await perf(app: app)
        await shot("06-五十万字书")

        finish()
    }

    // MARK: 性能

    private static func perf(app: AppModel) async {
        let folder = AppModel.libraryRoot.appendingPathComponent("五十万字测试书", isDirectory: true)
        let fm = FileManager.default
        try? fm.removeItem(at: folder)
        try? fm.createDirectory(at: folder.appendingPathComponent("chapters"), withIntermediateDirectories: true)
        let sentence = "夜色渐深，长街上只剩下打更人的梆子声，一声一声敲在青石板上。"
        var volumes: [Volume] = []
        for v in 0..<5 {
            var vol = Volume(title: "第" + ChineseNumber.from(v + 1) + "卷")
            for c in 0..<40 {
                let ch = ChapterMeta(title: "第" + ChineseNumber.from(v * 40 + c + 1) + "章")
                var text = ""
                for p in 0..<50 {
                    text += String(repeating: sentence, count: 1 + (p % 3)) + "\n"
                }
                try? Data(text.utf8).write(to: folder.appendingPathComponent("chapters/\(ch.id.uuidString).txt"))
                vol.chapters.append(ch)
            }
            volumes.append(vol)
        }
        let manifest = BookManifest(title: "五十万字测试书", volumes: volumes)
        try? JSONEncoder.app.encode(manifest).write(to: folder.appendingPathComponent("book.json"))
        app.books = AppModel.listBooks()

        let t0 = CFAbsoluteTimeGetCurrent()
        app.open(folder)
        await sleep(0.05)
        timings["打开50万字书(首次，含统计)(ms)"] = (CFAbsoluteTimeGetCurrent() - t0) * 1000
        await sleep(1.5)
        let store = app.store
        check("大书字数", store.stats.total > 400_000, "\(store.stats.total) 字")

        let chapters = store.allChapters
        var switches: [Double] = []
        for i in stride(from: 0, to: min(chapters.count, 40), by: 4) {
            let t = CFAbsoluteTimeGetCurrent()
            store.selectedChapterID = chapters[i].id
            await Task.yield()
            textView?.displayIfNeeded()
            switches.append((CFAbsoluteTimeGetCurrent() - t) * 1000)
            await sleep(0.15)
        }
        timings["切章平均(ms)"] = switches.reduce(0, +) / Double(max(1, switches.count))
        timings["切章最慢(ms)"] = switches.max() ?? 0

        if let tv = textView {
            window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: (tv.string as NSString).length, length: 0))
            var lat: [Double] = []
            for ch in "大书里继续打字测试一二三四五六七八九十" {
                lat.append(ms { tv.insertText(String(ch), replacementRange: tv.selectedRange()); tv.displayIfNeeded() })
            }
            timings["大书打字单字最慢(ms)"] = lat.max() ?? 0
            if let scroll = tv.enclosingScrollView, let lm = tv.layoutManager, let tc = tv.textContainer {
                lm.ensureLayout(for: tc)
                let used = lm.usedRect(for: tc)
                let right = used.maxX + tv.textContainerOrigin.x
                check("正文不超出可见宽度", tv.frame.width <= scroll.contentSize.width + 1 && right <= scroll.contentSize.width + 1,
                      "视图 \(Int(tv.frame.width)) / 可见 \(Int(scroll.contentSize.width)) / 文字右缘 \(Int(right))")
            }
        }
        timings["全书搜索(ms)"] = ms { _ = store.search("打更人", regex: false) }
        let hits = store.search("梆子", regex: false, limit: 100_000)
        check("大书搜索命中", hits.count > 1000, "\(hits.count) 处")

        let t1 = CFAbsoluteTimeGetCurrent()
        let book = Exporter.makeBook(store, includeVolumeTitles: true)
        try? Exporter.export(book, format: .epub, to: outDir.appendingPathComponent("export/五十万字.epub"))
        timings["导出50万字EPUB(ms)"] = (CFAbsoluteTimeGetCurrent() - t1) * 1000

        let t2 = CFAbsoluteTimeGetCurrent()
        app.open(folder.deletingLastPathComponent().appendingPathComponent("自检测试书"))
        app.open(folder)
        timings["再次打开50万字书(ms)"] = (CFAbsoluteTimeGetCurrent() - t2) * 1000 / 2
        await sleep(1)
    }

    // MARK: 辅助

    private static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && findTextView(in: $0.contentView) != nil }
            ?? NSApp.windows.first { $0.isVisible && $0.contentView != nil && !($0 is NSPanel) }
    }

    private static var textView: NovelTextView? {
        for w in NSApp.windows { if let tv = findTextView(in: w.contentView) { return tv } }
        return nil
    }

    private static func findTextView(in view: NSView?) -> NovelTextView? {
        guard let view else { return nil }
        if let tv = view as? NovelTextView { return tv }
        for sub in view.subviews { if let tv = findTextView(in: sub) { return tv } }
        return nil
    }

    private static func shot(_ name: String) async {
        await sleep(0.3)
        guard let w = window, let view = w.contentView?.superview ?? w.contentView else { return }
        view.layoutSubtreeIfNeeded()
        savePNG(view, name)
    }

    private static func savePNG(_ view: NSView, _ name: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: outDir.appendingPathComponent("screenshots/\(name).png"))
    }

    private static func shotSheet(_ name: String) async {
        guard let sheet = window?.attachedSheet, let view = sheet.contentView?.superview ?? sheet.contentView else {
            check("弹窗 \(name)", false, "没有弹出")
            return
        }
        check("弹窗 \(name)", true)
        savePNG(view, name)
    }

    /// 排版弹窗：按工具栏弹窗的同样宽度单独放进一个小窗截图，并核对内容宽度放得下（不截断分段控件）
    private static func shotFormatPanel(_ name: String, dark: Bool) async {
        let natural = NSHostingView(rootView: FormatControls().padding(16).fixedSize())
        let need = natural.fittingSize.width
        check("排版面板放得下 \(dark ? "深色" : "浅色")", need <= FormatControls.panelWidth + 0.5,
              "内容需要 \(Int(need)) / 弹窗 \(Int(FormatControls.panelWidth))")

        // cacheDisplay 不画窗口底色，要自己铺一层，否则深色截图是透明底上的白字
        let host = NSHostingView(rootView: FormatControls().padding(16).frame(width: FormatControls.panelWidth)
            .background(Color(nsColor: .windowBackgroundColor)))
        let size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(x: 60, y: 60, width: size.width, height: size.height),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        panel.backgroundColor = .windowBackgroundColor
        panel.contentView = host
        panel.orderFrontRegardless()
        await sleep(0.8)
        host.layoutSubtreeIfNeeded()
        if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: outDir.appendingPathComponent("screenshots/\(name).png"))
            }
        }
        panel.orderOut(nil)
    }

    /// 把 PDF 第一页渲染成 PNG，检查排版和页脚
    private static func renderPDF(_ url: URL, name: String) {
        guard let data = try? Data(contentsOf: url), let rep = NSPDFImageRep(data: data) else {
            check("PDF 可读", false); return
        }
        check("PDF 可读、按章分页", rep.pageCount >= 4, "\(rep.pageCount) 页")
        rep.currentPage = min(1, rep.pageCount - 1)
        let size = NSSize(width: rep.bounds.width * 1.5, height: rep.bounds.height * 1.5)
        guard let bmp = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        rep.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        if let png = bmp.representation(using: .png, properties: [:]) {
            try? png.write(to: outDir.appendingPathComponent("screenshots/\(name).png"))
        }
    }

    private static func finish() {
        let failed = checks.filter { !$0.ok }
        var md = "# 自检报告\n\n"
        md += failed.isEmpty ? "**全部通过**（\(checks.count) 项）\n\n" : "**\(failed.count) 项失败** / 共 \(checks.count) 项\n\n"
        md += "| 检查 | 结果 | 说明 |\n|---|---|---|\n"
        for c in checks { md += "| \(c.name) | \(c.ok ? "✅" : "❌") | \(c.detail.replacingOccurrences(of: "|", with: "/")) |\n" }
        md += "\n## 耗时\n\n| 项目 | 数值 |\n|---|---|\n"
        for (k, v) in timings.sorted(by: { $0.key < $1.key }) { md += "| \(k) | \(String(format: "%.1f", v)) |\n" }
        try? Data(md.utf8).write(to: outDir.appendingPathComponent("report.md"))
        let json: [String: Any] = ["passed": failed.isEmpty, "checks": checks.map { ["name": $0.name, "ok": $0.ok, "detail": $0.detail] }, "timings": timings]
        if let d = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: outDir.appendingPathComponent("report.json"))
        }
        NSLog("[selftest] done, \(failed.count) failed")
        exit(failed.isEmpty ? 0 : 1)
    }
}
