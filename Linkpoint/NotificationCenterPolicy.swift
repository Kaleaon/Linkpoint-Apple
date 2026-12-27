// Mirror cycle 434 (iOS, STAGED behind s896): pure policy mirror of
// Android PR76 f8a07de4 "Implement persistent notification center
// drawer, LoadURL, and script debit caution modal". iOS translation:
// touch sheet/drawer in safe areas, single window, 48pt targets,
// per-account UserDefaults persistence, external-browser open via
// the app layer; no macOS window/menu or Android Intent assumptions.
// No live wiring yet: base session owns codecs/queues (U-67).
// UNVERIFIED-ON-APPLE (no Xcode).
import Foundation

public enum NotificationCategory: String, Codable, Equatable, Sendable {
    case actionable = "ACTIONABLE"
    case links = "LINKS"
    case alerts = "ALERTS"
}

public enum NotificationKind: String, Codable, Equatable, Sendable {
    case scriptPermission = "SCRIPT_PERMISSION"
    case webLink = "WEB_LINK"
    case offer = "OFFER"
    case scriptDialog = "SCRIPT_DIALOG"
    case simulatorAlert = "SIMULATOR_ALERT"
}

/// Android NotificationOfferSubtype, same six cases in
/// Android order (s2045, Android 2688ebba). Stamped on
/// offer records so RLVa name redaction can tell a resident
/// offer subtitle from a group/conference name; nil on
/// non-offer records and on records persisted before s2045.
public enum NotificationOfferSubtype: String, Codable, Equatable, Sendable {
    case lure = "LURE"
    case teleportRequest = "TELEPORT_REQUEST"
    case friend = "FRIEND"
    case inventory = "INVENTORY"
    case groupInvitation = "GROUP_INVITATION"
    case conferenceInvitation = "CONFERENCE_INVITATION"
}

public enum NotificationStatus: String, Codable, Equatable, Sendable {
    case unread = "UNREAD"
    case read = "READ"
    case resolved = "RESOLVED"
    case dismissed = "DISMISSED"
    case expired = "EXPIRED"

    public var labelKey: L10nKey {
        switch self {
        case .unread: return L10n.Shell.Typed.EnumLabel.notifStatusUnread
        case .read: return L10n.Shell.Typed.EnumLabel.notifStatusRead
        case .resolved: return L10n.Shell.Typed.EnumLabel.notifStatusResolved
        case .dismissed: return L10n.Shell.Typed.EnumLabel.notifStatusDismissed
        case .expired: return L10n.Shell.Typed.EnumLabel.notifStatusExpired
        }
    }
}

public struct NotificationRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var category: NotificationCategory
    public var kind: NotificationKind
    public var title: String
    public var subtitle: String
    public var body: String
    public var timestampMs: Int64
    public var status: NotificationStatus
    public var resolutionSummary: String?
    public var requiresCaution: Bool
    public var modal: Bool
    public var url: String?
    public var host: String?
    public var senderId: String?
    public var senderName: String?
    public var senderIsObject: Bool
    public var offerSubtype: NotificationOfferSubtype?
    public var referenceId: String?
    public var sessionBound: Bool

    public init(id: String, category: NotificationCategory, kind: NotificationKind,
                title: String, subtitle: String = "", body: String = "",
                timestampMs: Int64, status: NotificationStatus = .unread,
                resolutionSummary: String? = nil, requiresCaution: Bool = false,
                modal: Bool = false, url: String? = nil, host: String? = nil,
                senderId: String? = nil, senderName: String? = nil,
                senderIsObject: Bool = false, referenceId: String? = nil,
                sessionBound: Bool = false,
                offerSubtype: NotificationOfferSubtype? = nil) {
        self.id = id; self.category = category; self.kind = kind
        self.title = title; self.subtitle = subtitle; self.body = body
        self.timestampMs = timestampMs; self.status = status
        self.resolutionSummary = resolutionSummary
        self.requiresCaution = requiresCaution; self.modal = modal
        self.url = url; self.host = host; self.senderId = senderId
        self.senderName = senderName; self.senderIsObject = senderIsObject
        self.referenceId = referenceId; self.sessionBound = sessionBound
        self.offerSubtype = offerSubtype
    }

    public var isActive: Bool { status == .unread || status == .read }
    public var isHistory: Bool { !isActive }
}

public struct PersistedNotifications: Codable, Equatable {
    public var items: [NotificationRecord]
    public var doNotDisturb: Bool
    public init(items: [NotificationRecord] = [], doNotDisturb: Bool = false) {
        self.items = items; self.doNotDisturb = doNotDisturb
    }
}

public enum NotificationCenterPolicy {
    public static let maxHistory = 200
    // Wire IDs (Low): AlertMessage 134, AgentAlertMessage 135,
    // LoadURL 194. ImDialog: MESSAGE_BOX 1, GOTO_URL 28,
    // FROM_TASK_AS_ALERT 31, FRIENDSHIP_OFFERED 38,
    // TYPING_START 41, TYPING_STOP 42.
    public static let alertMessageLow = 134
    public static let agentAlertMessageLow = 135
    public static let loadURLLow = 194
    public static let imMessageBox = 1
    public static let imGotoURL = 28
    public static let imFromTaskAsAlert = 31
    public static let imFriendshipOffered = 38
    public static let imTypingStart = 41
    public static let imTypingStop = 42
    public static let nullUUIDString = "00000000-0000-0000-0000-000000000000"

