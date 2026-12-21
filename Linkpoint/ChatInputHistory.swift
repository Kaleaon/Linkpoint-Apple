// Mirror cycle 798 (iOS): sent-message history recall for the
// chat composers — the history half of Android 31748b7a
// ("Add shared chat input history recall and @mention
// autocomplete", core ChatComposerAssist.kt). The @mention half
// already exists on iOS as MentionCompletion chip completion
// (ChatModernisation.swift), so it is not duplicated here.
//
// iOS translation, not a copy: Android cycles with Up/Down
// hardware keys. On iOS the same buffer is driven by (a) a
// touch recall chip row above the keyboard, inside the safe
// area, in the single-window composer, and (b) hardware
// keyboard Up/Down when one is attached. One buffer per chat
// thread; the unsent draft is preserved across recall and
// restored when stepping past the newest sent line, so a
// background/foreground cycle mid-recall never eats the draft.
// UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

import Foundation

/// Bounded sent-message history buffer for a single chat
/// thread. Preserves the active unsent draft while cycling
/// backward (older) and forward (newer) through previously
/// sent lines, and skips consecutive duplicate entries.
struct ChatInputHistoryBuffer: Equatable {
    /// Android `DEFAULT_MAX_ENTRIES`.
    static let defaultMaxEntries = 50

    let maxEntries: Int
    private(set) var entries: [String] = []
    private var cursor: Int?
    private var savedDraft: String?

    init(maxEntries: Int = ChatInputHistoryBuffer.defaultMaxEntries) {
        precondition(maxEntries > 0, "maxEntries must be positive")
        self.maxEntries = maxEntries
    }

    var size: Int { entries.count }
    var hasHistory: Bool { !entries.isEmpty }
    var isRecalling: Bool { cursor != nil }
    var canRecallPrevious: Bool {
        !entries.isEmpty && (cursor == nil || (cursor ?? 0) > 0)
    }

    var canRecallNext: Bool { cursor != nil }

    /// Records a sent line: blank lines are ignored,
    /// consecutive duplicates are suppressed, and the oldest
    /// entries are evicted beyond `maxEntries`. Recording
    /// exits recall mode.
    mutating func record(_ line: String) {
        if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return
        }
        if entries.last != line {
            entries.append(line)
            while entries.count > maxEntries {
                entries.removeFirst()
            }
        }
        cancelRecall()
    }

    /// Steps backward to an older sent line. When entering
    /// recall from an active draft, `currentDraft` is
    /// preserved so stepping forward past the newest sent
    /// line restores it. Nil when there is nothing older.
    mutating func recallPrevious(currentDraft: String) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let current = cursor else {
            savedDraft = currentDraft
            cursor = entries.count - 1
            return entries[entries.count - 1]
        }
        guard current > 0 else { return nil }
        cursor = current - 1
        return entries[current - 1]
    }

    /// Steps forward to a newer sent line, or exits recall
    /// and restores the saved draft when stepping past the
    /// newest sent line. Nil when not recalling.
    mutating func recallNext() -> String? {
        guard let current = cursor else { return nil }
        if current < entries.count - 1 {
            cursor = current + 1
            return entries[current + 1]
        }
        let restored = savedDraft ?? ""
        cancelRecall()
        return restored
    }

    /// Exits recall mode (for example when the resident
    /// manually edits the composer text).
    mutating func cancelRecall() {
        cursor = nil
        savedDraft = nil
    }

    mutating func clear() {
        entries.removeAll()
        cancelRecall()
    }

    /// Pure ring-buffer append for immutable history stores:
    /// ignores blank lines, suppresses consecutive
    /// duplicates, and evicts oldest entries beyond
    /// `maxEntries`.
    static func appendLine(
        _ existing: [String],
        _ line: String,
        maxEntries: Int = ChatInputHistoryBuffer.defaultMaxEntries
    ) -> [String] {
        precondition(maxEntries > 0, "maxEntries must be positive")
        if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return existing
        }
        if existing.last == line { return existing }
        let overflow = (existing.count + 1) - maxEntries
        if overflow > 0 {
            return Array(existing.dropFirst(overflow)) + [line]
        }
        return existing + [line]
    }

    /// Whether hardware Up/Down arrow keys should cycle
    /// sent-message history: plain arrows cycle in
    /// single-line inputs; inside multi-line text blocks
    /// Control must be held so plain arrows keep moving the
    /// text cursor between lines. Touch recall chips are
    /// unaffected by this gate.
    static func shouldHandleHistoryKey(
        text: String, isControlPressed: Bool
    ) -> Bool {
        isControlPressed || !text.contains("\n")
    }
}

/// Session 1679: idle chat-assist collapse (Android
/// `86f23a98`). The assist strip renders only while
/// `@mention` suggestions or active sent-message recall are
/// present, collapsing to zero height when idle; the recall
/// entry point moves inline into the composer row, shown
/// only with history, not already recalling, and an empty
/// draft. Mention selection already commits immediately on
/// iOS (no IME composing-span deferral to remove).
enum ChatComposerAssistPolicy {
    static func showsHistoryStrip(isRecalling: Bool) -> Bool {
        isRecalling
    }

    static func showsInlineRecallTrigger(
        hasHistory: Bool,
        isRecalling: Bool,
        draftIsEmpty: Bool
    ) -> Bool {
        hasHistory && !isRecalling && draftIsEmpty
    }
}
