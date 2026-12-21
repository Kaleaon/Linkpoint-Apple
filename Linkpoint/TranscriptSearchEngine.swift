// TranscriptSearchEngine.swift — pure-Swift inline transcript search engine,
// match navigation state, AttributedString highlight composition, and IM
// inbox filter predicates (mirroring Android TranscriptSearch.kt).
//
// Free of UIKit and linkpoint_base imports so LinkpointCore compiles and runs
// unit tests cleanly on both macOS and Linux via `swift test`.

import Foundation
import SwiftUI

/// Which rendered text slot inside a transcript row produced a search match.
enum TranscriptSearchField: Equatable, Hashable, Sendable {
    case sender
    case body
}

/// One searchable transcript line already projected through RLVa `@shownames`
/// anonymization so hidden resident names are never indexed.
struct SearchableTranscriptItem: Equatable, Sendable {
    let messageIndex: Int
    let messageId: Int64
    let senderHeader: String
    let displayBody: String
}

/// One ordered literal substring match inside a live transcript.
struct TranscriptSearchMatch: Equatable, Hashable, Sendable {
    let messageIndex: Int
    let messageId: Int64
    let field: TranscriptSearchField
    let occurrenceIndex: Int
    /// UTF-16 offset range within the matched field (`senderHeader` or `displayBody`).
    let utf16Range: Range<Int>
}

/// Contrast-verified highlight colors for soft (inactive) and strong (active)
/// inline search matches derived from the active `LinkpointScheme`.
struct TranscriptSearchHighlightColors: Equatable {
    let activeBackground: Color
    let activeForeground: Color
    let inactiveBackground: Color
    let inactiveForeground: Color
}

/// Pure-Swift inline transcript search and IM inbox filter helpers.
enum TranscriptSearchEngine {
    static let localChatChannelKey = "local"
    static let anonymizedResidentName = "Resident"

    static func imChannelKey(partnerId: UUID) -> String {
        "im_\(partnerId.uuidString.lowercased())"
    }

    static func groupChannelKey(groupId: UUID) -> String {
        "group_\(groupId.uuidString.lowercased())"
    }

    /// Finds all non-overlapping, case-insensitive literal substring match
    /// UTF-16 ranges for `query` in `text`. Regex metacharacters are treated
    /// strictly as literals.
    static func findCaseInsensitiveRanges(
        in text: String,
        query: String
    ) -> [Range<Int>] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, !text.isEmpty else { return [] }
        let nsText = text as NSString
        let totalLength = nsText.length
        let needleLength = (needle as NSString).length
        guard needleLength > 0, needleLength <= totalLength else { return [] }