    /// Session 1974 (Android 4dd19a0c): the identity a
    /// stored notification id carries, or nil when it
    /// carries none. Records persist sender/session
    /// ids as text and the nil UUID parses cleanly, so
    /// a plain UUID parse treated a nil sender as a
    /// real friend (profile offered for the nil agent)
    /// and a nil voice session as callable (Call Back
    /// into the nil session). Nil, blank and non-UUID
    /// ids identify nobody/no session; any other
    /// stored UUID returns exactly as parsed, so
    /// identity-gated actions (friend-presence
    /// profile, missed-call callback -- no iOS kinds
    /// yet) stay hidden for identity-less records.
    public static func identityUUID(_ raw: String?) -> UUID? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let parsed = UUID(uuidString: trimmed),
              parsed.uuidString.lowercased() != nullUUIDString
        else { return nil }
        return parsed
    }

    /// Session 1974: the sender id a record may store.
    /// Nil, blank and nil-UUID (any case -- the old
    /// web-link gate compared case-sensitively, so an
    /// uppercase nil UUID was stored as a sender)
    /// identify nobody and store as nil; every other
    /// value, legacy non-UUID keys included, is kept
    /// exactly as supplied.
    public static func storedSenderId(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        if trimmed.lowercased() == nullUUIDString { return nil }
        return raw
    }

    // Per-account persistence key (Android SharedPreferences key;
    // iOS: same key in UserDefaults, isolated per agent).
    public static func storageKey(agentId: String) -> String {
        "notifications_" + agentId
    }

    // Codec: JSON, unknown keys ignored, defaults encoded,
    // items truncated to maxHistory on both encode and decode;
    // blank or undecodable input decodes to nil.
    public static func capped(_ state: PersistedNotifications) -> PersistedNotifications {
        PersistedNotifications(items: Array(state.items.prefix(maxHistory)),
                               doNotDisturb: state.doNotDisturb)
    }

    /// Session 1978 (Android 7dfaf4c8): the sender id a
    /// persisted record may carry. Nil, blank and
    /// unparseable legacy values persist/restore as
    /// nil, matching the identityUUID read gate; real
    /// and partial-zero ids are kept canonical
    /// (lowercase). iOS records have no voice-session
    /// or group id fields, so senderId is the only
    /// identity field the codec sanitises; id and
    /// referenceId are untouched, as on Android.
    /// In-memory records are unchanged -- this gate is
    /// the persistence boundary only.
    public static func persistedSenderId(_ raw: String?) -> String? {
        identityUUID(raw)?.uuidString.lowercased()
    }

    static func sanitised(_ state: PersistedNotifications) -> PersistedNotifications {
        PersistedNotifications(
            items: state.items.map { item in
                var item = item
                item.senderId = persistedSenderId(item.senderId)
                return item
            },
            doNotDisturb: state.doNotDisturb)
    }

    public static func encode(_ state: PersistedNotifications) -> String? {
        guard let data = try? JSONEncoder().encode(sanitised(capped(state)))
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decode(_ raw: String) -> PersistedNotifications? {
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        guard let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(PersistedNotifications.self, from: data)
        else { return nil }
        return sanitised(capped(decoded))
    }

    // MARK: LoadURL validation (http/https with host only)

    public enum LoadURLValidation: Equatable {
        case valid(url: String, scheme: String, host: String)
        case rejected(reason: String)
    }

    public static func validateLoadURL(_ raw: String?) -> LoadURLValidation {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .rejected(reason: "Empty URL") }
        if trimmed.unicodeScalars.contains(where: {
            CharacterSet.whitespacesAndNewlines.contains($0)
                || CharacterSet.controlCharacters.contains($0)
        }) {
            return .rejected(reason: "URL contains invalid whitespace or control characters")
        }
        // Scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ) ":"
        guard let colon = trimmed.firstIndex(of: ":") else {
            // No colon at all: Android URI parses it scheme-less.
            if trimmed.contains("/") || !trimmed.contains(".") {
                return .rejected(reason: "Missing URL scheme")
            }
            return .rejected(reason: "Missing URL scheme")
        }
        let schemeRaw = String(trimmed[..<colon])
        let schemeOK = !schemeRaw.isEmpty
            && schemeRaw.first!.isLetter
            && schemeRaw.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "-" || $0 == "." }
        if !schemeOK { return .rejected(reason: "Malformed URL") }
        let scheme = schemeRaw.lowercased()
        if scheme != "https" && scheme != "http" {
            return .rejected(reason: "Unsupported scheme '\(scheme)' (only https and http are allowed)")
        }
        guard let comps = URLComponents(string: trimmed),
              let host = comps.host, !host.trimmingCharacters(in: .whitespaces).isEmpty
        else { return .rejected(reason: "URL must include a destination host") }
        return .valid(url: trimmed, scheme: scheme, host: host)
    }

    // IM_GOTO_URL payload: NUL-terminated URL in binaryBucket wins;
    // else first https?://\S+ in message (trailing .,;) stripped,
    // prompt = message with the match removed, trimmed); else
    // (trimmed message, "").
    public static func parseGotoURLPayload(message: String,
                                           binaryBucket: [UInt8]) -> (prompt: String, url: String) {
        var bucket = String(bytes: binaryBucket, encoding: .utf8) ?? ""
        while bucket.hasSuffix("\0") { bucket.removeLast() }
        bucket = bucket.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bucket.isEmpty {
            return (message.trimmingCharacters(in: .whitespacesAndNewlines), bucket)
        }
        if let regex = try? NSRegularExpression(pattern: "https?://\\S+",
                                                options: [.caseInsensitive]),
            let match = regex.firstMatch(in: message,
                                         range: NSRange(message.startIndex..., in: message)),
           let range = Range(match.range, in: message) {
            var extracted = String(message[range])
            while let last = extracted.last, ".,;)".contains(last) { extracted.removeLast() }
            var prompt = message
            prompt.removeSubrange(range)
            return (prompt.trimmingCharacters(in: .whitespacesAndNewlines), extracted)
        }
        return (message.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }

    // MARK: Script permissions

    public static let permDebit = 0x0002
    private static let permExperience = 0x2000
    public static let permPrivilegedDebit = 0x80000
    public static let cautionPermissions = permDebit | permPrivilegedDebit

    public static func requiresCaution(questions: Int) -> Bool {
        questions & cautionPermissions != 0
    }

    public static func isDebitRequest(questions: Int) -> Bool {
        questions & permDebit != 0
    }

    public static func isExperienceRequest(questions: Int) -> Bool {
        questions & permExperience != 0
    }

    public static func permissionLabels(questions: Int) -> [String] {
        let table: [(Int, String)] = [
            (0x0002, "Debit L$"), (0x0004, "Take Controls"),
            (0x0008, "Remap Controls"), (0x0010, "Animate Avatar"),
            (0x0020, "Attach to Avatar"), (0x0040, "Release Ownership"),
            (0x0080, "Change Links"), (0x0100, "Change Joints"),
            (0x0200, "Change Permissions"), (0x0400, "Track Camera"),
            (0x0800, "Control Camera"), (0x1000, "Teleport"),
            (0x2000, "Experience"), (0x4000, "Manage Estate"),
            (0x8000, "Override Animations"), (0x10000, "Return Objects"),
            (0x20000, "Force Sit Avatar"), (0x40000, "Change Environment"),
            (0x80000, "Transfer L$ (Elevated)"),
        ]
        var out = table.filter { questions & $0.0 != 0 }.map { $0.1 }
        if out.isEmpty {
            out.append("Script Permission (0x" + String(questions, radix: 16) + ")")
        }
        return out
    }

    public static func scriptPermissionRefId(taskId: String, itemId: String,
                                             questions: Int) -> String {
        "perm:\(taskId):\(itemId):\(questions)"
    }

    public static func scriptDialogRefId(objectId: String, channel: Int,
                                         receivedAt: Int64) -> String {
        "dlg:\(objectId):\(channel):\(receivedAt)"
    }

    // Grant answers with the full requested bitmask, Deny with 0.
    public static func scriptAnswerBits(questions: Int, grant: Bool) -> Int {
        grant ? questions : 0
    }

    public static func scriptAuditMessage(objectName: String, objectOwner: String,
                                          questions: Int, grant: Bool) -> String {
        let action = grant ? "Granted" : "Denied"
        let perms = permissionLabels(questions: questions).joined(separator: ", ")
        let obj = objectName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Scripted Object" : objectName
        let owner = objectOwner.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Unknown" : objectOwner
        let prefix = requiresCaution(questions: questions)
            ? "[Script Security Audit] " : "[Script Permissions] "
        return "\(prefix)\(action) \(perms) for \(obj) (Owner: \(owner))"
    }

    // Caution modal copy: debit wins over generic elevated; Deny is
    // the emphasised/default action and dismissing the modal denies.
    public static func cautionTitle(questions: Int) -> String {
        isDebitRequest(questions: questions)
            ? "L$ Debit Permission Warning" : "Elevated Script Permission Warning"
    }

    public static func cautionBody(questions: Int) -> String {
        if isDebitRequest(questions: questions) {
            return "Granting Debit L$ lets this script take L$ from your account. Deny unless you trust the owner."
        }
        let perms = permissionLabels(questions: questions).joined(separator: ", ")
        return "This script requests elevated permissions (\(perms)). Deny unless you trust the owner."
    }

    // MARK: Record factories (caller supplies nextId/clock)

    public static func alertRecord(nextId: Int64, nowMs: Int64, message: String,
                                   modal: Bool, senderName: String = "",
                                   senderId: String? = nil,
                                   senderIsObject: Bool = false) -> NotificationRecord? {
        let clean = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return nil }
        let title = senderIsObject ? "Object Alert" : "Simulator Alert"
        let subtitle = senderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return NotificationRecord(
            id: "alert:\(nextId):\(nowMs)", category: .alerts,
            kind: .simulatorAlert, title: title, subtitle: subtitle,
            body: clean, timestampMs: nowMs, modal: modal,
            senderId: storedSenderId(senderId),
            senderName: subtitle.isEmpty ? nil : subtitle,
            senderIsObject: senderIsObject, sessionBound: false
        )
    }

    public static func alertSystemMessage(title: String, subtitle: String,
                                          message: String) -> String {
        subtitle.isEmpty ? "[\(title)] \(message)" : "[\(title) · \(subtitle)] \(message)"
    }

    // LoadURL/GOTO_URL record: invalid URLs are still recorded
    // (host nil); the caution modal blocks opening them. Mute gate
    // is the caller's (object, or non-group owner).
    public static func webLinkRecord(nextId: Int64, nowMs: Int64, objectName: String,
                                     objectId: String, message: String,
                                     url: String) -> NotificationRecord {
        let cleanURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        var validHost: String?
        if case .valid(_, _, let host) = validateLoadURL(cleanURL) { validHost = host }
        let sender = objectName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Scripted Object" : objectName
        return NotificationRecord(
            id: "url:\(nextId):\(nowMs)", category: .links, kind: .webLink,
            title: "Web Link Request", subtitle: sender,
            body: message.trimmingCharacters(in: .whitespacesAndNewlines),
            timestampMs: nowMs, url: cleanURL, host: validHost,
            senderId: storedSenderId(objectId),
            senderName: sender, senderIsObject: true, sessionBound: false
        )
    }

    public static func webLinkSystemMessage(sender: String, host: String?,
                                            url: String) -> String {
        if let host = host { return "[Web Link] \(sender) sent a link (\(host)): \(url)" }
        return "[Web Link] \(sender) sent a link: \(url)"
    }

    public static func scriptPermissionRecord(nextId: Int64, nowMs: Int64,
                                              taskId: String, itemId: String,
                                              objectName: String, objectOwner: String,
                                              questions: Int,
                                              receivedAt: Int64) -> NotificationRecord {
        let obj = objectName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Scripted Object" : objectName
        let owner = objectOwner.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Unknown" : objectOwner
        let perms = permissionLabels(questions: questions).joined(separator: ", ")
        let title = isDebitRequest(questions: questions)
            ? "L$ Debit Permission Warning"
            : (requiresCaution(questions: questions)
                ? "Elevated Script Permission Warning" : "Script Permission Request")
        let body = isDebitRequest(questions: questions)
            ? "Granting Debit L$ lets this script take L$ from your account. Deny unless you trust the owner."
            : (requiresCaution(questions: questions)
                ? "This script requests elevated permissions (\(perms)). Deny unless you trust the owner."
                : "Requests: \(perms)")
        return NotificationRecord(
            id: "notif_perm:\(nextId):\(nowMs)", category: .actionable,
            kind: .scriptPermission, title: title,
            subtitle: "\(obj) · Owner: \(owner)", body: body,
            timestampMs: receivedAt > 0 ? receivedAt : nowMs,
            requiresCaution: requiresCaution(questions: questions),
            senderId: taskId, senderName: obj, senderIsObject: true,
            referenceId: scriptPermissionRefId(taskId: taskId, itemId: itemId,
                                               questions: questions),
            sessionBound: true
        )
    }

    public static func scriptDialogRecord(nextId: Int64, nowMs: Int64,
                                          objectId: String, objectName: String,
                                          ownerName: String, message: String,
                                          channel: Int,
                                          receivedAt: Int64) -> NotificationRecord {
        let obj = objectName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "Scripted Object" : objectName
        let subtitle = ownerName.trimmingCharacters(in: .whitespaces).isEmpty
            ? obj : "\(obj) · by \(ownerName)"
        return NotificationRecord(
            id: "notif_dlg:\(nextId):\(nowMs)", category: .actionable,
            kind: .scriptDialog, title: "Script Dialog", subtitle: subtitle,
            body: message.trimmingCharacters(in: .whitespaces).isEmpty
                ? "Script menu awaiting response" : message,
            timestampMs: receivedAt > 0 ? receivedAt : nowMs,
            senderId: objectId, senderName: obj, senderIsObject: true,
            referenceId: scriptDialogRefId(objectId: objectId, channel: channel,
                                           receivedAt: receivedAt),
            sessionBound: true
        )
    }

    public enum OfferKind: Equatable {
        case lure, teleportRequest, friend, inventoryOffer, groupInvitation

        /// Android subtype stamped on the offer record
        /// (s2045). Conference invitations have no iOS
        /// OfferKind yet; the subtype case exists for
        /// host-built records.
        public var notificationOfferSubtype: NotificationOfferSubtype {
            switch self {
            case .lure: return .lure
            case .teleportRequest: return .teleportRequest
            case .friend: return .friend
            case .inventoryOffer: return .inventory
            case .groupInvitation: return .groupInvitation
            }
        }
    }

    // Offer record: id/referenceId are the live offer id; only lure
    // and teleport-request are session-bound.
    public static func offerRecord(offerId: String, nowMs: Int64, kind: OfferKind,
                                   fromName: String, text: String,
                                   senderId: String?, groupName: String = "",
                                   membershipFee: Int = 0, assetTypeLabel: String = "",
                                   isTaskOffer: Bool = false) -> NotificationRecord {
        let dash = "—"
        var title = ""; var subtitle = ""; var body = ""
        var senderName: String? = fromName; var isObject = false
        switch kind {
        case .lure:
            title = "Teleport Offer"
            subtitle = fromName.isEmpty ? dash : fromName
            body = text.isEmpty ? "\(fromName) offered you a teleport." : text
        case .teleportRequest:
            title = "Teleport Request"
            subtitle = fromName.isEmpty ? dash : fromName
            body = text.isEmpty ? "\(fromName) requested a teleport." : text
        case .friend:
            title = "Friendship Offer"
            subtitle = fromName.isEmpty ? dash : fromName
            body = text.isEmpty ? "\(fromName) wants to be friends." : text
        case .inventoryOffer:
            title = isTaskOffer ? "Object Inventory Offer" : "Inventory Offer"
            subtitle = fromName.isEmpty ? dash : fromName
            body = "\(assetTypeLabel): \(text.isEmpty ? "Item" : text)"
            isObject = isTaskOffer
        case .groupInvitation:
            title = "Group Invitation"
            subtitle = groupName.isEmpty ? dash : groupName
            body = "Invited by \(fromName.isEmpty ? dash : fromName)"
            if membershipFee > 0 { body += " · Fee: L$\(membershipFee)" }
            senderName = groupName
        }
        return NotificationRecord(
            id: "notif_offer:\(offerId)", category: .actionable, kind: .offer,
            title: title, subtitle: subtitle, body: body, timestampMs: nowMs,
            senderId: storedSenderId(senderId), senderName: senderName,
            senderIsObject: isObject,
            referenceId: offerId,
            sessionBound: kind == .lure || kind == .teleportRequest,
            offerSubtype: kind.notificationOfferSubtype
        )
    }

    // MARK: Feed mutations (newest first, capped)

    public static func add(_ record: NotificationRecord,
                           to list: [NotificationRecord]) -> [NotificationRecord] {
        Array(([record] + list.filter { $0.id != record.id }).prefix(maxHistory))
    }

    public static func markRead(id: String,
                                in list: [NotificationRecord]) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.id == id && item.status == .unread { item.status = .read }
            return item
        }
    }

    public static func markAllRead(_ list: [NotificationRecord]) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.status == .unread { item.status = .read }
            return item
        }
    }

    public static func dismiss(id: String,
                               in list: [NotificationRecord]) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.id == id && item.isActive {
                item.status = .dismissed
                if item.resolutionSummary == nil { item.resolutionSummary = "Dismissed" }
            }
            return item
        }
    }

    // Android marks opened regardless of prior status.
    public static func markWebLinkOpened(id: String,
                                         in list: [NotificationRecord]) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.id == id {
                item.status = .resolved; item.resolutionSummary = "Opened"
            }
            return item
        }
    }

    // Clear Read keeps only UNREAD (read/resolved/dismissed/expired go).
    public static func clearRead(_ list: [NotificationRecord]) -> [NotificationRecord] {
        list.filter { $0.status == .unread }
    }

    public static func unreadCount(_ list: [NotificationRecord]) -> Int {
        list.filter { $0.status == .unread }.count
    }

    public static func resolveByReference(referenceId: String,
                                          status: NotificationStatus, summary: String,
                                          in list: [NotificationRecord]) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.referenceId == referenceId && item.isActive {
                item.status = status; item.resolutionSummary = summary
            }
            return item
        }
    }

    // Restore: active session-bound items expire ("previous
    // session"); logout expiry uses "logged out", then the feed,
    // unread count and DND reset in memory (persisted first).
    public static func expireSessionBound(_ list: [NotificationRecord],
                                          summary: String) -> [NotificationRecord] {
        list.map { item in
            var item = item
            if item.sessionBound && item.isActive {
                item.status = .expired
                if item.resolutionSummary == nil { item.resolutionSummary = summary }
            }
            return item
        }
    }

    // MARK: Drawer / bell / DND presentation policy

    public enum FilterTab: String, Equatable {
        case all = "All", actionable = "Actionable", links = "Links", alerts = "Alerts"

        public var labelKey: L10nKey {
            switch self {
            case .all: return L10n.Shell.Typed.EnumLabel.notifTabAll
            case .actionable: return L10n.Shell.Typed.EnumLabel.notifTabActionable
            case .links: return L10n.Shell.Typed.EnumLabel.notifTabLinks
            case .alerts: return L10n.Shell.Typed.EnumLabel.notifTabAlerts
            }
        }
    }

    public static func filtered(_ list: [NotificationRecord],
                                tab: FilterTab) -> [NotificationRecord] {
        switch tab {
        case .all: return list
        case .actionable: return list.filter { $0.category == .actionable }
        case .links: return list.filter { $0.category == .links }
        case .alerts: return list.filter { $0.category == .alerts }
        }
    }

    public static func emptyStateLabel(tab: FilterTab) -> String {
        "No notifications in \(tab.rawValue)"
    }

    public static func badgeLabel(unread: Int) -> String? {
        if unread <= 0 { return nil }
        return unread > 99 ? "99+" : String(unread)
    }

    public static func bellAccessibilityLabel(
        unread: Int, hasCaution: Bool, doNotDisturb: Bool,
        labels: NotificationBellAndCalendarChooserLabels = .english
    ) -> String {
        labels.bellLabel(
            unread: unread, hasCaution: hasCaution,
            doNotDisturb: doNotDisturb
        )
    }

    // DND suppresses offer banners, script-dialog cards and
    // non-caution script-permission banners; the caution modal,
    // bell and drawer are never suppressed. Zen mode hides the
    // banners but keeps a compact bell beside the Zen toggle.
    public static func showOffersBanner(doNotDisturb: Bool, zen: Bool) -> Bool {
        !zen && !doNotDisturb
    }

    public static func showScriptDialogCard(doNotDisturb: Bool, zen: Bool) -> Bool {
        !zen && !doNotDisturb
    }

    public static func showCautionModal(hasCautionPrompt: Bool) -> Bool {
        hasCautionPrompt
    }

    public static func showScriptPermissionBanner(hasPrompt: Bool,
                                                  hasCautionPrompt: Bool,
                                                  doNotDisturb: Bool, zen: Bool) -> Bool {
        !zen && hasPrompt && !hasCautionPrompt && !doNotDisturb
    }

    // Drawer geometry (Android dp -> iOS pt): 88% width, max 420,
    // scrim alpha 0.55, 48pt minimum touch targets.
    public static let drawerWidthFraction: Double = 0.88
    public static let drawerMaxWidthPt: Double = 420
    public static let scrimAlpha: Double = 0.55
    public static let minTouchTargetPt: Double = 48

    // Card action availability: live-queue actions only while the
    // referenced prompt/offer/dialog is still live; otherwise a
    // plain Dismiss. Web links always offer Open Link + Dismiss
    // while active; alerts Dismiss only.
    public enum CardAction: Equatable {
        case grantDeny, openLinkDismiss, acceptDecline, dialogButtons,
             dialogTextBox, regionRestartEvacuation, dismissOnly, none
    }

    public static func cardAction(item: NotificationRecord, hasLivePermission: Bool,
                                  hasLiveOffer: Bool, hasLiveDialog: Bool,
                                  dialogIsTextBox: Bool,
                                  isActiveRegionRestart: Bool = false) -> CardAction {
        if !item.isActive { return .none }
        switch item.kind {
        case .scriptPermission: return hasLivePermission ? .grantDeny : .dismissOnly
        case .webLink: return .openLinkDismiss
        case .offer: return hasLiveOffer ? .acceptDecline : .dismissOnly
        case .scriptDialog:
            if !hasLiveDialog { return .dismissOnly }
            return dialogIsTextBox ? .dialogTextBox : .dialogButtons
        case .simulatorAlert:
            return isActiveRegionRestart ? .regionRestartEvacuation : .dismissOnly
        }
    }

    /// Resolves the dialog matching `targetId`, falling back to the oldest
    /// queued dialog (`dialogs.first`) when `targetId` is `nil` or no longer
    /// present in the queue.
    public static func resolveTargetDialog<T>(
        in dialogs: [T],
        targetId: String?,
        id: (T) -> String
    ) -> T? {
        if let targetId, let exact = dialogs.first(where: { id($0) == targetId }) {
            return exact
        }
        return dialogs.first
    }

    /// Resolves the exact dialog matching `dismissedId` so sheet dismissal
    /// removes only the dismissed dialog without disturbing other queued items.
    public static func dialogToDismiss<T>(
        in dialogs: [T],
        dismissedId: String,
        id: (T) -> String
    ) -> T? {
        dialogs.first(where: { id($0) == dismissedId })
    }

    // Offer Block button: never for group invitations, null or self.
    public static func offerBlockable(isGroupInvitation: Bool,
                                      fromAgentId: String?,
                                      selfId: String?) -> Bool {
        if isGroupInvitation { return false }
        guard let from = storedSenderId(fromAgentId) else { return false }
        return from != selfId
    }

    // MARK: Typing peers (side fix in PR76)

    // TYPING_START adds, TYPING_STOP removes, a non-group
    // MESSAGE_FROM_AGENT removes; null UUID never tracked.
    // Login/disconnect clear the set.
    public static func typingPeers(_ peers: Set<String>, dialog: Int,
                                   from: String, fromGroup: Bool) -> Set<String> {
        var peers = peers
        switch dialog {
        case imTypingStart:
            if storedSenderId(from) != nil { peers.insert(from) }
        case imTypingStop:
            if storedSenderId(from) != nil { peers.remove(from) }
        case 0: // MESSAGE_FROM_AGENT
            if !fromGroup { peers.remove(from) }
        default:
            break
        }
        return peers
    }

    public static func typingIndicatorLabel(name: String) -> String {
        "\(name) is typing…"
    }

    // MARK: Background (companion) alert classification
    // (Android caa09829): the background path classifies
    // group notices, offers and payment notices through
    // the same classifier as the foreground instead of
    // blanket-suppressing on Do Not Disturb. Only a
    // classification that respects DND is suppressed by
    // it; a muted sender drops the alert; payment
    // notices ride the inventory-offers preference and
    // channel, not world alerts. iOS has no companion /
    // background-notification host yet (single-window
    // app, UNUserNotificationCenter delivery is host
    // work), so this is the pure policy half: the host
    // supplies foreground state, the per-channel notify
    // preference, DND and the muted-id set, and posts
    // on the classified channel category.
    public enum BackgroundAlertChannel: Equatable {
        case groupChat, inventoryOffers, worldAlerts
    }

    public struct BackgroundAlertClassification: Equatable {
        public let channel: BackgroundAlertChannel
        /// Mute-filter identity; nil means never muted.
        public let senderId: String?
        public let respectDoNotDisturb: Bool

        public init(channel: BackgroundAlertChannel,
                    senderId: String?,
                    respectDoNotDisturb: Bool = true) {
            self.channel = channel
            self.senderId = senderId
            self.respectDoNotDisturb = respectDoNotDisturb
        }
    }

    /// Group notices classify on the group channel with
    /// the group itself as the mute identity (Android
    /// `classifyGroupNotice`); a muted group drops its
    /// background notice even when group chat is on.
    public static func classifyGroupNoticeBackground(
        groupId: String?
    ) -> BackgroundAlertClassification {
        BackgroundAlertClassification(
            channel: .groupChat,
            senderId: storedSenderId(groupId))
    }

    /// Inventory offers ride the inventory-offers
    /// channel; lure / teleport / friend / group
    /// invitations are world alerts (Android
    /// `classifyOffer`). Sender is the mute identity.
    public static func classifyOfferBackground(
        kind: OfferKind,
        fromAgentId: String?
    ) -> BackgroundAlertClassification {
        BackgroundAlertClassification(
            channel: kind == .inventoryOffer
                ? .inventoryOffers : .worldAlerts,
            senderId: storedSenderId(fromAgentId))
    }

    public enum PaymentNoticeStatus: Equatable {
        case received, confirmed, sent, failed
    }

    public enum PaymentNoticeDirection: Equatable {
        case incoming, outgoing, system
    }

    /// Payment notices (Android `classifyPaymentNotice`):
    /// RECEIVED respects DND and is mute-filtered on the
    /// counterparty when incoming; CONFIRMED is the
    /// user's own completed payment, so it bypasses
    /// in-world DND and is never mute-filtered; SENT and
    /// FAILED produce no background alert at all.
    public static func classifyPaymentNoticeBackground(
        status: PaymentNoticeStatus,
        direction: PaymentNoticeDirection,
        targetId: String?
    ) -> BackgroundAlertClassification? {
        switch status {
        case .received:
            return BackgroundAlertClassification(
                channel: .inventoryOffers,
                senderId: direction == .incoming
                    ? storedSenderId(targetId) : nil,
                respectDoNotDisturb: true)
        case .confirmed:
            return BackgroundAlertClassification(
                channel: .inventoryOffers,
                senderId: nil,
                respectDoNotDisturb: false)
        case .sent, .failed:
            return nil
        }
    }

    /// Background delivery gate (Android caa09829): no
    /// alert while the app is in the foreground (the
    /// foreground surface owns it), none when the
    /// classified channel's notify preference is off --
    /// payments check the inventory-offers preference,
    /// not world alerts -- DND suppresses only
    /// classifications that respect it, and a muted
    /// sender drops the alert. Muted ids compare as
    /// canonical UUIDs when parseable, exact otherwise;
    /// a nil sender is never muted.
    public static func shouldDeliverBackgroundAlert(
        _ classification: BackgroundAlertClassification,
        appInForeground: Bool,
        notifyChannelEnabled: Bool,
        doNotDisturb: Bool,
        mutedIds: Set<String>
    ) -> Bool {
        if appInForeground || !notifyChannelEnabled {
            return false
        }
        if classification.respectDoNotDisturb
            && doNotDisturb {
            return false
        }
        guard let sender = classification.senderId else {
            return true
        }
        if mutedIds.contains(sender) { return false }
        if let senderUUID = identityUUID(sender) {
            return !mutedIds.contains {
                identityUUID($0) == senderUUID
            }
        }
        return true
    }

    /// Payment background line (Android
    /// `formatPaymentNoticeLine`, caa09829): amount,
    /// direction verb and counterparty, with the detail
    /// (description, else simulator message, newlines
    /// flattened) appended when present. A blank or
    /// em-dash counterparty, or names hidden by the
    /// privacy shield, falls back to the generic
    /// resident label. SYSTEM notices with no positive
    /// amount show the detail alone, or the generic
    /// payment-update label. English literals match the
    /// Android defaults; catalog localisation is owed
    /// with the background host.
    public static func paymentNoticeLine(
        direction: PaymentNoticeDirection,
        amount: Int,
        targetName: String,
        description: String,
        simulatorMessage: String,
        canShowNames: Bool = true,
        fallbackResident: String = "Resident"
    ) -> String {
        let formattedAmount = "L$\(amount)"
        let trimmedName = targetName.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let counterparty = canShowNames
            && !trimmedName.isEmpty && trimmedName != "\u2014"
            ? trimmedName : fallbackResident
        var detail = description.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if detail.isEmpty {
            detail = simulatorMessage.trimmingCharacters(
                in: .whitespacesAndNewlines)
        }
        detail = detail.replacingOccurrences(
            of: "\n", with: " ")
        switch direction {
        case .incoming:
            return detail.isEmpty
                ? "\(formattedAmount) received from \(counterparty)"
                : "\(formattedAmount) received from \(counterparty) \u2014 \(detail)"
        case .outgoing:
            return detail.isEmpty
                ? "\(formattedAmount) paid to \(counterparty)"
                : "\(formattedAmount) paid to \(counterparty) \u2014 \(detail)"
        case .system:
            if amount > 0 {
                return detail.isEmpty
                    ? "Payment update (\(formattedAmount))"
                    : "Payment update (\(formattedAmount)) \u2014 \(detail)"
            }
            return detail.isEmpty ? "Payment update" : detail
        }
    }
}

