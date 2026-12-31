// Linkpoint for iOS — chat modernisation (mirror cycle 139,
// linkpoint-pc be19cf5b slice 2, local twin c257520).
//
// The three chat behaviours the modern viewers converged on and
// the bridge lacked: @mentions (official viewer 26.5 /
// Firestorm), per-group snooze (Catznip, where group snoozing
// originated), and torn-off IM conversations (Firestorm-style
// detachable windows). Pure logic here mirrors
// `app/src/main/kotlin/app/linkpoint/pc/ChatModern.kt`
// (blob 264b4427, 8,462 bytes, at c257520 — the same content as
// remote be19cf5b, verified by tree); the wiring lives in
// SessionBridge (group snoozes, detached registry, IM mirror,
// mention flags) and the views (Groups list/session,
// composers, detached sheet).
//
// iOS parameters honoured here (never a copy of the Windows
// shell):
// - Touch-first, single-window phone/tablet: the composer
//   completion is a chip row above the field (no desktop
//   popup list); the snooze control is a Menu in the session
//   header (no JOptionPane dialog); torn-off IM has NO floating
//   desktop window on iOS — the translation is a detached
//   sheet (`DetachedConversationSheet`), presented per
//   conversation, closed by Reattach (D139.5). The sheet is
//   ready and the bridge verbs are live; its host is the
//   Messages view, which does not exist on iOS yet (O-139-4) —
//   nothing here pretends a host exists.
// - Safe areas / Dynamic Type: chips and menus use the
//   platform controls at 44–48 pt targets; no fixed heights
//   on text rows.
// - Lifecycle: snoozes persist per account in the
//   Application Support file (the AppearanceStore pattern);
//   the detached set is in-memory only, exactly like the pc
//   (its tornOffPartners is a plain var, no file).
// - Mention detection runs over the base's existing
//   `ChatEntry` fields (sender name, text, outgoing/history
//   flags — no base change needed); the local-chat call site
//   must add the `kind != .system` gate the pc's Main.kt
//   applies, when the local transcript view lands (F139.6).
//
// UNVERIFIED-ON-APPLE: no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written. This file
// compiles under Xcode when the linkpoint-base XCFramework is
// linked — it has never been compiled here. Do not present a
// Linux-side check as an Apple build.

import Foundation
import SwiftUI

// MARK: - Shared character rule

/// A mention-token character: a letter, a digit, `_` or `.` —
/// the pc's `MentionDetector.isWordChar` (ChatModern.kt).
/// A mention may only start/end at a non-word character, so
/// "Kaleaons" never mentions "Kaleaon".
private func isWordChar(_ c: Character) -> Bool {
    c.isLetter || c.isNumber || c == "_" || c == "."
}

// MARK: - @mentions

/// One detected mention: the matched span [start, endExclusive)
/// in the text (character offsets, pc-verbatim).
struct MentionMatch: Equatable {
    let start: Int
    let endExclusive: Int
    let token: String
}

/// @mention detection — a pure-Swift mirror of the pc's
/// `MentionDetector` (ChatModern.kt): whole-token matches
/// (word boundaries, case-insensitive) against the resident's
/// name forms, `@`-prefixed or bare.
enum MentionDetector {
    /// The name forms that count as addressing `fullName`: the
    /// full name, the first name, and the last name when it is
    /// not the generic "Resident" (pc-verbatim, order kept).
    static func nameForms(fullName: String) -> [String] {
        let parts = fullName.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if parts.isEmpty { return [] }
        var forms: [String] = []
        var seen = Set<String>()
        func add(_ form: String) {
            if seen.insert(form).inserted { forms.append(form) }
        }
        add(parts.joined(separator: " "))
        add(parts[0])
        if parts.count > 1, parts.last?.lowercased() != "resident" {
            add(parts.last!)
        }
        return forms
    }

    /// All mention spans in `text` for `fullName`, in order,
    /// non-overlapping. Longest form first, so "@Kaleaon
    /// Resident" wins over "@Kaleaon" (pc-verbatim).
    static func findMentions(text: String, fullName: String) -> [MentionMatch] {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return []
        }
        let forms = nameForms(fullName: fullName)
            .flatMap { ["@\($0)", $0] }
            .sorted { $0.count > $1.count }
        // Match on the lowercased text; take the token from the
        // original text at the same character offsets. Lowercasing
        // can change the character count for exotic scripts (e.g.
        // "İ"); when it does, match and tokenise on the lowercased
        // text instead — the spans stay right, only the token's
        // case may differ (F139.7).
        let original = Array(text)
        let lowered = Array(text.lowercased())
        let chars = original.count == lowered.count ? original : lowered
        let lowerForms = forms.map { Array($0.lowercased()) }
        var out: [MentionMatch] = []
        var i = 0
        while i < lowered.count {
            let atBoundary = i == 0 || !isWordChar(lowered[i - 1])
            var matched = false
            if atBoundary {
                for form in lowerForms {
                    guard i + form.count <= lowered.count else { continue }
                    if Array(lowered[i ..< (i + form.count)]) == form {
                        let end = i + form.count
                        if end >= lowered.count || !isWordChar(lowered[end]) {
                            out.append(MentionMatch(
                                start: i, endExclusive: end,
                                token: String(chars[i ..< end])
                            ))
                            i = end
                            matched = true
                            break
                        }
                    }
                }
            }
            if !matched { i += 1 }
        }
        return out
    }

    /// True when a line should be surfaced as a mention of
    /// `fullName`: a live, incoming line (never our own words,
    /// never a history row) whose text mentions the resident
    /// (pc `isMentionFor`, minus the kind gate — the call sites
    /// here are IM-only; the local-chat call site adds
    /// `kind != .system`, F139.6).
    static func isMention(
        text: String, fromName: String, outgoing: Bool,
        history: Bool, fullName: String
    ) -> Bool {
        if outgoing || history { return false }
        if fromName.lowercased() == fullName.lowercased() { return false }
        return !findMentions(text: text, fullName: fullName).isEmpty
    }
}

// MARK: - Mention completion (composer chips)

/// @mention completion for the composers: the trailing
/// "@<partial>" token and its candidates. The pc slice has no
/// composer completion (its detector is receive-side only);
/// this is the iOS translation of the same behaviour — the
/// picker the brief's parameters require, in the platform's
/// own form (a chip row, never a desktop popup).
enum MentionCompletion {
    /// At most this many chips — a phone row, not a list.
    static let maxCandidates = 8

