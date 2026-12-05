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
        tv.delegate = context.coordinator

        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.documentView = tv
        scroll.drawsBackground = true

        context.coordinator.textView = tv
        store.flushHandler = { [weak coordinator = context.coordinator] in coordinator?.flush() }
        context.coordinator.apply(format: format, typewriter: typewriter)
        context.coordinator.load(chapterID)
        context.coordinator.loadedToken = reloadToken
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

        @objc private func appWillTerminate() { flush(snapshot: true) }
        @objc private func appResigned() { flush() }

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
            tv.appearance = NSAppearance(named: format.theme.isDark ? .darkAqua : .aqua)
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
            loadedID = id
            dirty = false
            let text = id.map { store.readChapter($0) } ?? ""
            let attrs = currentFormat?.attributes ?? [:]
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.typingAttributes = attrs
            tv.undoManager?.removeAllActions()
            tv.isEditable = id != nil
            store.stats.currentChapter = WordCounter.count(text)
            if let id { store.snapshot(id, text) }
            store.rememberSelection()

            let sel = store.pendingSelection
            store.pendingSelection = nil
            DispatchQueue.main.async { [weak tv, weak self] in
                guard let self else { return }
                guard let tv else { return }
                // 新建章节时焦点留给左侧的重命名框
                if self.store.renamingID == nil { tv.window?.makeFirstResponder(tv) }
                let len = (tv.string as NSString).length
                if let sel, sel.location + sel.length <= len {
                    tv.setSelectedRange(sel)
                    tv.scrollRangeToVisible(sel)
                    tv.showFindIndicator(for: sel)
                } else {
                    tv.setSelectedRange(NSRange(location: 0, length: 0))
                    tv.scroll(.zero)
                }
            }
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
                guard !Task.isCancelled, let self, let tv = self.textView else { return }
                self.store.stats.currentChapter = WordCounter.count(tv.string)
            }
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
            let text = tv.string
            if dirty {
                dirty = false
                store.writeChapter(id, text)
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
        let changed = abs(newSize.width - frame.size.width) > 0.5
        super.setFrameSize(newSize)
        if changed { updateInsets() }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        updateInsets()
    }

    /// 版心居中；打字机模式下上下留出半屏空白，让光标行能停在中间
    func updateInsets() {
        let w = enclosingScrollView?.contentSize.width ?? bounds.width
        let side = max(28, (w - columnWidth) / 2)
        var vertical: CGFloat = 48
        if typewriterMode, let h = enclosingScrollView?.contentSize.height { vertical = max(48, h / 2 - 20) }
        let inset = NSSize(width: side, height: vertical)
        if textContainerInset != inset { textContainerInset = inset }
    }

    func centerCaret() {
        guard typewriterMode, let lm = layoutManager, let tc = textContainer,
              let scroll = enclosingScrollView else { return }
        let len = (string as NSString).length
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

    // 粘贴时只取纯文本，并按当前排版显示
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}