// MARK: - NotificationBellAndCalendarChooserLabels (session 1670)

/// Android 91ff625e: localized notification-bell
/// VoiceOver fragments (unread count, security warning,
/// Do Not Disturb) and the calendar .ics share chooser
/// title. English defaults reproduce the Android
/// literals; blank, raw-key, control-character, or
/// wrong-placeholder catalog values degrade per-field
/// to English (cycle-822/830 shape). The base
/// "Notifications" label reuses the existing
/// shell.notifications.title key, as Android reuses
/// its drawer-title key.
struct NotificationBellAndCalendarChooserLabels: Equatable {
    var notifications = "Notifications"
    var unreadTemplate = "%1$lld unread"
    var securityWarning = "security warning pending"
    var doNotDisturb = "Do Not Disturb enabled"
    var saveEventChooserTitle = "Save event"

    static let english =
        NotificationBellAndCalendarChooserLabels()

    static func localized(
        in locale: Locale
    ) -> NotificationBellAndCalendarChooserLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> NotificationBellAndCalendarChooserLabels {
        NotificationBellAndCalendarChooserLabels(
            notifications: plain(
                localized(L10n.Shell.Notifications.title),
                key: L10n.Shell.Notifications.title,
                androidKey: "shell_notification_center_notifications"
            ) ?? english.notifications,
            unreadTemplate: template(
                localized(L10n.Shell.Notifications.bellUnreadCd),
                key: L10n.Shell.Notifications.bellUnreadCd,
                androidKey: "shell_notification_bell_unread_cd"
            ) ?? english.unreadTemplate,
            securityWarning: plain(
                localized(
                    L10n.Shell.Notifications
                        .bellSecurityWarningCd
                ),
                key: L10n.Shell.Notifications
                    .bellSecurityWarningCd,
                androidKey: "shell_notification_bell_security_warning_cd"
            ) ?? english.securityWarning,
            doNotDisturb: plain(
                localized(
                    L10n.Shell.Notifications.bellDoNotDisturbCd
                ),
                key: L10n.Shell.Notifications
                    .bellDoNotDisturbCd,
                androidKey: "shell_notification_bell_do_not_disturb_cd"
            ) ?? english.doNotDisturb,
            saveEventChooserTitle: plain(
                localized(
                    L10n.Shell.Calendar.saveEventChooserTitle
                ),
                key: L10n.Shell.Calendar.saveEventChooserTitle,
                androidKey: "social_calendar_save_event_chooser_title"
            ) ?? english.saveEventChooserTitle
        )
    }

