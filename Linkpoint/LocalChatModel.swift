// Linkpoint for iOS — pure-Swift local chat, trigger pipeline, and
// 1-on-1 IM thread models.
//
// Foundation-only value types compiled into `LinkpointCore` (SwiftPM)
// as well as the `Linkpoint` iOS app target so the trigger parser,
// command-pipeline ordering, VoiceOver coalescer projection, and
// IM thread grouping are unit-tested without Xcode or a live session.

import Foundation

// MARK: - Local chat entries

/// Non-IM chat row kinds surfaced in the local chat transcript.
/// Mirrors `linkpoint_base.ChatKind` minus `.im`.
public enum LocalChatKind: String, Equatable, Codable {
    case local
    case objectIm
    case system

    /// Projection to `AccessibleChatKind` for `ChatAnnouncementCoalescer`.
    var accessibleChatKind: AccessibleChatKind {
        switch self {
        case .local: return .local
        case .objectIm: return .objectIm
        case .system: return .system
        }
    }
}

/// One line of the local chat transcript (local, object IM, or system),
/// mirrored from `session.chat.value_` in `SessionBridge`.
public struct LocalChatEntry: Identifiable, Equatable {
    public let id: Int64
    public let kind: LocalChatKind
    public let fromId: UUID?
    public let fromName: String
    public let text: String
    public let outgoing: Bool
    public let timestampMs: Int64
    /// True when this line is a stored history row (never a live mention).
    public let history: Bool
    /// True when this live incoming non-system line mentions the signed-in
    /// resident (`kind != .system` gate per docs/CHAT-MODERNISATION-IOS.md).
    public let isMention: Bool
    /// Wire `ChatFromViewer` type byte (0 = Whisper, 1 = Say, 2 = Shout).
    public let chatType: Int
    /// Wire `ChatFromSimulator` OwnerID provenance
    /// (mirror cycle 941, c940-staged): the resident
    /// who owns a speaking object, for object-owner
    /// mute purge and llSay-object anchoring. Nil
    /// when the feed carries none -- never the
    /// speaker id substituted, never the local
    /// avatar. Base `ChatEntry.ownerId` landed
    /// s1796 (linkpoint-base 4ff6978b); s1797
    /// bumped linkpoint-base.rev to that commit
    /// and SessionBridge maps entry.ownerId, so
    /// bridge rows now carry it. The shell drops
    /// nothing.
    public let ownerId: UUID?

    public init(
        id: Int64,
        kind: LocalChatKind,
        fromId: UUID?,
        fromName: String,
        text: String,
        outgoing: Bool,
        timestampMs: Int64,
        history: Bool,
        isMention: Bool,
        chatType: Int = 1, // LocalChatSpeechRange.say.rawValue
        ownerId: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.fromId = fromId
        self.fromName = fromName
        self.text = text
        self.outgoing = outgoing
        self.timestampMs = timestampMs
        self.history = history
        self.isMention = (kind == .system) ? false : isMention
        self.chatType = chatType
        // A zero UUID on the wire is absent
        // provenance, not a resident (c941).
        self.ownerId =
            ownerId?.uuidString
                == "00000000-0000-0000-0000-000000000000"
                ? nil : ownerId
    }

    /// Minimal projection for `ChatAnnouncementCoalescer`.
    var accessibleEntry: AccessibleChatEntry {
        AccessibleChatEntry(
            id: id,
            kind: kind.accessibleChatKind,
            fromName: fromName,
            fromId: fromId,
            text: text,
            outgoing: outgoing,
            chatType: chatType
        )
    }
}

// MARK: - Speech range & triggers

/// Local chat transmission range (`ChatFromViewer` wire type byte).
/// Ordered Whisper → Say → Shout for the docked composer segmented picker.
enum LocalChatSpeechRange: Int, CaseIterable, Identifiable, Equatable {
    case whisper = 0
    case say = 1
    case shout = 2

    var id: Int { rawValue }

    var chatType: Int { rawValue }

    var label: String {
        switch self {
        case .whisper: return "Whisper"
        case .say: return "Say"
        case .shout: return "Shout"
        }
    }

    var placeholder: String {
        switch self {
        case .whisper: return "Whisper in local chat…"
        case .say: return "Say in local chat…"
        case .shout: return "Shout in local chat…"
        }
    }
}

/// Output of Step 3 (chat-type & channel trigger parsing) in the local
/// composer pipeline.
enum LocalChatTriggerParse: Equatable {
    /// A bare trigger (`/me`, `/whisper`, `/say`, `/shout`, or `/<channel>`) had no
    /// message body — do not send or fall back to channel 0.
    case empty
    /// A bare speech/channel trigger had no body; surface
    /// the localized usage message, never send (s1692).
    case usageError(message: String)
    /// A chat-type or channel trigger matched; dispatch directly as chat
    /// with the resolved payload, `chatType`, and `channel` (skipping CmdLine).
    case triggered(text: String, chatType: Int, channel: Int)
    /// No chat-type or channel trigger matched; continue to Step 5 (CmdLine
    /// on channel 0) or plain chat with the selected `speechRange` and `channel`.
    case passthrough(text: String, chatType: Int, channel: Int)
}