    /// The partial name after the trailing "@", when the text
    /// ends in an "@<word-chars>" token whose "@" sits at a
    /// token boundary. Nil when the text ends mid-word, after
    /// punctuation, or with no "@" at all. A bare trailing "@"
    /// yields "" (every candidate matches).
    static func trailingMentionPrefix(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at != text.startIndex {
            if isWordChar(text[text.index(before: at)]) { return nil }
        }
        let after = text[text.index(after: at)...]
        if after.contains(where: { !isWordChar($0) }) { return nil }
        return String(after)
    }

    /// Candidate names for `prefix`: a name matches when its
    /// full name or its first name starts with the prefix
    /// (case-insensitive); `excluding` (the resident themself)
    /// never matches. Sorted case-insensitively, capped.
    static func candidates(
        prefix: String, names: [String], excluding: String? = nil
    ) -> [String] {
        let lower = prefix.lowercased()
        let filtered = names.filter { name in
            if let excluding, name.lowercased() == excluding.lowercased() {
                return false
            }
            let first = name.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? name
            return name.lowercased().hasPrefix(lower)
                || first.lowercased().hasPrefix(lower)
        }
        return Array(filtered
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .prefix(maxCandidates))
    }

    /// The text with the trailing "@<partial>" token replaced by
    /// "@Full Name " (trailing space, so the resident keeps
    /// typing after the mention).
    static func completed(text: String, fullName: String) -> String {
        guard let at = text.lastIndex(of: "@") else { return text }
        return String(text[..<at]) + "@\(fullName) "
    }
}

// MARK: - Group snooze (Catznip pattern)

/// Per-group notification snooze backed by `linkpoint-base`
/// `ConversationStore` with local persistence fallback: while a
/// group is snoozed its chat still renders in the transcript, but
/// it does not raise unread / notification surfaces. Default
/// duration is 15 minutes (900 seconds, matching Firestorm), with
/// custom presets for 30 minutes, 1 hour, 8 hours, or indefinite.
enum GroupSnooze {
    /// 15 minutes in milliseconds (Firestorm default group chat snooze duration).
    static let fifteenMinutesMs: Int64 = 900_000
    /// Default group chat snooze duration (15 minutes).
    static let defaultDurationMs: Int64 = fifteenMinutesMs
    /// 30 minutes in milliseconds.
    static let thirtyMinutesMs: Int64 = 1_800_000
    /// 1 hour in milliseconds.
    static let oneHourMs: Int64 = 3_600_000
    /// 8 hours in milliseconds.
    static let eightHoursMs: Int64 = 28_800_000
    /// Snoozed with no expiry (until unsnoozed).
    static let indefinite: Int64 = Int64.max
    /// Ordered Firestorm-aligned snooze duration presets.
    static let presetDurationsMs: [Int64] = [
        fifteenMinutesMs,
        thirtyMinutesMs,
        oneHourMs,
        eightHoursMs,
        indefinite,
    ]

    /// True when `groupId` is snoozed at `nowMs`.
    static func isSnoozed(_ snoozes: [UUID: Int64], groupId: UUID, nowMs: Int64) -> Bool {
        guard let until = snoozes[groupId] else { return false }
        return until == indefinite || nowMs < until
    }

    /// The map with `groupId` snoozed for `durationMs` from
    /// `nowMs`.
    static func snooze(
        _ snoozes: [UUID: Int64], groupId: UUID,
        durationMs: Int64, nowMs: Int64
    ) -> [UUID: Int64] {
        var out = snoozes
        out[groupId] = durationMs == indefinite ? indefinite : nowMs + durationMs
        return out
    }

    /// The map with `groupId`'s snooze removed.
    static func unsnooze(_ snoozes: [UUID: Int64], groupId: UUID) -> [UUID: Int64] {
        var out = snoozes
        out.removeValue(forKey: groupId)
        return out
    }

    /// The map with expired timed snoozes dropped (indefinite
    /// kept).
    static func pruneExpired(_ snoozes: [UUID: Int64], nowMs: Int64) -> [UUID: Int64] {
        snoozes.filter { $0.value == indefinite || nowMs < $0.value }
    }

    /// Serialise as v1 file text (`# linkpoint-group-snooze
    /// v1`, one `uuid=until` line per snooze, sorted by uuid —
    /// pc-verbatim).
    static func serialize(_ snoozes: [UUID: Int64]) -> String {
        var lines = ["# linkpoint-group-snooze v1"]
        for (id, until) in snoozes.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            lines.append("\(id.uuidString)=\(until)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Parse v1 file text. Fail-open: a missing/blank file is no
    /// snooze; a bad line is skipped, never fatal (pc-verbatim).
    static func parse(_ text: String?) -> [UUID: Int64] {
        guard let text,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return [:]
        }
        var out: [UUID: Int64] = [:]
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "="),
                  eq != line.startIndex else { continue }
            let idText = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let untilText = String(line[line.index(after: eq)...])
                .trimmingCharacters(in: .whitespaces)
            guard let id = UUID(uuidString: idText),
                  let until = Int64(untilText) else { continue }
            out[id] = until
        }
        return out
    }
}

/// The per-account group-snooze file — the AppearanceStore
/// pattern: Application Support `linkpoint/group-snooze/
/// <grid>_<name>/`, one `group-snooze.txt` per account,
/// sanitized account pieces, atomic writes. The shell owns the
/// file; the format version lives inside it.
enum GroupSnoozeStore: AccountTextFileStore {
    /// Subdirectory under `Application Support/linkpoint/`.
    static let category = "group-snooze"

    /// The file name inside the account directory. The format
    /// version lives inside the file (`# linkpoint-group-snooze
    /// v1`), not in the name.
    static let fileName = "group-snooze.txt"
}

// MARK: - Torn-off IM conversations (Firestorm pattern)

/// Bookkeeping for torn-off (detached) IM conversations: the
/// set of partners whose conversation currently lives in its own
/// sheet. Pure set logic here — a mirror of the pc's
/// `TornOffConversations` (ChatModern.kt); the bridge owns the
/// set and the sheet renders the same stitched entries as the
/// Messages pane.
enum TornOffConversations {
    static func detach(_ detached: Set<UUID>, partner: UUID) -> Set<UUID> {
        detached.union([partner])
    }