        var ranges: [Range<Int>] = []
        var searchLocation = 0
        while searchLocation <= totalLength - needleLength {
            let remaining = NSRange(
                location: searchLocation,
                length: totalLength - searchLocation
            )
            let found = nsText.range(
                of: needle,
                options: [.caseInsensitive, .literal],
                range: remaining
            )
            guard found.location != NSNotFound, found.length > 0 else {
                break
            }
            let end = found.location + found.length
            ranges.append(found.location ..< end)
            searchLocation = end
        }
        return ranges
    }

    /// Computes ordered in-memory search matches across sender headers and
    /// rendered message bodies.
    static func computeTranscriptSearchMatches(
        items: [SearchableTranscriptItem],
        query: String
    ) -> [TranscriptSearchMatch] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, !items.isEmpty else { return [] }

        var matches: [TranscriptSearchMatch] = []
        for item in items {
            let senderRanges = findCaseInsensitiveRanges(
                in: item.senderHeader,
                query: needle
            )
            for (occurrence, range) in senderRanges.enumerated() {
                matches.append(
                    TranscriptSearchMatch(
                        messageIndex: item.messageIndex,
                        messageId: item.messageId,
                        field: .sender,
                        occurrenceIndex: occurrence,
                        utf16Range: range
                    )
                )
            }
            let bodyRanges = findCaseInsensitiveRanges(
                in: item.displayBody,
                query: needle
            )
            for (occurrence, range) in bodyRanges.enumerated() {
                matches.append(
                    TranscriptSearchMatch(
                        messageIndex: item.messageIndex,
                        messageId: item.messageId,
                        field: .body,
                        occurrenceIndex: occurrence,
                        utf16Range: range
                    )
                )
            }
        }
        return matches
    }

    /// Formats the 1-based inline match counter, e.g. `"2 / 5"` or `"0 / 0"`.
    static func formatMatchCounter(
        activeIndex: Int,
        totalMatches: Int
    ) -> String {
        guard totalMatches > 0, activeIndex >= 0, activeIndex < totalMatches else {
            return "0 / 0"
        }
        return "\(activeIndex + 1) / \(totalMatches)"
    }

    /// Returns the active occurrence index if `activeMatch` targets the given
    /// `messageId` and `field`, or `nil` otherwise.
    static func activeOccurrenceIndex(
        activeMatch: TranscriptSearchMatch?,
        messageId: Int64,
        field: TranscriptSearchField
    ) -> Int? {
        guard let activeMatch,
              activeMatch.messageId == messageId,
              activeMatch.field == field
        else {
            return nil
        }
        return activeMatch.occurrenceIndex
    }

    /// Builds RLVa-safe `SearchableTranscriptItem` entries from any
    /// `ChatTranscriptLine` sequence (`ImChatEntry` or `GroupChatEntry`).
    static func searchableItems<Entry: ChatTranscriptLine>(
        from lines: [Entry],
        fallbackSenderName: String?,
        hideResidentNames: Bool
    ) -> [SearchableTranscriptItem] {
        lines.enumerated().map { index, line in
            let sender = ChatTranscriptView<Entry>.displaySenderName(
                fromName: line.fromName,
                outgoing: line.outgoing,
                fallback: fallbackSenderName,
                hideResidentNames: hideResidentNames
            )
            return SearchableTranscriptItem(
                messageIndex: index,
                messageId: line.id,
                senderHeader: sender,
                displayBody: line.text
            )
        }
    }

    /// Builds WCAG-contrast-verified highlight colors for inactive (soft) and
    /// active (strong) search matches from the active theme scheme.
    static func highlightColors(
        for scheme: LinkpointScheme
    ) -> TranscriptSearchHighlightColors {
        let activeBg = scheme.secondary
        let activeFg = ColorContrast.bestOnColor(
            container: activeBg,
            preferred: scheme.onSecondary,
            alternate: scheme.onSurface
        )
        let inactiveBg = ColorContrast.blend(
            scheme.surface,
            scheme.secondaryContainer,
            fraction: 0.72
        )
        let inactiveFg = ColorContrast.bestOnColor(
            container: inactiveBg,
            preferred: scheme.onSecondaryContainer,
            alternate: scheme.onSurface
        )
        return TranscriptSearchHighlightColors(
            activeBackground: activeBg.color,
            activeForeground: activeFg.color,
            inactiveBackground: inactiveBg.color,
            inactiveForeground: inactiveFg.color
        )
    }

    /// Layers soft and active search match highlights onto an existing
    /// `AttributedString` (such as linkified + keyword-highlighted text)
    /// without stripping `.link` attributes or breaking `OpenURLAction`.
    static func highlighted(
        _ attributed: AttributedString,
        rawText: String,
        query: String,
        activeOccurrenceIndex: Int?,
        colors: TranscriptSearchHighlightColors
    ) -> AttributedString {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return attributed }

        let displayedText = String(attributed.characters)
        let targetText = displayedText == rawText ? rawText : displayedText
        let ranges = findCaseInsensitiveRanges(in: targetText, query: needle)
        guard !ranges.isEmpty else { return attributed }

        var result = attributed
        for (idx, utf16Range) in ranges.enumerated() {
            let lower = String.Index(utf16Offset: utf16Range.lowerBound, in: targetText)
            let upper = String.Index(utf16Offset: utf16Range.upperBound, in: targetText)
            guard let aLower = AttributedString.Index(lower, within: result),
                  let aUpper = AttributedString.Index(upper, within: result),
                  aLower < aUpper
            else {
                continue
            }
            if idx == activeOccurrenceIndex {
                result[aLower ..< aUpper].backgroundColor = colors.activeBackground
                result[aLower ..< aUpper].foregroundColor = colors.activeForeground
                result[aLower ..< aUpper].inlinePresentationIntent = .stronglyEmphasized
            } else {
                result[aLower ..< aUpper].backgroundColor = colors.inactiveBackground
                result[aLower ..< aUpper].foregroundColor = colors.inactiveForeground
            }
        }
        return result
    }

    /// Builds a highlighted `AttributedString` for plain text such as sender
    /// headers or system chat lines.
    static func highlightedPlainText(
        _ text: String,
        query: String,
        activeOccurrenceIndex: Int?,
        colors: TranscriptSearchHighlightColors
    ) -> AttributedString {
        highlighted(
            AttributedString(text),
            rawText: text,
            query: query,
            activeOccurrenceIndex: activeOccurrenceIndex,
            colors: colors
        )
    }

    // MARK: - IM Inbox Filter Predicates

    /// Pure-Swift filter predicate for 1:1 IM threads in the Messages inbox.
    /// When `hideResidentNames` is true (`@shownames=n`), only the anonymized
    /// display name (`"Resident"`) and message body preview are searchable so
    /// hidden partner names never match or leak.
    static func matchesImInboxQuery(
        query: String,
        partnerName: String,
        preview: String,
        hideResidentNames: Bool = false
    ) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let visibleName = hideResidentNames ? anonymizedResidentName : partnerName
        return containsCaseInsensitive(visibleName, needle)
            || containsCaseInsensitive(preview, needle)
    }

    /// Pure-Swift filter predicate for active conference sessions in the
    /// Messages inbox. Respects `hideResidentNames` for conference titles and
    /// latest sender previews.
    static func matchesConferenceInboxQuery(
        query: String,
        title: String?,
        latestSenderName: String?,
        latestMessageText: String?,
        fallbackSubtitle: String = "Conference IM",
        hideResidentNames: Bool = false
    ) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let visibleTitle: String
        if hideResidentNames || title?.isEmpty != false {
            visibleTitle = fallbackSubtitle
        } else {
            visibleTitle = title ?? fallbackSubtitle
        }
        if containsCaseInsensitive(visibleTitle, needle) {
            return true
        }
        if let latestMessageText, containsCaseInsensitive(latestMessageText, needle) {
            return true
        }
        if let latestSenderName {
            let visibleSender = hideResidentNames ? anonymizedResidentName : latestSenderName
            if containsCaseInsensitive(visibleSender, needle) {
                return true
            }
        }
        return false
    }

    /// Pure-Swift filter predicate for pending conference invitations in the
    /// Messages inbox. Respects `hideResidentNames` so hidden inviter names
    /// return zero matches.
    static func matchesConferenceInviteInboxQuery(
        query: String,
        fromName: String,
        text: String,
        fallbackSubtitle: String = "Conference IM",
        hideResidentNames: Bool = false
    ) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        let visibleFrom: String
        if fromName.isEmpty {
            visibleFrom = fallbackSubtitle
        } else if hideResidentNames {
            visibleFrom = anonymizedResidentName
        } else {
            visibleFrom = fromName
        }
        return containsCaseInsensitive(visibleFrom, needle)
            || containsCaseInsensitive(text, needle)
    }

    private static func containsCaseInsensitive(_ text: String, _ needle: String) -> Bool {
        !findCaseInsensitiveRanges(in: text, query: needle).isEmpty
    }
}

