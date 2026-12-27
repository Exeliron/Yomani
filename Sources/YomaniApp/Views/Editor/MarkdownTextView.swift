import SwiftUI
import AppKit
import UniformTypeIdentifiers
import YomaniCore

/// Native AppKit NSTextView subclass supporting:
/// 1. First-class mixed Hebrew (RTL) + English (LTR) per-paragraph `.natural` directionality.
/// 2. Live subtle Markdown syntax styling while keeping underlying text 100% pure Markdown.
/// 3. Sprint Flow mode dimming of previous paragraphs to discourage self-editing.
/// 4. Native drag-and-drop & paste of photos/PDFs into the vault's `media/YYYY/MM/` folder.
final class YomaniNSTextView: NSTextView {
    var onImportMediaFile: ((URL) -> String?)?
    var onPasteImageData: ((Data) -> String?)?
    var onManualParagraphDirection: ((Int, NSWritingDirection) -> Void)?
    var placeholderText: String? {
        didSet {
            if oldValue != placeholderText {
                needsDisplay = true
            }
        }
    }
    var placeholderColor: NSColor = .secondaryLabelColor
    var placeholderFont: NSFont = .systemFont(ofSize: 15)

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty, let placeholderText, !placeholderText.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: placeholderFont,
                .foregroundColor: placeholderColor.withAlphaComponent(0.55)
            ]
            let inset = textContainerInset
            let padding = textContainer?.lineFragmentPadding ?? 4
            let rect = NSRect(
                x: inset.width + padding,
                y: inset.height,
                width: max(0, bounds.width - (inset.width + padding) * 2),
                height: max(0, bounds.height - inset.height * 2)
            )
            (placeholderText as NSString).draw(in: rect, withAttributes: attrs)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let urls = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            var insertedAny = false
            for url in urls {
                if let relPath = onImportMediaFile?(url) {
                    insertText("\n![](\(relPath))\n", replacementRange: selectedRange())
                    insertedAny = true
                }
            }
            if insertedAny { return true }
        }
        return super.performDragOperation(sender)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        // If pasting an image directly (e.g. screenshot) with no plain text string, save into vault media.
        if pb.string(forType: .string) == nil,
           let imgData = pb.data(forType: .png) ?? pb.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: imgData),
           let jpegData = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88]),
           let relPath = onPasteImageData?(jpegData) {
            insertText("\n![](\(relPath))\n", replacementRange: selectedRange())
            return
        }
        super.paste(sender)
    }

    /// Manual per-paragraph writing direction shortcuts (⌃⌘→ LTR / ⌃⌘← RTL).
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.control, .command] {
            if event.keyCode == 124 { // Right arrow -> LTR
                applyManualParagraphDirection(.leftToRight)
                return
            } else if event.keyCode == 123 { // Left arrow -> RTL
                applyManualParagraphDirection(.rightToLeft)
                return
            }
        }
        super.keyDown(with: event)
    }

    private func applyManualParagraphDirection(_ direction: NSWritingDirection) {
        guard let storage = textStorage, storage.length > 0 else { return }
        let nsString = storage.string as NSString
        let safeSel = NSRange(location: min(selectedRange().location, nsString.length), length: 0)
        let paraRange = nsString.paragraphRange(for: safeSel)
        guard paraRange.length > 0 else { return }

        // Determine paragraph index so Coordinator preserves this override across subsequent applyStyling passes.
        var paragraphIndex = 0
        var scan = 0
        while scan < paraRange.location && scan < nsString.length {
            let r = nsString.paragraphRange(for: NSRange(location: scan, length: 0))
            guard r.length > 0 else { break }
            paragraphIndex += 1
            scan = NSMaxRange(r)
        }
        onManualParagraphDirection?(paragraphIndex, direction)

        let attrLoc = min(paraRange.location, storage.length - 1)
        let style = (storage.attribute(.paragraphStyle, at: attrLoc, effectiveRange: nil) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        style.baseWritingDirection = direction
        storage.addAttribute(.paragraphStyle, value: style, range: paraRange)
    }
}