/// Pure parser for local chat triggers (`/me`, `/whisper`, `/say`, `/shout`, and
/// `/<channel>`) run after trim and `/lua` macro precedence, and before
/// channel-0 `CmdLine` word matching.
enum LocalChatTriggerParser {
    static func parse(
        trimmedLine: String,
        defaultRange: LocalChatSpeechRange = .say,
        defaultChannel: Int = 0,
        usageLabels: SlashCommandUsageLabels = .english
    ) -> LocalChatTriggerParse {
        if trimmedLine.isEmpty { return .empty }
        guard trimmedLine.hasPrefix("/") else {
            return .passthrough(
                text: trimmedLine,
                chatType: defaultRange.chatType,
                channel: defaultChannel
            )
        }

        let afterSlash = trimmedLine.dropFirst()
        let lowered = afterSlash.lowercased()

        // `/me <action>` or `/me'<possessive>` — preserve `/me ...` on the
        // wire so Second Life / OpenSim renders the resident emote.
        if lowered == "me" {
            return .empty
        }
        if lowered.hasPrefix("me"), let nextChar = afterSlash.dropFirst(2).first {
            if nextChar.isWhitespace {
                let body = afterSlash.dropFirst(2).trimmingCharacters(in: .whitespacesAndNewlines)
                if body.isEmpty { return .empty }
                return .triggered(
                    text: trimmedLine,
                    chatType: defaultRange.chatType,
                    channel: defaultChannel
                )
            }
            if nextChar == "'" {
                return .triggered(
                    text: trimmedLine,
                    chatType: defaultRange.chatType,
                    channel: defaultChannel
                )
            }
        }

        // Split `/<token>` and optional remainder on the first whitespace.
        let token: String
        let remainder: String
        if let spaceIdx = afterSlash.firstIndex(where: { $0.isWhitespace }) {
            token = String(afterSlash[..<spaceIdx])
            remainder = String(afterSlash[afterSlash.index(after: spaceIdx)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            token = String(afterSlash)
            remainder = ""
        }

        switch token.lowercased() {
        case "whisper":
            if remainder.isEmpty {
                return .usageError(message:
                    SlashBareTriggerUsagePolicy.message(
                        forTrimmedLine: trimmedLine,
                        labels: usageLabels
                    )
                        ?? usageLabels.errorMessage(
                            token: "whisper", prefix: "/",
                            trimmed: trimmedLine
                        ))
            }
            return .triggered(
                text: remainder,
                chatType: LocalChatSpeechRange.whisper.chatType,
                channel: defaultChannel
            )
        case "say":
            if remainder.isEmpty {
                return .usageError(message:
                    SlashBareTriggerUsagePolicy.message(
                        forTrimmedLine: trimmedLine,
                        labels: usageLabels
                    )
                        ?? usageLabels.errorMessage(
                            token: "say", prefix: "/",
                            trimmed: trimmedLine
                        ))
            }
            return .triggered(
                text: remainder,
                chatType: LocalChatSpeechRange.say.chatType,
                channel: defaultChannel
            )
        case "shout":
            if remainder.isEmpty {
                return .usageError(message:
                    SlashBareTriggerUsagePolicy.message(
                        forTrimmedLine: trimmedLine,
                        labels: usageLabels
                    )
                        ?? usageLabels.errorMessage(
                            token: "shout", prefix: "/",
                            trimmed: trimmedLine
                        ))
            }
            return .triggered(
                text: remainder,
                chatType: LocalChatSpeechRange.shout.chatType,
                channel: defaultChannel
            )
        default:
            break
        }

        // `/<channel> <message>` where `<channel>` is a base-10 integer
        // (positive, zero, or negative). Bare `/<channel>` returns `.empty`
        // so it never falls back to channel 0.
        if !token.isEmpty, let explicitChannel = Int(token) {
            if remainder.isEmpty {
                return .usageError(message:
                    SlashBareTriggerUsagePolicy.message(
                        forTrimmedLine: trimmedLine,
                        labels: usageLabels
                    )
                        ?? usageLabels.errorMessage(
                            token: token, prefix: "/",
                            trimmed: trimmedLine
                        ))
            }
            return .triggered(
                text: remainder,
                chatType: defaultRange.chatType,
                channel: explicitChannel
            )
        }

        // Unknown `/word` (including CmdLine words such as `/touch`, `/siton`,
        // `/standup`) passes through to Step 5 (channel-0 CmdLine) or chat.
        return .passthrough(
            text: trimmedLine,
            chatType: defaultRange.chatType,
            channel: defaultChannel
        )
    }
}

/// Active inventory gesture chat-trigger metadata for step-4 composer expansion.
struct LocalChatGestureTrigger: Identifiable, Equatable, Sendable {
    let itemId: UUID
    let trigger: String
    let replaceWith: String

    var id: UUID { itemId }
}

/// Result of step-4 gesture expansion on a chat line.
struct LocalChatGestureExpansionResult: Equatable, Sendable {
    let text: String
    let matchedGestureItemId: UUID?
}

/// Pure step-4 gesture expander matching active gesture triggers case-insensitively
/// on exact line matches or leading trigger tokens followed by whitespace.
enum LocalChatGestureExpander {
    static func expand(
        text: String,
        triggers: [LocalChatGestureTrigger]
    ) -> LocalChatGestureExpansionResult {
        guard !text.isEmpty, !triggers.isEmpty else {
            return LocalChatGestureExpansionResult(text: text, matchedGestureItemId: nil)
        }
        let sorted = triggers
            .map {
                LocalChatGestureTrigger(
                    itemId: $0.itemId,
                    trigger: $0.trigger.trimmingCharacters(in: .whitespacesAndNewlines),
                    replaceWith: $0.replaceWith.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            .filter { !$0.trigger.isEmpty }
            .sorted { $0.trigger.count > $1.trigger.count }

        let loweredText = text.lowercased()
        for entry in sorted {
            let loweredTrigger = entry.trigger.lowercased()
            if loweredText == loweredTrigger {
                let expanded = entry.replaceWith.isEmpty ? text : entry.replaceWith
                return LocalChatGestureExpansionResult(text: expanded, matchedGestureItemId: entry.itemId)
            }
            if loweredText.hasPrefix(loweredTrigger) {
                let boundaryIndex = text.index(text.startIndex, offsetBy: entry.trigger.count)
                if boundaryIndex < text.endIndex, text[boundaryIndex].isWhitespace {
                    let remainder = text[boundaryIndex...]
                    let expanded = entry.replaceWith.isEmpty ? text : entry.replaceWith + String(remainder)
                    return LocalChatGestureExpansionResult(text: expanded, matchedGestureItemId: entry.itemId)
                }
            }
        }
        return LocalChatGestureExpansionResult(text: text, matchedGestureItemId: nil)
    }
}

/// Pure, framework-independent classification of a local chat composer line,
/// enforcing strict pipeline order:
/// 1. Trim
/// 2. `/lua` macro prefix (always first, independent of channel/range)
/// 3. Chat-type & channel triggers (`/me`, `/whisper`, `/say`, `/shout`, `/<channel>`)
/// 4. Gesture expansion (replaces matched trigger text before step 5 `CmdLine`)
/// 5. `CmdLine` word match (ONLY on channel 0 when no step-3 trigger matched)
/// 6. Ordinary chat with resolved text, `chatType`, `channel`, and optional gesture ID
enum LocalChatPipelineRoute<Command: Equatable>: Equatable {
    case empty
    case usageError(message: String)
    case macro
    case cmdLineCandidate(
        command: Command,
        text: String,
        chatType: Int,
        channel: Int,
        matchedGestureItemId: UUID? = nil
    )
    case chat(
        text: String,
        chatType: Int,
        channel: Int,
        matchedGestureItemId: UUID? = nil
    )
}

enum LocalChatPipeline {
    static func classify<Command: Equatable>(
        line: String,
        luaPrefix: String,
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        cmdLineEnabled: Bool,
        gestureTriggers: [LocalChatGestureTrigger] = [],
        gesturesEnabled: Bool = true,
        usageLabels: SlashCommandUsageLabels = .english,
        lookupCommand: (String) -> Command?
    ) -> LocalChatPipelineRoute<Command> {
        // c856: gestures_enabled off suppresses step-4
        // expansion entirely (Android areGesturesEnabled
        // gate); the line sends verbatim, no gesture id.
        let effectiveTriggers = gesturesEnabled
            ? gestureTriggers : []
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        if !luaPrefix.isEmpty && trimmed.hasPrefix(luaPrefix) {
            return .macro
        }

        switch LocalChatTriggerParser.parse(
            trimmedLine: trimmed,
            defaultRange: speechRange,
            defaultChannel: channel,
            usageLabels: usageLabels
        ) {
        case .empty:
            return .empty
        case .usageError(let message):
            return .usageError(message: message)
        case .triggered(let resolvedText, let chatType, let resolvedChannel):
            // Step 4: Gesture expansion after chat-type/channel triggers.
            let expanded = LocalChatGestureExpander.expand(text: resolvedText, triggers: effectiveTriggers)
            return .chat(
                text: expanded.text,
                chatType: chatType,
                channel: resolvedChannel,
                matchedGestureItemId: expanded.matchedGestureItemId
            )
        case .passthrough(let resolvedText, let chatType, let resolvedChannel):
            // Step 4: Gesture expansion before step 5 CmdLine matching.
            let expanded = LocalChatGestureExpander.expand(text: resolvedText, triggers: effectiveTriggers)
            let candidateText = expanded.text

            // Step 5: CmdLine word matching runs ONLY on channel 0.
            if cmdLineEnabled && resolvedChannel == 0 {
                let firstWord: String
                if let ws = candidateText.firstIndex(where: { $0.isWhitespace }) {
                    firstWord = String(candidateText[..<ws])
                } else {
                    firstWord = candidateText
                }
                if let command = lookupCommand(firstWord) {
                    return .cmdLineCandidate(
                        command: command,
                        text: candidateText,
                        chatType: chatType,
                        channel: resolvedChannel,
                        matchedGestureItemId: expanded.matchedGestureItemId
                    )
                }
            }
            return .chat(
                text: candidateText,
                chatType: chatType,
                channel: resolvedChannel,
                matchedGestureItemId: expanded.matchedGestureItemId
            )
        }
    }
}

// MARK: - 1-on-1 IM entries & partner threads

/// Shared read-only projection for transcript rows rendered by
/// `ChatTranscriptView`, implemented by both `ImChatEntry` and
/// `GroupChatEntry`.
protocol ChatTranscriptLine: Identifiable where ID == Int64 {
    var id: Int64 { get }
    var fromId: UUID? { get }
    var fromName: String { get }
    var text: String { get }
    var outgoing: Bool { get }
    var timestampMs: Int64 { get }
    var isMention: Bool { get }
}

extension ChatTranscriptLine {
    /// Projection for `ChatAnnouncementCoalescer`
    /// (G-695-1): IM and group lines both announce as
    /// incoming messages; chatType is the local-chat wire
    /// byte and stays 0 here, never invented per line.
    var accessibleEntry: AccessibleChatEntry {
        AccessibleChatEntry(
            id: id,
            kind: .im,
            fromName: fromName,
            fromId: fromId,
            text: text,
            outgoing: outgoing,
            chatType: 0
        )
    }
}

/// One line of a 1-to-1 IM conversation, built from a base
/// `ChatEntry` whose sessionId is the partner id (the group
/// transcript's `GroupChatEntry` is the same shape for groups).
/// The id is the base chat row's id (a chat-row sequence number,
/// NOT a UUID — the trunk's GroupChatEntry.id is a Long for the
/// same reason).
struct ImChatEntry: Identifiable, Equatable, ChatTranscriptLine {
    let id: Int64
    let partnerId: UUID
    let fromId: UUID?
    let fromName: String
    let text: String
    let outgoing: Bool
    let timestampMs: Int64
    /// True when the grid held the message for offline delivery.
    let offline: Bool
    /// True when this line is a row of the chat service's stored
    /// history (base ChatEntry.history, U-54) — never a mention.
    let history: Bool
    /// True when this live incoming line mentions the signed-in
    /// resident (mirror cycle 139) — the sheet highlights it.
    let isMention: Bool
}

/// Summary row for one active 1-on-1 IM partner conversation in
/// `MessagesPanelView`.
struct ImPartnerThread: Identifiable, Equatable {
    var id: UUID { partnerId }
    let partnerId: UUID
    let partnerName: String
    let lastEntry: ImChatEntry
    let messageCount: Int
    let hasMention: Bool
    let isDetached: Bool
}

/// Pure grouping of `ImChatEntry` rows into partner threads sorted
/// most-recent-first.
public enum ImThreadBuilder {
    static func threads(
        from entries: [ImChatEntry],
        detachedPartners: Set<UUID> = [],
        knownNames: [UUID: String] = [:]
    ) -> [ImPartnerThread] {
        guard !entries.isEmpty else { return [] }
        var grouped: [UUID: [ImChatEntry]] = [:]
        for entry in entries {
            grouped[entry.partnerId, default: []].append(entry)
        }

        var result: [ImPartnerThread] = []
        result.reserveCapacity(grouped.count)

        for (partnerId, lines) in grouped {
            let ordered = lines.sorted { lhs, rhs in
                if lhs.timestampMs != rhs.timestampMs {
                    return lhs.timestampMs < rhs.timestampMs
                }
                return lhs.id < rhs.id
            }
            guard let lastEntry = ordered.last else { continue }

            let incomingName = ordered.last(where: { !$0.outgoing && !$0.fromName.isEmpty })?.fromName
            let knownName = knownNames[partnerId].flatMap { $0.isEmpty ? nil : $0 }
            let partnerName = incomingName
                ?? knownName
                ?? "\(partnerId.uuidString.prefix(8))…"

            result.append(ImPartnerThread(
                partnerId: partnerId,
                partnerName: partnerName,
                lastEntry: lastEntry,
                messageCount: ordered.count,
                hasMention: ordered.contains(where: { $0.isMention }),
                isDetached: detachedPartners.contains(partnerId)
            ))
        }

        return result.sorted { lhs, rhs in
            if lhs.lastEntry.timestampMs != rhs.lastEntry.timestampMs {
                return lhs.lastEntry.timestampMs > rhs.lastEntry.timestampMs
            }
            if lhs.lastEntry.id != rhs.lastEntry.id {
                return lhs.lastEntry.id > rhs.lastEntry.id
            }
            return lhs.partnerName.localizedCaseInsensitiveCompare(rhs.partnerName) == .orderedAscending
        }
    }
}

// MARK: - Local chat input history

/// Bounded, session-scoped sent-line history buffer shared across local chat
/// composers (`WorldChatBar` and `LocalChatPaneView`). Preserves an active
/// unsent draft while stepping Up/Down through sent lines and skips
/// consecutive duplicates.
public struct LocalChatInputHistory: Equatable, Sendable {
    public static let defaultCapacity = 50

    public let capacity: Int
    public private(set) var entries: [String] = []
    private var cursor: Int?
    private var stashedDraft: String?

    public init(capacity: Int = LocalChatInputHistory.defaultCapacity) {
        precondition(capacity > 0, "capacity must be positive")
        self.capacity = capacity
    }

    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }
    public var isNavigating: Bool { cursor != nil }
    public var canStepUp: Bool {
        !entries.isEmpty && (cursor == nil || (cursor ?? 0) > 0)
    }

    public var canStepDown: Bool { cursor != nil }

    /// Previously sent lines ordered newest-first for touch recent-lines pickers.
    public var recentLines: [String] {
        Array(entries.reversed())
    }

    /// Records a sent line after trimming surrounding whitespace. Blank lines
    /// are ignored, consecutive duplicates are skipped, oldest entries are
    /// evicted beyond `capacity`, and active navigation is reset.
    public mutating func record(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if entries.last != trimmed {
            entries.append(trimmed)
            while entries.count > capacity {
                entries.removeFirst()
            }
        }
        noteManualEdit()
    }

    /// Steps backward (older) through sent lines, stashing `currentDraft` on
    /// entry into history navigation. Returns `nil` when empty or already at
    /// the oldest line.
    public mutating func stepUp(currentDraft: String) -> String? {
        guard !entries.isEmpty else { return nil }
        guard let current = cursor else {
            stashedDraft = currentDraft
            cursor = entries.count - 1
            return entries[entries.count - 1]
        }
        guard current > 0 else { return nil }
        cursor = current - 1
        return entries[current - 1]
    }

    /// Steps forward (newer) through sent lines, restoring the stashed unsent
    /// draft when stepping past the newest entry. Returns `nil` when not
    /// navigating.
    public mutating func stepDown() -> String? {
        guard let current = cursor else { return nil }
        if current < entries.count - 1 {
            cursor = current + 1
            return entries[current + 1]
        }
        let restored = stashedDraft ?? ""
        noteManualEdit()
        return restored
    }

    /// Resets the navigation cursor and stashed draft after a manual edit so
    /// the next Up press starts from the newest entry.
    public mutating func noteManualEdit() {
        cursor = nil
        stashedDraft = nil
    }

    /// Clears all stored lines and navigation state (called on logout).
    public mutating func clear() {
        entries.removeAll()
        noteManualEdit()
    }
}

// MARK: - Outbound chat packet splitting (s2020)

// Android ChatOutboundPipeline (core/chat), ported for
// the split + explicit-OOC arms: 3050e14e keeps every
// long channel-0 OOC packet independently bracketed,
// b3c9f077 fails closed when the packet limit cannot
// hold delimiters plus one codepoint. Auto-close-OOC
// and MU* pose transforms are NOT ported here; the
// send-path host wiring is owed. Android `require`
// on a sub-4-byte limit becomes fail-closed empty
// here (never crash, never emit bare fragments).
// UNVERIFIED-ON-APPLE.

/// Android `OocBracketStyle`, same two cases.
public enum OocBracketStyle: String, Equatable, CaseIterable {
    case doubleParen
    case doubleBracket

    public var open: String {
        self == .doubleParen ? "((" : "[["
    }

    public var close: String {
        self == .doubleParen ? "))" : "]]"
    }
}

/// Split/wrap subset of Android `ChatOutboundOptions`.
public struct ChatOutboundOptions: Equatable {
    public var autoSplitLongMessages: Bool
    public var maxUtf8Bytes: Int
    public var wrapOutgoingOoc: Bool
    public var oocBracketStyle: OocBracketStyle

    public init(
        autoSplitLongMessages: Bool = true,
        maxUtf8Bytes: Int = ChatOutboundPipeline.maxChatUtf8Bytes,
        wrapOutgoingOoc: Bool = false,
        oocBracketStyle: OocBracketStyle = .doubleParen
    ) {
        self.autoSplitLongMessages = autoSplitLongMessages
        self.maxUtf8Bytes = maxUtf8Bytes
        self.wrapOutgoingOoc = wrapOutgoingOoc
        self.oocBracketStyle = oocBracketStyle
    }
}

public enum ChatOutboundPipeline {
    /// SL MAX_MSG_BUF_SIZE - 1 (1024 minus NUL).
    public static let maxChatUtf8Bytes = 1023
    /// Smallest limit holding any single UTF-8 codepoint.
    public static let minUtf8ChunkBytes = 4

    /// True when `trimmed` is enclosed in `(( ... ))`
    /// or `[[ ... ]]` (Android verbatim).
    public static func isWrappedInOocBrackets(
        _ trimmed: String
    ) -> Bool {
        guard trimmed.count >= 4 else { return false }
        return (trimmed.hasPrefix("((")
            && trimmed.hasSuffix("))"))
            || (trimmed.hasPrefix("[[")
                && trimmed.hasSuffix("]]"))
    }

    /// Android applyExplicitOocWrap: blank, `/me` pose,
    /// and already-wrapped messages pass unchanged.
    public static func applyExplicitOocWrap(
        _ message: String,
        style: OocBracketStyle = .doubleParen
    ) -> String {
        let trimmed = message.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return message }
        if isMePose(trimmed) { return message }
        if isWrappedInOocBrackets(trimmed) { return message }
        return "\(style.open) \(trimmed) \(style.close)"
    }

    private static func isMePose(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        guard trimmed.lowercased().hasPrefix("/me") else {
            return false
        }
        if trimmed.count == 3 { return true }
        let next = trimmed[trimmed.index(
            trimmed.startIndex, offsetBy: 3)]
        return next.isWhitespace || next == "'"
    }

    /// Android splitAtUtf8Limit: ordered non-empty
    /// chunks at or below `maxUtf8Bytes` UTF-8 bytes,
    /// preferring whitespace boundaries, never splitting
    /// a scalar. Sub-4-byte limit fails closed empty.
    public static func splitAtUtf8Limit(
        _ message: String,
        maxUtf8Bytes: Int = maxChatUtf8Bytes
    ) -> [String] {
        guard maxUtf8Bytes >= minUtf8ChunkBytes else {
            return []
        }
        if message.isEmpty { return [] }
        if message.utf8.count <= maxUtf8Bytes {
            return [message]
        }
        let scalars = Array(message.unicodeScalars)
        func text(_ range: Range<Int>) -> String {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars[range])
            return String(view)
        }
        func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
            CharacterSet.whitespacesAndNewlines
                .contains(scalar)
        }
        var chunks: [String] = []
        var start = 0
        while start < scalars.count {
            var index = start
            var byteCount = 0
            var lastWhitespace = -1
            while index < scalars.count {
                let scalar = scalars[index]
                let scalarBytes = scalar.utf8.count
                if byteCount + scalarBytes > maxUtf8Bytes {
                    break
                }
                if isWhitespace(scalar), index > start {
                    lastWhitespace = index
                }
                byteCount += scalarBytes
                index += 1
            }
            if index >= scalars.count {
                let tail = text(start..<scalars.count)
                if !tail.isEmpty { chunks.append(tail) }
                break
            }
            if lastWhitespace > start {
                // Android trimEnd only; a chunk's leading
                // space is preserved there.
                let endTrimmed = text(start..<lastWhitespace)
                var end = endTrimmed.endIndex
                while end > endTrimmed.startIndex {
                    let prev = endTrimmed.index(before: end)
                    guard endTrimmed[prev].isWhitespace else {
                        break
                    }
                    end = prev
                }
                let chunk = String(endTrimmed[..<end])
                if !chunk.isEmpty {
                    chunks.append(chunk)
                    var next = lastWhitespace
                    while next < scalars.count,
                          isWhitespace(scalars[next]) {
                        next += 1
                    }
                    start = next
                    continue
                }
            }
            var splitEnd = index
            if splitEnd <= start { splitEnd = start + 1 }
            chunks.append(text(start..<splitEnd))
            start = splitEnd
        }
        return chunks
    }

