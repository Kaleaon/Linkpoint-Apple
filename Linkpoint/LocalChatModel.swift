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
        chatType: Int = 1 // LocalChatSpeechRange.say.rawValue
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
        defaultChannel: Int = 0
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
            if remainder.isEmpty { return .empty }
            return .triggered(
                text: remainder,
                chatType: LocalChatSpeechRange.whisper.chatType,
                channel: defaultChannel
            )
        case "say":
            if remainder.isEmpty { return .empty }
            return .triggered(
                text: remainder,
                chatType: LocalChatSpeechRange.say.chatType,
                channel: defaultChannel
            )
        case "shout":
            if remainder.isEmpty { return .empty }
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
            if remainder.isEmpty { return .empty }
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

/// Pure, framework-independent classification of a local chat composer line,
/// enforcing strict pipeline order:
/// 1. Trim
/// 2. `/lua` macro prefix (always first, independent of channel/range)
/// 3. Chat-type & channel triggers (`/me`, `/whisper`, `/say`, `/shout`, `/<channel>`)
/// 4. Gesture expansion (reserved)
/// 5. `CmdLine` word match (ONLY on channel 0 when no trigger matched)
/// 6. Ordinary chat with resolved text, `chatType`, and `channel`
enum LocalChatPipelineRoute<Command: Equatable>: Equatable {
    case empty
    case macro
    case cmdLineCandidate(command: Command, text: String, chatType: Int, channel: Int)
    case chat(text: String, chatType: Int, channel: Int)
}

enum LocalChatPipeline {
    static func classify<Command: Equatable>(
        line: String,
        luaPrefix: String,
        speechRange: LocalChatSpeechRange = .say,
        channel: Int = 0,
        cmdLineEnabled: Bool,
        lookupCommand: (String) -> Command?
    ) -> LocalChatPipelineRoute<Command> {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .empty }
        if !luaPrefix.isEmpty && trimmed.hasPrefix(luaPrefix) {
            return .macro
        }

        switch LocalChatTriggerParser.parse(
            trimmedLine: trimmed,
            defaultRange: speechRange,
            defaultChannel: channel
        ) {
        case .empty:
            return .empty
        case .triggered(let resolvedText, let chatType, let resolvedChannel):
            return .chat(text: resolvedText, chatType: chatType, channel: resolvedChannel)
        case .passthrough(let resolvedText, let chatType, let resolvedChannel):
            // Step 5: CmdLine word matching runs ONLY on channel 0.
            if cmdLineEnabled && resolvedChannel == 0 {
                let firstWord: String
                if let ws = resolvedText.firstIndex(where: { $0.isWhitespace }) {
                    firstWord = String(resolvedText[..<ws])
                } else {
                    firstWord = resolvedText
                }
                if let command = lookupCommand(firstWord) {
                    return .cmdLineCandidate(
                        command: command,
                        text: resolvedText,
                        chatType: chatType,
                        channel: resolvedChannel
                    )
                }
            }
            return .chat(text: resolvedText, chatType: chatType, channel: resolvedChannel)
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
