// ChatAutoReplaceStore.swift — `@MainActor @Observable` persistence store and
// live composer controller for Firestorm-compatible chat auto-replace.
//
// Pure Foundation + Observation (`#if canImport(UIKit)` / `#if canImport(AppKit)`
// for IME marked-text range detection) so `LinkpointCore` compiles and unit-tests
// directly under `swift test`.

import Foundation
import Observation
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Detects whether an active platform IME composition (`markedTextRange` / `hasMarkedText`)
/// is in progress so live word-boundary replacement never mutates CJK or dead-key text
/// mid-composition.
enum ChatAutoReplaceImeState {
    @MainActor
    static func hasActiveMarkedText() -> Bool {
        #if canImport(UIKit)
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows where window.isKeyWindow {
                    if let responder = findFirstResponder(in: window),
                       let textInput = responder as? UITextInput,
                       textInput.markedTextRange != nil {
                        return true
                    }
                }
            }
            return false
        #elseif canImport(AppKit)
            if let textInput = NSApp?.keyWindow?.firstResponder as? NSTextInputClient {
                return textInput.hasMarkedText()
            }
            return false
        #else
            return false
        #endif
    }

    #if canImport(UIKit)
        @MainActor
        private static func findFirstResponder(in root: UIView) -> UIView? {
            var stack: [UIView] = [root]
            while let current = stack.popLast() {
                if current.isFirstResponder {
                    return current
                }
                stack.append(contentsOf: current.subviews)
            }
            return nil
        }
    #endif
}

/// Accessible auto-dismiss timeout calculation for transient Undo banners.
enum ChatAutoReplaceAccessibleTimeout {
    /// Base auto-dismiss duration: 6,000 ms (matching Linkpoint-Android).
    static let baseTimeoutMs: UInt64 = 6_000
    /// Extended auto-dismiss duration when VoiceOver or assistive technologies are active.
    static let assistiveTechTimeoutMs: UInt64 = 12_000

    static func resolveTimeoutMs(assistiveTechActive: Bool) -> UInt64 {
        assistiveTechActive ? assistiveTechTimeoutMs : baseTimeoutMs
    }

    @MainActor
    static func currentTimeoutMs() -> UInt64 {
        resolveTimeoutMs(assistiveTechActive: isAssistiveTechnologyActive())
    }

    @MainActor
    static func isAssistiveTechnologyActive() -> Bool {
        #if canImport(UIKit)
            return UIAccessibility.isVoiceOverRunning
                || UIAccessibility.isSwitchControlRunning
                || UIAccessibility.isAssistiveTouchRunning
        #elseif canImport(AppKit)
            return NSWorkspace.shared.isVoiceOverEnabled
                || NSWorkspace.shared.isSwitchControlEnabled
        #else
            return false
        #endif
    }
}

/// Persists chat auto-replace enabled state and priority-ordered rule lists in `UserDefaults`,
/// falling back safely to `DefaultAutoReplaceLists.defaults()` when stored data is missing or corrupt.
@MainActor
@Observable
final class ChatAutoReplaceStore {
    static let enabledDefaultsKey = "linkpoint.chatAutoReplace.enabled"
    static let listsXmlDefaultsKey = "linkpoint.chatAutoReplace.listsXml"

    static let shared = ChatAutoReplaceStore()

