// LSLCodeTextView.swift — Cross-platform native LSL code editor view
// wrapping UITextView (iOS 17+ / visionOS 2.0+) and NSTextView inside
// NSScrollView (macOS 14+) with debounced theme-aware syntax highlighting,
// live search match highlighting, and a synchronized line-number gutter.

import SwiftUI

/// Imperative cursor/scroll command dispatched from Go to Line, Find navigation,
/// or compiler error row taps.
struct LSLCursorCommand: Equatable {
    let id: UUID
    let utf16Range: NSRange

    init(id: UUID = UUID(), utf16Range: NSRange) {
        self.id = id
        self.utf16Range = utf16Range
    }

    init(id: UUID = UUID(), utf16Offset: Int) {
        self.id = id
        self.utf16Range = NSRange(location: max(0, utf16Offset), length: 0)
    }
}

#if canImport(UIKit)
    import UIKit

    private extension LinkpointRGB {
        var uiColor: UIColor {
            UIColor(red: red, green: green, blue: blue, alpha: 1.0)
        }
    }

    struct LSLCodeTextView: UIViewRepresentable {
        @Environment(\.linkpointTextScale) private var textScale
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        @Binding var text: String
        @Binding var cursorPosition: LSLCursorPosition
        let isEditable: Bool
        let theme: LinkpointTheme
        let errorLines: Set<Int>
        let searchMatches: [NSRange]
        let activeMatchIndex: Int?
        let cursorCommand: LSLCursorCommand?

        func makeCoordinator() -> Coordinator {
            Coordinator(parent: self)
        }

        func makeUIView(context: Context) -> LSLCodeEditorContainerView {
            let container = LSLCodeEditorContainerView()
            let textView = container.textView
            textView.delegate = context.coordinator
            textView.isEditable = isEditable
            textView.isSelectable = true
            textView.smartQuotesType = .no
            textView.smartDashesType = .no
            textView.smartInsertDeleteType = .no
            textView.autocapitalizationType = .none
            textView.autocorrectionType = .no
            textView.spellCheckingType = .no
            textView.keyboardType = .asciiCapable
            textView.alwaysBounceVertical = true
            textView.textContainerInset = UIEdgeInsets(top: 10, left: 6, bottom: 10, right: 8)
            textView.textContainer.lineFragmentPadding = 4
            textView.accessibilityIdentifier = "lsl_editor_source_input"
            textView.text = text

            let palette = LSLSyntaxPalette.resolve(theme: theme)
            context.coordinator.applyAppearance(to: container, palette: palette)
            context.coordinator.applyHighlightingImmediately(
                to: textView,
                palette: palette,
                searchMatches: searchMatches,
                activeMatchIndex: activeMatchIndex
            )
            container.updateGutter(
                activeLine: cursorPosition.line,
                errorLines: errorLines,
                palette: palette
            )
            return container
        }

        func updateUIView(_ container: LSLCodeEditorContainerView, context: Context) {
            let coordinator = context.coordinator
            coordinator.parent = self
            let textView = container.textView
            let palette = LSLSyntaxPalette.resolve(theme: theme)

            if textView.isEditable != isEditable {
                textView.isEditable = isEditable
            }
            let currentFontPointSize = coordinator.codeFont().pointSize
            coordinator.applyAppearance(to: container, palette: palette)

            var needsImmediateHighlight = false

            if !coordinator.isUpdatingFromTextView, textView.text != text {
                let previousSelection = textView.selectedRange
                coordinator.isUpdatingProgrammatically = true
                textView.text = text
                let maxLength = (text as NSString).length
                let clampedLoc = min(previousSelection.location, maxLength)
                let clampedLen = min(previousSelection.length, maxLength - clampedLoc)
                textView.selectedRange = NSRange(location: clampedLoc, length: clampedLen)
                coordinator.isUpdatingProgrammatically = false
                needsImmediateHighlight = true
            }

            if coordinator.lastPalette != palette
                || coordinator.lastFontPointSize != currentFontPointSize
                || coordinator.lastSearchMatches != searchMatches
                || coordinator.lastActiveMatchIndex != activeMatchIndex {
                needsImmediateHighlight = true
            }

            if needsImmediateHighlight {
                coordinator.lastFontPointSize = currentFontPointSize
                coordinator.applyHighlightingImmediately(
                    to: textView,
                    palette: palette,
                    searchMatches: searchMatches,
                    activeMatchIndex: activeMatchIndex
                )
            }

            if let command = cursorCommand, coordinator.lastHandledCommandID != command.id {
                coordinator.lastHandledCommandID = command.id
                let maxLength = (textView.text as NSString).length
                let loc = min(max(command.utf16Range.location, 0), maxLength)
                let len = min(max(command.utf16Range.length, 0), maxLength - loc)
                let targetRange = NSRange(location: loc, length: len)
                textView.selectedRange = targetRange
                textView.scrollRangeToVisible(targetRange)
                let newPos = LSLEditorRules.cursorPosition(atUTF16Offset: loc, in: textView.text ?? "")
                if cursorPosition != newPos {
                    DispatchQueue.main.async {
                        self.cursorPosition = newPos
                    }
                }
            }

            container.updateGutter(
                activeLine: cursorPosition.line,
                errorLines: errorLines,
                palette: palette
            )
        }

        final class Coordinator: NSObject, UITextViewDelegate {
            var parent: LSLCodeTextView
            var isUpdatingFromTextView = false
            var isUpdatingProgrammatically = false
            var lastPalette: LSLSyntaxPalette?
            var lastFontPointSize: CGFloat?
            var lastSearchMatches: [NSRange] = []
            var lastActiveMatchIndex: Int?
            var lastHandledCommandID: UUID?
            private var highlightWorkItem: DispatchWorkItem?

            init(parent: LSLCodeTextView) {
                self.parent = parent
            }

            deinit {
                highlightWorkItem?.cancel()
            }

            func codeFont() -> UIFont {
                UiFontScale.scaledUIFont(
                    style: .callout,
                    scale: parent.textScale,
                    design: .monospaced,
                    dynamicTypeSize: parent.dynamicTypeSize
                )
            }

            func applyAppearance(to container: LSLCodeEditorContainerView, palette: LSLSyntaxPalette) {
                container.backgroundColor = palette.background.uiColor
                container.textView.backgroundColor = palette.background.uiColor
                container.textView.tintColor = palette.keywordColor.uiColor
                container.textView.font = codeFont()
            }

            func textViewDidChange(_ textView: UITextView) {
                guard !isUpdatingProgrammatically else { return }
                let updated = textView.text ?? ""
                isUpdatingFromTextView = true
                parent.text = updated
                isUpdatingFromTextView = false

                let pos = LSLEditorRules.cursorPosition(
                    atUTF16Offset: textView.selectedRange.location,
                    in: updated
                )
                if parent.cursorPosition != pos {
                    parent.cursorPosition = pos
                }

                if let container = textView.superview as? LSLCodeEditorContainerView {
                    container.updateGutter(
                        activeLine: pos.line,
                        errorLines: parent.errorLines,
                        palette: LSLSyntaxPalette.resolve(theme: parent.theme)
                    )
                }
                scheduleDebouncedHighlighting(for: textView)
            }

            func textViewDidChangeSelection(_ textView: UITextView) {
                guard !isUpdatingProgrammatically else { return }
                let source = textView.text ?? ""
                let pos = LSLEditorRules.cursorPosition(
                    atUTF16Offset: textView.selectedRange.location,
                    in: source
                )
                if parent.cursorPosition != pos {
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.cursorPosition = pos
                    }
                }
                if let container = textView.superview as? LSLCodeEditorContainerView {
                    container.updateGutter(
                        activeLine: pos.line,
                        errorLines: parent.errorLines,
                        palette: LSLSyntaxPalette.resolve(theme: parent.theme)
                    )
                }
            }

            func scrollViewDidScroll(_ scrollView: UIScrollView) {
                if let container = scrollView.superview as? LSLCodeEditorContainerView {
                    container.gutterView.setNeedsDisplay()
                }
            }

            private func scheduleDebouncedHighlighting(for textView: UITextView) {
                highlightWorkItem?.cancel()
                let workItem = DispatchWorkItem { [weak self, weak textView] in
                    guard let self, let textView else { return }
                    let palette = LSLSyntaxPalette.resolve(theme: self.parent.theme)
                    self.applyHighlightingImmediately(
                        to: textView,
                        palette: palette,
                        searchMatches: self.parent.searchMatches,
                        activeMatchIndex: self.parent.activeMatchIndex
                    )
                }
                highlightWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
            }

            func applyHighlightingImmediately(
                to textView: UITextView,
                palette: LSLSyntaxPalette,
                searchMatches: [NSRange],
                activeMatchIndex: Int?
            ) {
                highlightWorkItem?.cancel()
                guard textView.markedTextRange == nil else { return }

                lastPalette = palette
                lastSearchMatches = searchMatches
                lastActiveMatchIndex = activeMatchIndex

                let storage = textView.textStorage
                let fullLength = storage.length
                let font = codeFont()
                let plainColor = palette.plainText.uiColor

                textView.typingAttributes = [
                    .font: font,
                    .foregroundColor: plainColor,
                ]

                guard fullLength > 0 else { return }

                let source = storage.string
                let tokens = LSLEditorRules.tokenizeLSL(source)
                let fullRange = NSRange(location: 0, length: fullLength)

                storage.beginEditing()
                storage.setAttributes(
                    [
                        .font: font,
                        .foregroundColor: plainColor,
                    ],
                    range: fullRange
                )
                for token in tokens {
                    guard token.range.location + token.range.length <= fullLength else { continue }
                    storage.addAttribute(
                        .foregroundColor,
                        value: palette.color(for: token.kind).uiColor,
                        range: token.range
                    )
                }

                let matchColor = palette.searchMatchBackground.uiColor
                let activeMatchColor = palette.activeSearchMatchBackground.uiColor
                for (index, match) in searchMatches.enumerated() {
                    guard match.location >= 0,
                          match.length > 0,
                          match.location + match.length <= fullLength else { continue }
                    let bgColor = (index == activeMatchIndex) ? activeMatchColor : matchColor
                    storage.addAttribute(.backgroundColor, value: bgColor, range: match)
                }
                storage.endEditing()
            }
        }
    }

    final class LSLCodeEditorContainerView: UIView {
        let gutterView = LSLGutterUIView()
        let textView: UITextView

        private var gutterWidth: CGFloat = 42

        override init(frame: CGRect) {
            textView = UITextView(usingTextLayoutManager: false)
            super.init(frame: frame)
            clipsToBounds = true
            gutterView.textView = textView
            addSubview(gutterView)
            addSubview(textView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            gutterView.frame = CGRect(x: 0, y: 0, width: gutterWidth, height: bounds.height)
            textView.frame = CGRect(
                x: gutterWidth,
                y: 0,
                width: max(0, bounds.width - gutterWidth),
                height: bounds.height
            )
            gutterView.setNeedsDisplay()
        }

        func updateGutter(
            activeLine: Int,
            errorLines: Set<Int>,
            palette: LSLSyntaxPalette
        ) {
            let lineTotal = LSLEditorRules.lineCount(in: textView.text ?? "")
            let digits = max(3, String(lineTotal).count)
            let desiredWidth = CGFloat(digits) * 9.0 + 18.0
            if abs(desiredWidth - gutterWidth) > 0.5 {
                gutterWidth = desiredWidth
                setNeedsLayout()
            }
            gutterView.activeLine = activeLine
            gutterView.errorLines = errorLines
            gutterView.palette = palette
            gutterView.setNeedsDisplay()
        }
    }

    final class LSLGutterUIView: UIView {
        weak var textView: UITextView?
        var activeLine: Int = 1
        var errorLines: Set<Int> = []
        var palette: LSLSyntaxPalette?

        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext(),
                  let textView,
                  let palette else { return }

            context.setFillColor(palette.gutterBackground.uiColor.cgColor)
            context.fill(rect)

            // Trailing hairline separator
            context.setFillColor(palette.gutterSeparator.uiColor.cgColor)
            context.fill(CGRect(x: bounds.width - 1.0, y: rect.minY, width: 1.0, height: rect.height))

            let basePointSize = max(11.0, (textView.font?.pointSize ?? 14.0) - 2.0)
            let regularFont = UIFont.monospacedDigitSystemFont(ofSize: basePointSize, weight: .regular)
            let boldFont = UIFont.monospacedDigitSystemFont(ofSize: basePointSize, weight: .bold)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right

            let contentOffsetY = textView.contentOffset.y
            let insetTop = textView.textContainerInset.top
            let source = textView.text ?? ""
            let layoutManager = textView.layoutManager
            let textContainer = textView.textContainer

            if source.isEmpty {
                let yPos = insetTop - contentOffsetY
                let lineHeight = regularFont.lineHeight + 4.0
                drawLineNumber(
                    1,
                    y: yPos,
                    height: lineHeight,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    paragraph: paragraph,
                    palette: palette,
                    context: context
                )
                return
            }

            let visibleRect = CGRect(
                x: 0,
                y: max(0, contentOffsetY - insetTop),
                width: textView.bounds.width,
                height: bounds.height + insetTop * 2.0
            )
            let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
            let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

            let lineStarts = LSLEditorRules.lineStartUTF16Offsets(in: source)
            let totalUTF16 = (source as NSString).length

            // Find first line intersecting visibleCharRange
            var firstLineIndex = 0
            var lo = 0
            var hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= visibleCharRange.location {
                    lo = mid
                } else {
                    hi = mid - 1
                }
            }
            firstLineIndex = max(0, lo - 1)
            let visibleEndChar = visibleCharRange.location + visibleCharRange.length

            for lineIdx in firstLineIndex ..< lineStarts.count {
                let charOffset = lineStarts[lineIdx]
                if charOffset > visibleEndChar, lineIdx > firstLineIndex + 1 {
                    break
                }

                let lineNumber = lineIdx + 1
                let fragmentRect: CGRect
                if charOffset < totalUTF16 {
                    let glyphIndex = layoutManager.glyphIndexForCharacter(at: charOffset)
                    fragmentRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                } else if layoutManager.extraLineFragmentRect.height > 0 {
                    fragmentRect = layoutManager.extraLineFragmentRect
                } else {
                    continue
                }

                let yPos = fragmentRect.minY + insetTop - contentOffsetY
                if yPos + fragmentRect.height < rect.minY { continue }
                if yPos > rect.maxY { break }

                drawLineNumber(
                    lineNumber,
                    y: yPos,
                    height: fragmentRect.height,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    paragraph: paragraph,
                    palette: palette,
                    context: context
                )
            }
        }

        private func drawLineNumber(
            _ lineNumber: Int,
            y: CGFloat,
            height: CGFloat,
            regularFont: UIFont,
            boldFont: UIFont,
            paragraph: NSParagraphStyle,
            palette: LSLSyntaxPalette,
            context: CGContext
        ) {
            let isActive = lineNumber == activeLine
            let isError = errorLines.contains(lineNumber)

            if isError {
                context.setFillColor(palette.gutterErrorBackground.uiColor.cgColor)
                context.fill(CGRect(x: 0, y: y, width: bounds.width - 1.0, height: height))

                let dotSize: CGFloat = 5.0
                let dotRect = CGRect(
                    x: 4.0,
                    y: y + (height - dotSize) * 0.5,
                    width: dotSize,
                    height: dotSize
                )
                context.setFillColor(palette.gutterErrorText.uiColor.cgColor)
                context.fillEllipse(in: dotRect)
            } else if isActive {
                context.setFillColor(palette.gutterActiveLineBackground.uiColor.cgColor)
                context.fill(CGRect(x: 0, y: y, width: bounds.width - 1.0, height: height))
            }

            let font = (isActive || isError) ? boldFont : regularFont
            let textColor: UIColor = if isError {
                palette.gutterErrorText.uiColor
            } else if isActive {
                palette.gutterActiveLineText.uiColor
            } else {
                palette.gutterText.uiColor
            }

            let label = "\(lineNumber)" as NSString
            let textY = y + max(0, (height - font.lineHeight) * 0.5)
            let drawRect = CGRect(x: 10.0, y: textY, width: max(0, bounds.width - 16.0), height: font.lineHeight)
            label.draw(
                in: drawRect,
                withAttributes: [
                    .font: font,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph,
                ]
            )
        }
    }