    static func reattach(_ detached: Set<UUID>, partner: UUID) -> Set<UUID> {
        detached.subtracting([partner])
    }

    static func isDetached(_ detached: Set<UUID>, partner: UUID) -> Bool {
        detached.contains(partner)
    }

    /// Detached partners that still have a conversation (prune on
    /// rebuild).
    static func prune(_ detached: Set<UUID>, livePartners: Set<UUID>) -> Set<UUID> {
        detached.intersection(livePartners)
    }
}

// `ImChatEntry` lives in `LocalChatModel.swift` so both `LinkpointCore`
// (SwiftPM tests) and the `Linkpoint` app target share a single definition.

// MARK: - Shared chat transcript link & mention wiring

/// Shared app-layer inline-link wiring for chat transcripts, keeping
/// `SharedChatComponents.swift` free of store dependencies while avoiding
/// duplicated `ViewerUriRouter` / `SocialChatStore` closures across IM,
/// group, detached, and local chat views.
@MainActor
struct ChatInlineLinkWiring {
    let viewerUriRouter: ViewerUriRouter
    let socialChatStore: SocialChatStore
    let teleportStore: TeleportStore
    let lifecycleStore: SessionLifecycleStore
    let hideResidentNames: Bool
    let fallbackSenderName: String?

    init(
        viewerUriRouter: ViewerUriRouter,
        socialChatStore: SocialChatStore,
        teleportStore: TeleportStore,
        lifecycleStore: SessionLifecycleStore,
        hideResidentNames: Bool = false,
        fallbackSenderName: String? = nil
    ) {
        self.viewerUriRouter = viewerUriRouter
        self.socialChatStore = socialChatStore
        self.teleportStore = teleportStore
        self.lifecycleStore = lifecycleStore
        self.hideResidentNames = hideResidentNames
        self.fallbackSenderName = fallbackSenderName
    }

    var linkLabelProvider: (InlineChatLinkSpan) -> String? {
        { span in
            viewerUriRouter.cachedEntityLabel(
                for: span,
                socialChatStore: socialChatStore,
                teleportStore: teleportStore
            )
        }
    }

    var isLinkLoadingProvider: (InlineChatLinkSpan) -> Bool {
        { span in
            socialChatStore.isViewerUriLookupInFlight(for: span)
        }
    }

    var onPrepareLinks: ([InlineChatLinkSpan]) -> Void {
        { spans in
            socialChatStore.prepareViewerUriLookups(for: spans)
        }
    }

    func resolvedSenderName(
        fromName: String,
        outgoing: Bool,
        isObject: Bool = false
    ) -> String? {
        if hideResidentNames && !outgoing && !isObject {
            return nil
        }
        return fromName.isEmpty ? fallbackSenderName : fromName
    }

    func openLink(
        _ span: InlineChatLinkSpan,
        fromName: String,
        outgoing: Bool,
        isObject: Bool = false,
        body: String
    ) {
        viewerUriRouter.openInlineLink(
            span,
            senderName: resolvedSenderName(
                fromName: fromName,
                outgoing: outgoing,
                isObject: isObject
            ),
            body: body,
            socialChatStore: socialChatStore,
            teleportStore: teleportStore,
            lifecycleStore: lifecycleStore
        )
    }

    func openLink<Entry: ChatTranscriptLine>(
        _ span: InlineChatLinkSpan,
        for line: Entry
    ) {
        openLink(
            span,
            fromName: line.fromName,
            outgoing: line.outgoing,
            body: line.text
        )
    }
}

@MainActor
extension ChatTranscriptView {
    init(
        lines: [Entry],
        emptyMessage: String,
        transcriptAccessibilityIdentifier: String? = nil,
        fallbackSenderName: String? = nil,
        onOpenProfile: ((Entry) -> Void)? = nil,
        inlineLinkWiring: ChatInlineLinkWiring,
        announcerIdentity: ConversationAnnouncerIdentity? = nil,
        hideResidentNames: Bool = false,
        keywordMatcher: KeywordAlertMatcher? = nil,
        keywordScope: KeywordAlertScope? = nil,
        keywordHighlightStyle: KeywordHighlightStyle = .amber,
        searchQuery: String = "",
        isSearchOpen: Bool = false,
        activeSearchMatch: TranscriptSearchMatch? = nil,
        searchNavigationRevision: Int = 0,
        translateIncoming: Bool = false,
        translationAccessibilityIdentifierPrefix: String? = nil
    ) {
        self.init(
            lines: lines,
            emptyMessage: emptyMessage,
            transcriptAccessibilityIdentifier: transcriptAccessibilityIdentifier,
            fallbackSenderName: fallbackSenderName,
            onOpenProfile: onOpenProfile,
            linkLabelProvider: inlineLinkWiring.linkLabelProvider,
            isLinkLoadingProvider: inlineLinkWiring.isLinkLoadingProvider,
            onPrepareLinks: inlineLinkWiring.onPrepareLinks,
            onTapLink: { span, line in
                inlineLinkWiring.openLink(span, for: line)
            },
            announcerIdentity: announcerIdentity,
            hideResidentNames: hideResidentNames,
            keywordMatcher: keywordMatcher,
            keywordScope: keywordScope,
            keywordHighlightStyle: keywordHighlightStyle,
            searchQuery: searchQuery,
            isSearchOpen: isSearchOpen,
            activeSearchMatch: activeSearchMatch,
            searchNavigationRevision: searchNavigationRevision,
            translateIncoming: translateIncoming,
            translationAccessibilityIdentifierPrefix: translationAccessibilityIdentifierPrefix
        )
    }
}

@MainActor
extension MentionCompletion {
    /// Returns matching mention completion candidates for `draft` using the
    /// live chat and lifecycle stores. When `hideResidentNames` is true
    /// (`@shownames=n`), returns `[]` so hidden names are not leaked.
    static func candidates(
        in draft: String,
        socialChatStore: SocialChatStore,
        lifecycleStore: SessionLifecycleStore,
        hideResidentNames: Bool = false
    ) -> [String] {
        guard !hideResidentNames else { return [] }
        guard let prefix = trailingMentionPrefix(in: draft) else {
            return []
        }
        return candidates(
            prefix: prefix,
            names: socialChatStore.mentionCandidateNames,
            excluding: lifecycleStore.signedInDisplayName
        )
    }