    private(set) var isEnabled: Bool
    private(set) var lists: [AutoReplaceList]

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: Self.enabledDefaultsKey)
        self.lists = Self.loadLists(from: defaults)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledDefaultsKey)
    }

    func setLists(_ newLists: [AutoReplaceList]) {
        lists = newLists
        let xml = AutoReplaceLlsdCodec.exportToXml(newLists)
        defaults.set(xml, forKey: Self.listsXmlDefaultsKey)
    }

    @discardableResult
    func addList(named name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if lists.contains(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return false
        }
        var updated = lists
        updated.append(AutoReplaceList(name: trimmed, entries: [:]))
        setLists(updated)
        return true
    }

    func deleteList(named name: String) {
        let updated = lists.filter { $0.name != name }
        setLists(updated)
    }

    func moveList(at index: Int, delta: Int) {
        let target = index + delta
        guard lists.indices.contains(index),
              lists.indices.contains(target),
              index != target
        else {
            return
        }
        var updated = lists
        let item = updated.remove(at: index)
        updated.insert(item, at: target)
        setLists(updated)
    }

    func moveLists(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = lists
        let moving = source.sorted().map { updated[$0] }
        for idx in source.sorted(by: >) {
            updated.remove(at: idx)
        }
        let adjustedDest = destination - source.filter { $0 < destination }.count
        let clampedDest = min(max(0, adjustedDest), updated.count)
        updated.insert(contentsOf: moving, at: clampedDest)
        setLists(updated)
    }

    @discardableResult
    func upsertEntry(
        inList listName: String,
        originalKeyword: String? = nil,
        keyword: String,
        replacement: String
    ) -> Bool {
        let cleanKeyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKeyword.isEmpty, !replacement.isEmpty else { return false }
        var changed = false
        let updated = lists.map { list -> AutoReplaceList in
            guard list.name == listName else { return list }
            var entries = list.entries
            if let originalKeyword, originalKeyword != cleanKeyword {
                entries.removeValue(forKey: originalKeyword)
            }
            entries[cleanKeyword] = replacement
            changed = true
            return AutoReplaceList(name: list.name, entries: entries)
        }
        if changed {
            setLists(updated)
        }
        return changed
    }

    func deleteEntry(inList listName: String, keyword: String) {
        let updated = lists.map { list -> AutoReplaceList in
            guard list.name == listName else { return list }
            var entries = list.entries
            entries.removeValue(forKey: keyword)
            return AutoReplaceList(name: list.name, entries: entries)
        }
        setLists(updated)
    }

    /// Merges imported lists into the existing list set (matching Android `ViewerHost.importAutoReplaceLists`):
    /// lists with a matching name (case-insensitive) merge their entries in place; new lists are appended.
    func importLists(_ imported: [AutoReplaceList]) {
        guard !imported.isEmpty else { return }
        var merged = lists
        for incoming in imported {
            if let existingIdx = merged.firstIndex(where: {
                $0.name.caseInsensitiveCompare(incoming.name) == .orderedSame
            }) {
                var combinedEntries = merged[existingIdx].entries
                for (keyword, replacement) in incoming.entries {
                    combinedEntries[keyword] = replacement
                }
                merged[existingIdx] = AutoReplaceList(
                    name: merged[existingIdx].name,
                    entries: combinedEntries
                )
            } else {
                merged.append(incoming)
            }
        }
        setLists(merged)
    }

    func resetToDefaults() {
        setLists(DefaultAutoReplaceLists.defaults())
    }

    private static func loadLists(from defaults: UserDefaults) -> [AutoReplaceList] {
        guard let rawXml = defaults.string(forKey: listsXmlDefaultsKey) else {
            return DefaultAutoReplaceLists.defaults()
        }
        switch AutoReplaceLlsdCodec.importFromXml(rawXml) {
        case .success(let parsed):
            return parsed
        case .failure:
            return DefaultAutoReplaceLists.defaults()
        }
    }
}

/// Coordinates live word-boundary auto-replace, IME marked-text deferral, one-tap Undo,
/// undone-token suppression, send-time final-word expansion, and accessible Undo banner
/// auto-dismissal for a single chat composer instance.
@MainActor
@Observable
final class ChatAutoReplaceController {
    private(set) var pendingUndo: AutoReplaceEdit?
    private(set) var suppressed: AutoReplaceSuppression?
    private(set) var lastCursorPosition: Int = 0

    @ObservationIgnored private var lastKnownText: String = ""
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private let hasMarkedTextProvider: @MainActor () -> Bool
    @ObservationIgnored private let timeoutMsProvider: @MainActor () -> UInt64

    init(
        hasMarkedTextProvider: (@MainActor () -> Bool)? = nil,
        timeoutMsProvider: (@MainActor () -> UInt64)? = nil
    ) {
        self.hasMarkedTextProvider = hasMarkedTextProvider ?? { ChatAutoReplaceImeState.hasActiveMarkedText() }
        self.timeoutMsProvider = timeoutMsProvider ?? { ChatAutoReplaceAccessibleTimeout.currentTimeoutMs() }
    }

