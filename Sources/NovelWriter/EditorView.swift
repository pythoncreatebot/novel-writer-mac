import AppKit
import SwiftUI

/// 正文编辑器：原生 NSTextView（TextKit 1），正文不经过 SwiftUI 状态，
/// 打字时只标记“脏”并延迟写盘，保证输入零延迟。
struct EditorView: NSViewRepresentable {
    let store: BookStore
    let chapterID: UUID?
    let reloadToken: Int
    let format: EditorFormat
    let typewriter: Bool

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Self.makeScrollView(delegate: context.coordinator)
        context.coordinator.textView = scroll.documentView as? NovelTextView
        let store = self.store
        store.flushHandler = { [weak coordinator = context.coordinator, weak store] in
            coordinator?.flush()
            store?.drainIO()
        }
        context.coordinator.apply(format: format, typewriter: typewriter)
        context.coordinator.load(chapterID)
        context.coordinator.loadedToken = reloadToken
        return scroll
    }

    /// 建正文视图（测试里也用这一份配置）
    static func makeScrollView(delegate: NSTextViewDelegate?) -> NSScrollView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)

        let tv = NovelTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: container)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.delegate = delegate

        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        // 不自动隐藏滚动条：用鼠标（传统滚动条占宽度）时，正文高度刚好在一屏上下，
        // 滚动条出现→变窄→重排→变矮→滚动条消失→变宽……会无限循环把应用卡死。
        // 触控板的浮动滚动条不受影响，照样自动淡出。
        scroll.autohidesScrollers = false
        scroll.borderType = .noBorder
        scroll.documentView = tv
        scroll.drawsBackground = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.apply(format: format, typewriter: typewriter)
        if c.loadedID != chapterID || c.loadedToken != reloadToken {
            if c.loadedID != chapterID { c.flush(snapshot: true) } else { c.cancelPendingSave() }
            c.loadedToken = reloadToken
            c.load(chapterID)
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.flush(snapshot: true)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let store: BookStore
        weak var textView: NovelTextView?
        var loadedID: UUID?
        var loadedToken = 0
        private var dirty = false
        private var saveTask: Task<Void, Never>?
        private var countTask: Task<Void, Never>?
        private var currentFormat: EditorFormat?

        init(store: BookStore) {
            self.store = store
            super.init()
            NotificationCenter.default.addObserver(self, selector: #selector(appWillTerminate),
                                                   name: NSApplication.willTerminateNotification, object: nil)
            NotificationCenter.default.addObserver(self, selector: #selector(appResigned),
                                                   name: NSApplication.didResignActiveNotification, object: nil)
        }

        @objc private func appWillTerminate() { rememberPosition(); flush(snapshot: true); store.drainIO() }
        @objc private func appResigned() { rememberPosition(); flush() }

        func apply(format: EditorFormat, typewriter: Bool) {
            guard let tv = textView else { return }
            tv.typewriterMode = typewriter
            tv.columnWidth = format.columnWidth
            guard format != currentFormat else { return }
            currentFormat = format
            let attrs = format.attributes
            tv.backgroundColor = format.theme.background
            tv.enclosingScrollView?.backgroundColor = format.theme.background
            tv.insertionPointColor = format.theme.text
            tv.selectedTextAttributes = [.backgroundColor: format.theme.isDark
                ? NSColor(srgbRed: 0.25, green: 0.32, blue: 0.45, alpha: 1)
                : NSColor(srgbRed: 0.80, green: 0.86, blue: 0.95, alpha: 1)]
            let look = NSAppearance(named: format.theme.isDark ? .darkAqua : .aqua)
            tv.appearance = look
            // 滚动条槽跟着正文背景走，夜间主题右侧不再露出一条浅色
            tv.enclosingScrollView?.appearance = look
            tv.enclosingScrollView?.scrollerKnobStyle = format.theme.isDark ? .light : .dark
            tv.font = format.font
            tv.defaultParagraphStyle = format.paragraphStyle
            tv.typingAttributes = attrs
            if let storage = tv.textStorage, storage.length > 0 {
                storage.beginEditing()
                storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
                storage.endEditing()
            }
            tv.updateInsets()
        }

        func load(_ id: UUID?) {
            guard let tv = textView else { return }
            rememberPosition()
            loadedID = id
            dirty = false
            countTask?.cancel()
            let text = id.map { store.readChapter($0) } ?? ""
            let attrs = currentFormat?.attributes ?? [:]
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.typingAttributes = attrs
            tv.undoManager?.removeAllActions()
            tv.isEditable = id != nil
            store.stats.currentChapter = WordCounter.count(text)
            if let id { store.snapshot(id, text) }  // 后台比较、写入
            store.rememberSelection()

            let sel = store.pendingSelection
            store.pendingSelection = nil
            // 等 SwiftUI 这一轮更新完再定位光标（测试里可以直接调用 finishLoad 同步执行）
            pendingFinish = { [weak tv, weak self] in
                guard let self else { return }
                guard let tv else { return }
                // 新建章节时焦点留给左侧的重命名框
                if self.store.renamingID == nil { tv.window?.makeFirstResponder(tv) }
                let len = tv.textStorage?.length ?? 0
                if let sel, sel.location + sel.length <= len {
                    tv.setSelectedRange(sel)
                    tv.scrollRangeToVisible(sel)
                    tv.showFindIndicator(for: sel)
                } else if let id, let pos = self.store.position(id), NSMaxRange(pos.selection) <= len, pos.topChar <= len {
                    tv.setSelectedRange(pos.selection)
                    tv.scroll(toTopChar: pos.topChar)
                } else {
                    tv.setSelectedRange(NSRange(location: 0, length: 0))
                    tv.scroll(.zero)
                }
            }
            DispatchQueue.main.async { [weak self] in self?.finishLoad() }
        }

        private var pendingFinish: (() -> Void)?

        func finishLoad() {
            let f = pendingFinish
            pendingFinish = nil
            f?()
        }

        /// 记下当前章节的光标和滚动位置
        func rememberPosition() {
            guard let id = loadedID, let tv = textView, let len = tv.textStorage?.length else { return }
            var sel = tv.selectedRange()
            if NSMaxRange(sel) > len { sel = NSRange(location: len, length: 0) }
            store.setPosition(.init(selection: sel, topChar: min(tv.topVisibleChar(), len)), for: id)
        }

        // MARK: 保存

        func textDidChange(_ notification: Notification) {
            dirty = true
            scheduleSave()
            scheduleCount()
        }

        private func scheduleSave() {
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled else { return }
                self?.flush()
            }
        }

        private func scheduleCount() {
            countTask?.cancel()
            countTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                self?.updateCount()
            }
        }

        /// 当前章节字数：不算输入法里还没上屏的拼音；没变就不发通知，状态栏不重绘
        func updateCount() {
            let n = committedCount()
            if store.stats.currentChapter != n { store.stats.currentChapter = n }
        }

        /// 已上屏正文的字数（不复制正文）
        func committedCount() -> Int {
            guard let tv = textView, let storage = tv.textStorage else { return 0 }
            let ns = storage.mutableString
            var n = WordCounter.count(ns)
            if tv.hasMarkedText() {
                let m = tv.markedRange()
                if m.location != NSNotFound, NSMaxRange(m) <= ns.length { n -= WordCounter.count(ns, range: m) }
            }
            return n
        }

        /// 已上屏的正文：输入法组字中的拼音不写进文件
        func committedText() -> String {
            guard let tv = textView, let storage = tv.textStorage else { return "" }
            if tv.hasMarkedText() {
                let m = tv.markedRange()
                let ns = storage.mutableString
                if m.location != NSNotFound, NSMaxRange(m) <= ns.length {
                    return ns.replacingCharacters(in: m, with: "")
                }
            }
            return storage.string
        }

        func cancelPendingSave() {
            saveTask?.cancel()
            dirty = false
        }

        /// 立即把未保存内容写盘
        func flush(snapshot: Bool = false) {
            saveTask?.cancel()
            guard let id = loadedID, let tv = textView else { return }
            // 输入法组字中（拼音未上屏）时不打断，稍后再存
            if tv.hasMarkedText() && !snapshot { scheduleSave(); return }
            // 切章、退出时若还在组字，只存已上屏的部分，拼音字母不进正文
            let text = committedText()
            if dirty {
                dirty = false
                // 字数在主线程用 NSString 快速数，写盘在后台
                store.writeChapter(id, text, count: committedCount())
            }
            if snapshot { store.snapshot(id, text) }
        }

        // MARK: 打字机滚动

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = textView, tv.typewriterMode else { return }
            tv.centerCaret()
        }
    }
}

