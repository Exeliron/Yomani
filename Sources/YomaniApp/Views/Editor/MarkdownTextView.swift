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
        guard let storage = textStorage else { return }
        let nsString = storage.string as NSString
        let paraRange = nsString.paragraphRange(for: selectedRange())
        let style = (storage.attribute(.paragraphStyle, at: paraRange.location, effectiveRange: nil) as? NSParagraphStyle)?
            .mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
        style.baseWritingDirection = direction
        storage.addAttribute(.paragraphStyle, value: style, range: paraRange)
    }
}

public struct MarkdownTextView: NSViewRepresentable {
    @Binding var text: String
    let palette: YomaniPalette
    let fontFamily: EditorFontFamily
    let fontSize: Double
    let lineSpacing: Double
    let isSprintFlowActive: Bool
    let typewriterScrolling: Bool
    let onImportMediaFile: (URL) -> String?
    let onPasteImageData: (Data) -> String?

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

        let textView = YomaniNSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.isAutomaticDashSubstitutionEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isContinuousSpellCheckingEnabled = true
        textView.usesFindBar = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 18)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 4
        textView.baseWritingDirection = .natural
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.onImportMediaFile = onImportMediaFile
        textView.onPasteImageData = onPasteImageData

        scrollView.documentView = textView
        context.coordinator.textView = textView

        textView.string = text
        context.coordinator.applyStyling(to: textView)
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? YomaniNSTextView else { return }
        textView.onImportMediaFile = onImportMediaFile
        textView.onPasteImageData = onPasteImageData
        textView.insertionPointColor = palette.nsAccent

        if textView.string != text && !context.coordinator.isEditingFromUI {
            let previousSelection = textView.selectedRange()
            textView.string = text
            let safeLoc = min(previousSelection.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLoc, length: 0))
            context.coordinator.applyStyling(to: textView)
        } else {
            context.coordinator.applyStyling(to: textView)
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownTextView
        weak var textView: YomaniNSTextView?
        var isEditingFromUI = false

        init(_ parent: MarkdownTextView) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            isEditingFromUI = true
            parent.text = tv.string
            applyStyling(to: tv)
            isEditingFromUI = false

            if parent.typewriterScrolling || parent.isSprintFlowActive {
                centerActiveLine(in: tv)
            }
        }

        public func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.isSprintFlowActive {
                applyStyling(to: tv)
            }
        }

        func applyStyling(to textView: NSTextView) {
            guard let storage = textView.textStorage else { return }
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
            defaultParagraph.paragraphSpacing = 6
            defaultParagraph.baseWritingDirection = .natural // Automatic Hebrew RTL / English LTR per paragraph

            textView.typingAttributes = [
                .font: bodyFont,
                .foregroundColor: parent.palette.nsPrimaryText,
                .paragraphStyle: defaultParagraph
            ]

            guard fullRange.length > 0 else { return }

            storage.beginEditing()
            storage.setAttributes([
                .font: bodyFont,
                .foregroundColor: parent.palette.nsPrimaryText,
                .paragraphStyle: defaultParagraph
            ], range: fullRange)

            // Per-paragraph natural direction + heading / blockquote / timestamp styling
            var cursor = 0
            while cursor < nsString.length {
                let paraRange = nsString.paragraphRange(for: NSRange(location: cursor, length: 0))
                let line = nsString.substring(with: paraRange)
                let trimmed = line.trimmingCharacters(in: .whitespaces)

                let paraStyle = defaultParagraph.mutableCopy() as! NSMutableParagraphStyle
                paraStyle.baseWritingDirection = Self.inferredDirection(for: trimmed)

                if trimmed.hasPrefix("# ") {
                    paraStyle.paragraphSpacingBefore = 8
                    storage.addAttributes([.font: h1Font, .paragraphStyle: paraStyle], range: paraRange)
                } else if trimmed.hasPrefix("## ") {
                    paraStyle.paragraphSpacingBefore = 8
                    storage.addAttributes([.font: h2Font, .paragraphStyle: paraStyle], range: paraRange)
                } else if trimmed.hasPrefix("### ") {
                    paraStyle.paragraphSpacingBefore = 6
                    storage.addAttributes([
                        .font: h3Font,
                        .foregroundColor: parent.palette.nsAccent,
                        .paragraphStyle: paraStyle
                    ], range: paraRange)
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
            }

            // Inline **bold**
            applyRegex(#"\*\*[^*\n]+\*\*"#, in: fullString, storage: storage) { range in
                storage.addAttribute(.font, value: boldFont, range: range)
            }

            // Inline `code`
            applyRegex(#"`[^`\n]+`"#, in: fullString, storage: storage) { range in
                storage.addAttributes([
                    .font: monoFont,
                    .foregroundColor: parent.palette.nsAccent
                ], range: range)
            }

            // Inline #tags (avoid matching headings)
            applyRegex(#"(?<!\S)#[A-Za-z0-9_\u0590-\u05FF-]+"#, in: fullString, storage: storage) { range in
                storage.addAttribute(.foregroundColor, value: parent.palette.nsAccent, range: range)
            }

            // Image references `![](...)` subtly muted so they don't dominate prose
            applyRegex(#"!\[[^\]]*\]\([^)]+\)"#, in: fullString, storage: storage) { range in
                storage.addAttributes([
                    .font: monoFont,
                    .foregroundColor: parent.palette.nsSecondaryText
                ], range: range)
            }

            // Sprint Flow Mode: softly dim all paragraphs except the active paragraph
            if parent.isSprintFlowActive {
                let sel = textView.selectedRange()
                let safeLoc = min(sel.location, max(0, nsString.length - 1))
                let activeParaRange = nsString.paragraphRange(for: NSRange(location: safeLoc, length: 0))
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
            }

            storage.endEditing()
        }

        private func applyRegex(
            _ pattern: String,
            in text: String,
            storage: NSTextStorage,
            apply: (NSRange) -> Void
        ) {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
            let fullRange = NSRange(location: 0, length: (text as NSString).length)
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
            let glyphRange = layoutManager.glyphRange(forCharacterRange: textView.selectedRange(), actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            let targetY = rect.midY - (scrollView.contentView.bounds.height * 0.42)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, targetY)))
        }
    }
}