    /// Android splitForTransmission: long channel-0 OOC
    /// text keeps delimiters on every packet (four
    /// delimiter bytes reserved before splitting the
    /// body); an impossible limit fails closed empty.
    /// Non-zero (script) channels split plainly.
    public static func splitForTransmission(
        _ text: String,
        options: ChatOutboundOptions = ChatOutboundOptions(),
        channel: Int = 0
    ) -> [String] {
        if text.isEmpty { return [] }
        if !options.autoSplitLongMessages { return [text] }
        let trimmed = text.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if channel == 0,
           isWrappedInOocBrackets(trimmed),
           text.utf8.count > options.maxUtf8Bytes {
            let bodyLimit = options.maxUtf8Bytes - 4
            if bodyLimit < minUtf8ChunkBytes { return [] }
            let open = String(trimmed.prefix(2))
            let close = String(trimmed.suffix(2))
            let body = String(
                trimmed.dropFirst(2).dropLast(2))
            return splitAtUtf8Limit(
                body, maxUtf8Bytes: bodyLimit
            ).map { "\(open)\($0)\(close)" }
        }
        return splitAtUtf8Limit(
            text, maxUtf8Bytes: options.maxUtf8Bytes)
    }

    /// Explicit-OOC wrap (channel 0 only) then split.
    /// Android prepareOutbound also auto-closes OOC and
    /// expands MU* poses first; those transforms are
    /// not ported yet and are not faked here.
    public static func prepareOutbound(
        _ text: String,
        channel: Int = 0,
        options: ChatOutboundOptions = ChatOutboundOptions()
    ) -> [String] {
        var transformed = text
        if channel == 0, options.wrapOutgoingOoc {
            transformed = applyExplicitOocWrap(
                text, style: options.oocBracketStyle)
        }
        return splitForTransmission(
            transformed, options: options, channel: channel)
    }
}

