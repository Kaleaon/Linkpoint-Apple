// Mirror cycle 532 (iOS): Android PR #381 merge
// 3bb6ed93c20416397c8834dbabe09b0ec6b39301 "Add Android
// RemoteInput inline direct-reply to IM and group chat
// notifications" (7 files +1170/-26, head d7ea1814).
// Semantics mirrored: inline reply action on 1-on-1 IM
// and group chat notifications only; typed target
// (peer/session for IM, group for group chat); trimmed
// non-blank reply text; extras round-trip with channel /
// group / notification-id defaults; dispatch resolves a
// session-only IM to its peer, routes group chat by
// group id, and on disconnected / send failure posts a
// failure update whose tap reconnects (reconnecting ->
// retry recovery, disconnected -> reset-if-exhausted +
// schedule, otherwise no-op); a sent reply is appended
// to the tracked conversation as outgoing WITHOUT
// inflating unread, and the notification is re-posted
// in place to clear the reply progress indicator.
//
// iOS PARAMETERS (translation, never Android copy):
// UNTextInputNotificationAction in per-conversation-kind
// categories, WITHOUT the .foreground option (the
// showsUserInterface=false equivalent: replying never
// opens the single-window touch shell); userInfo carries
// the same wire keys; threadIdentifier groups by
// conversation key; the host registers categories, owns
// UNUserNotificationCenter, begins a background task
// for the send (strict background limits) and posts the
// disconnected plan on expiration. No PendingIntent /
// RemoteInput / BroadcastReceiver concepts cross over.
// UNVERIFIED-ON-APPLE: no Xcode; Appetize owed G-532-2,
// live wiring G-532-1. Base untouched (U-67).
//
// Android defects recorded, NOT copied:
//  - Dispatcher returns Ignored with NO callback when a
//    connected session-only IM cannot resolve its peer,
//    leaving the inline-reply progress indicator up
//    forever; here every non-nil request reaches exactly
//    one terminal callback (sent / disconnected /
//    unresolved).
//  - Only IllegalStateException from the send is treated
//    as disconnected; any other throw escapes the
//    receiver and also strands the indicator; here any
//    send error is a disconnected outcome.
//  - Group reply eligibility checks channel + target id
//    but not destination, so a group-channel card with a
//    mismatched destination still gets a reply action;
//    here channel AND destination must agree.
//  - Channel/group extras are accepted untrimmed when
//    merely non-blank (" private_im " stays as-is); here
//    they are trimmed before the blank check.
//  - Fallback titles/labels are hardcoded English
//    ("Resident"/"Group"/"You"); here they are caller-
//    supplied localized strings / localization keys.
//  - Request-code / fallback notification-id hashing
//    relies on Kotlin String.hashCode over a 100k span
//    (collisions silently share a PendingIntent); here
//    a stable FNV-1a hash is used and the identifier is
//    the conversation key, not the hashed code.

import Foundation

public enum ChatDirectReplyTarget: Equatable {
    case privateIm(peerId: UUID?, sessionId: UUID?, peerName: String)
    case groupChat(groupId: UUID, groupName: String)

    public func conversationTitle(
        residentFallback: String, groupFallback: String
    ) -> String {
        switch self {
        case .privateIm(_, _, let peerName):
            let clean = peerName.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return clean.isEmpty ? residentFallback : clean
        case .groupChat(_, let groupName):
            let clean = groupName.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return clean.isEmpty ? groupFallback : clean
        }
    }

    /// Thread / conversation key: "im:<id>" / "group:<id>".
    public var conversationKey: String? {
        switch self {
        case .privateIm(let peerId, let sessionId, _):
            guard let targetId = peerId ?? sessionId else {
                return nil
            }
            return "im:" + targetId.uuidString.lowercased()
        case .groupChat(let groupId, _):
            return "group:" + groupId.uuidString.lowercased()
        }
    }

    public var isGroup: Bool {
        if case .groupChat = self { return true }
        return false
    }
}

public struct ChatDirectReplyDeepLink: Equatable {
    public var destination: String
    public var targetId: UUID?
    public var displayName: String
    public var reconnect: Bool