public struct MarkdownTextView: NSViewRepresentable {
    let entryID: String
    @Binding var text: String
    let palette: YomaniPalette
    let fontFamily: EditorFontFamily
    let fontSize: Double
    let lineSpacing: Double
    let isSprintFlowActive: Bool
    let typewriterScrolling: Bool
    let placeholder: String?
    let focusRequestID: Int
    let onKeystroke: ((Bool) -> Void)?
    let onImportMediaFile: (URL) -> String?
    let onPasteImageData: (Data) -> String?

    public init(
        entryID: String = "",
        text: Binding<String>,
        palette: YomaniPalette,
        fontFamily: EditorFontFamily,
        fontSize: Double,
        lineSpacing: Double,
        isSprintFlowActive: Bool,
        typewriterScrolling: Bool,
        placeholder: String? = nil,
        focusRequestID: Int = 0,
        onKeystroke: ((Bool) -> Void)? = nil,
        onImportMediaFile: @escaping (URL) -> String?,
        onPasteImageData: @escaping (Data) -> String?
    ) {
        self.entryID = entryID
        self._text = text
        self.palette = palette
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
        self.isSprintFlowActive = isSprintFlowActive
        self.typewriterScrolling = typewriterScrolling
        self.placeholder = placeholder
        self.focusRequestID = focusRequestID
        self.onKeystroke = onKeystroke
        self.onImportMediaFile = onImportMediaFile
        self.onPasteImageData = onPasteImageData
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.autohidesScrollers = true

        // Use an explicit TextKit 1 stack (NSTextStorage + NSLayoutManager + NSTextContainer).
        // TextKit 2 on macOS can hang or leave the insertion point stuck on trailing newlines
        // when NSTextStorage attributes are updated live during textDidChange.
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)