// MARK: - Transcript layout indices (mirror c1114)

/// Non-message chrome (compact header / footer rows in the
/// single-window iOS transcript list) participates in layout
/// indices, but never in unread-message accounting.
/// Android b9c158fd: transcriptLayoutItemCount =
/// messageCount.coerceAtLeast(0) + extraLayoutItems.coerceAtLeast(0);
/// search scroll target = messageIndex + leadingLayoutItems;
/// auto-scroll / jump-to-bottom target = layoutItemCount - 1.
/// iOS parameters: touch ScrollView/List rows inside the safe
/// area; no macOS window/menu parameters are involved.
public enum TranscriptLayoutPolicy {
    public static func layoutItemCount(
        messageCount: Int, extraLayoutItems: Int
    ) -> Int {
        max(0, messageCount) + max(0, extraLayoutItems)
    }

    /// Layout row for a search match, offset by leading chrome.
    public static func layoutIndex(
        messageIndex: Int, leadingLayoutItems: Int
    ) -> Int {
        messageIndex + max(0, leadingLayoutItems)
    }

    /// Last layout row (auto-scroll / jump-to-bottom target),
    /// nil when there are no messages to land on.
    public static func lastLayoutIndex(
        messageCount: Int, extraLayoutItems: Int
    ) -> Int? {
        guard messageCount > 0 else { return nil }
        return layoutItemCount(
            messageCount: messageCount,
            extraLayoutItems: extraLayoutItems) - 1
    }