    /// Builds a reusable `ChatMessageComposerView` mention-candidates closure
    /// backed by `socialChatStore` and `lifecycleStore`.
    static func candidatesProvider(
        socialChatStore: SocialChatStore,
        lifecycleStore: SessionLifecycleStore,
        hideResidentNames: Bool = false
    ) -> (String) -> [String] {
        { draft in
            candidates(
                in: draft,
                socialChatStore: socialChatStore,
                lifecycleStore: lifecycleStore,
                hideResidentNames: hideResidentNames
            )
        }
    }
}

// c663: !SWIFT_PACKAGE, not canImport(UIKit) — MessagesView
// compiles in the macOS app target and presents this sheet;
// the sheet itself uses no UIKit API (cc441af8 Appetize
// macOS job 153388983709). This file is excluded from
// SwiftPM LinkpointCore in Package.swift either way.
#if !SWIFT_PACKAGE

    // MARK: - Shared IM conversation body

    /// Shared 1:1 IM transcript, typing indicator, `@recvim=n` lock
    /// banner, and composer body used by both docked (`ImThreadDetailView`)
    /// and detached (`DetachedConversationSheet`) hosts.
    struct ImConversationBodyView: View {
        @Environment(\.locale) private var locale
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(SessionLifecycleStore.self) private var lifecycleStore
        @Environment(TeleportStore.self) private var teleportStore
        @Environment(ViewerUriRouter.self) private var viewerUriRouter
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(VoiceStore.self) private var voiceStore
        @Environment(ChatIntelligenceController.self) private var chatIntelligence

        let partnerId: UUID
        let partnerName: String
        var onOpenProfile: ((UUID, String) -> Void)?
        let typingIndicatorAccessibilityId: String
        let receiveImBlockedBannerAccessibilityId: String
        var composerTextFieldAccessibilityId: String?
        var composerSendButtonAccessibilityId: String?
        var showsComposerDivider: Bool = false
        var translationAccessibilityIdentifierPrefix: String?
        @Binding var searchState: TranscriptSearchState
        var searchAccessibilityIdentifierPrefix: String = "im_thread"

        /// Resolves the RLVa-safe display name for an IM partner under
        /// `@shownames=n`, shared by host headers, thread switchers, and
        /// sheet titles so hosts do not repeat `RlvaUiGateDecision.decide`.
        static func displayPartnerName(
            _ partnerName: String,
            rlvaRestrictions: RlvaRestrictionStore
        ) -> String {
            RlvaUiGateDecision.displayResidentName(
                partnerName,
                store: rlvaRestrictions
            ) ?? "Resident"
        }

        @State private var searchMatches: [TranscriptSearchMatch] = []
        @State private var showingOlderLogs = false

        private var lines: [ImChatEntry] {
            socialChatStore.imChatEntries.filter { $0.partnerId == partnerId }
        }

        private func recomputeSearchMatches() {
            guard searchState.hasActiveQuery else {
                searchMatches = []
                searchState.syncMatches([])
                return
            }
            let items = TranscriptSearchEngine.searchableItems(
                from: lines,
                fallbackSenderName: displayPartnerName,
                hideResidentNames: hideResidentNames
            )
            let computed = TranscriptSearchEngine.computeTranscriptSearchMatches(
                items: items,
                query: searchState.query
            )
            searchMatches = computed
            searchState.syncMatches(computed)
        }

        private var imThreadKey: String {
            ChatIntelligenceController.imThreadKey(partnerId)
        }

        private var sendImBlockedNotice: String? {
            RlvaUiGateDecision.sendImBlockedNotice(
                store: commerceInventoryStore.rlvaRestrictions,
                targetId: partnerId,
                locale: locale
            )
        }

        private var isPeerMuted: Bool {
            socialChatStore.mutedResidentIds.contains(partnerId)
        }

        private func digestMessages(for targetPartnerId: UUID) -> [ChatDigestMessage] {
            socialChatStore.imChatEntries
                .filter { $0.partnerId == targetPartnerId }
                .map { entry in
                    ChatDigestMessage(
                        id: entry.id,
                        senderName: hideResidentNames && !entry.outgoing ? "Resident" : entry.fromName,
                        text: entry.text,
                        timestampMs: entry.timestampMs,
                        isOutgoing: entry.outgoing,
                        isSystem: false
                    )
                }
        }

        private func captureUnreadAndRefreshReplies(for targetPartnerId: UUID, title: String) {
            let key = ChatIntelligenceController.imThreadKey(targetPartnerId)
            let messages = digestMessages(for: targetPartnerId)
            let unreadCount = socialChatStore.chatUnreadCounts.imCounts[targetPartnerId] ?? 0
            _ = chatIntelligence.captureAndSummarizeUnread(
                threadKey: key,
                threadTitle: title,
                messages: messages,
                unreadCount: unreadCount
            )
            chatIntelligence.requestSmartReplies(
                threadKey: key,
                recentMessages: messages,
                isPeerMuted: socialChatStore.mutedResidentIds.contains(targetPartnerId)
            )
        }

        /// `@shownames=n` (session 1483): partner/sender names
        /// anonymise everywhere in the thread; ids and profile
        /// resolution keep the real name internally.
        private var hideResidentNames: Bool {
            RlvaUiGateDecision.decide(
                store: commerceInventoryStore.rlvaRestrictions
            ).hideNames
        }

        private var displayPartnerName: String {
            Self.displayPartnerName(
                partnerName,
                rlvaRestrictions: commerceInventoryStore.rlvaRestrictions
            )
        }

        /// `@recvim=n` per-partner notice (session 1491):
        /// nil for a per-sender exception partner, so the
        /// banner never claims a block that does not apply
        /// to this thread.
        private var receiveImBlockedNotice: String? {
            RlvaUiGateDecision.receiveImBlockedNotice(
                store: commerceInventoryStore.rlvaRestrictions,
                senderId: partnerId,
                locale: locale
            )
        }

        private func openSenderProfile(for line: ImChatEntry) {
            let targetId = line.fromId ?? (line.outgoing ? lifecycleStore.selfId : partnerId)
            guard let targetId else { return }
            let name = hideResidentNames && !line.outgoing
                ? "Resident"
                : (line.fromName.isEmpty ? partnerName : line.fromName)
            if let onOpenProfile {
                onOpenProfile(targetId, name)
            } else {
                socialChatStore.openProfile(id: targetId, name: name)
            }
        }

        var body: some View {
            VStack(spacing: 0) {
                InlineTranscriptSearchBar(
                    isOpen: searchState.isOpen,
                    query: searchState.query,
                    activeMatchIndex: searchState.activeMatchIndex,
                    totalMatches: searchMatches.count,
                    accessibilityIdentifierPrefix: searchAccessibilityIdentifierPrefix,
                    onQueryChange: { newQuery in
                        searchState.updateQuery(newQuery)
                        recomputeSearchMatches()
                    },
                    onPrevious: {
                        searchState.previousMatch(totalMatches: searchMatches.count)
                    },
                    onNext: {
                        searchState.nextMatch(totalMatches: searchMatches.count)
                    },
                    onClose: {
                        searchState.close()
                        searchMatches = []
                    },
                    onSearchOlderLogs: {
                        showingOlderLogs = true
                    }
                )

                if let digestState = chatIntelligence.digestStates[imThreadKey] {
                    ChatCatchUpDigestCard(
                        state: digestState,
                        onToggleExpanded: {
                            chatIntelligence.toggleDigestExpanded(threadKey: imThreadKey)
                        },
                        onDismiss: {
                            chatIntelligence.dismissDigest(threadKey: imThreadKey)
                        },
                        onOpenSlurl: { slurl in
                            if let url = URL(string: slurl) {
                                _ = lifecycleStore.handleExternalSlurl(url)
                            }
                        },
                        accessibilityPrefix: "im_chat_digest_card"
                    )
                }
                ChatTranscriptView(
                    lines: lines,
                    emptyMessage: AppLocalization.string(
                        .chatMessagesEmptyThread,
                        locale: locale,
                        placeholders: ["name": displayPartnerName]
                    ),
                    fallbackSenderName: displayPartnerName,
                    onOpenProfile: { line in openSenderProfile(for: line) },
                    inlineLinkWiring: ChatInlineLinkWiring(
                        viewerUriRouter: viewerUriRouter,
                        socialChatStore: socialChatStore,
                        teleportStore: teleportStore,
                        lifecycleStore: lifecycleStore,
                        hideResidentNames: hideResidentNames,
                        fallbackSenderName: partnerName
                    ),
                    announcerIdentity: ConversationAnnouncerIdentity(
                        kind: .im, conversationId: partnerId
                    ),
                    hideResidentNames: hideResidentNames,
                    keywordMatcher: KeywordAlertMatcher.compile(
                        config: voiceStore.keywordAlertConfig,
                        avatarName: lifecycleStore.signedInDisplayName
                    ),
                    keywordScope: .privateIm,
                    keywordHighlightStyle: voiceStore.keywordAlertConfig.highlightStyle,
                    searchQuery: searchState.query,
                    isSearchOpen: searchState.isOpen,
                    activeSearchMatch: searchState.activeMatch(in: searchMatches),
                    searchNavigationRevision: searchState.navigationRevision,
                    translateIncoming: socialChatStore.translateIncomingChat,
                    translationAccessibilityIdentifierPrefix: translationAccessibilityIdentifierPrefix
                )

                if let typingText = socialChatStore.typingIndicatorText(
                    for: partnerId,
                    partnerName: displayPartnerName
                ) {
                    ChatTypingIndicatorRow(
                        text: typingText,
                        accessibilityIdentifier: typingIndicatorAccessibilityId
                    )
                }

                if let receiveImBlockedNotice {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill")
                            .linkpointFont(.caption)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                        Text(verbatim: receiveImBlockedNotice)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier(receiveImBlockedBannerAccessibilityId)
                }

                if showsComposerDivider {
                    Divider()
                }

                if sendImBlockedNotice == nil,
                   !isPeerMuted,
                   let suggestions = chatIntelligence.smartReplies[imThreadKey],
                   !suggestions.isEmpty {
                    SmartReplyChipStrip(suggestions: suggestions) { reply in
                        _ = socialChatStore.sendInstantMessage(partnerId: partnerId, text: reply)
                    }
                }

                ChatMessageComposerView(
                    hint: AppLocalization.string(
                        .chatMessagesComposerPlaceholder,
                        locale: locale,
                        placeholders: ["name": displayPartnerName]
                    ),
                    blockedNotice: sendImBlockedNotice,
                    mentionCandidatesProvider: MentionCompletion.candidatesProvider(
                        socialChatStore: socialChatStore,
                        lifecycleStore: lifecycleStore,
                        hideResidentNames: hideResidentNames
                    ),
                    textFieldAccessibilityIdentifier: composerTextFieldAccessibilityId,
                    sendButtonAccessibilityIdentifier: composerSendButtonAccessibilityId,
                    onTypingStateChanged: { isTyping in
                        socialChatStore.sendImTyping(partnerId: partnerId, typing: isTyping)
                    },
                    onSend: { draft in
                        socialChatStore.sendInstantMessage(partnerId: partnerId, text: draft)
                    }
                )
            }
            .onAppear {
                captureUnreadAndRefreshReplies(for: partnerId, title: displayPartnerName)
                socialChatStore.markImRead(sessionId: partnerId)
                socialChatStore.noteImConversationVisible(partnerId, visible: true)
            }
            .onChange(of: partnerId) { oldPartnerId, newPartnerId in
                chatIntelligence.cancelThreadJobs(
                    threadKey: ChatIntelligenceController.imThreadKey(oldPartnerId)
                )
                socialChatStore.noteImConversationVisible(oldPartnerId, visible: false)
                socialChatStore.sendImTyping(partnerId: oldPartnerId, typing: false)
                searchState.close()
                searchMatches = []
                captureUnreadAndRefreshReplies(for: newPartnerId, title: displayPartnerName)
                socialChatStore.markImRead(sessionId: newPartnerId)
                socialChatStore.noteImConversationVisible(newPartnerId, visible: true)
            }
            .onChange(of: searchState.isOpen) { _, isOpen in
                if isOpen {
                    recomputeSearchMatches()
                } else {
                    searchMatches = []
                }
            }
            .onChange(of: lines.count) { _, _ in
                chatIntelligence.requestSmartReplies(
                    threadKey: imThreadKey,
                    recentMessages: digestMessages(for: partnerId),
                    isPeerMuted: isPeerMuted
                )
                if searchState.isOpen {
                    recomputeSearchMatches()
                }
            }
            .onChange(of: hideResidentNames) { _, _ in
                if searchState.isOpen {
                    recomputeSearchMatches()
                }
            }
            .onKeyPress(.escape) {
                guard searchState.isOpen else { return .ignored }
                searchState.close()
                searchMatches = []
                return .handled
            }
            .sheet(isPresented: $showingOlderLogs) {
                ChatLogHistoryView(
                    initialChannelKey: TranscriptSearchEngine.imChannelKey(partnerId: partnerId),
                    initialQuery: searchState.trimmedQuery
                )
                .environment(socialChatStore)
            }
            .onDisappear {
                chatIntelligence.cancelThreadJobs(threadKey: imThreadKey)
                socialChatStore.noteImConversationVisible(partnerId, visible: false)
                socialChatStore.sendImTyping(partnerId: partnerId, typing: false)
            }
        }
    }

    // MARK: - Detached conversation sheet

    /// A torn-off IM conversation, in iOS form: a sheet (never a
    /// floating desktop window) rendering the same stitched entries
    /// as the Messages pane and sending through the same session
    /// verb (`SessionBridge.sendInstantMessage`). Reattach returns
    /// the conversation to the pane only — the pc's windowClosed
    /// arm, in sheet form.
    struct DetachedConversationSheet: View {
        @Environment(\.locale) private var locale
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
        @Environment(\.dismiss) private var dismiss

        let partnerId: UUID
        let partnerName: String
        var onOpenProfile: ((UUID, String) -> Void)?

        @State private var searchState = TranscriptSearchState()

        private var displayPartnerName: String {
            ImConversationBodyView.displayPartnerName(
                partnerName,
                rlvaRestrictions: commerceInventoryStore.rlvaRestrictions
            )
        }

        var body: some View {
            ImConversationBodyView(
                partnerId: partnerId,
                partnerName: partnerName,
                onOpenProfile: onOpenProfile,
                typingIndicatorAccessibilityId: "detached_im_typing_indicator",
                receiveImBlockedBannerAccessibilityId: "detached_im_recvim_blocked_banner",
                showsComposerDivider: false,
                translationAccessibilityIdentifierPrefix: "detached_im",
                searchState: $searchState,
                searchAccessibilityIdentifierPrefix: "detached_im"
            )
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Chat.reattach.key) {
                        socialChatStore.reattachImConversation(partnerId: partnerId)
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("detached_conversation_reattach_button")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    TranscriptSearchHeaderButton(
                        isOpen: searchState.isOpen,
                        accessibilityIdentifierPrefix: "detached_im"
                    ) {
                        searchState.toggle()
                    }
                    #if canImport(Translation)
                        if #available(iOS 17.4, macOS 14.4, visionOS 2.0, *) {
                            Button {
                                socialChatStore.toggleTranslateIncomingChat()
                            } label: {
                                Image(
                                    systemName: socialChatStore.translateIncomingChat
                                        ? "character.bubble.fill"
                                        : "character.bubble"
                                )
                                .frame(minWidth: 44, minHeight: 44)
                            }
                            .tint(socialChatStore.translateIncomingChat ? Color.accentColor : nil)
                            .accessibilityIdentifier("detached_conversation_translate_toggle")
                            .accessibilityLabel(L10n.Settings.translateChat.key)
                            .accessibilityAddTraits(socialChatStore.translateIncomingChat ? .isSelected : [])
                        }
                    #endif
                    Button {
                        if let onOpenProfile {
                            onOpenProfile(partnerId, partnerName)
                        } else {
                            socialChatStore.openProfile(id: partnerId, name: partnerName)
                        }
                    } label: {
                        Image(systemName: "person.crop.circle")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("detached_conversation_profile_button")
                    .accessibilityLabel(L10n.Shell.Ui.openProfileFor.formatted(in: locale, ["v1": "\(displayPartnerName)"]))
                }
            }
            .linkpointSheetChrome(
                verbatimTitle: displayPartnerName.isEmpty ? "—" : displayPartnerName,
                showsDismissButton: false
            )
            .accessibilityIdentifier("detached_conversation_sheet")
        }
    }
