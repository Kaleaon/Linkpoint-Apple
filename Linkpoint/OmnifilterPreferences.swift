// Linkpoint for iOS — Omnifilter preferences (U-65, design §14).
//
// Swift-side mirror of the base `OmnifilterSettings` + `MessageRule`
// data classes (core/filter/OmnifilterSettings.kt + MessageRule.kt,
// linkpoint-base remote main 679aebeb, local aeda00d): the message-rule
// model Firestorm 7.2.5's Omnifilter carries — one rule ("needle") in a
// named rule set; first enabled rule in user order wins, one match per
// message; chat/IM paths replace-or-drop, notification paths
// auto-answer by button label or textbox reply.
//
// The core owns the FORMAT, the shell owns the FILE (D65.1, the
// U-63/U-64 precedent): the format is LLSD XML — the same shape
// Firestorm's `exportToLLSD()` writes, header "linkpoint-omnifilter"
// v1. The shell persists the Swift model per account (the
// MacroPreferences precedent — one JSON blob per grid + avatar name in
// UserDefaults) and pushes the document to the core with
// `ViewerSession.updateOmnifilterSettings`; the core's own
// `serialize()` text is the interchange/export format, never re-parsed
// on iOS. A corrupt or unreadable store fails safe to the viewer
// defaults — Omnifilter OFF, "Default" set, zero rules — so a corrupt
// file can never silently turn auto-replies on.
//
// Viewer defaults, verbatim from the base:
// - enabled = false (ships OFF, D-U65-2 — automatic script-dialog
//   replies touch U-24 and the RLVa enforcement duty, so nothing fires
//   until the user writes a rule and turns the master toggle on)
// - selectedRuleSet = "Default" (always exists, cannot be removed —
//   Firestorm's `removeCurrentRuleSet` returns 0 at index 0)
// - new rules default to case-insensitive substring on both fields,
//   empty content (matches anything), no action yet
//
// The 13 source types are Firestorm's `eType` minus the dead one
// (D65.2): `ScriptError` has an enum value + UI toggle in Firestorm
// but NO hook assigns it, so the iOS editor does NOT render an Error
// checkbox — do not copy the dead toggle (WinUI spec §2.2, D-U65-8).
// Ordinal 7 is dropped on import; the ordinals below are Firestorm's,
// kept so notecard import/export round-trips.
//
// The shell NEVER re-implements matching (WinUI spec §3): the core's
// `MessageRuleEngine` is the only matcher. The Swift model carries
// only what the editor needs — field values, the action derivation
// (which reply field acts on which hook path), and the
// matches-everything warning — plus the `toBase()` / `init(base:)`
// mapping. Sender regex is a FULL match, content regex is a
// PARTIAL/search match (K-U65-4) — the asymmetry is in Firestorm's
// code and is kept deliberately; the editor shows the per-field hint,
// the shell never unifies them.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the base data classes export their
// constructors with every parameter explicit (Kotlin default arguments
// do not cross into Swift), so `toBase()` passes every field. Kotlin
// Int maps to Swift Int32, Kotlin List to Swift Array, Kotlin Set to
// Swift Set, Kotlin `Uuid?` to the `Uuid` the shell already uses
// (`Uuid.parse(text:)` — see SessionBridge.swift). Enum cases cross
// lowerCamelCase (`localChat`, `objectIm`, `tpLure`, …). The
// `OmnifilterImportResult` sealed-class flattening
// (`OmnifilterImportResultImported` / `OmnifilterImportResultRejected`)
// and the `FilterLogEntry` field spellings are pinned against the
// built framework's generated header — see SessionBridge.swift.
//
// TODO(first-Xcode-build): pin the `MessageRule` /
// `OmnifilterRuleSet` / `OmnifilterSettings` constructor spellings,
// the `Set<MessageSourceType>` crossing, the `Uuid?` owner crossing,
// and the `OmnifilterImportResult` subclass names against the built
// framework's generated header.

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
import linkpoint_base

/// The 13 message source types (Firestorm `eType` ordinals 0–6, 8–13;
/// ordinal 7 ScriptError is dropped, D65.2), in Firestorm's order.
enum OmnifilterSourceType: String, CaseIterable, Codable {
    case localChat = "local_chat"
    case groupChat = "group_chat"
    case notice = "notice"
    case invite = "invite"
    case instantMessage = "im"
    case objectChat = "obj_chat"
    case objectIm = "object_im"
    case dialog = "dialog"
    case friendship = "friendship"
    case offer = "offer"
    case tpLure = "tp_lure"
    case tpRequest = "tp_request"
    case loadUrl = "load_url"

