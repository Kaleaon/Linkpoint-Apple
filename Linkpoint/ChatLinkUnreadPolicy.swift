// Mirror cycle 485 (iOS): Android PR #276 "feat(chat): inline
// clickable SLURLs, web links, and session read-cursor unread
// badges" (merge 657a6a795310dd338934bfc2f67d0953744fc1b6, head
// 938f199d8da6d16181adf295cb8ba5a883e06536, base d92d55df;
// 10 files +806/-43; HEAD form read at Android b28b84cb, the
// PR #246 Spotless tooling merge), translated to iOS parameters:
// touch targets >= 44 pt, single-window phone/tablet, safe-area
// tab/sub-tab badges, strict lifecycle (cursors are session
// state, reset on logout, never persisted across accounts).
// Pure Foundation policy; the SwiftUI host renders spans as
// underlined AttributedString links and routes taps through
// `tapRoute` (SLURL -> teleport confirmation, web -> caution
// sheet) — never straight to Safari / openURL.
//
// Credited prior iOS work, not duplicated: cycle 74 SlurlParser
// (parseUrl is the one SLURL parser, reused here), cycle 434
// NotificationCenterPolicy.validateLoadURL + webLinkRecord
// shape, SessionBridge.handleExternalSlurl deep-link route,
// ChatModernisation / LocalChatModel / GroupChat surfaces.
// This file adds only the PR #276 delta: inline detection,
// tap routing, and per-channel read cursors.
//
// Android defects deliberately NOT copied:
//  - candidate regex has no left boundary for scheme links, so
//    "xhttps://…" matches mid-word -> a boundary is required
//    for every candidate here.
//  - trailing trim ignores balanced "}" -> balanced (), []
//    and {} all trim only when unbalanced.
//  - openWebLinkCaution falls back to the raw trimmed URL when
//    validation fails, opening a caution for an invalid link
//    -> `webCautionRecord` returns nil for invalid URLs.
//  - caution record id uses System.nanoTime() and status READ
//    before the resident has seen it -> caller-supplied id
//    components, status .unread.
//  - tab badge is maxOf(chatUnread.total, a second counter),
//    two sources that can disagree -> badge is the cursor
//    total only, one source.
//  - mark-read on an empty channel leaves the cursor at 0, so
//    replayed history counts as unread -> `advance…(to:)`
//    lets the host pin a high-water mark even when entries
//    were evicted; cursors only ever move forward.
//  - source-string contract tests -> behaviour tests.
// Recorded, parity kept: muting removes a sender's unread
// retroactively (Android test-asserted), so unmuting resurrects
// counts for entries still past the cursor; the host should
// mark the channel read on unmute if that is unwanted.
// UNVERIFIED-ON-APPLE (no Xcode/swift on VM); Appetize owed.

import Foundation

// MARK: - Inline chat links (ChatLinkParser.kt)

enum InlineChatLinkKind: Equatable {
    case slurl
    case web
    case viewerUri
}

/// One detected clickable span. Offsets are UTF-16 code units
/// into the original text (Kotlin String indices on Android;
/// NSRange/AttributedString-compatible on iOS), after trailing
/// sentence punctuation is trimmed out of the span.
struct InlineChatLinkSpan: Equatable {
    let utf16Start: Int
    let utf16EndExclusive: Int
    let rawText: String
    let url: String
    let kind: InlineChatLinkKind
    let slurl: SlurlDestination?
    let viewerUri: ViewerUri?

    init(
        utf16Start: Int,
        utf16EndExclusive: Int,
        rawText: String,
        url: String,
        kind: InlineChatLinkKind,
        slurl: SlurlDestination?,
        viewerUri: ViewerUri? = nil
    ) {
        self.utf16Start = utf16Start
        self.utf16EndExclusive = utf16EndExclusive
        self.rawText = rawText
        self.url = url
        self.kind = kind
        self.slurl = slurl
        self.viewerUri = viewerUri
    }
}