    public init(
        destination: String, targetId: UUID?,
        displayName: String, reconnect: Bool
    ) {
        self.destination = destination
        self.targetId = targetId
        self.displayName = displayName
        self.reconnect = reconnect
    }
}

public struct ChatDirectReplyRequest: Equatable {
    public var target: ChatDirectReplyTarget
    public var replyText: String
    public var notificationId: Int
    public var channelId: String
    public var groupKey: String

    public init(
        target: ChatDirectReplyTarget, replyText: String,
        notificationId: Int, channelId: String,
        groupKey: String
    ) {
        self.target = target
        self.replyText = replyText
        self.notificationId = notificationId
        self.channelId = channelId
        self.groupKey = groupKey
    }

    public func deepLink(
        reconnect: Bool, residentFallback: String,
        groupFallback: String
    ) -> ChatDirectReplyDeepLink {
        let title = target.conversationTitle(
            residentFallback: residentFallback,
            groupFallback: groupFallback
        )
        switch target {
        case .privateIm(let peerId, let sessionId, _):
            return ChatDirectReplyDeepLink(
                destination: ChatDirectReplyPolicy
                    .destinationPrivateIm,
                targetId: peerId ?? sessionId,
                displayName: title, reconnect: reconnect
            )
        case .groupChat(let groupId, _):
            return ChatDirectReplyDeepLink(
                destination: ChatDirectReplyPolicy
                    .destinationGroupChat,
                targetId: groupId,
                displayName: title, reconnect: reconnect
            )
        }
    }
}

public enum ChatDirectReplyOutcome: Equatable {
    case sent(ChatDirectReplyRequest)
    case disconnected(ChatDirectReplyRequest)
    case unresolved(ChatDirectReplyRequest)
    /// Session 1479: a 1:1 reply refused by RLVa
    /// `@sendim=n`. Distinct from `.disconnected` so the
    /// failure update reports the restriction instead of
    /// "while disconnected / tap to reconnect" — reconnect
    /// cannot lift an RLVa lock.
    case blocked(ChatDirectReplyRequest, notice: String)
    case ignored
}

/// What the host posts after a terminal outcome. The
/// same notification identifier is replaced in place so
/// the text-input progress indicator clears; onlyAlertOnce
/// keeps the update silent.
public struct ChatDirectReplyUpdatePlan: Equatable {
    public var notificationId: Int
    public var threadIdentifier: String?
    public var categoryIdentifier: String
    public var title: String
    public var body: String
    public var onlyAlertOnce: Bool
    public var deepLink: ChatDirectReplyDeepLink
    /// Localization key for the body when the body is a
    /// failure string rather than the reply text.
    public var bodyLocalizationKey: String?
}

public enum ChatDirectReplyPolicy {
    // Wire keys (same strings as the Android extras).
    public static let keyTextReply = "key_direct_reply_text"
    public static let extraTargetType =
        "linkpoint_direct_reply_target_type"
    public static let extraPeerId =
        "linkpoint_direct_reply_peer_id"
    public static let extraSessionId =
        "linkpoint_direct_reply_session_id"
    public static let extraGroupId =
        "linkpoint_direct_reply_group_id"
    public static let extraConversationTitle =
        "linkpoint_direct_reply_title"
    public static let extraNotificationId =
        "linkpoint_direct_reply_notification_id"
    public static let extraChannelId =
        "linkpoint_direct_reply_channel_id"
    public static let extraGroupKey =
        "linkpoint_direct_reply_group_key"
    public static let typePrivateIm = "private_im"
    public static let typeGroupChat = "group_chat"
    public static let channelPrivateIm = "private_im"
    public static let channelGroupChat = "group_chat"
    public static let destinationPrivateIm = "private_im"
    public static let destinationGroupChat = "group_chat"
    public static let defaultGroupKey = "linkpoint.messages"

