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
    case viewerUri(ViewerUri)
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

    var viewerUri: ViewerUri? {
        if case .viewerUri(let uri) = kind {
            return uri
        }
        return nil
    }
}

/// Localized caution-sheet title for a tapped web link in chat
/// (Android ae0ffcbd `notification_web_link_in_chat`, mirror
/// cycle 815). Blank or raw-key catalog values degrade to the
/// English title rather than rendering a key in the sheet or
/// its VoiceOver announcement.
public struct ChatWebLinkLabels: Equatable, Sendable {
    public var webLinkInChat: String

    public static let english = ChatWebLinkLabels(
        webLinkInChat: "Web link in chat"
    )

    /// Resolve the title in `locale` from the catalog.
    public static func localized(
        in locale: Locale
    ) -> ChatWebLinkLabels {
        ChatWebLinkLabels(
            webLinkInChat: L10n.Shell.Notifications
                .webLinkInChat.localized(in: locale)
        )
    }

    /// Sheet title; blank/raw-key values degrade to English.
    public func title() -> String {
        let trimmed = webLinkInChat.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty
            || trimmed.hasPrefix("shell.notifications.")
            || trimmed.hasPrefix("notification_web_link") {
            return Self.english.webLinkInChat
        }
        return webLinkInChat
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
        if let uri = SlurlParser.parseViewerUri(normalized) {
            return InlineChatLinkSpan(
                utf16Start: utf16Start, utf16EndExclusive: end,
                rawText: trimmed, url: normalized,
                kind: .viewerUri(uri), slurl: nil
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
        /// Route a Viewer URI (`secondlife:///app/...` / `sl:///app/...`)
        /// through `ViewerUriRouter`.
        case viewerUri(ViewerUri)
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
        case .viewerUri(let uri):
            return .viewerUri(uri)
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
        case .viewerUri(let uri):
            return accessibilityLabel(for: uri, resolvedLabel: resolvedLabel)
        }
    }

    static func accessibilityLabel(
        for uri: ViewerUri,
        resolvedLabel: String? = nil
    ) -> String {
        let label = resolvedLabel?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let nonEmptyLabel = (label?.isEmpty == false) ? label : nil
        switch uri {
        case .teleport(let dest):
            return "Teleport link to \(dest.toDisplayLabel())"
        case .worldmap(let dest):
            return "World map link to \(dest.toDisplayLabel())"
        case .agent(let id, let action):
            let target = nonEmptyLabel ?? id.uuidString
            if action == .im {
                return "Instant message link for \(target)"
            }
            return "Resident profile link for \(target)"
        case .group(let id, _):
            return "Group profile link for \(nonEmptyLabel ?? id.uuidString)"
        case .parcel(let id, _):
            return "Parcel link for \(nonEmptyLabel ?? id.uuidString)"
        case .experience(let id, _):
            return "Experience profile link for \(nonEmptyLabel ?? id.uuidString)"
        case .chat(let channel, let message):
            return "Chat command link on channel \(channel): \(message)"
        case .objectIm(let id, let name, _, _, _):
            let target = nonEmptyLabel ?? name ?? id.uuidString
            return "Object link for \(target)"
        }
    }

    /// Caution record for a tapped web link. Nil when the URL
    /// does not validate — an invalid link gets no caution
    /// sheet and no open path (Android's raw-URL fallback is
    /// not copied). Id components are caller-supplied so the
    /// host's record-id sequence stays the single source.
    static func webCautionRecord(
        span: InlineChatLinkSpan, senderName: String?, body: String,
        nextId: Int64, nowMs: Int64,
        labels: ChatWebLinkLabels = .english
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
            title: labels.title(), subtitle: sender,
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

// MARK: - Shell tab badge surface (s2021)

// Android 4f9d9589 "Keep unread badge fill equal to
// calibrated contrast color": ShellTabBadge now renders
// ThemedSurface(role: .badge, applySurfaceTreatment:
// false, tonalElevation: 0, shadowElevation: 0) so a
// functional count shows the calibrated container /
// content pair from resolveShellTabBadgeColors, never a
// decorative glass/card gloss (its Robolectric test uses
// the frutiger_aero pack with glass effects on and
// samples the badge interior). iOS had badge text only
// (ChatUnreadCounts485.badgeText) and no surface policy,
// so a glossy/frosted host could wash the fill out.
// This verdict is the iOS form: the host resolves the
// calibrated pair, this policy pins how it is rendered.
// Single-window touch parameters; the badge itself is
// not a touch target (the tab is, >= 44 pt host-side).
// UNVERIFIED-ON-APPLE.
enum ShellTabBadgeSurfacePolicy {
    /// Android defaultMinSize(16.dp, 16.dp).
    static let minWidthPt: Double = 16
    static let minHeightPt: Double = 16
    /// Android inner Box vertical padding 1.dp;
    /// horizontal padding is the density microSpacing
    /// token, supplied by the host.
    static let verticalPaddingPt: Double = 1

    struct Verdict: Equatable {
        /// Nil badge text hides the badge entirely.
        var isVisible: Bool
        var badgeText: String?
        /// Fill is the calibrated opaque pair, alpha 1;
        /// no glass, gloss, or card treatment over it.
        var fillAlpha: Double
        var appliesSurfaceTreatment: Bool
        var tonalElevationPt: Double
        var shadowElevationPt: Double
        var minWidthPt: Double
        var minHeightPt: Double
        var horizontalPaddingPt: Double
        var verticalPaddingPt: Double
    }

    /// `glassEffectsEnabled` and
    /// `decorativeSurfaceTreatment` are accepted so the
    /// host passes its resolved look through one call;
    /// neither may change the verdict — that invariance
    /// is the Android fix. A non-finite or negative
    /// microSpacing token sanitises to 0 rather than
    /// collapsing the badge below its 16 pt minimum.
    static func verdict(
        count: Int,
        microSpacingPt: Double,
        glassEffectsEnabled: Bool,
        decorativeSurfaceTreatment: Bool
    ) -> Verdict {
        _ = glassEffectsEnabled
        _ = decorativeSurfaceTreatment
        let text = ChatUnreadCounts485.badgeText(for: count)
        let horizontal = microSpacingPt.isFinite
            && microSpacingPt > 0 ? microSpacingPt : 0
        return Verdict(
            isVisible: text != nil,
            badgeText: text,
            fillAlpha: 1,
            appliesSurfaceTreatment: false,
            tonalElevationPt: 0,
            shadowElevationPt: 0,
            minWidthPt: minWidthPt,
            minHeightPt: minHeightPt,
            horizontalPaddingPt: horizontal,
            verticalPaddingPt: verticalPaddingPt
        )
    }
}

// MARK: - Shell tab badge clearance (mirror cycle 1127)

// Android 89797bdf "center badged Winamp icons and expand
// compact badge clearance": resolveShellTabBadgeClearance
// reserves top/end space inside the badged tab icon so the
// badge stays in the container. Compact icons (<= 16 dp,
// the Winamp transport glyphs) reserve at least 16 dp of
// end clearance, growing for multi-digit badges and font
// scale, capped at 32 dp; larger icons keep 8 dp. Winamp
// also centres its badged icon (start offset 0) instead of
// the default 17 dp start-ward shift other shells use.
// iOS parameters: points in the single touch window, the
// clearance is reserved inside the tab key so the 44 pt
// touch target and safe-area layout never shrink; the
// badge sits at the top-end (top-leading in RTL), so the
// icon shift flips sign with layout direction.
enum ShellTabBadgeClearancePolicy {
    struct Clearance: Equatable {
        let topPt: Double
        let endPt: Double
    }

    static let minBadgeHeightPt = 16.0
    static let baseTopClearancePt = 5.0
    static let endClearancePt = 8.0
    static let compactIconThresholdPt = 16.0
    static let compactBaseEndClearancePt = 16.0
    static let compactTwoDigitExtraPt = 5.0
    static let compactThreeCharExtraPt = 10.0
    static let compactMaxEndClearancePt = 32.0
    static let defaultBadgedIconStartOffsetPt = 17.0
    /// Winamp transport tabs centre the badged icon.
    static let winampBadgedIconStartOffsetPt = 0.0

    static func clearance(
        fontScale: Double = 1,
        iconSizePt: Double = 20,
        badgeCount: Int = 0
    ) -> Clearance {
        let safeFontScale = fontScale.isFinite
            ? max(fontScale, 1) : 1
        let badgeHeightGrowth = max(
            minBadgeHeightPt * (safeFontScale - 1), 0)
        let endPt: Double
        if iconSizePt <= compactIconThresholdPt {
            let digitExtra: Double
            if badgeCount >= 100 {
                digitExtra = compactThreeCharExtraPt
            } else if badgeCount >= 10 {
                digitExtra = compactTwoDigitExtraPt
            } else {
                digitExtra = 0
            }
            let baseCompactEnd =
                compactBaseEndClearancePt + digitExtra
            let scaledCompactEnd = baseCompactEnd
                + baseCompactEnd
                * ((safeFontScale - 1) * 0.4)
            endPt = min(
                max(scaledCompactEnd,
                    compactBaseEndClearancePt),
                compactMaxEndClearancePt)
        } else {
            endPt = endClearancePt
        }
        return Clearance(
            topPt: baseTopClearancePt
                + badgeHeightGrowth * 0.5,
            endPt: endPt)
    }

    /// Signed x shift for a badged icon: start-ward so the
    /// top-end badge clears the centred label below, hence
    /// negative in LTR and positive in RTL. No badge, or a
    /// zero configured offset (Winamp), means no shift.
    static func badgedIconXOffsetPt(
        badgeCount: Int,
        configuredStartOffsetPt: Double =
            defaultBadgedIconStartOffsetPt,
        isRightToLeft: Bool
    ) -> Double {
        guard badgeCount > 0,
              configuredStartOffsetPt.isFinite,
              configuredStartOffsetPt != 0
        else { return 0 }
        return isRightToLeft
            ? configuredStartOffsetPt
            : -configuredStartOffsetPt
    }
}

// MARK: - Shell tab badge host layout (mirror cycle 1128)

// c1127 landed ShellTabBadgeClearancePolicy and s2021 the
// ShellTabBadgeSurfacePolicy, but no host composed them:
// the clearance, the badged-icon shift, and the opaque
// badge surface were three verdicts a tab strip would have
// to wire by hand (and could wire inconsistently, e.g.
// reserving clearance for a hidden badge). This layout is
// the single composition the SwiftUI host
// (ShellTabBadgedIconView) renders: hidden badge means
// zero clearance and zero icon shift so the icon centres
// in its key; a visible badge reserves the c1127 top/end
// clearance inside the key and shifts the icon start-ward
// (Winamp's zero offset stays centred), while the s2021
// surface verdict pins the opaque calibrated fill.
// iOS parameters: points, single touch window, the key
// never shrinks below the 44 pt touch target, safe areas
// are the tab strip's (clearance is inside the key).
// UNVERIFIED-ON-APPLE.
enum ShellTabBadgeHostLayoutPolicy {
    static let minTouchTargetPt = 44.0

    struct Layout: Equatable {
        var isBadgeVisible: Bool
        var badgeText: String?
        var topClearancePt: Double
        var endClearancePt: Double
        var iconXOffsetPt: Double
        var badgeMinWidthPt: Double
        var badgeMinHeightPt: Double
        var badgeHorizontalPaddingPt: Double
        var badgeVerticalPaddingPt: Double
        var fillAlpha: Double
        var minTouchTargetPt: Double
    }

    static func layout(
        badgeCount: Int,
        iconSizePt: Double = 20,
        fontScale: Double = 1,
        microSpacingPt: Double,
        configuredStartOffsetPt: Double =
            ShellTabBadgeClearancePolicy
                .defaultBadgedIconStartOffsetPt,
        isRightToLeft: Bool
    ) -> Layout {
        let surface = ShellTabBadgeSurfacePolicy.verdict(
            count: badgeCount,
            microSpacingPt: microSpacingPt,
            glassEffectsEnabled: false,
            decorativeSurfaceTreatment: false)
        guard surface.isVisible else {
            return Layout(
                isBadgeVisible: false,
                badgeText: nil,
                topClearancePt: 0,
                endClearancePt: 0,
                iconXOffsetPt: 0,
                badgeMinWidthPt: surface.minWidthPt,
                badgeMinHeightPt: surface.minHeightPt,
                badgeHorizontalPaddingPt:
                    surface.horizontalPaddingPt,
                badgeVerticalPaddingPt:
                    surface.verticalPaddingPt,
                fillAlpha: surface.fillAlpha,
                minTouchTargetPt: minTouchTargetPt)
        }
        let clearance = ShellTabBadgeClearancePolicy
            .clearance(
                fontScale: fontScale,
                iconSizePt: iconSizePt,
                badgeCount: badgeCount)
        return Layout(
            isBadgeVisible: true,
            badgeText: surface.badgeText,
            topClearancePt: clearance.topPt,
            endClearancePt: clearance.endPt,
            iconXOffsetPt: ShellTabBadgeClearancePolicy
                .badgedIconXOffsetPt(
                    badgeCount: badgeCount,
                    configuredStartOffsetPt:
                        configuredStartOffsetPt,
                    isRightToLeft: isRightToLeft),
            badgeMinWidthPt: surface.minWidthPt,
            badgeMinHeightPt: surface.minHeightPt,
            badgeHorizontalPaddingPt:
                surface.horizontalPaddingPt,
            badgeVerticalPaddingPt:
                surface.verticalPaddingPt,
            fillAlpha: surface.fillAlpha,
            minTouchTargetPt: minTouchTargetPt)
    }
}