        let textView = YomaniNSTextView(frame: .zero, textContainer: textContainer)
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isContinuousSpellCheckingEnabled = true
        textView.usesFindBar = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 0, height: 10)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.baseWritingDirection = .natural
        textView.insertionPointColor = palette.nsAccent
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.onImportMediaFile = onImportMediaFile
        textView.onPasteImageData = onPasteImageData
        textView.onManualParagraphDirection = { [weak coordinator = context.coordinator] paraIndex, dir in
            coordinator?.manualParagraphDirections[paraIndex] = dir
        }
        textView.placeholderText = placeholder
        textView.placeholderColor = palette.nsSecondaryText
        textView.placeholderFont = YomaniPalette.editorNSFont(family: fontFamily, size: fontSize)

        scrollView.documentView = textView
        // Retain TextKit 1 storage & layout manager explicitly for the lifetime of the view.
        context.coordinator.textStorage = textStorage
        context.coordinator.layoutManager = layoutManager
        context.coordinator.textView = textView
        context.coordinator.lastEntryID = entryID
        context.coordinator.lastModelText = text

        textView.string = text
        context.coordinator.applyStyling(to: textView)
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? YomaniNSTextView else { return }
        textView.onImportMediaFile = onImportMediaFile
        textView.onPasteImageData = onPasteImageData
        textView.onManualParagraphDirection = { [weak coordinator = context.coordinator] paraIndex, dir in
            coordinator?.manualParagraphDirections[paraIndex] = dir
        }
        textView.placeholderText = placeholder
        textView.placeholderColor = palette.nsSecondaryText
        textView.placeholderFont = YomaniPalette.editorNSFont(family: fontFamily, size: fontSize)
        textView.insertionPointColor = palette.nsAccent

        let newSignature = Coordinator.StyleSignature(parent: self)
        let styleChanged = context.coordinator.lastStyleSignature != newSignature
        let switchedEntry = context.coordinator.lastEntryID != entryID
        let externalTextUpdate = !switchedEntry
            && text != context.coordinator.lastModelText
            && text != textView.string
            && !context.coordinator.isEditingFromUI

        if switchedEntry {
            context.coordinator.lastEntryID = entryID
            context.coordinator.lastModelText = text
            context.coordinator.manualParagraphDirections.removeAll()
            context.coordinator.isEditingFromUI = true
            textView.string = text
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.undoManager?.removeAllActions()
            context.coordinator.applyStyling(to: textView)
            context.coordinator.isEditingFromUI = false
            textView.needsDisplay = true
        } else if externalTextUpdate {
            context.coordinator.lastModelText = text
            context.coordinator.isEditingFromUI = true
            let previousSelection = textView.selectedRange()
            textView.string = text
            let safeLoc = min(previousSelection.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.applyStyling(to: textView)
            context.coordinator.isEditingFromUI = false
            textView.needsDisplay = true
        } else if styleChanged {
            context.coordinator.applyStyling(to: textView)
        }

        if context.coordinator.lastFocusRequestID != focusRequestID {
            context.coordinator.lastFocusRequestID = focusRequestID
            DispatchQueue.main.async { [weak textView] in
                guard let textView else { return }
                let endLoc = (textView.string as NSString).length
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: endLoc, length: 0))
                textView.scrollRangeToVisible(NSRange(location: endLoc, length: 0))
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        struct StyleSignature: Equatable {
            let fontFamily: EditorFontFamily
            let fontSize: Double
            let lineSpacing: Double
            let isSprintFlowActive: Bool
            let primaryTextColor: NSColor
            let secondaryTextColor: NSColor
            let accentColor: NSColor

            init(parent: MarkdownTextView) {
                self.fontFamily = parent.fontFamily
                self.fontSize = parent.fontSize
                self.lineSpacing = parent.lineSpacing
                self.isSprintFlowActive = parent.isSprintFlowActive
                self.primaryTextColor = parent.palette.nsPrimaryText
                self.secondaryTextColor = parent.palette.nsSecondaryText
                self.accentColor = parent.palette.nsAccent
            }
        }

        private static let boldRegex = try? NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*"#)
        private static let codeRegex = try? NSRegularExpression(pattern: #"`[^`\n]+`"#)
        private static let tagRegex = try? NSRegularExpression(pattern: #"(?<!\S)#[A-Za-z0-9_\u0590-\u05FF-]+"#)
        private static let imageRegex = try? NSRegularExpression(pattern: #"!\[[^\]]*\]\([^)]+\)"#)

        var parent: MarkdownTextView
        var textStorage: NSTextStorage?
        var layoutManager: NSLayoutManager?
        weak var textView: YomaniNSTextView?
        var isEditingFromUI = false
        var isApplyingStyling = false
        var lastEntryID: String = ""
        var lastModelText: String?
        var lastFocusRequestID: Int = -1
        var lastStyleSignature: StyleSignature?
        var lastStyledActiveParagraphRange: NSRange?
        var manualParagraphDirections: [Int: NSWritingDirection] = [:]

        init(_ parent: MarkdownTextView) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            isEditingFromUI = true
            let previousCount = lastModelText?.count ?? 0
            let current = tv.string
            let isBackspace = current.count < previousCount
            lastModelText = current
            parent.text = current
            parent.onKeystroke?(isBackspace)
            applyStyling(to: tv)
            isEditingFromUI = false

            if parent.typewriterScrolling || parent.isSprintFlowActive {
                centerActiveLine(in: tv)
            }
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            guard parent.isSprintFlowActive, !isApplyingStyling, !isEditingFromUI else { return }
            let nsString = tv.string as NSString
            let activeRange = Self.activeParagraphRange(in: nsString, selection: tv.selectedRange())
            if activeRange != lastStyledActiveParagraphRange {
                applyStyling(to: tv)
            }
        }

        func applyStyling(to textView: NSTextView) {
            guard !isApplyingStyling else { return }
            // Avoid mutating NSTextStorage while an IME/accent composition is active.
            guard !textView.hasMarkedText() else { return }
            guard let storage = textView.textStorage else { return }

            isApplyingStyling = true
            defer { isApplyingStyling = false }

            lastStyleSignature = StyleSignature(parent: parent)

            let fullString = storage.string
            let nsString = fullString as NSString
            let fullRange = NSRange(location: 0, length: nsString.length)

            let bodyFont = YomaniPalette.editorNSFont(family: parent.fontFamily, size: parent.fontSize)
            let boldFont = YomaniPalette.editorNSFont(family: parent.fontFamily, size: parent.fontSize, weight: .bold)
            let h1Font = YomaniPalette.editorNSFont(family: parent.fontFamily, size: parent.fontSize + 7, weight: .bold)
            let h2Font = YomaniPalette.editorNSFont(family: parent.fontFamily, size: parent.fontSize + 4, weight: .semibold)
            let h3Font = YomaniPalette.editorNSFont(family: parent.fontFamily, size: parent.fontSize + 1.5, weight: .semibold)
            let monoFont = NSFont.monospacedSystemFont(ofSize: CGFloat(parent.fontSize - 1), weight: .regular)

            let defaultParagraph = NSMutableParagraphStyle()
            defaultParagraph.lineSpacing = CGFloat(parent.lineSpacing)
            defaultParagraph.paragraphSpacing = 10
            defaultParagraph.baseWritingDirection = .natural // Automatic Hebrew RTL / English LTR per paragraph

            textView.typingAttributes = [
                .font: bodyFont,
                .foregroundColor: parent.palette.nsPrimaryText,
                .paragraphStyle: defaultParagraph
            ]

            guard fullRange.length > 0 else {
                lastStyledActiveParagraphRange = nil
                return
            }

            storage.beginEditing()
            storage.addAttributes([
                .font: bodyFont,
                .foregroundColor: parent.palette.nsPrimaryText,
                .paragraphStyle: defaultParagraph
            ], range: fullRange)

            // Per-paragraph natural direction (or manual override) + heading / blockquote / timestamp styling
            var headingRanges: [NSRange] = []
            var cursor = 0
            var paragraphIndex = 0
            while cursor < nsString.length {
                let paraRange = nsString.paragraphRange(for: NSRange(location: cursor, length: 0))
                guard paraRange.length > 0 else { break }
                let line = nsString.substring(with: paraRange)
                let trimmed = line.trimmingCharacters(in: .whitespaces)

                let paraStyle = (defaultParagraph.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                paraStyle.baseWritingDirection = manualParagraphDirections[paragraphIndex] ?? Self.inferredDirection(for: trimmed)

                if trimmed.hasPrefix("# ") {
                    paraStyle.paragraphSpacingBefore = 14
                    storage.addAttributes([.font: h1Font, .paragraphStyle: paraStyle], range: paraRange)
                    headingRanges.append(paraRange)
                } else if trimmed.hasPrefix("## ") {
                    paraStyle.paragraphSpacingBefore = 12
                    storage.addAttributes([.font: h2Font, .paragraphStyle: paraStyle], range: paraRange)
                    headingRanges.append(paraRange)
                } else if trimmed.hasPrefix("### ") {
                    paraStyle.paragraphSpacingBefore = 10
                    storage.addAttributes([
                        .font: h3Font,
                        .foregroundColor: parent.palette.nsAccent,
                        .paragraphStyle: paraStyle
                    ], range: paraRange)
                    headingRanges.append(paraRange)
                } else if trimmed.hasPrefix("> ") {
                    paraStyle.headIndent = 14
                    paraStyle.firstLineHeadIndent = 14
                    storage.addAttributes([
                        .foregroundColor: parent.palette.nsSecondaryText,
                        .paragraphStyle: paraStyle
                    ], range: paraRange)
                } else {
                    storage.addAttribute(.paragraphStyle, value: paraStyle, range: paraRange)
                }

                cursor = NSMaxRange(paraRange)
                paragraphIndex += 1
            }

            // Inline **bold** (skip heading ranges so bold text inside headings keeps heading font size)
            applyRegex(Self.boldRegex, in: fullString, fullRange: fullRange) { range in
                let overlapsHeading = headingRanges.contains { NSIntersectionRange($0, range).length > 0 }
                if !overlapsHeading {
                    storage.addAttribute(.font, value: boldFont, range: range)
                }
            }

            // Inline `code`
            applyRegex(Self.codeRegex, in: fullString, fullRange: fullRange) { range in
                storage.addAttributes([
                    .font: monoFont,
                    .foregroundColor: parent.palette.nsAccent
                ], range: range)
            }

            // Inline #tags (avoid matching headings)
            applyRegex(Self.tagRegex, in: fullString, fullRange: fullRange) { range in
                storage.addAttribute(.foregroundColor, value: parent.palette.nsAccent, range: range)
            }

            // Image references `![](...)` subtly muted so they don't dominate prose
            applyRegex(Self.imageRegex, in: fullString, fullRange: fullRange) { range in
                storage.addAttributes([
                    .font: monoFont,
                    .foregroundColor: parent.palette.nsSecondaryText
                ], range: range)
            }

            // Sprint Flow Mode: softly dim all paragraphs except the active paragraph
            if parent.isSprintFlowActive {
                let activeParaRange = Self.activeParagraphRange(in: nsString, selection: textView.selectedRange())
                lastStyledActiveParagraphRange = activeParaRange
                let dimmedColor = parent.palette.nsPrimaryText.withAlphaComponent(0.28)
                if activeParaRange.location > 0 {
                    storage.addAttribute(
                        .foregroundColor,
                        value: dimmedColor,
                        range: NSRange(location: 0, length: activeParaRange.location)
                    )
                }
                let afterEnd = NSMaxRange(activeParaRange)
                if afterEnd < nsString.length {
                    storage.addAttribute(
                        .foregroundColor,
                        value: dimmedColor,
                        range: NSRange(location: afterEnd, length: nsString.length - afterEnd)
                    )
                }
            } else {
                lastStyledActiveParagraphRange = nil
            }

            storage.endEditing()

            // Ensure the blinking caret repositions immediately onto a new trailing empty line.
            if textView.window?.firstResponder === textView {
                textView.updateInsertionPointStateAndRestartTimer(true)
            }
        }

        private static func activeParagraphRange(in nsString: NSString, selection: NSRange) -> NSRange {
            guard nsString.length > 0 else { return NSRange(location: 0, length: 0) }
            // When the cursor is on a brand-new empty line after a trailing newline,
            // treat that empty trailing line as the active paragraph so previous lines dim immediately.
            if selection.location >= nsString.length,
               nsString.character(at: nsString.length - 1) == 0x0A {
                return NSRange(location: nsString.length, length: 0)
            }
            let safeLoc = min(selection.location, nsString.length - 1)
            return nsString.paragraphRange(for: NSRange(location: safeLoc, length: 0))
        }

        private func applyRegex(
            _ regex: NSRegularExpression?,
            in text: String,
            fullRange: NSRange,
            apply: (NSRange) -> Void
        ) {
            guard let regex else { return }
            for match in regex.matches(in: text, range: fullRange) {
                apply(match.range)
            }
        }

        /// Detects the first strong letter in a paragraph (skipping leading Markdown punctuation like `#`, `-`, `>`)
        /// so Hebrew paragraphs starting with `- שלום` or `> מחשבה` align cleanly RTL while English stays LTR.
        static func inferredDirection(for line: String) -> NSWritingDirection {
            for scalar in line.unicodeScalars {
                if (0x0590...0x05FF).contains(scalar.value) || (0x0600...0x06FF).contains(scalar.value) {
                    return .rightToLeft
                }
                if (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) {
                    return .leftToRight
                }
            }
            return .natural
        }

        private func centerActiveLine(in textView: NSTextView) {
            guard let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer,
                  let scrollView = textView.enclosingScrollView else { return }
            let nsString = textView.string as NSString
            let rawSel = textView.selectedRange()
            let safeLoc = min(rawSel.location, nsString.length)
            let safeLen = min(rawSel.length, max(0, nsString.length - safeLoc))
            let sel = NSRange(location: safeLoc, length: safeLen)
            let rect: NSRect
            if sel.location >= nsString.length,
               (nsString.length == 0 || nsString.character(at: nsString.length - 1) == 0x0A),
               !layoutManager.extraLineFragmentRect.isEmpty {
                rect = layoutManager.extraLineFragmentRect
            } else {
                let glyphRange = layoutManager.glyphRange(forCharacterRange: sel, actualCharacterRange: nil)
                rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            }
            guard !rect.isEmpty else { return }
            let clipHeight = scrollView.contentView.bounds.height
            let docHeight = scrollView.documentView?.bounds.height ?? 0
            let maxScrollY = max(0, docHeight - clipHeight)
            let targetY = max(0, min(rect.midY - (clipHeight * 0.42), maxScrollY))
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }
}