    // iOS category / action identifiers.
    public static let categoryPrivateIm =
        "linkpoint.directReply.privateIm"
    public static let categoryGroupChat =
        "linkpoint.directReply.groupChat"
    public static let categoryDisconnected =
        "linkpoint.directReply.disconnected"
    public static let actionReply =
        "linkpoint.directReply.reply"
    public static let actionReconnect =
        "linkpoint.directReply.reconnect"
    public static let actionQuickReplyPrefix =
        "linkpoint.directReply.quickReply."
    public static let extraQuickReplies =
        "linkpoint_direct_reply_quick_replies"
    public static let extraCatchUpLine =
        "linkpoint_direct_reply_catch_up_line"
    public static let maxQuickReplyActions = 3

    // Localization keys (host supplies the strings).
    public static let replyLabelKey = "notif_action_reply"
    public static let selfLabelKey = "notif_direct_reply_you"
    public static let disconnectedTextKey =
        "notif_direct_reply_disconnected_text"
    public static let disconnectedActionKey =
        "notif_direct_reply_disconnected_action"

    public static let requestCodeOffset = 200_000
    public static let requestCodeSpan = 100_000
    public static let fallbackNotificationIdBase = 2_100
    /// iOS notification line cap for the tracked
    /// conversation card (display only; the sent reply
    /// itself is never truncated).
    public static let maxNotificationLineLength = 240
    public static let maxInboxLines = 8

    /// The reply action must NOT carry .foreground:
    /// answering from the lock screen / banner never
    /// opens the viewer.
    public static let replyActionOpensApp = false
    /// Generated / suggested replies are allowed, as on
    /// Android (setAllowGeneratedReplies(true)).
    public static let allowsGeneratedReplies = true

    public static func sanitizeReplyText(
        _ raw: String?
    ) -> String? {
        guard let raw = raw else { return nil }
        let clean = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return clean.isEmpty ? nil : clean
    }

    /// Stable FNV-1a (Swift hashValue is per-process
    /// randomized and must never key a notification).
    public static func stableHash(_ value: String) -> Int {
        var hash: UInt32 = 2_166_136_261
        for byte in value.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return Int(hash & 0x7FFF_FFFF)
    }

    public static func requestCode(
        target: ChatDirectReplyTarget, notificationId: Int
    ) -> Int {
        let key: String
        switch target {
        case .privateIm(let peerId, let sessionId, _):
            let id = (sessionId ?? peerId)?
                .uuidString.lowercased() ?? "none"
            key = "reply:im:\(id):\(notificationId)"
        case .groupChat(let groupId, _):
            key = "reply:group:"
                + groupId.uuidString.lowercased()
                + ":\(notificationId)"
        }
        return requestCodeOffset
            + stableHash(key) % requestCodeSpan
    }

    public static func extras(
        target: ChatDirectReplyTarget, notificationId: Int,
        channelId: String, groupKey: String
    ) -> [String: String] {
        var map: [String: String] = [
            extraNotificationId: String(notificationId),
            extraChannelId: channelId,
            extraGroupKey: groupKey,
        ]
        switch target {
        case .privateIm(let peerId, let sessionId, let name):
            map[extraTargetType] = typePrivateIm
            if let peerId = peerId {
                map[extraPeerId] =
                    peerId.uuidString.lowercased()
            }
            if let sessionId = sessionId {
                map[extraSessionId] =
                    sessionId.uuidString.lowercased()
            }
            let clean = name.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !clean.isEmpty {
                map[extraConversationTitle] = clean
            }
        case .groupChat(let groupId, let name):
            map[extraTargetType] = typeGroupChat
            map[extraGroupId] =
                groupId.uuidString.lowercased()
            let clean = name.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            if !clean.isEmpty {
                map[extraConversationTitle] = clean
            }
        }
        return map
    }

    private static func parseUuid(_ raw: String?) -> UUID? {
        guard let raw = raw else { return nil }
        let clean = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if clean.isEmpty { return nil }
        guard let id = UUID(uuidString: clean) else {
            return nil
        }
        // Session 1979 (Android a84184e1): nil UUID is
        // no identity -- a direct-reply payload naming
        // it as peer/session/group parses to no target
        // (a real session id beside a nil peer still
        // resolves). Partial-zero ids are kept.
        return id.uuidString
            == "00000000-0000-0000-0000-000000000000"
            ? nil : id
    }

