// LSLCodeEditorView.swift — Native UIKit-backed LSL code editor with a
// synchronized line-number gutter, theme-aware NSTextStorage syntax
// highlighting, search-match highlights, error-line jump, and undo-safe
// Replace actions.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Imperative editor command dispatched from `LSLEditorSheetView` to
/// `LSLCodeEditorView` (matched by strictly increasing `nonce`).
struct LSLCodeEditorCommand: Equatable {
    enum Action: Equatable {
        case jumpTo(line: Int, column: Int, highlightLine: Bool)
        case selectRange(LSLUTF16Range)
        case replaceRange(LSLUTF16Range, with: String)
        case replaceAll(query: String, replacement: String, caseSensitive: Bool)
    }

    let nonce: Int
    let action: Action
}

/// SwiftUI wrapper around the UIKit `UITextView` LSL code editor.
struct LSLCodeEditorView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointTextScale) private var textScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Binding var text: String
    @Binding var cursorPosition: LSLCursorPosition
    let isEditable: Bool
    let searchMatches: [LSLUTF16Range]
    let activeMatchIndex: Int?
    let command: LSLCodeEditorCommand?

    var body: some View {
        #if canImport(UIKit)
            LSLCodeEditorRepresentable(
                text: $text,
                cursorPosition: $cursorPosition,
                isEditable: isEditable,
                searchMatches: searchMatches,
                activeMatchIndex: activeMatchIndex,
                command: command,
                theme: theme,
                textScale: textScale,
                dynamicTypeSize: dynamicTypeSize
            )
        #else
            TextEditor(text: $text)
                .linkpointMonospacedFont(.callout)
                .disabled(!isEditable)
                .accessibilityIdentifier("lsl_editor_source_input")
        #endif
    }
}