#endif

// MARK: - ChatTypingToggleLabels (mirror cycle 891)

/// Android 546aec92: three outgoing-typing toggles
/// (play typing animation, send local-chat typing
/// status, send IM typing notifications), all
/// default on. iOS parameters: single-window
/// Settings form, 44 pt touch toggles, safe areas,
/// VoiceOver title + on/off summary. Seam only:
/// the preference store and session wiring (stop
/// packet when disabled mid-typing) are owed.
struct ChatTypingToggleLabels: Equatable {
    var playAnimationTitle = "Play typing animation"
    var playAnimationSummaryOn =
        "Enabled \u{2014} play avatar typing animation "
            + "while typing in local chat"
    var playAnimationSummaryOff =
        "Off \u{2014} avatar keeps its current pose "
            + "while typing in local chat"
    var sendLocalTitle = "Send local chat typing status"
    var sendLocalSummaryOn =
        "Enabled \u{2014} broadcast typing status to "
            + "nearby residents in local chat"
    var sendLocalSummaryOff =
        "Off \u{2014} do not broadcast typing status "
            + "to nearby residents in local chat"
    var sendImTitle = "Send IM typing notifications"
    var sendImSummaryOn =
        "Enabled \u{2014} notify the other resident "
            + "when you are typing in 1-to-1 instant messages"
    var sendImSummaryOff =
        "Off \u{2014} hide your typing indicator "
            + "during 1-to-1 instant messages"