    /// Firestorm's `eType` ordinal, kept for notecard round-trips.
    var firestormOrdinal: Int {
        switch self {
        case .localChat: return 0
        case .groupChat: return 1
        case .notice: return 2
        case .invite: return 3
        case .instantMessage: return 4
        case .objectChat: return 5
        case .objectIm: return 6
        case .dialog: return 8
        case .friendship: return 9
        case .offer: return 10
        case .tpLure: return 11
        case .tpRequest: return 12
        case .loadUrl: return 13
        }
    }

    /// The editor label (WinUI spec §2.2 order and wording).
    var displayName: String {
        switch self {
        case .localChat: return "Local Chat"
        case .groupChat: return "Group Chat"
        case .notice: return "Notice"
        case .invite: return "Invite"
        case .instantMessage: return "IM"
        case .objectChat: return "Obj. Chat"
        case .objectIm: return "Object IM"
        case .dialog: return "Dialog"
        case .friendship: return "Friendship"
        case .offer: return "Offer"
        case .tpLure: return "TP Lure"
        case .tpRequest: return "TP Request"
        case .loadUrl: return "Load URL"
        }
    }

    /// The core enum value. TODO(first-Xcode-build): pin the
    /// lowerCamelCase spellings against the generated header.
    var baseValue: MessageSourceType {
        switch self {
        case .localChat: return .localChat
        case .groupChat: return .groupChat
        case .notice: return .notice
        case .invite: return .invite
        case .instantMessage: return .instantMessage
        case .objectChat: return .objectChat
        case .objectIm: return .objectIm
        case .dialog: return .dialog
        case .friendship: return .friendship
        case .offer: return .offer
        case .tpLure: return .tpLure
        case .tpRequest: return .tpRequest
        case .loadUrl: return .loadUrl
        }
    }

    init?(base: MessageSourceType) {
        switch base {
        case .localChat: self = .localChat
        case .groupChat: self = .groupChat
        case .notice: self = .notice
        case .invite: self = .invite
        case .instantMessage: self = .instantMessage
        case .objectChat: self = .objectChat
        case .objectIm: self = .objectIm
        case .dialog: self = .dialog
        case .friendship: self = .friendship
        case .offer: self = .offer
        case .tpLure: self = .tpLure
        case .tpRequest: self = .tpRequest
        case .loadUrl: self = .loadUrl
        default: return nil
        }
    }

    static func fromFirestormOrdinal(_ ordinal: Int) -> OmnifilterSourceType? {
        allCases.first { $0.firestormOrdinal == ordinal }
    }
}

/// The three field match kinds (Firestorm `eMatchType`:
/// Exact = 0, Substring = 1, Regex = 2).
enum OmnifilterMatchKind: Int, CaseIterable, Codable {
    case exact = 0
    case substring = 1
    case regex = 2

    var displayName: String {
        switch self {
        case .exact: return "Exact"
        case .substring: return "Substring"
        case .regex: return "Regex"
        }
    }

    /// The core enum value. TODO(first-Xcode-build): pin the
    /// lowerCamelCase spellings against the generated header.
    var baseValue: FieldMatchKind {
        switch self {
        case .exact: return .exact
        case .substring: return .substring
        case .regex: return .regex
        }
    }

    init?(base: FieldMatchKind) {
        switch base {
        case .exact: self = .exact
        case .substring: self = .substring
        case .regex: self = .regex
        default: return nil
        }
    }
}

/// One Omnifilter rule ("needle") — the Swift mirror of the base
/// `MessageRule`. The field names follow Firestorm's LLSD keys
/// (`sender_name`, `content`, `region_name`, `chat_replace`,
/// `button_reply`, `textbox_reply`, `reply_delay`, `owner_id`) so the
/// notecard shape round-trips; see `OmnifilterNotecard`.
///
/// Actions, by hook (Firestorm's split, kept): on chat/IM paths only
/// `chatReplace` acts — empty means DROP the message, non-empty
/// rewrites it as `Omnifilter Replacement: [REPLACEMENT]`; on
/// notification paths (dialogs/offers) only `buttonReply` /
/// `textBoxReply` act — `chatReplace` is ignored there. A rule whose
/// button label does not exist on the dialog answers nothing and the
/// offer surfaces normally instead (the safe failure mode, D65.7).
struct OmnifilterRuleValue: Codable, Equatable, Identifiable {
    var id: String { name }
    var name: String
    var enabled: Bool
    var order: Int
    var sender: String
    var senderMatch: OmnifilterMatchKind
    /// The stored flag is `*_case_insensitive`; new needles default true.
    var senderCaseInsensitive: Bool
    var content: String
    var contentMatch: OmnifilterMatchKind
    var contentCaseInsensitive: Bool
    var region: String
    /// The owner UUID as text; "" = any owner. A set owner must equal
    /// the haystack's owner exactly (a rule with an owner set never
    /// matches a haystack whose owner is unknown).
    var ownerId: String
    /// Empty = any type.
    var types: [OmnifilterSourceType]
    var chatReplace: String
    var buttonReply: String
    /// Used only for textbox dialogs (a ScriptDialog with zero
    /// buttons — the llTextBox shape). An empty string is a real
    /// action: it submits a blank, which the wire carries as boolean
    /// `true` so submitted-blank differs from ignored (Firestorm).
    var textBoxReply: String
    /// 0...3000 ms (Firestorm's 0–3 s in 0.1 s steps).
    var replyDelayMs: Int