/// 保证正文视图宽度始终等于可见宽度，否则长段落会伸出右边被裁掉
final class EditorScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let tv = documentView as? NSTextView else { return }
        let w = contentSize.width
        if abs(tv.frame.width - w) > 0.5 {
            tv.setFrameSize(NSSize(width: w, height: max(tv.frame.height, contentSize.height)))
        }
        (tv as? NovelTextView)?.updateInsets()
    }
}

final class NovelTextView: NSTextView {
    var typewriterMode = false {
        didSet { if oldValue != typewriterMode { updateInsets(); if typewriterMode { centerCaret() } } }
    }
    var columnWidth: CGFloat = 760 {
        didSet { if oldValue != columnWidth { updateInsets() } }
    }

    override func setFrameSize(_ newSize: NSSize) {
        // 先按新宽度算好左右留白再改尺寸，版心宽度始终不变，避免中间状态触发整章重排
        if abs(newSize.width - frame.size.width) > 0.5 { updateInsets(width: newSize.width) }
        super.setFrameSize(newSize)
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        updateInsets()
    }

    /// 版心居中；打字机模式下上下留出半屏空白，让光标行能停在中间
    func updateInsets(width: CGFloat? = nil) {
        let w = width ?? enclosingScrollView?.contentSize.width ?? bounds.width
        let side = max(28, (w - columnWidth) / 2)
        var vertical: CGFloat = 48
        if typewriterMode, let h = enclosingScrollView?.contentSize.height { vertical = max(48, h / 2 - 20) }
        let inset = NSSize(width: side, height: vertical)
        if textContainerInset != inset { textContainerInset = inset }
    }