#if canImport(UIKit)
    private struct LSLSyntaxUIPalette: Equatable {
        let background: UIColor
        let gutterBackground: UIColor
        let gutterBorder: UIColor
        let gutterText: UIColor
        let gutterActiveText: UIColor
        let defaultText: UIColor
        let keyword: UIColor
        let type: UIColor
        let event: UIColor
        let builtinFunction: UIColor
        let constant: UIColor
        let string: UIColor
        let comment: UIColor
        let number: UIColor
        let matchBackground: UIColor
        let activeMatchBackground: UIColor
        let errorLineBackground: UIColor
        let tint: UIColor

        init(theme: LinkpointTheme) {
            let minRatio = theme.highContrast ? ColorContrast.wcagAAAText : ColorContrast.wcagAAText
            let editorBgRGB = theme.scheme.surfaceContainerLowest
            let gutterBgRGB = theme.scheme.surfaceContainerLow

            func contrasting(_ fg: LinkpointRGB, on bg: LinkpointRGB = editorBgRGB) -> UIColor {
                let adjusted = ColorContrast.ensureMinContrast(fg: fg, bg: bg, minRatio: minRatio)
                return Self.uiColor(adjusted, alpha: 1.0)
            }

            background = Self.uiColor(editorBgRGB, alpha: 1.0)
            gutterBackground = Self.uiColor(gutterBgRGB, alpha: 1.0)
            gutterBorder = Self.uiColor(theme.scheme.outlineVariant, alpha: 0.6)
            gutterText = contrasting(theme.extra.mutedOnSurface, on: gutterBgRGB)
            gutterActiveText = contrasting(theme.scheme.primary, on: gutterBgRGB)
            defaultText = contrasting(theme.scheme.onSurface)
            keyword = contrasting(theme.scheme.primary)
            type = contrasting(theme.scheme.tertiary)
            event = contrasting(theme.scheme.secondary)
            builtinFunction = contrasting(theme.extra.info)
            constant = contrasting(theme.extra.warn)
            string = contrasting(theme.extra.ok)
            comment = contrasting(theme.extra.mutedOnSurface)
            number = contrasting(theme.scheme.error)
            matchBackground = Self.uiColor(theme.extra.warn, alpha: theme.extra.isLight ? 0.24 : 0.28)
            activeMatchBackground = Self.uiColor(theme.scheme.primary, alpha: theme.extra.isLight ? 0.30 : 0.40)
            errorLineBackground = Self.uiColor(theme.scheme.error, alpha: theme.extra.isLight ? 0.20 : 0.28)
            tint = contrasting(theme.scheme.primary)
        }

        func color(for kind: LSLTokenKind) -> UIColor {
            switch kind {
            case .keyword: return keyword
            case .type: return type
            case .event: return event
            case .builtinFunction: return builtinFunction
            case .constant: return constant
            case .string: return string
            case .comment: return comment
            case .number: return number
            }
        }

        private static func uiColor(_ rgb: LinkpointRGB, alpha: CGFloat) -> UIColor {
            UIColor(
                red: CGFloat(rgb.red),
                green: CGFloat(rgb.green),
                blue: CGFloat(rgb.blue),
                alpha: alpha
            )
        }
    }

    /// `UITextView` subclass that notifies its host whenever `font` is modified
    /// externally (for example by `UiFontScale.apply(to:scale:)`).
    private final class LSLCodeTextView: UITextView {
        var onExternalFontChange: (() -> Void)?
        var isApplyingInternalFont = false

        override var font: UIFont? {
            didSet {
                guard !isApplyingInternalFont, font != oldValue else { return }
                onExternalFontChange?()
            }
        }
    }

    /// Left-hand line-number gutter synchronized with `LSLCodeTextView`'s
    /// TextKit 1 `layoutManager` and scroll offset.
    private final class LSLGutterView: UIView {
        weak var textView: UITextView?
        var palette: LSLSyntaxUIPalette?
        var activeLine: Int = 1
        var highlightedLine: Int?

        override init(frame: CGRect) {
            super.init(frame: frame)
            contentMode = .redraw
            clipsToBounds = true
            isOpaque = false
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func draw(_ rect: CGRect) {
            guard let textView, let palette, let context = UIGraphicsGetCurrentContext() else {
                return
            }

            palette.gutterBackground.setFill()
            context.fill(rect)

            // Trailing hairline separator between gutter and code area
            let borderWidth: CGFloat = 1.0 / max(1.0, window?.screen.scale ?? 2.0)
            palette.gutterBorder.setFill()
            context.fill(CGRect(x: bounds.width - borderWidth, y: rect.minY, width: borderWidth, height: rect.height))

            let baseFont = textView.font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let gutterFontSize = max(10, baseFont.pointSize * 0.85)
            let regularFont = UIFont.monospacedDigitSystemFont(ofSize: gutterFontSize, weight: .regular)
            let activeFont = UIFont.monospacedDigitSystemFont(ofSize: gutterFontSize, weight: .semibold)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right

            let regularAttrs: [NSAttributedString.Key: Any] = [
                .font: regularFont,
                .foregroundColor: palette.gutterText,
                .paragraphStyle: paragraph,
            ]
            let activeAttrs: [NSAttributedString.Key: Any] = [
                .font: activeFont,
                .foregroundColor: palette.gutterActiveText,
                .paragraphStyle: paragraph,
            ]

            let layoutManager = textView.layoutManager
            let textContainer = textView.textContainer
            let nsText = (textView.text ?? "") as NSString
            let contentOffsetY = textView.contentOffset.y
            let insetTop = textView.textContainerInset.top
            let horizontalPadding: CGFloat = 6

            func drawLineNumber(_ lineNumber: Int, lineRect: CGRect) {
                let y = lineRect.minY + insetTop - contentOffsetY
                guard y + lineRect.height >= rect.minY - 4, y <= rect.maxY + 4 else { return }

                if highlightedLine == lineNumber {
                    palette.errorLineBackground.setFill()
                    context.fill(CGRect(x: 0, y: y, width: bounds.width - borderWidth, height: lineRect.height))
                }

                let isActive = (lineNumber == activeLine)
                let attrs = isActive ? activeAttrs : regularAttrs
                let font = isActive ? activeFont : regularFont
                let verticalOffset = max(0, (lineRect.height - font.lineHeight) * 0.5)
                let drawRect = CGRect(
                    x: 2,
                    y: y + verticalOffset,
                    width: max(0, bounds.width - horizontalPadding - 2),
                    height: font.lineHeight
                )
                ("\(lineNumber)" as NSString).draw(in: drawRect, withAttributes: attrs)
            }

            if nsText.length == 0 {
                let fallbackRect = CGRect(x: 0, y: 0, width: bounds.width, height: baseFont.lineHeight)
                drawLineNumber(1, lineRect: fallbackRect)
                return
            }

            let visibleRect = CGRect(
                x: 0,
                y: max(0, contentOffsetY - insetTop),
                width: textContainer.size.width,
                height: textView.bounds.height + 40
            )
            let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
            let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

            // Count logical lines before the visible range
            var lineNumber = 1
            var scanIndex = 0
            while scanIndex < visibleCharRange.location {
                if nsText.character(at: scanIndex) == 0x0A {
                    lineNumber += 1
                }
                scanIndex += 1
            }

            // Walk logical lines intersecting the visible character range
            var lineStart = visibleCharRange.location
            if lineStart > 0 {
                let prevLineRange = nsText.lineRange(for: NSRange(location: lineStart, length: 0))
                lineStart = prevLineRange.location
            }

            let visibleUpperBound = min(nsText.length, visibleCharRange.location + visibleCharRange.length)
            var index = lineStart
            while index < nsText.length {
                let lineRange = nsText.lineRange(for: NSRange(location: index, length: 0))
                let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
                if glyphIndex < layoutManager.numberOfGlyphs {
                    let fragmentRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                    drawLineNumber(lineNumber, lineRect: fragmentRect)
                }
                lineNumber += 1
                index = lineRange.location + lineRange.length
                if index > visibleUpperBound {
                    break
                }
            }

            // Draw trailing empty line number if text ends with a newline
            if nsText.length > 0, nsText.character(at: nsText.length - 1) == 0x0A {
                let extraRect = layoutManager.extraLineFragmentRect
                if extraRect.height > 0 {
                    drawLineNumber(lineNumber, lineRect: extraRect)
                }
            }
        }
    }

    /// Container `UIView` hosting `LSLCodeTextView` and its leading `LSLGutterView`.
    private final class LSLCodeEditorContainerView: UIView {
        let textView: LSLCodeTextView
        let gutterView = LSLGutterView()
        private var currentGutterWidth: CGFloat = 36

        override init(frame: CGRect) {
            textView = LSLCodeTextView(usingTextLayoutManager: false)
            super.init(frame: frame)

            clipsToBounds = true
            textView.autocapitalizationType = .none
            textView.autocorrectionType = .no
            textView.spellCheckingType = .no
            textView.smartQuotesType = .no
            textView.smartDashesType = .no
            textView.smartInsertDeleteType = .no
            textView.alwaysBounceVertical = true
            textView.keyboardDismissMode = .interactive
            textView.accessibilityIdentifier = "lsl_editor_source_input"
            textView.textContainer.lineFragmentPadding = 6

            addSubview(textView)
            addSubview(gutterView)
            gutterView.textView = textView
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) is not supported")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            textView.frame = bounds
            updateGutterGeometry(lineCount: LSLTextPositionMapper.lineCount(in: textView.text ?? ""))
            gutterView.setNeedsDisplay()
        }

        func updateGutterGeometry(lineCount: Int) {
            let digits = max(2, String(max(1, lineCount)).count)
            let baseFont = textView.font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
            let gutterFont = UIFont.monospacedDigitSystemFont(ofSize: max(10, baseFont.pointSize * 0.85), weight: .regular)
            let sample = String(repeating: "8", count: digits) as NSString
            let textWidth = ceil(sample.size(withAttributes: [.font: gutterFont]).width)
            let targetWidth = max(32, textWidth + 14)

            if abs(targetWidth - currentGutterWidth) > 0.5 || gutterView.frame.height != bounds.height {
                currentGutterWidth = targetWidth
                gutterView.frame = CGRect(x: 0, y: 0, width: targetWidth, height: bounds.height)
                let desiredInset = UIEdgeInsets(top: 8, left: targetWidth + 4, bottom: 8, right: 8)
                if textView.textContainerInset != desiredInset {
                    textView.textContainerInset = desiredInset
                }
            }
        }
    }

    private struct LSLCodeEditorRepresentable: UIViewRepresentable {
        @Binding var text: String
        @Binding var cursorPosition: LSLCursorPosition
        let isEditable: Bool
        let searchMatches: [LSLUTF16Range]
        let activeMatchIndex: Int?
        let command: LSLCodeEditorCommand?
        let theme: LinkpointTheme
        let textScale: CGFloat
        let dynamicTypeSize: DynamicTypeSize

        func makeCoordinator() -> Coordinator {
            Coordinator(parent: self)
        }

        func makeUIView(context: Context) -> LSLCodeEditorContainerView {
            let container = LSLCodeEditorContainerView()
            let textView = container.textView
            textView.delegate = context.coordinator
            context.coordinator.container = container

            textView.onExternalFontChange = { [weak coordinator = context.coordinator] in
                coordinator?.handleExternalFontChange()
            }

            applyConfiguration(to: container, coordinator: context.coordinator, initial: true)
            return container
        }

        func updateUIView(_ uiView: LSLCodeEditorContainerView, context: Context) {
            context.coordinator.parent = self
            applyConfiguration(to: uiView, coordinator: context.coordinator, initial: false)
            if let command, command.nonce != context.coordinator.lastHandledCommandNonce {
                context.coordinator.lastHandledCommandNonce = command.nonce
                context.coordinator.execute(command: command, in: uiView)
            }
        }

        private func applyConfiguration(
            to container: LSLCodeEditorContainerView,
            coordinator: Coordinator,
            initial: Bool
        ) {
            let textView = container.textView
            let palette = LSLSyntaxUIPalette(theme: theme)
            let font = UiFontScale.scaledUIFont(
                style: .callout,
                scale: textScale,
                design: .monospaced,
                dynamicTypeSize: dynamicTypeSize
            )

            coordinator.isUpdatingFromSwiftUI = true
            defer { coordinator.isUpdatingFromSwiftUI = false }

            let paletteChanged = coordinator.lastPalette != palette
            let fontChanged = abs((textView.font?.pointSize ?? 0) - font.pointSize) > 0.01
            let matchesChanged = coordinator.lastSearchMatches != searchMatches
                || coordinator.lastActiveMatchIndex != activeMatchIndex

            container.backgroundColor = palette.background
            textView.backgroundColor = palette.background
            textView.tintColor = palette.tint
            container.gutterView.palette = palette

            if textView.isEditable != isEditable {
                textView.isEditable = isEditable
            }
            if !textView.isSelectable {
                textView.isSelectable = true
            }

            if fontChanged || initial {
                textView.isApplyingInternalFont = true
                textView.font = font
                textView.isApplyingInternalFont = false
            }

            var textReplaced = false
            if textView.text != text, textView.markedTextRange == nil {
                let previousSelection = textView.selectedRange
                textView.text = text
                let clampedLocation = min(previousSelection.location, text.utf16.count)
                textView.selectedRange = NSRange(location: clampedLocation, length: 0)
                textReplaced = true
            }

            coordinator.lastPalette = palette
            coordinator.lastSearchMatches = searchMatches
            coordinator.lastActiveMatchIndex = activeMatchIndex

            if initial || textReplaced || paletteChanged || fontChanged || matchesChanged {
                coordinator.applySyntaxHighlighting(in: container, palette: palette)
                container.updateGutterGeometry(lineCount: LSLTextPositionMapper.lineCount(in: textView.text ?? ""))
                container.gutterView.setNeedsDisplay()
            }
        }

        final class Coordinator: NSObject, UITextViewDelegate {
            var parent: LSLCodeEditorRepresentable
            weak var container: LSLCodeEditorContainerView?
            var isUpdatingFromSwiftUI = false
            var lastHandledCommandNonce: Int = 0
            var lastPalette: LSLSyntaxUIPalette?
            var lastSearchMatches: [LSLUTF16Range] = []
            var lastActiveMatchIndex: Int?
            var highlightedLineRange: LSLUTF16Range?
            private var highlightClearWorkItem: DispatchWorkItem?

            init(parent: LSLCodeEditorRepresentable) {
                self.parent = parent
            }

            func handleExternalFontChange() {
                guard !isUpdatingFromSwiftUI, let container, let palette = lastPalette else { return }
                applySyntaxHighlighting(in: container, palette: palette)
                container.updateGutterGeometry(lineCount: LSLTextPositionMapper.lineCount(in: container.textView.text ?? ""))
                container.gutterView.setNeedsDisplay()
            }

            func scrollViewDidScroll(_ scrollView: UIScrollView) {
                container?.gutterView.setNeedsDisplay()
            }

            func textViewDidChange(_ textView: UITextView) {
                guard !isUpdatingFromSwiftUI else { return }
                let updatedText = textView.text ?? ""
                if parent.text != updatedText {
                    parent.text = updatedText
                }
                if let container, let palette = lastPalette {
                    applySyntaxHighlighting(in: container, palette: palette)
                    container.updateGutterGeometry(lineCount: LSLTextPositionMapper.lineCount(in: updatedText))
                    container.gutterView.setNeedsDisplay()
                }
                publishCursorPosition(from: textView)
            }

            func textViewDidChangeSelection(_ textView: UITextView) {
                guard !isUpdatingFromSwiftUI else { return }
                publishCursorPosition(from: textView)
            }

            private func publishCursorPosition(from textView: UITextView) {
                let source = textView.text ?? ""
                let position = LSLTextPositionMapper.lineAndColumn(
                    atUTF16Offset: textView.selectedRange.location,
                    in: source
                )
                container?.gutterView.activeLine = position.line
                container?.gutterView.setNeedsDisplay()
                if parent.cursorPosition != position {
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.cursorPosition = position
                    }
                }
            }

            func applySyntaxHighlighting(
                in container: LSLCodeEditorContainerView,
                palette: LSLSyntaxUIPalette
            ) {
                let textView = container.textView
                // Never mutate NSTextStorage attributes while IME composition is active.
                guard textView.markedTextRange == nil else { return }

                let textStorage = textView.textStorage
                let source = textStorage.string
                let fullLength = textStorage.length
                let font = textView.font ?? UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
                let savedSelection = textView.selectedRange

                textView.typingAttributes = [
                    .font: font,
                    .foregroundColor: palette.defaultText,
                ]

                guard fullLength > 0 else { return }
                let fullRange = NSRange(location: 0, length: fullLength)

                textStorage.beginEditing()
                textStorage.addAttributes(
                    [
                        .font: font,
                        .foregroundColor: palette.defaultText,
                    ],
                    range: fullRange
                )
                textStorage.removeAttribute(.backgroundColor, range: fullRange)

                let tokens = LSLSyntaxTokenizer.tokenize(source)
                for token in tokens where token.range.upperBound <= fullLength {
                    textStorage.addAttribute(
                        .foregroundColor,
                        value: palette.color(for: token.kind),
                        range: token.range.nsRange
                    )
                }

                for (index, match) in parent.searchMatches.enumerated() where match.upperBound <= fullLength {
                    let bgColor = (index == parent.activeMatchIndex)
                        ? palette.activeMatchBackground
                        : palette.matchBackground
                    textStorage.addAttribute(.backgroundColor, value: bgColor, range: match.nsRange)
                }

                if let highlightedLineRange, highlightedLineRange.upperBound <= fullLength, highlightedLineRange.length > 0 {
                    textStorage.addAttribute(
                        .backgroundColor,
                        value: palette.errorLineBackground,
                        range: highlightedLineRange.nsRange
                    )
                }
                textStorage.endEditing()

                let clampedLocation = min(savedSelection.location, fullLength)
                let clampedLength = min(savedSelection.length, max(0, fullLength - clampedLocation))
                let restoredRange = NSRange(location: clampedLocation, length: clampedLength)
                if textView.selectedRange != restoredRange {
                    textView.selectedRange = restoredRange
                }
            }

            func execute(command: LSLCodeEditorCommand, in container: LSLCodeEditorContainerView) {
                let textView = container.textView
                switch command.action {
                case .jumpTo(let line, let column, let highlightLine):
                    let source = textView.text ?? ""
                    let offset = LSLTextPositionMapper.utf16Offset(forLine: line, column: column, in: source)
                    let lineRange = LSLTextPositionMapper.lineUTF16Range(forLine: line, in: source)
                    let caretRange = NSRange(location: offset, length: 0)
                    textView.selectedRange = caretRange
                    textView.scrollRangeToVisible(lineRange.length > 0 ? lineRange.nsRange : caretRange)
                    if highlightLine {
                        flashLineHighlight(line: line, range: lineRange, in: container)
                    }
                    publishCursorPosition(from: textView)

                case .selectRange(let range):
                    let fullLength = (textView.text ?? "").utf16.count
                    guard range.upperBound <= fullLength else { return }
                    let nsRange = range.nsRange
                    textView.selectedRange = nsRange
                    textView.scrollRangeToVisible(nsRange)
                    publishCursorPosition(from: textView)

                case .replaceRange(let range, let replacement):
                    guard parent.isEditable else { return }
                    performUndoableReplacement(in: textView, utf16Range: range, replacement: replacement)
                    syncAfterProgrammaticEdit(in: container)

                case .replaceAll(let query, let replacement, let caseSensitive):
                    guard parent.isEditable else { return }
                    let source = textView.text ?? ""
                    let matches = LSLSearchEngine.findMatches(in: source, query: query, caseSensitive: caseSensitive)
                    guard !matches.isEmpty else { return }
                    textView.undoManager?.beginUndoGrouping()
                    for match in matches.reversed() {
                        performUndoableReplacement(in: textView, utf16Range: match, replacement: replacement)
                    }
                    textView.undoManager?.endUndoGrouping()
                    syncAfterProgrammaticEdit(in: container)
                }
            }

            private func performUndoableReplacement(
                in textView: UITextView,
                utf16Range: LSLUTF16Range,
                replacement: String
            ) {
                guard let startPos = textView.position(from: textView.beginningOfDocument, offset: utf16Range.location),
                      let endPos = textView.position(from: startPos, offset: utf16Range.length),
                      let uiRange = textView.textRange(from: startPos, to: endPos)
                else {
                    return
                }
                textView.replace(uiRange, withText: replacement)
            }

            private func syncAfterProgrammaticEdit(in container: LSLCodeEditorContainerView) {
                let textView = container.textView
                let updatedText = textView.text ?? ""
                if parent.text != updatedText {
                    parent.text = updatedText
                }
                if let palette = lastPalette {
                    applySyntaxHighlighting(in: container, palette: palette)
                }
                container.updateGutterGeometry(lineCount: LSLTextPositionMapper.lineCount(in: updatedText))
                container.gutterView.setNeedsDisplay()
                publishCursorPosition(from: textView)
            }

            private func flashLineHighlight(
                line: Int,
                range: LSLUTF16Range,
                in container: LSLCodeEditorContainerView
            ) {
                highlightClearWorkItem?.cancel()
                highlightedLineRange = range
                container.gutterView.highlightedLine = line
                if let palette = lastPalette {
                    applySyntaxHighlighting(in: container, palette: palette)
                }
                container.gutterView.setNeedsDisplay()

                let clearWorkItem = DispatchWorkItem { [weak self, weak container] in
                    guard let self, let container else { return }
                    self.highlightedLineRange = nil
                    container.gutterView.highlightedLine = nil
                    if let palette = self.lastPalette {
                        self.applySyntaxHighlighting(in: container, palette: palette)
                    }
                    container.gutterView.setNeedsDisplay()
                }
                highlightClearWorkItem = clearWorkItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: clearWorkItem)
            }
        }
    }
#endif