    /// The delay Firestorm stores (seconds, 0.1 s steps) — the
    /// file/notecard unit.
    var replyDelaySeconds: Double { Double(replyDelayMs) / 1000.0 }

    /// The list / log display name. Empty name renders as
    /// "Untitled rule", never as a blank row.
    var displayName: String { name.isEmpty ? "Untitled rule" : name }

    /// Which action this rule carries, derived from the hook path —
    /// there is no single `action` field in the core model: the
    /// landed core stores the three reply fields and derives the
    /// action from the hook. Exactly one action per rule in the
    /// editor (WinUI spec §2.2); the core applies at most one per
    /// match anyway (one match per message, first match only).
    enum ActionKind: String {
        case drop = "Drop"
        case replace = "Replace"
        case buttonReply = "Reply"
        case textReply = "Text Reply"
        case none = "No action"
    }

    var actionKind: ActionKind {
        if !buttonReply.isEmpty { return .buttonReply }
        if !textBoxReply.isEmpty { return .textReply }
        if !chatReplace.isEmpty { return .replace }
        return .none
    }

    /// Whether this rule matches every message of its source types:
    /// both match fields empty, no region, no owner, no type gate.
    /// The editor warns on save: "This rule matches everything."
    var matchesEverything: Bool {
        sender.isEmpty && content.isEmpty && region.isEmpty
            && ownerId.isEmpty && types.isEmpty
    }

    /// The needle summary the rule list shows (`sender / content`,
    /// truncated at 48 chars — WinUI spec §2.1).
    var summary: String {
        let text = "\(sender) / \(content)"
        return text.count > 48 ? String(text.prefix(48)) + "…" : text
    }

    /// The viewer defaults for a fresh rule (Firestorm's `newNeedle`
    /// defaults): disabled, case-insensitive substring on both
    /// fields, empty content (matches anything), no action yet — the
    /// editor opens on it immediately so an actionless rule is never
    /// saved by accident (WinUI spec §2.1).
    static func fresh(order: Int) -> OmnifilterRuleValue {
        OmnifilterRuleValue(
            name: "", enabled: false, order: order,
            sender: "", senderMatch: .substring, senderCaseInsensitive: true,
            content: "", contentMatch: .substring, contentCaseInsensitive: true,
            region: "", ownerId: "", types: [],
            chatReplace: "", buttonReply: "", textBoxReply: "",
            replyDelayMs: 0
        )
    }

    /// Whether the owner field holds a well-formed UUID or is empty.
    /// The editor refuses a save otherwise: "Owner must be a UUID or
    /// empty." — the shell never sends a malformed needle to the core.
    var isOwnerValid: Bool {
        ownerId.isEmpty || UUID(uuidString: ownerId) != nil
    }