    /// Bell VoiceOver label: base label plus the
    /// fragments that apply, comma-joined exactly as
    /// Android builds its content description.
    func bellLabel(
        unread: Int, hasCaution: Bool, doNotDisturb dnd: Bool
    ) -> String {
        var label = notifications
        if unread > 0 {
            label += ", " + unreadTemplate.replacingOccurrences(
                of: "%1$lld", with: String(unread)
            )
        }
        if hasCaution { label += ", " + securityWarning }
        if dnd { label += ", " + doNotDisturb }
        return label
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard trimmed != key.rawValue,
              trimmed != androidKey,
              trimmed.components(separatedBy: "%1$lld").count == 2,
              !trimmed.replacingOccurrences(
                  of: "%1$lld", with: ""
              ).contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ScriptCautionAndGroupNoticeLabels (session 1671)

/// Android 190ba614: localized script-caution assertive
/// announcement (title, object, owner, warning body) and
/// the group-notice link source-label fallback for a
/// blank notice title. English defaults reproduce the
/// Android literals; blank, raw-key, control-character,
/// or wrong-placeholder catalog values degrade per-field
/// to English (cycle-822/830 shape). iOS parameters:
/// VoiceOver label on the caution modal body (Android's
/// assertive alert announcement); no iOS group-notice
/// link site exists yet, so the fallback helper is
/// policy-only until one lands.
struct ScriptCautionAndGroupNoticeLabels: Equatable {
    var announcementTemplate =
        "%1$@ from %2$@, owner %3$@. %4$@"
    var groupNoticeFallback = "Group Notice"

    static let english =
        ScriptCautionAndGroupNoticeLabels()

    static func localized(
        in locale: Locale
    ) -> ScriptCautionAndGroupNoticeLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ScriptCautionAndGroupNoticeLabels {
        ScriptCautionAndGroupNoticeLabels(
            announcementTemplate: template(
                localized(
                    L10n.Shell.Notifications
                        .scriptCautionAnnouncement
                ),
                key: L10n.Shell.Notifications
                    .scriptCautionAnnouncement,
                androidKey: "social_script_caution_announcement"
            ) ?? english.announcementTemplate,
            groupNoticeFallback: plain(
                localized(
                    L10n.Shell.Notifications
                        .groupNoticeFallback
                ),
                key: L10n.Shell.Notifications
                    .groupNoticeFallback,
                androidKey: "social_info_group_notice_fallback"
            ) ?? english.groupNoticeFallback
        )
    }

    /// Assertive announcement, single-pass positional
    /// render: placeholder-looking text inside an
    /// argument is never re-substituted.
    func announcement(
        title: String, object: String,
        owner: String, body: String
    ) -> String {
        let args = [title, object, owner, body]
        var out = ""
        var rest = announcementTemplate[...]
        while let pct = rest.firstIndex(of: "%") {
            out += rest[..<pct]
            let tail = rest[pct...]
            var matched = false
            for (index, arg) in args.enumerated() {
                let token = "%\(index + 1)$@"
                if tail.hasPrefix(token) {
                    out += arg
                    rest = tail.dropFirst(token.count)
                    matched = true
                    break
                }
            }
            if !matched {
                out += "%"
                rest = tail.dropFirst()
            }
        }
        out += rest
        return out
    }

    /// Android `title.ifBlank { fallback }` for the
    /// group-notice link source label.
    func groupNoticeSourceLabel(title: String) -> String {
        title.trimmingCharacters(
            in: .whitespacesAndNewlines
        ).isEmpty ? groupNoticeFallback : title
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        var stripped = trimmed
        for n in 1 ... 4 {
            let token = "%\(n)$@"
            guard trimmed.components(
                separatedBy: token
            ).count == 2 else { return nil }
            stripped = stripped.replacingOccurrences(
                of: token, with: ""
            )
        }
        guard trimmed != key.rawValue,
              trimmed != androidKey,
              !stripped.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - RLVa offer name redaction (Android 2688ebba)

/// Mirrors Android RlvaOfferNameRedaction.kt: under RLVa
/// @shownames=n (hideNames), a resident offer sender is
/// anonymized in the offer dialog and on notification
/// cards, while a task/object inventory offer keeps its
/// giver name (it is a prim, not a resident). Group and
/// conference invitation subtitles name the group/event,
/// never a resident, so they are never redacted; a record
/// with no subtype (persisted before s2045) is not
/// redacted either, matching Android's null arm. The
/// anonymous label is host-localized (Android
/// system_dialog_anonymous_resident, added to the iOS
/// catalog in c1132); the host passes the resolved
/// string.
public enum RlvaOfferNameRedactionPolicy {
    public static let anonymousResidentKey =
        "system_dialog_anonymous_resident"
    public static let blankSenderFallback = "—"

    /// Offer-dialog arm: anonymize unless this is a task
    /// (object) inventory offer.
    public static func shouldAnonymizeOfferSender(
        isTaskInventoryOffer: Bool, hideNames: Bool
    ) -> Bool {
        hideNames && !isTaskInventoryOffer
    }

    /// Display sender for the offer dialog: the anonymous
    /// label when redacted, else the sender name with a
    /// dash for a blank name (Android ifBlank).
    public static func offerDisplaySender(
        fromName: String,
        isTaskInventoryOffer: Bool,
        hideNames: Bool,
        anonymousResidentLabel: String
    ) -> String {
        if shouldAnonymizeOfferSender(
            isTaskInventoryOffer: isTaskInventoryOffer,
            hideNames: hideNames) {
            return anonymousResidentLabel
        }
        return fromName.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty
            ? blankSenderFallback : fromName
    }

    /// Notification-card arm: only resident offer subtypes
    /// redact; object senders, group/conference invitations
    /// and subtype-less records keep their subtitle.
    public static func shouldAnonymizeNotificationSubtitle(
        record: NotificationRecord, hideNames: Bool
    ) -> Bool {
        guard hideNames, record.kind == .offer,
              !record.senderIsObject else { return false }
        switch record.offerSubtype {
        case .inventory, .lure, .teleportRequest, .friend:
            return true
        case .groupInvitation, .conferenceInvitation, nil:
            return false
        }
    }

    /// Card subtitle: blank stays blank (never replaced by
    /// the anonymous label), redacted resident offers show
    /// the label, everything else is verbatim.
    public static func notificationCardSubtitle(
        record: NotificationRecord,
        hideNames: Bool,
        anonymousResidentLabel: String
    ) -> String {
        if record.subtitle.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty {
            return ""
        }
        return shouldAnonymizeNotificationSubtitle(
            record: record, hideNames: hideNames)
            ? anonymousResidentLabel : record.subtitle
    }
}

// MARK: - Reconnect restore watermark (Android 62dbc26b)

/// One restored chat entry reduced to what the watermark
/// needs: its id and whether it was already historical
/// before the disconnect.
public struct WatermarkChatEntry: Equatable, Sendable {
    public var id: Int64
    public var isHistorical: Bool
    public init(id: Int64, isHistorical: Bool = false) {
        self.id = id
        self.isHistorical = isHistorical
    }
}

/// Notification baseline published immediately before
/// re-emitting restored reconnect snapshot flows, mirroring
/// Android ReconnectRestoreWatermark: alert observers
/// advance their high-water marks to it so restored
/// entries never replay chimes, spoken alerts, chat-log
/// appends or background notifications, while genuinely
/// new entries after it still fire. Host wiring (session
/// snapshot publish + alert/notice observers) is owed.
public struct ReconnectRestoreWatermark: Equatable, Sendable {
    /// Highest non-historical IM/local chat id restored;
    /// -1 when none (Android EMPTY).
    public var maxChatId: Int64
    public var maxGroupChatIds: [UUID: Int64]
    public var maxConferenceChatIds: [UUID: Int64]
    public var restoredNoticeIds: Set<UUID>

    public init(
        maxChatId: Int64 = -1,
        maxGroupChatIds: [UUID: Int64] = [:],
        maxConferenceChatIds: [UUID: Int64] = [:],
        restoredNoticeIds: Set<UUID> = []
    ) {
        self.maxChatId = maxChatId
        self.maxGroupChatIds = maxGroupChatIds
        self.maxConferenceChatIds = maxConferenceChatIds
        self.restoredNoticeIds = restoredNoticeIds
    }

    public static let empty = ReconnectRestoreWatermark()

    /// Android fromSnapshot: IM and group maxima ignore
    /// historical entries (a channel with only historical
    /// entries contributes no mark), conference maxima take
    /// every entry, notice ids are the full restored set.
    public static func fromSnapshot(
        imChat: [WatermarkChatEntry],
        groupChat: [UUID: [WatermarkChatEntry]],
        conferenceChat: [UUID: [WatermarkChatEntry]],
        noticeIds: [UUID]
    ) -> ReconnectRestoreWatermark {
        var groupMax: [UUID: Int64] = [:]
        for (groupId, entries) in groupChat {
            if let maxId = entries.filter({ !$0.isHistorical })
                .map(\.id).max() {
                groupMax[groupId] = maxId
            }
        }
        var conferenceMax: [UUID: Int64] = [:]
        for (conferenceId, entries) in conferenceChat {
            if let maxId = entries.map(\.id).max() {
                conferenceMax[conferenceId] = maxId
            }
        }
        return ReconnectRestoreWatermark(
            maxChatId: imChat.filter { !$0.isHistorical }
                .map(\.id).max() ?? -1,
            maxGroupChatIds: groupMax,
            maxConferenceChatIds: conferenceMax,
            restoredNoticeIds: Set(noticeIds))
    }
}

public enum ReconnectWatermarkPolicy {
    /// Chat high-water after applying the watermark:
    /// Android advances only for a non-negative restored
    /// maximum that is ahead of the current mark, so an
    /// EMPTY watermark never rewinds alerting.
    public static func effectiveLastSoundedChatId(
        current: Int64, watermark: ReconnectRestoreWatermark
    ) -> Int64 {
        let restored = watermark.maxChatId
        return restored >= 0 && restored > current
            ? restored : current
    }

    /// Group/conference high-water: Android takes the max
    /// of the observer mark and the restored mark, with a
    /// missing mark on either side counting as no mark.
    public static func effectiveLastSoundedChannelId(
        current: Int64?, restored: Int64?
    ) -> Int64 {
        max(current ?? Int64.min, restored ?? Int64.min)
    }

    /// An entry alerts only when strictly past the
    /// effective high-water mark; restored entries at or
    /// below it stay silent, the next new id fires.
    public static func shouldAlert(
        entryId: Int64, effectiveLastSoundedId: Int64
    ) -> Bool {
        entryId > effectiveLastSoundedId
    }

    /// Notice seen-set after seeding from the watermark:
    /// restored notices are pre-seen, so neither the
    /// foreground router nor the chat-log collector
    /// replays them; live notices still process once.
    public static func seededSeenNoticeIds(
        seen: Set<UUID>, watermark: ReconnectRestoreWatermark
    ) -> Set<UUID> {
        seen.union(watermark.restoredNoticeIds)
    }

    public static func shouldProcessNotice(
        id: UUID, seen: Set<UUID>
    ) -> Bool {
        !seen.contains(id)
    }

    /// Notice-collector emission verdict (Android
    /// collectGroupNoticeChatLogging): an empty emission
    /// clears the seen set, the first non-empty emission
    /// only seeds it, later emissions process new ids
    /// (after watermark seeding above).
    public enum NoticeEmissionVerdict: Equatable, Sendable {
        case clearSeenAndSkip
        case seedSeenAndSkip
        case processNew
    }

    public static func noticeEmissionVerdict(
        isEmpty: Bool, isFirstEmission: Bool
    ) -> NoticeEmissionVerdict {
        if isEmpty { return .clearSeenAndSkip }
        return isFirstEmission ? .seedSeenAndSkip : .processNew
    }

    /// Chat-log channel key for a group notice
    /// (Android "group_<uuid>", lower-case uuid).
    public static func noticeChannelKey(groupId: UUID) -> String {
        "group_" + groupId.uuidString.lowercased()
    }

    /// Display group label: blank or the em-dash
    /// placeholder falls back to "Group" (Android).
    public static func noticeGroupLabel(_ groupName: String) -> String {
        let trimmed = groupName.trimmingCharacters(
            in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "—"
            ? "Group" : groupName
    }

    /// Chat-log line: "[Notice] <subject> — <body>" with
    /// either part omitted when blank; empty when both
    /// are blank, and the host appends nothing then.
    public static func noticeLogText(
        subject: String, body: String
    ) -> String {
        var parts: [String] = []
        let subject = subject.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let body = body.trimmingCharacters(
            in: .whitespacesAndNewlines)
        if !subject.isEmpty { parts.append("[Notice] " + subject) }
        if !body.isEmpty { parts.append(body) }
        return parts.joined(separator: " — ")
    }
}