    func centerCaret() {
        guard typewriterMode, let lm = layoutManager, let tc = textContainer,
              let scroll = enclosingScrollView else { return }
        // 不经过 string：长章每次按键都桥接一遍正文没必要
        let len = textStorage?.length ?? 0
        let loc = min(selectedRange().location, len)
        var rect: NSRect
        if len == 0 || (loc == len && lm.extraLineFragmentTextContainer != nil) {
            rect = lm.extraLineFragmentRect
            if rect == .zero, len > 0 {
                rect = lm.lineFragmentRect(forGlyphAt: max(0, lm.numberOfGlyphs - 1), effectiveRange: nil)
            }
        } else {
            let charIndex = min(loc, len - 1)
            lm.ensureLayout(forCharacterRange: NSRange(location: charIndex, length: 1))
            let glyph = lm.glyphIndexForCharacter(at: charIndex)
            rect = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        _ = tc
        let caretY = rect.midY + textContainerOrigin.y
        let visibleH = scroll.contentSize.height
        let maxY = max(0, frame.height - visibleH)
        let targetY = min(max(0, caretY - visibleH / 2), maxY)
        let clip = scroll.contentView
        if abs(clip.bounds.origin.y - targetY) > 1 {
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: targetY))
            scroll.reflectScrolledClipView(clip)
        }
    }

    /// 窗口顶端第一个字的位置
    func topVisibleChar() -> Int {
        guard let lm = layoutManager, let tc = textContainer, (textStorage?.length ?? 0) > 0 else { return 0 }
        let origin = textContainerOrigin
        // 用滚动视图的实际位置（visibleRect 会被窗口裁剪，在屏幕外/被遮挡时不准）；
        // 工具栏下方被遮住的部分不算
        let top = (enclosingScrollView.map { $0.contentView.bounds.minY + $0.contentView.contentInsets.top }) ?? visibleRect.minY
        let p = NSPoint(x: 1, y: max(0, top - origin.y))
        let glyph = lm.glyphIndex(for: p, in: tc)
        return lm.characterIndexForGlyph(at: glyph)
    }

    /// 把第 charIndex 个字所在的行滚到窗口顶端
    func scroll(toTopChar charIndex: Int) {
        guard let lm = layoutManager, let sv = enclosingScrollView else { return }
        let len = textStorage?.length ?? 0
        guard charIndex > 0, len > 0 else { scroll(NSPoint.zero); return }
        let c = min(charIndex, len - 1)
        // 把这个字之前的正文都排好，位置才准（只排到这里，后面的照样按需排）
        // 再多排一屏，正文视图的高度才够滚到这里
        lm.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(len, c + 2000)))
        let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: c), effectiveRange: nil)
        let clip = sv.contentView
        let y = rect.minY + textContainerOrigin.y - clip.contentInsets.top
        if frame.height < y + clip.bounds.height {
            setFrameSize(NSSize(width: frame.width, height: y + clip.bounds.height))
        }
        let maxY = max(0, frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(maxY, max(0, y))))
        sv.reflectScrolledClipView(clip)
    }

    // 粘贴时只取纯文本，并按当前排版显示
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}