    /// Extra layout rows contributed by optional header/footer
    /// chrome: one row each when present.
    public static func extraLayoutItems(
        hasHeader: Bool, hasFooter: Bool
    ) -> Int {
        (hasHeader ? 1 : 0) + (hasFooter ? 1 : 0)
    }
}

// MARK: - Chat display preferences (mirror cycle 1126)

/// Android 22a15154: independent chat font size and timestamp
/// preferences. iOS had no chat font-size or timestamp-visibility
/// preference at all (search: chatFontSize/showTimestamps 0).
/// iOS parameters: the scale multiplies the transcript point
/// size and composes with Dynamic Type / large-type settings
/// (never replaces them); timestamps render in the Environment
/// locale the host passes in. Settings host wiring (picker +
/// toggles + persistence under the Android keys) is owed with
/// the settings section; this policy pins the contract.
public enum ChatFontSize: String, CaseIterable, Sendable {
    case small
    case medium
    case large
    case huge

    /// Multiplicative scale over the base transcript size.
    public var scale: Double {
        switch self {
        case .small: return 0.85
        case .medium: return 1.0
        case .large: return 1.15
        case .huge: return 1.30
        }
    }

    /// Persisted key, identical to Android storageKey.
    public var storageKey: String { rawValue }

    /// Unknown/blank keys fall back to medium (Android fromKey).
    public static func fromKey(_ raw: String?) -> ChatFontSize {
        let key = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return ChatFontSize(rawValue: key) ?? .medium
    }
}