    /// Processes a composer text change and returns the replacement text if live
    /// auto-replace triggered, or `nil` when no mutation should occur.
    func handleTextChange(
        from previousText: String,
        to currentText: String,
        cursorPosition: Int? = nil,
        store: ChatAutoReplaceStore,
        isLocalChat: Bool,
        commandLineEnabled: Bool = true,
        isViewerCommandInput: (String) -> Bool = { _ in false }
    ) -> String? {
        if currentText == lastKnownText {
            return nil
        }

        if currentText.isEmpty {
            resetTransientState()
            lastKnownText = ""
            lastCursorPosition = 0
            return nil
        }

        if let currentSuppression = suppressed, !currentSuppression.stillPresent(in: currentText) {
            suppressed = nil
        }

        let effectiveCursor = cursorPosition ?? ChatAutoReplaceEngine.inferredInsertionCursorPosition(
            previousText: previousText,
            currentText: currentText
        )

        // Never mutate text while an IME marked text range is active or auto-replace is off.
        if hasMarkedTextProvider() || !store.isEnabled || store.lists.isEmpty {
            lastKnownText = currentText
            lastCursorPosition = effectiveCursor
            if !store.isEnabled {
                clearPendingUndo()
            }
            return nil
        }

        if let edit = ChatAutoReplaceEngine.tryLiveReplace(
            previousText: previousText,
            currentText: currentText,
            cursorPosition: effectiveCursor,
            lists: store.lists,
            isLocalChat: isLocalChat,
            commandLineEnabled: commandLineEnabled,
            isViewerCommandInput: isViewerCommandInput,
            suppressed: suppressed
        ) {
            lastKnownText = edit.text
            lastCursorPosition = edit.cursorPosition
            presentPendingUndo(edit)
            return edit.text
        }

        if pendingUndo != nil, currentText.count < previousText.count {
            clearPendingUndo()
        }
        lastKnownText = currentText
        lastCursorPosition = effectiveCursor
        return nil
    }

    /// Reverts the most recent live auto-replace edit, records suppression for that token,
    /// and returns the restored original text.
    func undo() -> String? {
        guard let edit = pendingUndo else { return nil }
        suppressed = AutoReplaceSuppression(
            startIndex: edit.replacementStart,
            keyword: edit.originalKeyword
        )
        clearPendingUndo()
        lastKnownText = edit.originalText
        lastCursorPosition = min(max(0, edit.originalCursorPosition), edit.originalText.count)
        return edit.originalText
    }

    /// Expands the trailing word on Send unless auto-replace is disabled, the input is
    /// a viewer command, or the token was explicitly reverted via Undo.
    func expandForSend(
        _ outgoing: String,
        store: ChatAutoReplaceStore,
        isLocalChat: Bool,
        commandLineEnabled: Bool = true,
        isViewerCommandInput: (String) -> Bool = { _ in false }
    ) -> String {
        guard store.isEnabled, !store.lists.isEmpty else {
            return outgoing
        }
        return ChatAutoReplaceEngine.expandFinalWordOnSend(
            text: outgoing,
            lists: store.lists,
            isLocalChat: isLocalChat,
            commandLineEnabled: commandLineEnabled,
            isViewerCommandInput: isViewerCommandInput,
            suppressed: suppressed
        )
    }

    /// Clears pending Undo banner and suppression state (e.g. after sending or switching threads).
    func resetTransientState() {
        clearPendingUndo()
        suppressed = nil
        lastKnownText = ""
        lastCursorPosition = 0
    }

    /// Synchronizes internal state after programmatic text updates (such as `@mention` completion)
    /// so the programmatic insertion does not re-trigger live expansion.
    func syncExternalText(_ text: String) {
        lastKnownText = text
        lastCursorPosition = text.count
        if text.isEmpty {
            resetTransientState()
        }
    }

    private func presentPendingUndo(_ edit: AutoReplaceEdit) {
        dismissTask?.cancel()
        pendingUndo = edit
        let timeoutMs = timeoutMsProvider()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: timeoutMs * 1_000_000)
            guard !Task.isCancelled else { return }
            if self?.pendingUndo == edit {
                self?.pendingUndo = nil
            }
        }
    }

    private func clearPendingUndo() {
        dismissTask?.cancel()
        dismissTask = nil
        pendingUndo = nil
    }
}