/// Pure-Swift state holder for in-thread inline transcript search.
/// Manages open state, trimmed query, wrapping previous/next navigation,
/// revision counters for `ScrollViewReader` jumps, and `1 / N` counter formatting.
struct TranscriptSearchState: Equatable, Sendable {
    private(set) var isOpen: Bool
    private(set) var query: String
    private(set) var activeMatchIndex: Int
    private(set) var navigationRevision: Int
    private var lastSyncedQuery: String

    init(
        isOpen: Bool = false,
        query: String = "",
        activeMatchIndex: Int = -1,
        navigationRevision: Int = 0
    ) {
        self.isOpen = isOpen
        self.query = isOpen ? query : ""
        let trimmed = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if isOpen, !trimmed.isEmpty {
            self.activeMatchIndex = max(activeMatchIndex, -1)
            lastSyncedQuery = activeMatchIndex >= 0 ? trimmed : ""
        } else {
            self.activeMatchIndex = -1
            lastSyncedQuery = ""
        }
        self.navigationRevision = navigationRevision
    }

    var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var hasActiveQuery: Bool {
        isOpen && !trimmedQuery.isEmpty
    }

    func formattedCounter(totalMatches: Int) -> String {
        TranscriptSearchEngine.formatMatchCounter(
            activeIndex: activeMatchIndex,
            totalMatches: totalMatches
        )
    }

    func activeMatch(in matches: [TranscriptSearchMatch]) -> TranscriptSearchMatch? {
        guard isOpen, activeMatchIndex >= 0, activeMatchIndex < matches.count else {
            return nil
        }
        return matches[activeMatchIndex]
    }

    mutating func open() {
        if !isOpen {
            isOpen = true
        }
    }

    mutating func close() {
        isOpen = false
        query = ""
        activeMatchIndex = -1
        lastSyncedQuery = ""
    }

    mutating func toggle() {
        if isOpen {
            close()
        } else {
            open()
        }
    }

    mutating func updateQuery(_ newQuery: String) {
        query = newQuery
        if newQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeMatchIndex = -1
            lastSyncedQuery = ""
        }
    }

    /// Synchronizes `activeMatchIndex` with the latest computed `matches`.
    /// When the trimmed query changes or the active index falls out of bounds,
    /// jumps to the newest match (`matches.count - 1`) and bumps
    /// `navigationRevision`.
    mutating func syncMatches(_ matches: [TranscriptSearchMatch]) {
        let trimmed = trimmedQuery
        guard isOpen, !trimmed.isEmpty, !matches.isEmpty else {
            activeMatchIndex = -1
            lastSyncedQuery = trimmed
            return
        }
        if trimmed != lastSyncedQuery || activeMatchIndex < 0 || activeMatchIndex >= matches.count {
            activeMatchIndex = matches.count - 1
            lastSyncedQuery = trimmed
            navigationRevision += 1
        }
    }

    /// Moves to the previous (older) match, wrapping from the first match to the last.
    mutating func previousMatch(totalMatches: Int) {
        guard totalMatches > 0 else {
            activeMatchIndex = -1
            return
        }
        if activeMatchIndex <= 0 {
            activeMatchIndex = totalMatches - 1
        } else {
            activeMatchIndex -= 1
        }
        navigationRevision += 1
    }

    /// Moves to the next (newer) match, wrapping from the last match to the first.
    mutating func nextMatch(totalMatches: Int) {
        guard totalMatches > 0 else {
            activeMatchIndex = -1
            return
        }
        if activeMatchIndex < 0 || activeMatchIndex >= totalMatches - 1 {
            activeMatchIndex = 0
        } else {
            activeMatchIndex += 1
        }
        navigationRevision += 1
    }
}