/// Snapshot of the three independent chat display preferences.
public struct ChatDisplayPrefs: Equatable, Sendable {
    public var chatFontSize: ChatFontSize
    public var showChatTimestamps: Bool
    public var showChatTimestampSeconds: Bool

    public init(
        chatFontSize: ChatFontSize = .medium,
        showChatTimestamps: Bool = true,
        showChatTimestampSeconds: Bool = false
    ) {
        self.chatFontSize = chatFontSize
        self.showChatTimestamps = showChatTimestamps
        self.showChatTimestampSeconds = showChatTimestampSeconds
    }

    /// Android preference keys, for the owed settings host.
    public static let fontSizeKey = "chat_font_size"
    public static let showTimestampsKey = "show_chat_timestamps"
    public static let showTimestampSecondsKey =
        "show_chat_timestamp_seconds"
}

public enum ChatDisplayPrefsPolicy {
    /// Base point size scaled by the chat font-size preference.
    /// Medium is identity; non-finite/negative bases floor to 0
    /// so a garbage host value cannot produce a negative size.
    public static func scaledPointSize(
        basePt: Double, fontSize: ChatFontSize
    ) -> Double {
        guard basePt.isFinite, basePt > 0 else { return 0 }
        return basePt * fontSize.scale
    }

    /// Chat timestamp text, or nil when timestamps are hidden.
    /// Seconds on -> medium time style, off -> short, matching
    /// Android formatChatTimestamp; locale/time zone are the
    /// host's Environment values, never the device default
    /// behind the in-app language's back.
    public static func timestampText(
        timestampMs: Int64,
        prefs: ChatDisplayPrefs,
        locale: Locale,
        timeZone: TimeZone = .current
    ) -> String? {
        guard prefs.showChatTimestamps else { return nil }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = prefs.showChatTimestampSeconds
            ? .medium : .short
        let date = Date(
            timeIntervalSince1970: TimeInterval(timestampMs) / 1000
        )
        return formatter.string(from: date)
    }
}