enum InlineChatLinkParser {
    /// iOS minimum touch target for a tappable link run; the
    /// host pads line height / hit area to at least this.
    static let minimumTapTargetPoints: Double = 44

    /// Deterministic internal URL scheme used for inline
    /// `AttributedString` link runs so tapped runs map back to
    /// their exact `InlineChatLinkSpan` and never leak to Safari.
    static let internalLinkScheme = "linkpoint-chat-link"

    private static let schemePrefixes = [
        "secondlife://", "sl://", "hop://", "https://", "http://",
    ]
    private static let bareHostPrefixes = [
        "maps.secondlife.com/secondlife/",
        "www.slurl.com/secondlife/",
        "slurl.com/secondlife/",
    ]
    private static let boundaryCharacters: Set<Character> = [
        " ", "\t", "\n", "\r", "(", "[", "<", "\"", "'",
    ]
    private static let alwaysTrimTrailing: Set<Character> = [
        ".", ",", "!", "?", ";", ":", ">", "\"", "'",
    ]

    static func parse(_ text: String) -> [InlineChatLinkSpan] {
        if text.isEmpty { return [] }
        let chars = Array(text)
        var spans: [InlineChatLinkSpan] = []
        var i = 0
        while i < chars.count {
            let atBoundary = i == 0 || boundaryCharacters.contains(chars[i - 1])
            if atBoundary, let prefixLength = candidatePrefixLength(chars, at: i) {
                var end = i + prefixLength
                while end < chars.count && !chars[end].isWhitespace {
                    end += 1
                }
                let candidate = String(chars[i ..< end])
                let trimmed = trimTrailingPunctuation(candidate)
                if !trimmed.isEmpty, let span = classify(
                    trimmed: trimmed,
                    utf16Start: String(chars[0 ..< i]).utf16.count
                ) {
                    spans.append(span)
                }
                i = end
            } else {
                i += 1
            }
        }
        return spans
    }

    private static func candidatePrefixLength(
        _ chars: [Character], at start: Int
    ) -> Int? {
        for prefix in schemePrefixes + bareHostPrefixes {
            let length = prefix.count
            if start + length <= chars.count,
               String(chars[start ..< (start + length)]).lowercased() == prefix {
                return length
            }
        }
        return nil
    }

