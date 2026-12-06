import AppKit
import QuartzCore
import SwiftUI

/// 正文编辑器：原生 NSTextView（TextKit 1），打字零阻塞、IME 安全、支持聚光灯/打字机/中文成对引号
struct EditorView: NSViewRepresentable {
    let store: BookStore
    let chapterID: UUID?
    let reloadToken: Int
    let format: EditorFormat
    let typewriter: Bool
    var spotlight: Bool = false
    var autoPair: Bool = false
    var onContextAction: ((EditorContextAction) -> Void)? = nil

    enum EditorContextAction {
        case lookupCodex(CodexEntry), quickLookupCard(CodexEntry), addCodex(String, CodexKind), searchBook(String), renameEntity(String), speakFrom(Int, String), stopSpeaking
    }

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = Self.makeScrollView(delegate: context.coordinator)
        let tv = scroll.documentView as? NovelTextView
        context.coordinator.textView = tv; tv?.storeRef = store; tv?.onContextAction = onContextAction
        let store = self.store
        store.flushHandler = { [weak c = context.coordinator, weak store] in c?.flush(); store?.drainIO() }
        context.coordinator.apply(format: format, typewriter: typewriter, spotlight: spotlight, autoPair: autoPair)
        context.coordinator.load(chapterID); context.coordinator.loadedToken = reloadToken
        return scroll
    }

    static func makeScrollView(delegate: NSTextViewDelegate?) -> NSScrollView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true; storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true; layout.addTextContainer(container)

        let tv = NovelTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), textContainer: container)
        tv.minSize = .zero; tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true; tv.isHorizontallyResizable = false; tv.autoresizingMask = [.width]
        tv.isRichText = false; tv.importsGraphics = false; tv.allowsUndo = true; tv.usesFindBar = true; tv.isIncrementalSearchingEnabled = true
        tv.isContinuousSpellCheckingEnabled = false; tv.isGrammarCheckingEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false; tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false; tv.isAutomaticTextReplacementEnabled = false; tv.smartInsertDeleteEnabled = false
        tv.delegate = delegate

        let scroll = EditorScrollView()
        scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = false; scroll.borderType = .noBorder; scroll.documentView = tv; scroll.drawsBackground = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.textView?.onContextAction = onContextAction
        c.apply(format: format, typewriter: typewriter, spotlight: spotlight, autoPair: autoPair)
        if c.loadedID != chapterID || c.loadedToken != reloadToken {
            if c.loadedID != chapterID { c.flush(snapshot: true) } else { c.cancelPendingSave() }
            c.loadedToken = reloadToken; c.load(chapterID)
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) { coordinator.flush(snapshot: true) }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        let store: BookStore
        weak var textView: NovelTextView?
        var loadedID: UUID?, loadedToken = 0
        private var dirty = false, saveTask: Task<Void, Never>?, countTask: Task<Void, Never>?, currentFormat: EditorFormat?
        private var pendingFinish: (() -> Void)?

        init(store: BookStore) {
            self.store = store; super.init()
            let nc = NotificationCenter.default
            nc.addObserver(self, selector: #selector(appWillTerminate), name: NSApplication.willTerminateNotification, object: nil)
            nc.addObserver(self, selector: #selector(appResigned), name: NSApplication.didResignActiveNotification, object: nil)
            nc.addObserver(self, selector: #selector(appBecameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        }

        @objc private func appWillTerminate() { rememberPosition(); flush(snapshot: true); store.drainIO() }
        @objc private func appResigned() { rememberPosition(); flush() }
        @objc private func appBecameActive() { if let id = loadedID { store.checkExternalChange(id) } }

        func apply(format: EditorFormat, typewriter: Bool, spotlight: Bool = false, autoPair: Bool = false) {
            guard let tv = textView else { return }
            tv.typewriterMode = typewriter; tv.spotlightMode = spotlight; tv.autoPairMode = autoPair; tv.columnWidth = format.columnWidth
            guard format != currentFormat else { tv.updateSpotlight(themeText: format.theme.text); return }
            let themeChanged = currentFormat != nil && currentFormat?.theme != format.theme
            currentFormat = format
            let attrs = format.attributes
            if themeChanged, let scroll = tv.enclosingScrollView, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                scroll.wantsLayer = true
                let fade = CATransition(); fade.type = .fade; fade.duration = 0.20; fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                scroll.layer?.add(fade, forKey: "themeFade")
            }
            tv.backgroundColor = format.theme.background; tv.enclosingScrollView?.backgroundColor = format.theme.background
            tv.insertionPointColor = format.theme.text
            tv.selectedTextAttributes = [.backgroundColor: format.theme.isDark ? NSColor(srgbRed: 0.25, green: 0.32, blue: 0.45, alpha: 1) : NSColor(srgbRed: 0.80, green: 0.86, blue: 0.95, alpha: 1)]
            let look = NSAppearance(named: format.theme.isDark ? .darkAqua : .aqua)
            tv.appearance = look; tv.enclosingScrollView?.appearance = look; tv.enclosingScrollView?.scrollerKnobStyle = format.theme.isDark ? .light : .dark
            tv.font = format.font; tv.defaultParagraphStyle = format.paragraphStyle; tv.typingAttributes = attrs
            if let storage = tv.textStorage, storage.length > 0 {
                storage.beginEditing(); storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length)); storage.endEditing()
            }
            tv.updateInsets(); tv.updateSpotlight(themeText: format.theme.text)
        }

        func load(_ id: UUID?) {
            guard let tv = textView else { return }
            rememberPosition(); loadedID = id; dirty = false; countTask?.cancel()
            let text = id.map { store.readChapter($0) } ?? "", attrs = currentFormat?.attributes ?? [:]
            tv.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attrs))
            tv.typingAttributes = attrs; tv.undoManager?.removeAllActions(); tv.isEditable = id != nil
            store.stats.currentChapter = WordCounter.count(text)
            if let id { store.snapshot(id, text) }
            store.rememberSelection()
            let sel = store.pendingSelection; store.pendingSelection = nil
            pendingFinish = { [weak tv, weak self] in
                guard let self, let tv else { return }
                if self.store.renamingID == nil { tv.window?.makeFirstResponder(tv) }
                let len = tv.textStorage?.length ?? 0
                if let sel, sel.location + sel.length <= len { tv.setSelectedRange(sel); tv.scrollRangeToVisible(sel); tv.showFindIndicator(for: sel) }
                else if let id, let pos = self.store.position(id), NSMaxRange(pos.selection) <= len, pos.topChar <= len {
                    tv.setSelectedRange(pos.selection); tv.scroll(toTopChar: pos.topChar)
                } else { tv.setSelectedRange(NSRange(location: 0, length: 0)); tv.scroll(.zero) }
            }
            DispatchQueue.main.async { [weak self] in self?.finishLoad() }
        }

        func finishLoad() { let f = pendingFinish; pendingFinish = nil; f?() }

        func rememberPosition() {
            guard let id = loadedID, let tv = textView, let len = tv.textStorage?.length else { return }
            var sel = tv.selectedRange(); if NSMaxRange(sel) > len { sel = NSRange(location: len, length: 0) }
            store.setPosition(.init(selection: sel, topChar: min(tv.topVisibleChar(), len)), for: id)
        }

        func textDidChange(_ notification: Notification) {
            dirty = true
            saveTask?.cancel()
            saveTask = Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: 800_000_000); if !Task.isCancelled { self?.flush() } }
            countTask?.cancel()
            countTask = Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: 250_000_000); if !Task.isCancelled { self?.updateCount() } }
        }

        func updateCount() { let n = committedCount(); if store.stats.currentChapter != n { store.stats.currentChapter = n } }

        func committedCount() -> Int {
            guard let tv = textView, let s = tv.textStorage else { return 0 }
            let ns = s.mutableString; var n = WordCounter.count(ns)
            if tv.hasMarkedText() { let m = tv.markedRange(); if m.location != NSNotFound, NSMaxRange(m) <= ns.length { n -= WordCounter.count(ns, range: m) } }
            return n
        }

        func committedText() -> String {
            guard let tv = textView, let s = tv.textStorage else { return "" }
            if tv.hasMarkedText() {
                let m = tv.markedRange(), ns = s.mutableString
                if m.location != NSNotFound, NSMaxRange(m) <= ns.length { return ns.replacingCharacters(in: m, with: "") }
            }
            return s.string
        }

        func cancelPendingSave() { saveTask?.cancel(); dirty = false }

        func flush(snapshot: Bool = false) {
            saveTask?.cancel()
            guard let id = loadedID, let tv = textView else { return }
            if tv.hasMarkedText() && !snapshot {
                saveTask = Task { @MainActor [weak self] in try? await Task.sleep(nanoseconds: 800_000_000); if !Task.isCancelled { self?.flush() } }
                return
            }
            let text = committedText()
            if dirty { dirty = false; store.writeChapter(id, text, count: committedCount()) }
            if snapshot { store.snapshot(id, text) }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = textView else { return }
            if let storage = tv.textStorage {
                let sel = tv.selectedRange()
                let n = sel.length > 0 && NSMaxRange(sel) <= storage.length ? WordCounter.count(storage.mutableString, range: sel) : 0
                if store.stats.selectedWords != n { store.stats.selectedWords = n }
            }
            if tv.spotlightMode, let color = currentFormat?.theme.text { tv.updateSpotlight(themeText: color) }
            if tv.typewriterMode { tv.centerCaret() }
        }
    }
}