    /// The base value to push with
    /// `ViewerSession.updateOmnifilterSettings`. TODO(first-Xcode-build):
    /// pin the constructor spelling, the `Set<MessageSourceType>`
    /// crossing, and the `Uuid?` owner crossing against the
    /// generated header.
    func toBase() -> MessageRule {
        MessageRule(
            name: name,
            enabled: enabled,
            order: Int32(order),
            sender: sender,
            senderMatch: senderMatch.baseValue,
            senderCaseInsensitive: senderCaseInsensitive,
            content: content,
            contentMatch: contentMatch.baseValue,
            contentCaseInsensitive: contentCaseInsensitive,
            region: region,
            ownerId: ownerId.isEmpty ? nil : Uuid.companion.parse(text: ownerId),
            types: Set(types.map { $0.baseValue }),
            chatReplace: chatReplace,
            buttonReply: buttonReply,
            textBoxReply: textBoxReply,
            replyDelayMs: Int32(replyDelayMs)
        )
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: MessageRule) {
        self.name = base.name
        self.enabled = base.enabled
        self.order = Int(base.order)
        self.sender = base.sender
        self.senderMatch = OmnifilterMatchKind(base: base.senderMatch) ?? .substring
        self.senderCaseInsensitive = base.senderCaseInsensitive
        self.content = base.content
        self.contentMatch = OmnifilterMatchKind(base: base.contentMatch) ?? .substring
        self.contentCaseInsensitive = base.contentCaseInsensitive
        self.region = base.region
        self.ownerId = base.ownerId?.description ?? ""
        self.types = base.types.compactMap { OmnifilterSourceType(base: $0) }
        self.chatReplace = base.chatReplace
        self.buttonReply = base.buttonReply
        self.textBoxReply = base.textBoxReply
        self.replyDelayMs = Int(base.replyDelayMs)
    }

    init(
        name: String, enabled: Bool, order: Int,
        sender: String, senderMatch: OmnifilterMatchKind, senderCaseInsensitive: Bool,
        content: String, contentMatch: OmnifilterMatchKind, contentCaseInsensitive: Bool,
        region: String, ownerId: String, types: [OmnifilterSourceType],
        chatReplace: String, buttonReply: String, textBoxReply: String,
        replyDelayMs: Int
    ) {
        self.name = name
        self.enabled = enabled
        self.order = order
        self.sender = sender
        self.senderMatch = senderMatch
        self.senderCaseInsensitive = senderCaseInsensitive
        self.content = content
        self.contentMatch = contentMatch
        self.contentCaseInsensitive = contentCaseInsensitive
        self.region = region
        self.ownerId = ownerId
        self.types = types
        self.chatReplace = chatReplace
        self.buttonReply = buttonReply
        self.textBoxReply = textBoxReply
        self.replyDelayMs = replyDelayMs
    }
}

/// One named rule set — the Swift mirror of the base
/// `OmnifilterRuleSet`.
struct OmnifilterRuleSetValue: Codable, Equatable, Identifiable {
    var id: String { name }
    var name: String
    var rules: [OmnifilterRuleValue]

    /// Rules in user order (the list IS the priority order — first
    /// enabled rule in user order wins).
    var orderedRules: [OmnifilterRuleValue] {
        rules.sorted { $0.order < $1.order }
    }

    func toBase() -> OmnifilterRuleSet {
        OmnifilterRuleSet(name: name, rules: orderedRules.map { $0.toBase() })
    }

    init(base: OmnifilterRuleSet) {
        self.name = base.name
        self.rules = base.rules.map { OmnifilterRuleValue(base: $0) }
    }

    init(name: String, rules: [OmnifilterRuleValue]) {
        self.name = name
        self.rules = rules
    }
}

/// The Omnifilter settings: the Swift mirror of the base
/// `OmnifilterSettings` (LLSD header "linkpoint-omnifilter" v1).
struct OmnifilterPreferences: Codable, Equatable {
    static let defaultSetName = "Default"
    static let header = "linkpoint-omnifilter"
    static let version = 1

    var enabled: Bool
    var selectedRuleSet: String
    var ruleSets: [OmnifilterRuleSetValue]

    /// The viewer defaults — identical to `OmnifilterSettings.DEFAULT`.
    static let `default` = OmnifilterPreferences(
        enabled: false,
        selectedRuleSet: defaultSetName,
        ruleSets: [OmnifilterRuleSetValue(name: defaultSetName, rules: [])]
    )

    /// The selected set, or "Default" when the selection names nothing
    /// that exists.
    func selected() -> OmnifilterRuleSetValue {
        ruleSets.first { $0.name == selectedRuleSet }
            ?? ruleSets.first { $0.name == Self.defaultSetName }
            ?? OmnifilterRuleSetValue(name: Self.defaultSetName, rules: [])
    }

    /// The selected set's rules in user order.
    func selectedRules() -> [OmnifilterRuleValue] { selected().orderedRules }

    /// Adds a rule set (replaces one of the same name). "Default" is
    /// never lost.
    func withRuleSet(_ set: OmnifilterRuleSetValue) -> OmnifilterPreferences {
        var copy = self
        copy.ruleSets = ruleSets.filter { $0.name != set.name } + [set]
        return copy
    }