    private static func trimmedOrNil(
        _ raw: String?
    ) -> String? {
        guard let raw = raw else { return nil }
        let clean = raw.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return clean.isEmpty ? nil : clean
    }

    /// Pure parser from notification userInfo + the
    /// text-input response into a request.
    public static func parse(
        userInfo: [String: String], rawReplyText: String?
    ) -> ChatDirectReplyRequest? {
        guard let replyText = sanitizeReplyText(rawReplyText)
        else { return nil }
        let title = trimmedOrNil(
            userInfo[extraConversationTitle]
        ) ?? ""
        let target: ChatDirectReplyTarget
        switch userInfo[extraTargetType] {
        case typePrivateIm:
            let peer = parseUuid(userInfo[extraPeerId])
            let session = parseUuid(userInfo[extraSessionId])
            if peer == nil && session == nil { return nil }
            target = .privateIm(
                peerId: peer, sessionId: session,
                peerName: title
            )
        case typeGroupChat:
            guard let group = parseUuid(
                userInfo[extraGroupId]
            ) else { return nil }
            target = .groupChat(
                groupId: group, groupName: title
            )
        default:
            return nil
        }
        let channel = trimmedOrNil(userInfo[extraChannelId])
            ?? (target.isGroup
                ? channelGroupChat : channelPrivateIm)
        let groupKey = trimmedOrNil(userInfo[extraGroupKey])
            ?? defaultGroupKey
        let rawId = Int(
            trimmedOrNil(userInfo[extraNotificationId]) ?? ""
        )
            ?? -1
        let notificationId: Int
        if rawId > 0 {
            notificationId = rawId
        } else {
            guard let key = target.conversationKey
            else { return nil }
            notificationId = fallbackNotificationIdBase
                + stableHash(key) % requestCodeSpan
        }
        return ChatDirectReplyRequest(
            target: target, replyText: replyText,
            notificationId: notificationId,
            channelId: channel, groupKey: groupKey
        )
    }

    /// Reply eligibility for a tracked conversation card:
    /// IM and group chat only, channel and destination in
    /// agreement, target id present.
    public static func replyTarget(
        channelId: String, destination: String,
        targetId: UUID?, title: String
    ) -> ChatDirectReplyTarget? {
        guard let targetId = targetId,
              targetId.uuidString
                != "00000000-0000-0000-0000-000000000000"
        else { return nil }
        if channelId == channelPrivateIm
            && destination == destinationPrivateIm {
            return .privateIm(
                peerId: targetId, sessionId: nil,
                peerName: title
            )
        }
        if channelId == channelGroupChat
            && destination == destinationGroupChat {
            return .groupChat(
                groupId: targetId, groupName: title
            )
        }
        return nil
    }

    public static func categoryIdentifier(
        for target: ChatDirectReplyTarget
    ) -> String {
        target.isGroup ? categoryGroupChat : categoryPrivateIm
    }