final class EditorScrollView: NSScrollView {
    override func tile() {
        super.tile()
        guard let tv = documentView as? NSTextView else { return }
        let w = contentSize.width
        if abs(tv.frame.width - w) > 0.5 { tv.setFrameSize(NSSize(width: w, height: max(tv.frame.height, contentSize.height))) }
        (tv as? NovelTextView)?.updateInsets()
    }
}

final class NovelTextView: NSTextView {
    weak var storeRef: BookStore?
    var onContextAction: ((EditorView.EditorContextAction) -> Void)?
    var typewriterMode = false { didSet { if oldValue != typewriterMode { updateInsets(); if typewriterMode { centerCaret() } } } }
    var spotlightMode = false, autoPairMode = false
    var columnWidth: CGFloat = 760 { didSet { if oldValue != columnWidth { updateInsets() } } }
    private var lastCenterAt: CFTimeInterval = 0

    func updateSpotlight(themeText: NSColor) {
        guard let lm = layoutManager, let storage = textStorage else { return }
        let full = NSRange(location: 0, length: storage.length)
        lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: full)
        guard spotlightMode, full.length > 0 else { return }
        let sel = selectedRange(), loc = min(sel.location, full.length)
        let para = storage.mutableString.paragraphRange(for: NSRange(location: loc, length: min(sel.length, max(0, full.length - loc))))
        let dim = themeText.withAlphaComponent(0.32)
        if para.location > 0 { lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: NSRange(location: 0, length: para.location)) }
        let after = NSMaxRange(para)
        if after < full.length { lm.addTemporaryAttribute(.foregroundColor, value: dim, forCharacterRange: NSRange(location: after, length: full.length - after)) }
    }

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if autoPairMode, !hasMarkedText(), let s = string as? String, s.count == 1, let storage = textStorage {
            let ns = storage.mutableString, sel = selectedRange()
            if sel.length == 0, AutoPair.isClosing(s), sel.location < ns.length, ns.substring(with: NSRange(location: sel.location, length: 1)) == s {
                setSelectedRange(NSRange(location: sel.location + 1, length: 0)); return
            }
            if let close = AutoPair.closing(for: s) {
                if sel.length > 0, NSMaxRange(sel) <= ns.length {
                    super.insertText(s + ns.substring(with: sel) + close, replacementRange: sel)
                    setSelectedRange(NSRange(location: sel.location + (s as NSString).length, length: sel.length))
                } else {
                    super.insertText(s + close, replacementRange: replacementRange)
                    setSelectedRange(NSRange(location: sel.location + (s as NSString).length, length: 0))
                }
                return
            }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard let onContextAction else { return menu }
        let ns = (textStorage?.mutableString ?? "") as NSString, sel = selectedRange()
        let selected = sel.length > 0 && NSMaxRange(sel) <= ns.length ? ns.substring(with: sel).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        var extra: [NSMenuItem] = []
        if !selected.isEmpty && selected.count <= 30 {
            if let entry = storeRef?.notes.findEntry(named: selected) {
                extra.append(ActionItem("浮窗速查「\(entry.name)」") { onContextAction(.quickLookupCard(entry)) })
                extra.append(ActionItem("在设定库编辑「\(entry.name)」") { onContextAction(.lookupCodex(entry)) })
            } else {
                let add = NSMenuItem(title: "将「\(selected)」加入设定库", action: nil, keyEquivalent: ""); let sub = NSMenu()
                for k in CodexKind.allCases { sub.addItem(ActionItem(k.label) { onContextAction(.addCodex(selected, k)) }) }
                add.submenu = sub; extra.append(add)
            }
            extra.append(ActionItem("全书搜索「\(selected)」") { onContextAction(.searchBook(selected)) })
            extra.append(ActionItem("全书联动改名「\(selected)」…") { onContextAction(.renameEntity(selected)) })
        }
        if !selected.isEmpty { extra.append(ActionItem("朗读选中内容") { onContextAction(.speakFrom(sel.location, selected)) }) }
        else if ns.length > 0 { let loc = min(sel.location, ns.length); extra.append(ActionItem("从光标处朗读校对") { onContextAction(.speakFrom(loc, ns.substring(from: loc))) }) }
        if !extra.isEmpty { extra.append(.separator()); for (i, item) in extra.enumerated() { menu.insertItem(item, at: i) } }
        return menu
    }

    override func setFrameSize(_ newSize: NSSize) { if abs(newSize.width - frame.size.width) > 0.5 { updateInsets(width: newSize.width) }; super.setFrameSize(newSize) }
    override func viewDidMoveToSuperview() { super.viewDidMoveToSuperview(); updateInsets() }
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }

    func updateInsets(width: CGFloat? = nil) {
        let w = width ?? enclosingScrollView?.contentSize.width ?? bounds.width
        let v: CGFloat = typewriterMode ? max(48, (enclosingScrollView?.contentSize.height ?? 400) / 2 - 20) : 48
        let inset = NSSize(width: max(28, (w - columnWidth) / 2), height: v)
        if textContainerInset != inset { textContainerInset = inset }
    }

    func centerCaret() {
        guard typewriterMode, let lm = layoutManager, let scroll = enclosingScrollView else { return }
        let len = textStorage?.length ?? 0, loc = min(selectedRange().location, len)
        var rect: NSRect
        if len == 0 || (loc == len && lm.extraLineFragmentTextContainer != nil) {
            rect = lm.extraLineFragmentRect
            if rect == .zero, len > 0 { rect = lm.lineFragmentRect(forGlyphAt: max(0, lm.numberOfGlyphs - 1), effectiveRange: nil) }
        } else {
            let ci = min(loc, len - 1); lm.ensureLayout(forCharacterRange: NSRange(location: ci, length: 1))
            rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: ci), effectiveRange: nil)
        }
        let visH = scroll.contentSize.height, targetY = min(max(0, rect.midY + textContainerOrigin.y - visH / 2), max(0, frame.height - visH))
        let clip = scroll.contentView
        let delta = abs(clip.bounds.origin.y - targetY)
        guard delta > 1 else { return }
        let now = CACurrentMediaTime(), smooth = delta > 6 && (now - lastCenterAt) >= 0.045 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        lastCenterAt = now
        if smooth {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                clip.animator().setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: targetY))
            }, completionHandler: { [weak scroll, weak clip] in
                if let scroll, let clip { scroll.reflectScrolledClipView(clip) }
            })
        } else {
            clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: targetY)); scroll.reflectScrolledClipView(clip)
        }
    }

    func topVisibleChar() -> Int {
        guard let lm = layoutManager, let tc = textContainer, (textStorage?.length ?? 0) > 0 else { return 0 }
        let top = (enclosingScrollView.map { $0.contentView.bounds.minY + $0.contentView.contentInsets.top }) ?? visibleRect.minY
        return lm.characterIndexForGlyph(at: lm.glyphIndex(for: NSPoint(x: 1, y: max(0, top - textContainerOrigin.y)), in: tc))
    }

    func scroll(toTopChar charIndex: Int) {
        guard let lm = layoutManager, let sv = enclosingScrollView else { return }
        let len = textStorage?.length ?? 0; guard charIndex > 0, len > 0 else { scroll(.zero); return }
        let c = min(charIndex, len - 1)
        lm.ensureLayout(forCharacterRange: NSRange(location: 0, length: min(len, c + 2000)))
        let rect = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: c), effectiveRange: nil)
        let clip = sv.contentView, y = rect.minY + textContainerOrigin.y - clip.contentInsets.top
        if frame.height < y + clip.bounds.height { setFrameSize(NSSize(width: frame.width, height: y + clip.bounds.height)) }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: min(max(0, frame.height - clip.bounds.height), max(0, y))))
        sv.reflectScrolledClipView(clip)
    }
}