#elseif canImport(AppKit)
    import AppKit

    private extension LinkpointRGB {
        var nsColor: NSColor {
            NSColor(srgbRed: red, green: green, blue: blue, alpha: 1.0)
        }
    }

    struct LSLCodeTextView: NSViewRepresentable {
        @Binding var text: String
        @Binding var cursorPosition: LSLCursorPosition
        let isEditable: Bool
        let theme: LinkpointTheme
        let errorLines: Set<Int>
        let searchMatches: [NSRange]
        let activeMatchIndex: Int?
        let cursorCommand: LSLCursorCommand?

        func makeCoordinator() -> Coordinator {
            Coordinator(parent: self)
        }

        func makeNSView(context: Context) -> NSScrollView {
            let scrollView = NSScrollView()
            scrollView.hasVerticalScroller = true
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
            scrollView.borderType = .noBorder
            scrollView.contentView.postsBoundsChangedNotifications = true

            let textView = NSTextView()
            textView.delegate = context.coordinator
            textView.isRichText = false
            textView.importsGraphics = false
            textView.allowsUndo = true
            textView.isEditable = isEditable
            textView.isSelectable = true
            textView.isAutomaticQuoteSubstitutionEnabled = false
            textView.isAutomaticDashSubstitutionEnabled = false
            textView.isAutomaticTextReplacementEnabled = false
            textView.isAutomaticSpellingCorrectionEnabled = false
            textView.isContinuousSpellCheckingEnabled = false
            textView.isGrammarCheckingEnabled = false
            textView.isVerticallyResizable = true
            textView.isHorizontallyResizable = false
            textView.autoresizingMask = [.width]
            textView.textContainerInset = NSSize(width: 6, height: 10)
            textView.textContainer?.widthTracksTextView = true
            textView.textContainer?.containerSize = NSSize(
                width: scrollView.contentSize.width,
                height: CGFloat.greatestFiniteMagnitude
            )
            textView.setAccessibilityIdentifier("lsl_editor_source_input")
            textView.string = text

            scrollView.documentView = textView

            let gutterRuler = LSLGutterRulerView(scrollView: scrollView, textView: textView)
            scrollView.verticalRulerView = gutterRuler
            scrollView.hasVerticalRuler = true
            scrollView.rulersVisible = true

            context.coordinator.scrollView = scrollView
            context.coordinator.textView = textView
            context.coordinator.gutterRuler = gutterRuler
            context.coordinator.observeScrollNotifications(for: scrollView)

            let palette = LSLSyntaxPalette.resolve(theme: theme)
            context.coordinator.applyAppearance(palette: palette)
            context.coordinator.applyHighlightingImmediately(
                palette: palette,
                searchMatches: searchMatches,
                activeMatchIndex: activeMatchIndex
            )
            gutterRuler.update(
                activeLine: cursorPosition.line,
                errorLines: errorLines,
                palette: palette
            )
            return scrollView
        }

        func updateNSView(_ scrollView: NSScrollView, context: Context) {
            let coordinator = context.coordinator
            coordinator.parent = self
            guard let textView = coordinator.textView,
                  let gutterRuler = coordinator.gutterRuler else { return }

            let palette = LSLSyntaxPalette.resolve(theme: theme)
            if textView.isEditable != isEditable {
                textView.isEditable = isEditable
            }
            coordinator.applyAppearance(palette: palette)

            var needsImmediateHighlight = false

            if !coordinator.isUpdatingFromTextView, textView.string != text {
                let previousSelection = textView.selectedRange()
                coordinator.isUpdatingProgrammatically = true
                textView.string = text
                let maxLength = (text as NSString).length
                let clampedLoc = min(previousSelection.location, maxLength)
                let clampedLen = min(previousSelection.length, maxLength - clampedLoc)
                textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
                coordinator.isUpdatingProgrammatically = false
                needsImmediateHighlight = true
            }

            if coordinator.lastPalette != palette
                || coordinator.lastSearchMatches != searchMatches
                || coordinator.lastActiveMatchIndex != activeMatchIndex {
                needsImmediateHighlight = true
            }

            if needsImmediateHighlight {
                coordinator.applyHighlightingImmediately(
                    palette: palette,
                    searchMatches: searchMatches,
                    activeMatchIndex: activeMatchIndex
                )
            }

            if let command = cursorCommand, coordinator.lastHandledCommandID != command.id {
                coordinator.lastHandledCommandID = command.id
                let maxLength = (textView.string as NSString).length
                let loc = min(max(command.utf16Range.location, 0), maxLength)
                let len = min(max(command.utf16Range.length, 0), maxLength - loc)
                let targetRange = NSRange(location: loc, length: len)
                textView.setSelectedRange(targetRange)
                textView.scrollRangeToVisible(targetRange)
                let newPos = LSLEditorRules.cursorPosition(atUTF16Offset: loc, in: textView.string)
                if cursorPosition != newPos {
                    DispatchQueue.main.async {
                        self.cursorPosition = newPos
                    }
                }
            }

            gutterRuler.update(
                activeLine: cursorPosition.line,
                errorLines: errorLines,
                palette: palette
            )
        }

        final class Coordinator: NSObject, NSTextViewDelegate {
            var parent: LSLCodeTextView
            weak var scrollView: NSScrollView?
            weak var textView: NSTextView?
            weak var gutterRuler: LSLGutterRulerView?

            var isUpdatingFromTextView = false
            var isUpdatingProgrammatically = false
            var lastPalette: LSLSyntaxPalette?
            var lastSearchMatches: [NSRange] = []
            var lastActiveMatchIndex: Int?
            var lastHandledCommandID: UUID?
            private var highlightWorkItem: DispatchWorkItem?
            private var boundsObserver: NSObjectProtocol?

            init(parent: LSLCodeTextView) {
                self.parent = parent
            }

            deinit {
                highlightWorkItem?.cancel()
                if let boundsObserver {
                    NotificationCenter.default.removeObserver(boundsObserver)
                }
            }

            func observeScrollNotifications(for scrollView: NSScrollView) {
                boundsObserver = NotificationCenter.default.addObserver(
                    forName: NSView.boundsDidChangeNotification,
                    object: scrollView.contentView,
                    queue: .main
                ) { [weak self] _ in
                    self?.gutterRuler?.needsDisplay = true
                }
            }

            private func codeFont() -> NSFont {
                NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            }

            func applyAppearance(palette: LSLSyntaxPalette) {
                scrollView?.backgroundColor = palette.background.nsColor
                textView?.backgroundColor = palette.background.nsColor
                textView?.insertionPointColor = palette.keywordColor.nsColor
                textView?.font = codeFont()
            }

            func textDidChange(_ notification: Notification) {
                guard !isUpdatingProgrammatically, let textView else { return }
                let updated = textView.string
                isUpdatingFromTextView = true
                parent.text = updated
                isUpdatingFromTextView = false

                let pos = LSLEditorRules.cursorPosition(
                    atUTF16Offset: textView.selectedRange().location,
                    in: updated
                )
                if parent.cursorPosition != pos {
                    parent.cursorPosition = pos
                }

                gutterRuler?.update(
                    activeLine: pos.line,
                    errorLines: parent.errorLines,
                    palette: LSLSyntaxPalette.resolve(theme: parent.theme)
                )
                scheduleDebouncedHighlighting()
            }

            func textViewDidChangeSelection(_ notification: Notification) {
                guard !isUpdatingProgrammatically, let textView else { return }
                let pos = LSLEditorRules.cursorPosition(
                    atUTF16Offset: textView.selectedRange().location,
                    in: textView.string
                )
                if parent.cursorPosition != pos {
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.cursorPosition = pos
                    }
                }
                gutterRuler?.update(
                    activeLine: pos.line,
                    errorLines: parent.errorLines,
                    palette: LSLSyntaxPalette.resolve(theme: parent.theme)
                )
            }

            private func scheduleDebouncedHighlighting() {
                highlightWorkItem?.cancel()
                let workItem = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    let palette = LSLSyntaxPalette.resolve(theme: self.parent.theme)
                    self.applyHighlightingImmediately(
                        palette: palette,
                        searchMatches: self.parent.searchMatches,
                        activeMatchIndex: self.parent.activeMatchIndex
                    )
                }
                highlightWorkItem = workItem
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: workItem)
            }

            func applyHighlightingImmediately(
                palette: LSLSyntaxPalette,
                searchMatches: [NSRange],
                activeMatchIndex: Int?
            ) {
                highlightWorkItem?.cancel()
                guard let textView, !textView.hasMarkedText(), let storage = textView.textStorage else {
                    return
                }

                lastPalette = palette
                lastSearchMatches = searchMatches
                lastActiveMatchIndex = activeMatchIndex

                let font = codeFont()
                let plainColor = palette.plainText.nsColor
                textView.typingAttributes = [
                    .font: font,
                    .foregroundColor: plainColor,
                ]

                let fullLength = storage.length
                guard fullLength > 0 else { return }

                let source = storage.string
                let tokens = LSLEditorRules.tokenizeLSL(source)
                let fullRange = NSRange(location: 0, length: fullLength)

                storage.beginEditing()
                storage.setAttributes(
                    [
                        .font: font,
                        .foregroundColor: plainColor,
                    ],
                    range: fullRange
                )
                for token in tokens {
                    guard token.range.location + token.range.length <= fullLength else { continue }
                    storage.addAttribute(
                        .foregroundColor,
                        value: palette.color(for: token.kind).nsColor,
                        range: token.range
                    )
                }

                let matchColor = palette.searchMatchBackground.nsColor
                let activeMatchColor = palette.activeSearchMatchBackground.nsColor
                for (index, match) in searchMatches.enumerated() {
                    guard match.location >= 0,
                          match.length > 0,
                          match.location + match.length <= fullLength else { continue }
                    let bgColor = (index == activeMatchIndex) ? activeMatchColor : matchColor
                    storage.addAttribute(.backgroundColor, value: bgColor, range: match)
                }
                storage.endEditing()
            }
        }
    }

    final class LSLGutterRulerView: NSRulerView {
        private weak var textView: NSTextView?
        private var activeLine: Int = 1
        private var errorLines: Set<Int> = []
        private var palette: LSLSyntaxPalette?

        init(scrollView: NSScrollView, textView: NSTextView) {
            self.textView = textView
            super.init(scrollView: scrollView, orientation: .verticalRuler)
            clientView = textView
            ruleThickness = 42
        }

        @available(*, unavailable)
        required init(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func update(activeLine: Int, errorLines: Set<Int>, palette: LSLSyntaxPalette) {
            self.activeLine = activeLine
            self.errorLines = errorLines
            self.palette = palette
            let lineTotal = LSLEditorRules.lineCount(in: textView?.string ?? "")
            let digits = max(3, String(lineTotal).count)
            let desiredThickness = CGFloat(digits) * 8.5 + 18.0
            if abs(desiredThickness - ruleThickness) > 0.5 {
                ruleThickness = desiredThickness
            }
            needsDisplay = true
        }

        override func drawHashMarksAndLabels(in rect: NSRect) {
            guard let textView,
                  let layoutManager = textView.layoutManager,
                  let textContainer = textView.textContainer,
                  let palette else { return }

            palette.gutterBackground.nsColor.setFill()
            rect.fill()

            palette.gutterSeparator.nsColor.setFill()
            NSRect(x: bounds.width - 1.0, y: rect.minY, width: 1.0, height: rect.height).fill()

            let basePointSize = max(10.0, (textView.font?.pointSize ?? NSFont.systemFontSize) - 1.5)
            let regularFont = NSFont.monospacedDigitSystemFont(ofSize: basePointSize, weight: .regular)
            let boldFont = NSFont.monospacedDigitSystemFont(ofSize: basePointSize, weight: .bold)

            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right

            let visibleRect = scrollView?.documentVisibleRect ?? textView.visibleRect
            let insetHeight = textView.textContainerInset.height
            let source = textView.string

            if source.isEmpty {
                drawLineNumber(
                    1,
                    y: insetHeight - visibleRect.minY,
                    height: regularFont.ascender - regularFont.descender + 4.0,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    paragraph: paragraph,
                    palette: palette
                )
                return
            }

            let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
            let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
            let lineStarts = LSLEditorRules.lineStartUTF16Offsets(in: source)
            let totalUTF16 = (source as NSString).length

            var lo = 0
            var hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= visibleCharRange.location {
                    lo = mid
                } else {
                    hi = mid - 1
                }
            }
            let firstLineIndex = max(0, lo - 1)
            let visibleEndChar = visibleCharRange.location + visibleCharRange.length

            for lineIdx in firstLineIndex ..< lineStarts.count {
                let charOffset = lineStarts[lineIdx]
                if charOffset > visibleEndChar, lineIdx > firstLineIndex + 1 {
                    break
                }

                let lineNumber = lineIdx + 1
                let fragmentRect: NSRect
                if charOffset < totalUTF16 {
                    let glyphIndex = layoutManager.glyphIndexForCharacter(at: charOffset)
                    fragmentRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
                } else if layoutManager.extraLineFragmentRect.height > 0 {
                    fragmentRect = layoutManager.extraLineFragmentRect
                } else {
                    continue
                }

                let yPos = fragmentRect.minY + insetHeight - visibleRect.minY
                if yPos + fragmentRect.height < rect.minY { continue }
                if yPos > rect.maxY { break }

                drawLineNumber(
                    lineNumber,
                    y: yPos,
                    height: fragmentRect.height,
                    regularFont: regularFont,
                    boldFont: boldFont,
                    paragraph: paragraph,
                    palette: palette
                )
            }
        }

        private func drawLineNumber(
            _ lineNumber: Int,
            y: CGFloat,
            height: CGFloat,
            regularFont: NSFont,
            boldFont: NSFont,
            paragraph: NSParagraphStyle,
            palette: LSLSyntaxPalette
        ) {
            let isActive = lineNumber == activeLine
            let isError = errorLines.contains(lineNumber)

            if isError {
                palette.gutterErrorBackground.nsColor.setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1.0, height: height).fill()

                let dotSize: CGFloat = 5.0
                let dotRect = NSRect(
                    x: 4.0,
                    y: y + (height - dotSize) * 0.5,
                    width: dotSize,
                    height: dotSize
                )
                palette.gutterErrorText.nsColor.setFill()
                NSBezierPath(ovalIn: dotRect).fill()
            } else if isActive {
                palette.gutterActiveLineBackground.nsColor.setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1.0, height: height).fill()
            }

            let font = (isActive || isError) ? boldFont : regularFont
            let textColor: NSColor = if isError {
                palette.gutterErrorText.nsColor
            } else if isActive {
                palette.gutterActiveLineText.nsColor
            } else {
                palette.gutterText.nsColor
            }

            let label = "\(lineNumber)" as NSString
            let lineHeight = font.ascender - font.descender
            let textY = y + max(0, (height - lineHeight) * 0.5)
            let drawRect = NSRect(x: 10.0, y: textY, width: max(0, bounds.width - 16.0), height: lineHeight + 2.0)
            label.draw(
                in: drawRect,
                withAttributes: [
                    .font: font,
                    .foregroundColor: textColor,
                    .paragraphStyle: paragraph,
                ]
            )
        }
    }
#endif