    static let english = ChatTypingToggleLabels()
    /// Android/official-viewer defaults: all on.
    static let defaultPlayAnimation = true
    static let defaultSendLocal = true
    static let defaultSendIm = true

    func playAnimationSummary(on: Bool) -> String {
        on ? playAnimationSummaryOn
            : playAnimationSummaryOff
    }

    func sendLocalSummary(on: Bool) -> String {
        on ? sendLocalSummaryOn : sendLocalSummaryOff
    }

    func sendImSummary(on: Bool) -> String {
        on ? sendImSummaryOn : sendImSummaryOff
    }

    static func localized(
        in locale: Locale
    ) -> ChatTypingToggleLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ChatTypingToggleLabels {
        func field(
            _ key: L10nKey, _ androidKey: String,
            _ fallback: String
        ) -> String {
            plain(localized(key), rawKey: key.rawValue,
                  androidKey: androidKey) ?? fallback
        }
        let e = english
        return ChatTypingToggleLabels(
            playAnimationTitle: field(
                L10n.Settings.chatPlayTypingAnimationTitle,
                "settings_chat_play_typing_animation_title",
                e.playAnimationTitle
            ),
            playAnimationSummaryOn: field(
                L10n.Settings
                    .chatPlayTypingAnimationSummaryOn,
                "settings_chat_play_typing_animation_"
                    + "summary_on",
                e.playAnimationSummaryOn
            ),
            playAnimationSummaryOff: field(
                L10n.Settings
                    .chatPlayTypingAnimationSummaryOff,
                "settings_chat_play_typing_animation_"
                    + "summary_off",
                e.playAnimationSummaryOff
            ),
            sendLocalTitle: field(
                L10n.Settings
                    .chatSendLocalTypingIndicatorsTitle,
                "settings_chat_send_local_typing_"
                    + "indicators_title",
                e.sendLocalTitle
            ),
            sendLocalSummaryOn: field(
                L10n.Settings
                    .chatSendLocalTypingIndicatorsSummaryOn,
                "settings_chat_send_local_typing_"
                    + "indicators_summary_on",
                e.sendLocalSummaryOn
            ),
            sendLocalSummaryOff: field(
                L10n.Settings
                    .chatSendLocalTypingIndicatorsSummaryOff,
                "settings_chat_send_local_typing_"
                    + "indicators_summary_off",
                e.sendLocalSummaryOff
            ),
            sendImTitle: field(
                L10n.Settings
                    .chatSendImTypingIndicatorsTitle,
                "settings_chat_send_im_typing_"
                    + "indicators_title",
                e.sendImTitle
            ),
            sendImSummaryOn: field(
                L10n.Settings
                    .chatSendImTypingIndicatorsSummaryOn,
                "settings_chat_send_im_typing_"
                    + "indicators_summary_on",
                e.sendImSummaryOn
            ),
            sendImSummaryOff: field(
                L10n.Settings
                    .chatSendImTypingIndicatorsSummaryOff,
                "settings_chat_send_im_typing_"
                    + "indicators_summary_off",
                e.sendImSummaryOff
            )
        )
    }