// MARK: - Queued chat bubble (Android 9dc86623)

/// Outbound queued-message lifecycle, mirroring Android
/// QueuedChatStatus. The bubble host is owed; this policy pins
/// the display contract so the host cannot drift from Android.
public enum QueuedChatStatus: String, Equatable, Sendable {
    case pending
    case sending
    case failed

    /// Android status copy keys, for the host's catalog lookup.
    public var statusKey: String {
        switch self {
        case .pending:
            return "chat_queued_will_send_on_reconnect"
        case .sending:
            return "chat_queued_sending"
        case .failed:
            return "chat_queued_failed"
        }
    }

    /// Failed rows take the error accent; pending/sending the
    /// tertiary accent (Android accentColor branch).
    public var usesErrorAccent: Bool { self == .failed }
}

/// Surface descriptor for one queued row. Colours stay with the
/// host (this file is Foundation-only); the numbers are the
/// Android resolveQueuedChatRowSurfaceStyle contract.
public struct QueuedChatRowSurface: Equatable, Sendable {
    /// Press quiet card: transparent container, full width,
    /// no bubble border. Otherwise the tinted bubble.
    public var isQuietCard: Bool
    /// Bubble border alpha over the accent (0.50); 0 when quiet.
    public var borderAlpha: Double
    /// Quiet bottom rule, at least 1pt; 0 when not quiet.
    public var bottomRuleWidthPt: Double
    /// Quiet start accent bar (3pt); 0 when not quiet. The host
    /// insets content by this width so text never sits on it.
    public var startAccentBarWidthPt: Double
    /// Bubble width cap (320pt); nil means full width (quiet).
    public var maxWidthPt: Double?
    /// Host calibrates the quiet accent bar and bottom rule
    /// against the surface at this floor (Android
    /// WCAG_AA_CHROME) before painting either.
    public var chromeContrastFloor: Double
}