    private static func classify(
        trimmed: String, utf16Start: Int
    ) -> InlineChatLinkSpan? {
        let normalized = trimmed.contains("://")
            ? trimmed : "https://" + trimmed
        let end = utf16Start + trimmed.utf16.count
        if let dest = SlurlParser.parseUrl(normalized) {
            return InlineChatLinkSpan(
                utf16Start: utf16Start, utf16EndExclusive: end,
                rawText: trimmed, url: normalized,
                kind: .slurl, slurl: dest
            )
        }
        if let viewerUri = ViewerUriParser.parse(normalized) {
            return InlineChatLinkSpan(
                utf16Start: utf16Start, utf16EndExclusive: end,
                rawText: trimmed, url: normalized,
                kind: .viewerUri, slurl: nil, viewerUri: viewerUri
            )
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://"),
           case .valid(let url, _, _) =
           NotificationCenterPolicy.validateLoadURL(trimmed) {
            return InlineChatLinkSpan(
                utf16Start: utf16Start, utf16EndExclusive: end,
                rawText: trimmed, url: url,
                kind: .web, slurl: nil
            )
        }
        return nil
    }

    static func trimTrailingPunctuation(_ candidate: String) -> String {
        var chars = Array(candidate)
        while let last = chars.last {
            let shouldTrim: Bool
            if alwaysTrimTrailing.contains(last) {
                shouldTrim = true
            } else if last == ")" {
                shouldTrim = count(chars, ")") > count(chars, "(")
            } else if last == "]" {
                shouldTrim = count(chars, "]") > count(chars, "[")
            } else if last == "}" {
                shouldTrim = count(chars, "}") > count(chars, "{")
            } else {
                shouldTrim = false
            }
            if !shouldTrim { break }
            chars.removeLast()
        }
        return String(chars)
    }

    private static func count(_ chars: [Character], _ target: Character) -> Int {
        chars.filter { $0 == target }.count
    }

    // MARK: Inline AttributedString rendering

    static func internalLinkURL(forSpanIndex index: Int) -> URL? {
        URL(string: "\(internalLinkScheme)://span/\(index)")
    }

    static func spanIndex(forInternalLinkURL url: URL) -> Int? {
        guard url.scheme?.lowercased() == internalLinkScheme,
              url.host?.lowercased() == "span"
        else {
            return nil
        }
        let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return Int(trimmed)
    }

    /// Builds an `AttributedString` replacing each detected span's UTF-16 range
    /// with its resolved inline display label and attaching an internal link URL
    /// for safe in-app tap routing.
    static func attributedText(
        for text: String,
        spans: [InlineChatLinkSpan]? = nil,
        resolveDisplayLabel: (InlineChatLinkSpan) -> String = { $0.rawText }
    ) -> AttributedString {
        let resolvedSpans = spans ?? parse(text)
        guard !resolvedSpans.isEmpty else {
            return AttributedString(text)
        }
        let utf16 = text.utf16
        let totalUtf16 = utf16.count
        var result = AttributedString()
        var cursor = 0

        for (index, span) in resolvedSpans.enumerated() {
            let start = max(cursor, min(span.utf16Start, totalUtf16))
            let end = max(start, min(span.utf16EndExclusive, totalUtf16))
            if start > cursor {
                let plainStart = utf16.index(utf16.startIndex, offsetBy: cursor)
                let plainEnd = utf16.index(utf16.startIndex, offsetBy: start)
                if let plain = String(utf16[plainStart ..< plainEnd]) {
                    result.append(AttributedString(plain))
                }
            }
            let label = resolveDisplayLabel(span)
            var linkRun = AttributedString(label.isEmpty ? span.rawText : label)
            linkRun.link = internalLinkURL(forSpanIndex: index)
            result.append(linkRun)
            cursor = end
        }

        if cursor < totalUtf16 {
            let tailStart = utf16.index(utf16.startIndex, offsetBy: cursor)
            if let tail = String(utf16[tailStart ..< utf16.endIndex]) {
                result.append(AttributedString(tail))
            }
        }
        return result
    }

    // MARK: Tap routing

    enum TapRoute: Equatable {
        /// Route via the existing external-SLURL confirmation
        /// (SessionBridge.handleExternalSlurl), never teleport
        /// silently from chat text.
        case slurlConfirmation(url: String)
        /// Show the LoadURL caution sheet first; only its
        /// explicit Open action may leave the app.
        case webCaution(url: String, host: String)
        /// Open `ResidentProfileSheet` for the referenced agent.
        case agentProfile(id: UUID)
        /// Open the referenced group view/chat.
        case groupInfo(id: UUID)
        /// Prompt for explicit user confirmation before sending
        /// a scripted chat command on `channel`.
        case scriptChat(channel: Int, message: String)
    }

    static func tapRoute(for span: InlineChatLinkSpan) -> TapRoute? {
        switch span.kind {
        case .slurl:
            return .slurlConfirmation(url: span.url)
        case .web:
            guard case .valid(let url, _, let host) =
                NotificationCenterPolicy.validateLoadURL(span.url)
            else { return nil }
            return .webCaution(url: url, host: host)
        case .viewerUri:
            guard let uri = span.viewerUri else { return nil }
            switch uri {
            case .agent(let id, _):
                return .agentProfile(id: id)
            case .group(let id, _):
                return .groupInfo(id: id)
            case .chat(let channel, let message):
                return .scriptChat(channel: channel, message: message)
            }
        }
    }

    /// VoiceOver label for a link run in a merged transcript row.
    static func accessibilityLabel(
        for span: InlineChatLinkSpan,
        resolvedLabel: String? = nil
    ) -> String {
        switch span.kind {
        case .slurl:
            if let dest = span.slurl {
                return "Teleport link to \(dest.toDisplayLabel())"
            }
            return "Teleport link"
        case .web:
            if case .valid(_, _, let host) =
                NotificationCenterPolicy.validateLoadURL(span.url) {
                return "Web link to \(host)"
            }
            return "Web link"
        case .viewerUri:
            guard let uri = span.viewerUri else { return "Viewer link" }
            let cleanLabel = resolvedLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            switch uri {
            case .agent:
                return cleanLabel.isEmpty
                    ? "Resident profile link"
                    : "Resident profile link for \(cleanLabel)"
            case .group:
                return cleanLabel.isEmpty
                    ? "Group link"
                    : "Group link for \(cleanLabel)"
            case .chat(let channel, let message):
                return "Script chat command on channel \(channel): \(message)"
            }
        }
    }

    /// Caution record for a tapped web link. Nil when the URL
    /// does not validate — an invalid link gets no caution
    /// sheet and no open path (Android's raw-URL fallback is
    /// not copied). Id components are caller-supplied so the
    /// host's record-id sequence stays the single source.
    static func webCautionRecord(
        span: InlineChatLinkSpan, senderName: String?, body: String,
        nextId: Int64, nowMs: Int64
    ) -> NotificationRecord? {
        guard span.kind == .web,
              case .valid(let url, _, let host) =
              NotificationCenterPolicy.validateLoadURL(span.url)
        else { return nil }
        let sender = (senderName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return NotificationRecord(
            id: "chat_link:\(nextId):\(nowMs)",
            category: .links, kind: .webLink,
            title: "Web link in chat", subtitle: sender,
            body: body, timestampMs: nowMs, status: .unread,
            requiresCaution: true, url: url, host: host,
            senderName: sender.isEmpty ? nil : sender
        )
    }
}

// MARK: - Read-cursor unread badges (ViewerSession.kt / Models.kt)

/// Session-scoped unread counts derived from read cursors.
/// Mirrors Android `ChatUnreadState`; zero-count channels are
/// omitted from the maps, as on Android.
struct ChatUnreadCounts485: Equatable {
    var localCount: Int = 0
    var imCounts: [UUID: Int] = [:]
    var groupCounts: [UUID: Int] = [:]

    var imTotal: Int { imCounts.values.reduce(0, +) }
    var groupTotal: Int { groupCounts.values.reduce(0, +) }
    var totalCount: Int { localCount + imTotal + groupTotal }

    /// Tab badge text: nil hides the badge; counts cap at 99+
    /// so the single-window tab bar never truncates labels.
    var tabBadgeText: String? {
        Self.badgeText(for: totalCount)
    }

    static func badgeText(for count: Int) -> String? {
        if count <= 0 { return nil }
        return count > 99 ? "99+" : String(count)
    }
}

enum ChatUnreadChannel: Equatable {
    case local
    case im(sessionId: UUID)
    case group(groupId: UUID)
}

/// The unread-relevant projection of one chat entry. The host
/// maps its ChatEntry/GroupChatEntry equivalents onto this;
/// `countsTowardUnread` is false for system lines (Android
/// `addChat(trackUnread: false)`), true otherwise.
struct ChatUnreadEntry: Equatable {
    let id: Int64
    let channel: ChatUnreadChannel
    let outgoing: Bool
    let senderId: UUID?
    var countsTowardUnread: Bool = true
}

/// Per-channel message-id read cursors. Value type: the host
/// owns one instance on the main actor (iOS strict lifecycle —
/// no lock needed, unlike Android's synchronized block) and
/// resets it on logout/account switch.
struct ChatReadCursorState: Equatable {
    private(set) var localCursorId: Int64 = 0
    private(set) var imCursorIds: [UUID: Int64] = [:]
    private(set) var groupCursorIds: [UUID: Int64] = [:]
    private(set) var nonUnreadLocalIds: Set<Int64> = []

    static let nullUUID = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    mutating func reset() {
        localCursorId = 0
        imCursorIds = [:]
        groupCursorIds = [:]
        nonUnreadLocalIds = []
    }

    /// Register a system (non-unread) local entry id.
    mutating func registerNonUnreadLocal(id: Int64) {
        nonUnreadLocalIds.insert(id)
    }

    /// Drop non-unread ids whose entries were evicted, so the
    /// set stays bounded by the live transcript (Android
    /// retainAll on every recompute).
    mutating func pruneNonUnreadLocal(activeIds: Set<Int64>) {
        nonUnreadLocalIds.formIntersection(activeIds)
    }

    // Cursors only move forward; advancing to an older id is a
    // no-op, so out-of-order mark-read calls cannot resurrect
    // already-read messages as unread.
    mutating func advanceLocal(to id: Int64) {
        if id > localCursorId { localCursorId = id }
    }

    mutating func advanceIm(sessionId: UUID, to id: Int64) {
        if id > (imCursorIds[sessionId] ?? 0) {
            imCursorIds[sessionId] = id
        }
    }

    mutating func advanceGroup(groupId: UUID, to id: Int64) {
        if id > (groupCursorIds[groupId] ?? 0) {
            groupCursorIds[groupId] = id
        }
    }

    mutating func markLocalRead(entries: [ChatUnreadEntry]) {
        for entry in entries where entry.channel == .local {
            advanceLocal(to: entry.id)
        }
    }

    mutating func markImRead(sessionId: UUID, entries: [ChatUnreadEntry]) {
        for entry in entries
            where entry.channel == .im(sessionId: sessionId) {
            advanceIm(sessionId: sessionId, to: entry.id)
        }
    }

    mutating func markGroupRead(groupId: UUID, entries: [ChatUnreadEntry]) {
        for entry in entries
            where entry.channel == .group(groupId: groupId) {
            advanceGroup(groupId: groupId, to: entry.id)
        }
    }

    mutating func markAllImsRead(entries: [ChatUnreadEntry]) {
        for entry in entries {
            if case .im(let sessionId) = entry.channel {
                advanceIm(sessionId: sessionId, to: entry.id)
            }
        }
    }

    mutating func markAllGroupsRead(entries: [ChatUnreadEntry]) {
        for entry in entries {
            if case .group(let groupId) = entry.channel {
                advanceGroup(groupId: groupId, to: entry.id)
            }
        }
    }

    /// Recompute counts from the live entries. Outgoing,
    /// self-echo, muted-sender (null UUID never muted), and
    /// non-unread system entries never count.
    func counts(
        entries: [ChatUnreadEntry], selfId: UUID?, mutedIds: Set<UUID>
    ) -> ChatUnreadCounts485 {
        var result = ChatUnreadCounts485()
        for entry in entries {
            if entry.outgoing { continue }
            if let sender = entry.senderId {
                if let selfId, sender == selfId { continue }
                if sender != Self.nullUUID && mutedIds.contains(sender) {
                    continue
                }
            }
            switch entry.channel {
            case .local:
                if !entry.countsTowardUnread { continue }
                if nonUnreadLocalIds.contains(entry.id) { continue }
                if entry.id > localCursorId { result.localCount += 1 }
            case .im(let sessionId):
                if entry.id > (imCursorIds[sessionId] ?? 0) {
                    result.imCounts[sessionId, default: 0] += 1
                }
            case .group(let groupId):
                if entry.id > (groupCursorIds[groupId] ?? 0) {
                    result.groupCounts[groupId, default: 0] += 1
                }
            }
        }
        return result
    }
}