    /// Removes a rule set by name; "Default" cannot be removed and
    /// the call is a no-op for it.
    func withoutRuleSet(_ name: String) -> OmnifilterPreferences {
        guard name != Self.defaultSetName else { return self }
        var copy = self
        copy.ruleSets = ruleSets.filter { $0.name != name }
        if copy.selectedRuleSet == name { copy.selectedRuleSet = Self.defaultSetName }
        return copy
    }

    /// The base value to push with
    /// `ViewerSession.updateOmnifilterSettings`.
    func toBase() -> OmnifilterSettings {
        OmnifilterSettings(
            enabled: enabled,
            selectedRuleSet: selectedRuleSet,
            ruleSets: ruleSets.map { $0.toBase() }
        )
    }

    /// Read a base value back (e.g. after the core replaces its
    /// settings flow): the field mapping is one-to-one.
    init(base: OmnifilterSettings) {
        self.enabled = base.enabled
        self.selectedRuleSet = base.selectedRuleSet
        self.ruleSets = base.ruleSets.map { OmnifilterRuleSetValue(base: $0) }
    }

    init(enabled: Bool, selectedRuleSet: String, ruleSets: [OmnifilterRuleSetValue]) {
        self.enabled = enabled
        self.selectedRuleSet = selectedRuleSet
        // "Default" always exists (the core restores it on parse too).
        if !ruleSets.contains(where: { $0.name == Self.defaultSetName }) {
            self.ruleSets = [OmnifilterRuleSetValue(name: Self.defaultSetName, rules: [])] + ruleSets
        } else {
            self.ruleSets = ruleSets
        }
    }

    /// The settings as the core's LLSD v1 file text
    /// (`# linkpoint-omnifilter` — produced by the core's own
    /// `serialize()`), the interchange format if the user ever copies
    /// the settings to another shell. The shell's own store is the
    /// JSON below; this text is export/inspection only and is never
    /// parsed back on iOS.
    var coreFormatText: String {
        toBase().serialize()
    }

    // MARK: - Per-account persistence (UserDefaults)

    private static let prefsDomain = "omnifilter"

    /// One key per account: the grid key and the avatar name the
    /// bridge logged in with. No password or token ever lives here.
    /// Rule text may contain anything the user typed, including
    /// names — that is the file's content, not a secret, and it is
    /// never logged.
    static func prefsKey(gridKey: String, name: String) -> String {
        AccountUserDefaults.key(domain: prefsDomain, gridKey: gridKey, name: name)
    }

    /// Load the stored preferences for an account, or the viewer
    /// defaults when nothing was ever stored. A stored value with a
    /// corrupt shape fails safe to the defaults (OFF).
    static func load(gridKey: String, name: String, defaults: UserDefaults = .standard) -> OmnifilterPreferences {
        AccountUserDefaults.loadJSON(
            OmnifilterPreferences.self,
            domain: prefsDomain,
            gridKey: gridKey,
            name: name,
            defaultValue: .default,
            defaults: defaults
        )
    }

    /// Store these preferences for an account.
    func save(gridKey: String, name: String, defaults: UserDefaults = .standard) {
        AccountUserDefaults.saveJSON(
            self,
            domain: Self.prefsDomain,
            gridKey: gridKey,
            name: name,
            defaults: defaults
        )
    }
}

/// One row of the visible filter log — the Swift mirror of the base
/// `FilterLogEntry` (`timestampMs`, `ruleName`, `action`-sentence).
/// Every auto-reply and every drop is logged here for the shell to
/// show, so the filter's actions are inspectable, never silent. The
/// log is session-scoped (cleared on logout — the store holds rules,
/// never the log) and capped at 200 rows, newest last. A dropped line
/// appears in the log even though it never reaches chat history — the
/// log is the audit trail for drops; a replaced line's original text
/// is NOT logged (the log proves the rule fired, it is not a second
/// copy of chat).
struct FilterLogEntryRow: Identifiable {
    var id: Int64 { timestampMs }
    var timestampMs: Int64
    var ruleName: String
    var action: String

    /// Local time, `HH:mm:ss`.
    var timeText: String {
        let date = Date(timeIntervalSince1970: TimeInterval(timestampMs) / 1000.0)
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    /// The rule's name (or "Untitled rule").
    var displayRuleName: String { ruleName.isEmpty ? "Untitled rule" : ruleName }

    init(base: FilterLogEntry) {
        self.timestampMs = base.timestampMs
        self.ruleName = base.ruleName
        self.action = base.action
    }

    init(timestampMs: Int64, ruleName: String, action: String) {
        self.timestampMs = timestampMs
        self.ruleName = ruleName
        self.action = action
    }
}
