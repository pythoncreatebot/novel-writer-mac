import AppKit
import SwiftUI

/// 首次启动的欢迎页：三种开始方式 + 常用快捷键。帮助菜单里可以再次打开。
struct WelcomeSheet: View {
    @ObservedObject var app: AppModel
    @Environment(\.dismiss) private var dismiss

    private let shortcuts: [(String, String)] = [
        ("⌘N", "新建章节"), ("⇧⌘N", "新建卷"),
        ("⌘P", "快速跳转（章/设定/书）"), ("⌘J", "跳到最新一章"),
        ("⌥⌘↑ / ⌥⌘↓", "上一章 / 下一章"), ("⇧⌘F", "全书搜索替换"),
        ("⌥⌘\\", "参考章节分屏对照"), ("⌥⌘R", "从光标处朗读校对"),
        ("⌥⌘G", "人物与势力关系图"), ("⌃⌘1–4", "资料栏：设定/大纲/关系图/统计"),
        ("⇧⌘↩", "专注模式"), ("⌥⌘T", "打字机滚动"),
        ("⌥⌘0", "显示/隐藏资料栏"), ("⌥⌘Y", "本章历史版本"),
        ("⌥⌘K", "在光标处拆分本章"), ("⇧⌘I", "导入书稿"),
        ("⇧⌘E", "导出"), ("⌥⇧⌘C", "复制本章（网文格式）"),
        ("⌥⌘L", "排版整理"), ("⌥⌘B", "书稿体检"),
        ("⌘,", "设置（字体、背景、目标）"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("欢迎使用小说写作").font(.title2.bold())
                    Text("书稿自动保存在“文稿/小说写作”里，一章一个文件，并定时备份到 iCloud 云盘。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                choice("square.and.arrow.down", "导入已有书稿", "TXT、Word、RTF，或一章一个文件的文件夹，自动分章") {
                    dismiss()
                    DispatchQueue.main.async { app.showImport = true }
                }
                choice("book", "看看示例书", "一本讲功能的小书，边看边试，可随时删掉") {
                    dismiss()
                    DispatchQueue.main.async { app.openSampleBook() }
                }
                choice("square.and.pencil", "直接开始写", "从“第一章”开始，章节列表在左边") {
                    dismiss()
                }
            }
            Divider()
            Text("常用快捷键").font(.headline)
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
                ForEach(shortcuts, id: \.1) { s in
                    HStack(spacing: 8) {
                        Text(s.0).font(.callout.monospaced()).frame(width: 96, alignment: .leading)
                        Text(s.1).font(.callout)
                    }
                }
            }
            HStack {
                Text("这个页面可以从“帮助 → 欢迎与快捷键”再次打开。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("开始") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
    }

    private func choice(_ icon: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(Color.accentColor)
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title + "。" + detail)
    }
}

// MARK: - 示例书

enum SampleBook {
    static let title = "示例：小说写作使用说明"

    static var book: ImportedBook {
        ImportedBook(title: title, volumes: [
            .init(title: "第一卷 上手", chapters: [
                .init(title: "第一章 章节和卷", text: """
                左边是章节列表，这是整本书的骨架。按 ⌘N 在当前章后面新建一章，⇧⌘N 新建一卷。
                拖动章节可以调整顺序，也能拖到别的卷里。双击卷名或右键章节可以重命名。
                章名后面的灰色数字是这一章的字数，卷名旁边是这一卷的章数和字数。
                删除的章节会进回收站（章节菜单 → 回收站），随时可以恢复。
                """),
                .init(title: "第二章 写作和保存", text: """
                正文不用手动保存：停笔一会儿、切换章节、切到别的应用、退出时都会自动写盘。
                持续写作时每十分钟留一个历史版本，章节菜单 → 本章历史版本（⌥⌘Y）可以对比和恢复。
                工具栏上的排版按钮可以改字体、字号、行距、段距、首行缩进和背景色。背景选“自动”时，系统深色模式下会换成夜间配色。
                ⇧⌘↩ 进入专注模式：全屏、隐藏侧栏，光标行保持在屏幕中间。
                """),
                .init(title: "第三章 设定库和大纲", text: """
                右边的资料栏（⌥⌘0 显示/隐藏）有三页：设定库、大纲、统计，⌃⌘1、⌃⌘2、⌃⌘3 直接切换。
                设定库记人物、地点、伏笔。条目可以填别名，打开条目能看到它在哪几章出场，点一下跳过去。人物不用手动建：设定库的“人物”页顶上会列出从正文里自动识别出的名字（按出现次数排，带首次出场的章节），点“加入”收进来，不是人物的点 × 忽略，以后不再提示；右键还能加成地点或某人的别名。写完保存后几秒钟会自动更新。伏笔可以标记埋在哪章、在哪章回收，大纲页的“伏笔线”能看清哪些伏笔还没收。
                统计页有全书字数和每日字数，每日目标在设置里改。
                """),
            ]),
            .init(title: "第二卷 整理和导出", chapters: [
                .init(title: "第四章 导入已有书稿", text: """
                文件 → 导入书稿（⇧⌘I），或直接把文件拖进窗口。支持 TXT、Word、RTF，也可以选一个“一章一个文件”的文件夹。
                会按“第X章”“第X卷”“楔子”“番外”等标题自动分章，导入前可以先预览。
                分得不对也没关系：章节菜单里有“在光标处拆分本章”（⌥⌘K）、“与下一章合并”和“重新编号章节”。
                """),
                .init(title: "第五章 体检和排版整理", text: """
                章节菜单 → 书稿体检（⌥⌘B）：找出空章、字数偏少的章、重复章名、跳号和遗留的待办标记。
                编辑菜单 → 排版整理（⌥⌘L）：把汉字后的半角标点改成全角，统一省略号和破折号，清掉多余的空格和空行。整理前会留历史版本。
                """),
                .init(title: "第六章 导出和上传", text: """
                文件 → 导出（⇧⌘E）：纯文本、网文平台 TXT、每章一个 TXT、Word、PDF、EPUB。
                网文平台格式是段首两个全角空格、段间空一行（也可以选不空行），可以直接粘贴到作者后台。只想发一章时，用章节菜单 → 复制本章（网文格式）。
                PDF 带扉页和书签目录，在“预览”的侧栏里能按卷、章跳转。
                设定库、大纲和各章梗概可以单独导出：文件 → 导出设定集，得到一份 Markdown。
                看完这本示例书就可以删掉它：文件 → 在访达中显示书稿文件夹，把整个文件夹移到废纸篓即可。
                """),
            ]),
        ])
    }
}

extension AppModel {
    /// 打开示例书（没有就先建一本）
    func openSampleBook() {
        let fm = FileManager.default
        let folder = Self.libraryRoot.appendingPathComponent(SampleBook.title, isDirectory: true)
        if !fm.fileExists(atPath: folder.appendingPathComponent("book.json").path) {
            try? BookStore.createBook(SampleBook.book, in: folder)
        }
        open(folder)
    }
}