    private static func plain(
        _ value: String, rawKey: String,
        androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != rawKey,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.contains("{"),
              trimmed.unicodeScalars.allSatisfy({
                  !CharacterSet.controlCharacters
                      .contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ChatTypingPreferencePolicy (mirror cycle 892)

//
// Android 546aec92 added three outgoing-typing preference toggles
// (play typing animation, send local-chat typing status, send IM
// typing notifications; all default on, matching official viewer
// PlayTypingAnim / Firestorm FSSendTypingState). Cycle 891 landed
// the iOS label seam (ChatTypingToggleLabels, 9 keys x11); the
// preference store and session wiring were owed. This is that
// owed piece as a pure policy: stored values, gating decisions,
// and the stop-on-disable transition. No packet is sent here and
// no protocol behaviour is invented — callers map `.sendStop`
// onto the existing typing-stop send they already own.
//
// iOS parameters: single-window Settings form, 44 pt touch
// toggles with safe areas, VoiceOver title + on/off summary from
// ChatTypingToggleLabels; persistence via the app preference
// store (UserDefaults) at landing. iOS lifecycle: backgrounding
// must always be able to send a stop, so a stop is never gated
// by these preferences — only a start is.

/// The three outgoing-typing preferences, all default on.
struct ChatTypingPreferences: Equatable {
    var playAnimation = true
    var sendLocal = true
    var sendIm = true

    /// Android Prefs keys, verbatim, so a shared/exported
    /// preference set means the same thing on both shells.
    enum Key {
        static let playAnimation = "play_typing_animation"
        static let sendLocal = "send_local_typing_indicators"
        static let sendIm = "send_im_typing_indicators"
    }

    /// Missing keys keep the default (on); only an explicitly
    /// stored value overrides it. Unknown keys are ignored.
    init(stored: [String: Bool] = [:]) {
        if let value = stored[Key.playAnimation] {
            playAnimation = value
        }
        if let value = stored[Key.sendLocal] {
            sendLocal = value
        }
        if let value = stored[Key.sendIm] {
            sendIm = value
        }
    }

    var storedValues: [String: Bool] {
        [
            Key.playAnimation: playAnimation,
            Key.sendLocal: sendLocal,
            Key.sendIm: sendIm,
        ]
    }
}

enum ChatTypingChannel: Equatable, Hashable {
    case localChat
    case instantMessage
}

/// What a preference change obliges the session layer to do for
/// typing state that is already on the wire / on screen.
enum ChatTypingTransitionAction: Equatable, Hashable {
    case sendStop(ChatTypingChannel)
    case stopAnimation
}

enum ChatTypingPreferencePolicy {
    /// A typing *start* is gated by the channel preference; a
    /// *stop* is always allowed, so disabling a toggle (or
    /// backgrounding the app) can never trap a stale indicator
    /// on the other resident's screen.
    static func shouldSendTyping(
        channel: ChatTypingChannel,
        isTyping: Bool,
        preferences: ChatTypingPreferences
    ) -> Bool {
        guard isTyping else { return true }
        switch channel {
        case .localChat:
            return preferences.sendLocal
        case .instantMessage:
            return preferences.sendIm
        }
    }

    /// The avatar typing animation plays only while composing
    /// in local chat and only when its toggle is on; stopping
    /// the animation is likewise never gated.
    static func shouldPlayAnimation(
        isTypingLocally: Bool,
        preferences: ChatTypingPreferences
    ) -> Bool {
        isTypingLocally && preferences.playAnimation
    }

    /// Actions owed when preferences change mid-typing: every
    /// channel that was just disabled while its indicator is
    /// active gets exactly one stop, and disabling the
    /// animation while it is playing stops it. Enabling a
    /// toggle mid-composition sends nothing by itself — the
    /// next keystroke's start decision picks it up.
    static func transitionActions(
        from old: ChatTypingPreferences,
        to new: ChatTypingPreferences,
        activeChannels: Set<ChatTypingChannel>,
        animationPlaying: Bool
    ) -> [ChatTypingTransitionAction] {
        var actions: [ChatTypingTransitionAction] = []
        if old.sendLocal, !new.sendLocal,
           activeChannels.contains(.localChat) {
            actions.append(.sendStop(.localChat))
        }
        if old.sendIm, !new.sendIm,
           activeChannels.contains(.instantMessage) {
            actions.append(.sendStop(.instantMessage))
        }
        if old.playAnimation, !new.playAnimation, animationPlaying {
            actions.append(.stopAnimation)
        }
        return actions
    }
}

/// UserDefaults persistence for ChatTypingPreferences
/// (session 1732): Android Prefs keys verbatim, missing
/// key keeps the default (on), explicit false honoured.
enum ChatTypingPreferencesStore {
    static func load(
        from defaults: UserDefaults
    ) -> ChatTypingPreferences {
        var stored: [String: Bool] = [:]
        for key in [
            ChatTypingPreferences.Key.playAnimation,
            ChatTypingPreferences.Key.sendLocal,
            ChatTypingPreferences.Key.sendIm,
        ] {
            if let value = defaults.object(forKey: key) as? Bool {
                stored[key] = value
            }
        }
        return ChatTypingPreferences(stored: stored)
    }

    static func save(
        _ preferences: ChatTypingPreferences,
        to defaults: UserDefaults
    ) {
        for (key, value) in preferences.storedValues {
            defaults.set(value, forKey: key)
        }
    }
}

// MARK: - LocalTypingProducerPolicy (mirror cycle 904)

//
// Android 546aec92 ViewerSession local-typing producer,
// owed on iOS since s1732: the sendLocal and
// playAnimation preferences persisted and gated nothing
// because no iOS producer existed. This is that producer
// as a pure state machine; the session caller maps each
// action onto the sends it already owns (ChatFromViewer
// START_TYPING/STOP_TYPING on channel 0, AgentAnimation
// start/stop) and supplies the animation id (client-AO
// TYPING override or the default typing animation), so
// no protocol behaviour or UUID is invented here.
//
// Contract mirrored from Android: the two gates are
// independent (either may fire alone), starts dedupe
// (no repeat start while already sent/playing), a stop
// fires only for state actually started, and disabling
// a preference mid-typing owes exactly its stop.
// Flagged, not copied: Android updateTypingSettings
// clears localTypingIndicatorSent before checking the
// circuit/RLVA gate, so a blocked stop is silently
// lost; here a stop that cannot be sent stays owed
// (localStopOwed) and flushes on the next opportunity.
// Android also gates the animation on RLVA canSendChat;
// iOS gates it on connection only, since a chat
// restriction is not an animation restriction.
//
// iOS parameters: single-window local-chat composer,
// touch keyboard focus drives setTyping, backgrounding
// calls setTyping(false) while transport is up so the
// stop is never trapped; no new i18n keys (c891 labels
// already cover the toggles x11).

/// Wire constants for the local typing producer,
/// verbatim Android: ChatType.START_TYPING /
/// STOP_TYPING (core ImDialog.kt) and
/// AvatarAnimations.TYPE_ANIM_ID (ANIM_AGENT_TYPE,
/// core AvatarAppearance.kt).
enum LocalTypingWire {
    static let startChatType: Int32 = 4
    static let stopChatType: Int32 = 5
    static let defaultAnimationId = UUID(
        uuidString: "c541c47f-e0c0-058b-ad1a-d6ae3a4584d9"
    )!
}

enum LocalTypingProducerAction: Equatable {
    case sendLocalStart
    case sendLocalStop
    case startAnimation(UUID)
    case stopAnimation(UUID)
}

struct LocalTypingProducerState: Equatable {
    private(set) var localIndicatorSent = false
    private(set) var localStopOwed = false
    private(set) var activeAnimationId: UUID?

    var isActive: Bool {
        localIndicatorSent || activeAnimationId != nil
    }

    /// Composer typing edge. `connected`/`canSendChat`
    /// describe transport at this instant; a start that
    /// cannot go out is not marked sent, so the next
    /// keystroke retries it (Android parity).
    mutating func setTyping(
        _ typing: Bool,
        preferences: ChatTypingPreferences,
        connected: Bool,
        canSendChat: Bool,
        animationId: UUID
    ) -> [LocalTypingProducerAction] {
        var actions: [LocalTypingProducerAction] = []
        if typing {
            if localStopOwed, connected, canSendChat {
                localStopOwed = false
                localIndicatorSent = false
                actions.append(.sendLocalStop)
            }
            if preferences.sendLocal, !localIndicatorSent,
               connected, canSendChat {
                localIndicatorSent = true
                actions.append(.sendLocalStart)
            }
            if preferences.playAnimation,
               activeAnimationId == nil, connected {
                activeAnimationId = animationId
                actions.append(.startAnimation(animationId))
            }
        } else {
            actions += stopLocal(
                connected: connected, canSendChat: canSendChat
            )
            if let active = activeAnimationId, connected {
                activeAnimationId = nil
                actions.append(.stopAnimation(active))
            }
        }
        return actions
    }

    /// Preference change mid-typing (c892 transition
    /// actions, local/animation arms): disabling owes
    /// exactly the matching stop; enabling sends nothing
    /// by itself, the next keystroke picks it up.
    mutating func preferencesChanged(
        from old: ChatTypingPreferences,
        to new: ChatTypingPreferences,
        connected: Bool,
        canSendChat: Bool
    ) -> [LocalTypingProducerAction] {
        var actions: [LocalTypingProducerAction] = []
        if old.sendLocal, !new.sendLocal {
            actions += stopLocal(
                connected: connected, canSendChat: canSendChat
            )
        }
        if old.playAnimation, !new.playAnimation,
           let active = activeAnimationId, connected {
            activeAnimationId = nil
            actions.append(.stopAnimation(active))
        }
        return actions
    }

    /// Session teardown: no packet can be sent, so all
    /// producer state (including an owed stop) drops
    /// with the session, matching Android
    /// resetOutgoingTypingState.
    mutating func disconnect() {
        localIndicatorSent = false
        localStopOwed = false
        activeAnimationId = nil
    }

    private mutating func stopLocal(
        connected: Bool,
        canSendChat: Bool
    ) -> [LocalTypingProducerAction] {
        guard localIndicatorSent else { return [] }
        guard connected, canSendChat else {
            localStopOwed = true
            return []
        }
        localIndicatorSent = false
        localStopOwed = false
        return [.sendLocalStop]
    }
}