    public static func sentUpdatePlan(
        request: ChatDirectReplyRequest,
        residentFallback: String, groupFallback: String
    ) -> ChatDirectReplyUpdatePlan {
        ChatDirectReplyUpdatePlan(
            notificationId: request.notificationId,
            threadIdentifier: request.target.conversationKey,
            categoryIdentifier: categoryIdentifier(
                for: request.target
            ),
            title: request.target.conversationTitle(
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            body: request.replyText,
            onlyAlertOnce: true,
            deepLink: request.deepLink(
                reconnect: false,
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            bodyLocalizationKey: nil
        )
    }

    /// Failure update: no text-input action (replying
    /// again into a dead session only loops), tap or the
    /// Reconnect action deep-links with reconnect=true.
    public static func disconnectedUpdatePlan(
        request: ChatDirectReplyRequest,
        residentFallback: String, groupFallback: String,
        failureBody: String
    ) -> ChatDirectReplyUpdatePlan {
        ChatDirectReplyUpdatePlan(
            notificationId: request.notificationId,
            threadIdentifier: request.target.conversationKey,
            categoryIdentifier: categoryDisconnected,
            title: request.target.conversationTitle(
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            body: failureBody,
            onlyAlertOnce: true,
            deepLink: request.deepLink(
                reconnect: true,
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            bodyLocalizationKey: disconnectedTextKey
        )
    }

    /// Blocked update (session 1479): body is the RLVa
    /// `@sendim` notice verbatim (already a final string,
    /// so no localization key), the conversation category
    /// is kept (retrying after the lock lifts works, and
    /// a still-blocked retry re-posts this notice), and
    /// the deep link carries reconnect=false — tapping
    /// opens the conversation, never a pointless reconnect.
    public static func blockedUpdatePlan(
        request: ChatDirectReplyRequest,
        residentFallback: String, groupFallback: String,
        notice: String
    ) -> ChatDirectReplyUpdatePlan {
        ChatDirectReplyUpdatePlan(
            notificationId: request.notificationId,
            threadIdentifier: request.target.conversationKey,
            categoryIdentifier: categoryIdentifier(
                for: request.target
            ),
            title: request.target.conversationTitle(
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            body: notice,
            onlyAlertOnce: true,
            deepLink: request.deepLink(
                reconnect: false,
                residentFallback: residentFallback,
                groupFallback: groupFallback
            ),
            bodyLocalizationKey: nil
        )
    }

    public static func parseReconnectFlag(
        _ raw: String?
    ) -> Bool {
        trimmedOrNil(raw)?.lowercased() == "true"
    }

    public static func quickReplyActionIdentifier(index: Int) -> String {
        actionQuickReplyPrefix + String(index)
    }

    public static func encodeQuickReplies(_ replies: [String]) -> String {
        replies
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(maxQuickReplyActions)
            .joined(separator: "\n")
    }

    public static func decodeQuickReplies(_ raw: String?) -> [String] {
        guard let raw, !raw.isEmpty else { return [] }
        return raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(maxQuickReplyActions)
            .map { $0 }
    }

    public static func quickReplyCategoryIdentifier(
        baseCategory: String,
        replies: [String]
    ) -> String {
        let cleaned = decodeQuickReplies(encodeQuickReplies(replies))
        guard !cleaned.isEmpty else { return baseCategory }
        let digest = stableHash(baseCategory + "|" + cleaned.joined(separator: "|"))
        return baseCategory + ".qr." + String(digest)
    }

    /// Parses a tapped quick-reply `UNNotificationAction` back into a
    /// `ChatDirectReplyRequest` so it routes through `ChatDirectReplyDispatcher`.
    public static func parseQuickReply(
        userInfo: [String: String],
        actionIdentifier: String
    ) -> ChatDirectReplyRequest? {
        guard actionIdentifier.hasPrefix(actionQuickReplyPrefix) else { return nil }
        let suffix = String(actionIdentifier.dropFirst(actionQuickReplyPrefix.count))
        guard let index = Int(suffix), index >= 0, index < maxQuickReplyActions else {
            return nil
        }
        let replies = decodeQuickReplies(userInfo[extraQuickReplies])
        guard index < replies.count else { return nil }
        return parse(userInfo: userInfo, rawReplyText: replies[index])
    }
}

/// Reconnect decision when a failure notification is
/// tapped (ViewerHost semantics).
public enum ChatDirectReplyReconnectDecision: Equatable {
    case retryActiveRecovery
    case resetIfExhaustedAndSchedule
    case none
}

public enum ChatDirectReplyConnectionState: Equatable {
    case connected
    case reconnecting
    case disconnected
    case other
}

public func chatDirectReplyReconnectDecision(
    state: ChatDirectReplyConnectionState, reconnect: Bool
) -> ChatDirectReplyReconnectDecision {
    if !reconnect { return .none }
    switch state {
    case .reconnecting: return .retryActiveRecovery
    case .disconnected: return .resetIfExhaustedAndSchedule
    case .connected, .other: return .none
    }
}

/// One tracked conversation card's lines. Appending an
/// outgoing direct reply never inflates unread.
public struct ChatDirectReplyConversation: Equatable {
    public struct Line: Equatable {
        public var text: String
        public var timestampMs: Int64
        public var senderName: String?
        public var outgoing: Bool
    }

    public var lines: [Line] = []
    public var totalUnreadCount: Int = 0

    public init() {}

    @discardableResult
    public mutating func recordOutgoingReply(
        senderName: String, selfFallback: String,
        text: String, timestampMs: Int64
    ) -> Bool {
        let clean = text.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if clean.isEmpty { return false }
        let sender = senderName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        lines.append(Line(
            text: String(clean.prefix(
                ChatDirectReplyPolicy
                    .maxNotificationLineLength
            )),
            timestampMs: timestampMs,
            senderName: sender.isEmpty
                ? selfFallback : sender,
            outgoing: true
        ))
        while lines.count
            > ChatDirectReplyPolicy.maxInboxLines {
            lines.removeFirst()
        }
        return true
    }
}

/// Pure dispatcher: exactly one terminal callback per
/// non-nil request, so the notification update always
/// happens and the progress indicator always clears.
public struct ChatDirectReplyDispatcher {
    public var isConnected: () -> Bool
    public var resolvePeerIdForSession: (UUID) -> UUID?
    public var sendPrivateIm:
        (UUID, String, String?) throws -> Void
    public var sendGroupChat: (UUID, String) throws -> Void
    public var onReplySent: (ChatDirectReplyRequest) -> Void
    public var onReplyDisconnected:
        (ChatDirectReplyRequest) -> Void
    public var onReplyUnresolved:
        (ChatDirectReplyRequest) -> Void
    /// RLVa `@sendim=n` blocked-send notice for a peer, or
    /// nil when the IM may be sent (session 1479).
    /// Consulted only for 1:1 IM after peer resolution,
    /// so a per-target `@sendim:<uuid>=add` exception
    /// (nil) sends normally and group chat is never gated.
    public var imSendBlockedNotice: (UUID) -> String?
    public var onReplyBlocked:
        (ChatDirectReplyRequest, String) -> Void

    public init(
        isConnected: @escaping () -> Bool,
        resolvePeerIdForSession: @escaping (UUID) -> UUID?,
        sendPrivateIm: @escaping (UUID, String, String?) throws -> Void,
        sendGroupChat: @escaping (UUID, String) throws -> Void,
        onReplySent: @escaping (ChatDirectReplyRequest) -> Void,
        onReplyDisconnected: @escaping (ChatDirectReplyRequest) -> Void,
        onReplyUnresolved: @escaping (ChatDirectReplyRequest) -> Void,
        imSendBlockedNotice: @escaping (UUID) -> String? = { _ in nil },
        onReplyBlocked: @escaping (ChatDirectReplyRequest, String) -> Void = { _, _ in }
    ) {
        self.isConnected = isConnected
        self.resolvePeerIdForSession = resolvePeerIdForSession
        self.sendPrivateIm = sendPrivateIm
        self.sendGroupChat = sendGroupChat
        self.onReplySent = onReplySent
        self.onReplyDisconnected = onReplyDisconnected
        self.onReplyUnresolved = onReplyUnresolved
        self.imSendBlockedNotice = imSendBlockedNotice
        self.onReplyBlocked = onReplyBlocked
    }

    public func dispatch(
        _ request: ChatDirectReplyRequest?
    ) -> ChatDirectReplyOutcome {
        guard let request = request else { return .ignored }
        if !isConnected() {
            onReplyDisconnected(request)
            return .disconnected(request)
        }
        do {
            switch request.target {
            case .privateIm(let peerId, let sessionId,
                            let peerName):
                let resolved = peerId
                    ?? sessionId.flatMap(resolvePeerIdForSession)
                guard let resolvedPeer = resolved else {
                    onReplyUnresolved(request)
                    return .unresolved(request)
                }
                if let notice = imSendBlockedNotice(
                    resolvedPeer
                ) {
                    onReplyBlocked(request, notice)
                    return .blocked(request, notice: notice)
                }
                let cleanName = peerName.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                try sendPrivateIm(
                    resolvedPeer, request.replyText,
                    cleanName.isEmpty ? nil : cleanName
                )
            case .groupChat(let groupId, _):
                try sendGroupChat(groupId, request.replyText)
            }
        } catch {
            onReplyDisconnected(request)
            return .disconnected(request)
        }
        onReplySent(request)
        return .sent(request)
    }
}

// MARK: - Chat detail inspector message selection (c1087)

/// Active chat thread routed to the tablet detail inspector
/// (Android ChatDetailSelection, 102a5a7f). iOS parameters:
/// single-window touch shell — the inspector is a split-view
/// secondary column on iPad / regular width and a sheet on
/// compact width; selection state itself is presentation-free.
public enum ChatDetailSelection: Equatable, Sendable {
    case local
    case im(peerId: UUID, peerName: String)
    case conference(sessionId: UUID, name: String)
    case group(groupId: UUID, groupName: String)

    /// Stable per-thread draft key (Android draftStorageKey):
    /// "local" / "im:<peer>" / "conference:<session>" /
    /// "group:<group>", UUIDs lowercased as Android prints them.
    public var draftStorageKey: String {
        switch self {
        case .local: return "local"
        case .im(let peerId, _):
            return "im:\(peerId.uuidString.lowercased())"
        case .conference(let sessionId, _):
            return "conference:\(sessionId.uuidString.lowercased())"
        case .group(let groupId, _):
            return "group:\(groupId.uuidString.lowercased())"
        }
    }
}

/// One chat-stream entry as the inspector policy sees it.
/// `kind` mirrors Android ChatKind cases the inspector reads;
/// other kinds simply never match a selection.
public struct ChatDetailMessageInput: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case local, objectIm, im, other
    }
    public let kind: Kind
    public let sessionId: UUID?
    public let fromName: String
    public let text: String
    public let timestampMs: Int64
    public init(kind: Kind, sessionId: UUID?, fromName: String,
                text: String, timestampMs: Int64) {
        self.kind = kind
        self.sessionId = sessionId
        self.fromName = fromName
        self.text = text
        self.timestampMs = timestampMs
    }
}

/// Immutable display row for the inspector (Android
/// ChatDetailMessage).
public struct ChatDetailMessage: Equatable, Sendable {
    public let fromName: String
    public let text: String
    public let timestampMs: Int64
    public init(fromName: String, text: String,
                timestampMs: Int64) {
        self.fromName = fromName
        self.text = text
        self.timestampMs = timestampMs
    }
}

/// Android selectChatDetailMessages (102a5a7f): up to
/// `maxMessages` most recent messages, chronological order.
/// Local reads LOCAL + OBJECT_IM from the mixed stream; IM
/// matches kind IM on the derived session id (host supplies
/// the canonical derivation — never invented here — falling
/// back to the peer id when disconnected, exactly as
/// Android); conference/group read their own keyed streams,
/// NOT the mixed stream (the pre-102a5a7f bug matched IM
/// entries by session/group id and showed nothing/wrong rows).
public enum ChatDetailMessageSelectionPolicy {
    public static let defaultMessageLimit = 8

    public static func select(
        selection: ChatDetailSelection,
        chat: [ChatDetailMessageInput],
        conferenceChat: [UUID: [ChatDetailMessage]],
        groupChat: [UUID: [ChatDetailMessage]],
        selfId: UUID?,
        imSessionId: (UUID, UUID) -> UUID,
        maxMessages: Int = defaultMessageLimit
    ) -> [ChatDetailMessage] {
        guard maxMessages > 0 else { return [] }
        switch selection {
        case .local:
            return Array(chat.filter {
                $0.kind == .local || $0.kind == .objectIm
            }.suffix(maxMessages)).map(row)
        case .im(let peerId, _):
            let expected = selfId.map {
                imSessionId($0, peerId)
            } ?? peerId
            return Array(chat.filter {
                $0.kind == .im && $0.sessionId == expected
            }.suffix(maxMessages)).map(row)
        case .conference(let sessionId, _):
            return Array((conferenceChat[sessionId] ?? [])
                .suffix(maxMessages))
        case .group(let groupId, _):
            return Array((groupChat[groupId] ?? [])
                .suffix(maxMessages))
        }
    }

    private static func row(
        _ entry: ChatDetailMessageInput
    ) -> ChatDetailMessage {
        ChatDetailMessage(fromName: entry.fromName,
                          text: entry.text,
                          timestampMs: entry.timestampMs)
    }
}