public enum QueuedChatBubblePolicy {
    public static let bubbleBorderAlpha = 0.50
    public static let bubbleMaxWidthPt = 320.0
    public static let quietAccentBarWidthPt = 3.0
    public static let quietBottomRuleMinPt = 1.0
    public static let chromeContrastFloor = 3.0

    /// Cancel is offered only when a handler exists and the
    /// message is not already sending (Android guard).
    public static func showsCancel(
        status: QueuedChatStatus, hasCancelHandler: Bool
    ) -> Bool {
        hasCancelHandler && status != .sending
    }

    /// Row surface for the active card style. A garbage host
    /// bottom-rule width floors to the 1pt minimum on quiet
    /// cards and is ignored entirely on bubble cards.
    public static func surface(
        isQuietCard: Bool, hostBottomRuleWidthPt: Double
    ) -> QueuedChatRowSurface {
        if isQuietCard {
            let rule = hostBottomRuleWidthPt.isFinite
                ? max(hostBottomRuleWidthPt, quietBottomRuleMinPt)
                : quietBottomRuleMinPt
            return QueuedChatRowSurface(
                isQuietCard: true,
                borderAlpha: 0,
                bottomRuleWidthPt: rule,
                startAccentBarWidthPt: quietAccentBarWidthPt,
                maxWidthPt: nil,
                chromeContrastFloor: chromeContrastFloor
            )
        }
        return QueuedChatRowSurface(
            isQuietCard: false,
            borderAlpha: bubbleBorderAlpha,
            bottomRuleWidthPt: 0,
            startAccentBarWidthPt: 0,
            maxWidthPt: bubbleMaxWidthPt,
            chromeContrastFloor: chromeContrastFloor
        )
    }

    /// Message text size under the chat font-size preference;
    /// composes with Dynamic Type at the host, never replaces it.
    public static func textPointSize(
        basePt: Double, prefs: ChatDisplayPrefs
    ) -> Double {
        ChatDisplayPrefsPolicy.scaledPointSize(
            basePt: basePt, fontSize: prefs.chatFontSize)
    }

    /// Header timestamp, or nil when the preference hides it —
    /// the host omits the separator and label entirely then,
    /// rather than rendering an empty "· " (Android 9dc86623).
    public static func headerTimestampText(
        enqueuedAtMs: Int64,
        prefs: ChatDisplayPrefs,
        locale: Locale,
        timeZone: TimeZone = .current
    ) -> String? {
        ChatDisplayPrefsPolicy.timestampText(
            timestampMs: enqueuedAtMs, prefs: prefs,
            locale: locale, timeZone: timeZone)
    }
}
