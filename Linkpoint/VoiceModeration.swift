// Linkpoint for iOS — parcel/group voice moderation (U-62, mirror cycle 18).
//
// The pure-Swift mirror of linkpoint-base `voice/VoiceModeration.kt`,
// `voice/VoiceProcessingSettings.kt` and `voice/TrustRank.kt` (base
// remote main 17c9be78, CORE LANDED — see docs/VOICE-MODERATION-IOS.md
// for the full pin table). This file is the pure-Swift mirror (the
// models, the predicate, the settings format, the rank rules); only
// `VoiceProcessingSettingsValue.toBase()` touches the framework, in
// the AnimeshPreferences pattern (the constructor takes every
// parameter explicitly — Kotlin default arguments do not cross into
// Swift; Kotlin Int maps to Swift Int32). The live values come
// from the core, not from here — `ViewerSession.moderationContext()`,
// `VoiceController.participants`, `ViewerSession.trustRankFor` and the
// `voiceProcessingSettings` StateFlow are read by `SessionBridge`
// (`refreshModerationContext` / `refreshVoiceParticipants` /
// `refreshVoiceProcessingSettings`); the models below are the
// parity mirror (and the test-vector target), not a second core.
//
// What this file does NOT do:
// - No moderation logic of its own: the shell reads the core's
//   context, issues the four verbs, and renders the flows. The
//   `isNearbyChatModerator` transliteration exists so the gate chain
//   can be vector-verified in Swift and so the first-Xcode-build
//   pass can compare the shell's decision against the core's
//   `VoiceModeration.isNearbyChatModerator` on the same context —
//   the core's answer is the authority, and any disagreement is a
//   bug to report, not a shell override.
// - No engine APM: the voice-processing settings are the three
//   stored values the core applies at join and on update; the APM
//   itself is the engine's (U-32's half — Apple VoiceProcessingIO).
//   The settings UI must not promise per-knob control the engine
//   cannot deliver (F355.7).
// - No trust-rank gating: the rank is a display badge + local
//   defaults, never moderation power (F355.8). Nothing in this file
//   gates a menu item or a verb on a rank.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the bridge pins the generated spellings
// for `VoiceModeration.shared.isNearbyChatModerator(ctx:)`,
// `VoiceController.moderateMute/Unmute/MuteAll/UnmuteAll`,
// `ViewerSession.trustRankFor` and the `TrustRank.label` read
// against the built framework; this file itself needs no framework
// and is the part that can be checked here (brace/paren scan +
// the doc's test vectors).

import Foundation

// TODO(first-Xcode-build): confirm the framework module name
// against the linkpoint-base XCFramework produced from
// iosArm64 / iosSimulatorArm64 (see SessionBridge.swift).
#if canImport(linkpoint_base)
    import linkpoint_base
#endif

// MARK: - Operands (VoiceModeration.Operand, :55-59)

/// The four moderation operands, exactly as the viewer POSTs them
/// (`VoiceModeration.Operand.wire`). The `_all` forms omit
/// `agent_id` — see `VoiceSignaling.moderate`.
enum VoiceModerationOperand: String, CaseIterable {
    case mute = "mute"
    case unmute = "unmute"
    case muteAll = "mute_all"
    case unmuteAll = "unmute_all"

    /// The wire string the cap POST carries.
    var wire: String { rawValue }

    /// Whether this operand addresses one participant (`agent_id`
    /// present) or the whole parcel (`agent_id` omitted).
    var isAll: Bool {
        switch self {
        case .muteAll, .unmuteAll: return true
        case .mute, .unmute: return false
        }
    }
}

// MARK: - Flags and powers (VoiceModeration.kt:44-53)

/// Parcel flags and group powers, verbatim from the viewer
/// (`llparcelflags.h:62-63`, `roles_constants.h:146` @ cf586871).
enum VoiceModerationFlags {
    /// `PF_ALLOW_VOICE_CHAT` — residents may use voice on the parcel.
    static let allowVoiceChat: UInt32 = ParcelFlags.allowVoiceChat
    /// `PF_USE_ESTATE_VOICE_CHAN` — the parcel uses the estate
    /// (region) voice channel, not its own.
    static let useEstateVoiceChan: UInt32 = ParcelFlags.useEstateVoiceChan
    /// `GP_SESSION_MODERATOR` — "Can mute people's session" (the
    /// 2008 'Moderate Group Chat' ability); in GP_DEFAULT_OFFICER.
    static let sessionModerator: Int64 = 1 << 37
}

// MARK: - Parcel view (VoiceModeration.ParcelView, :95-120)

/// The parcel as the eligibility check sees it — the Swift mirror
/// of `VoiceModeration.ParcelView`. `nil` parcel means no
/// ParcelProperties has arrived yet: the check has no input, so it
/// must not guess (the viewer falls through to the estate branch).
struct ModerationParcelView: Equatable {
    let localId: Int
    let ownerId: String?
    let groupId: String?
    let isGroupOwned: Bool
    /// `!flags.has(PF_USE_ESTATE_VOICE_CHAN)` — the parcel has its
    /// own voice channel.
    let voiceRestricted: Bool
    /// `flags.has(PF_ALLOW_VOICE_CHAT)`.
    let allowsVoice: Bool

    /// The `ParcelView.from` derivation (`VoiceModeration.kt:105-115`):
    /// nil flags → nil view. `ownerId` / `groupId` are canonical
    /// UUID strings, or nil when the parcel carries none.
    static func from(
        parcelFlags: UInt32?,
        localId: Int,
        ownerId: String?,
        groupId: String?,
        isGroupOwned: Bool
    ) -> ModerationParcelView? {
        guard let flags = parcelFlags else { return nil }
        return ModerationParcelView(
            localId: localId,
            ownerId: ownerId,
            groupId: groupId,
            isGroupOwned: isGroupOwned,
            voiceRestricted: flags & VoiceModerationFlags.useEstateVoiceChan == 0,
            allowsVoice: flags & VoiceModerationFlags.allowVoiceChat != 0
        )
    }

    static func from(
        parcelFlags: Int?,
        localId: Int,
        ownerId: String?,
        groupId: String?,
        isGroupOwned: Bool
    ) -> ModerationParcelView? {
        guard let flags = parcelFlags else { return nil }
        return from(
            parcelFlags: ParcelFlags.fromRawInt64(Int64(flags)),
            localId: localId,
            ownerId: ownerId,
            groupId: groupId,
            isGroupOwned: isGroupOwned
        )
    }
}

// MARK: - Eligibility context (VoiceModeration.Context, :122-143)

/// Everything `isNearbyChatModerator` reads — the Swift mirror of
/// `VoiceModeration.Context`. The live context comes from the core
/// (`ViewerSession.moderationContext()`); this struct carries the
/// same fields so the predicate can be vector-verified in Swift.
/// `hasGroupPower` answers our powers in a group, by group id —
/// the session reads them from its own group list (the bridge never
/// constructs this from Swift; it passes the core's context to the
/// core's predicate and uses this mirror for the vectors).
struct ModerationContext {
    /// SimulatorFeatures answered WebRTC (the `VoiceAvailability.WebRtc` gate).
    let regionWebRtcEnabled: Bool
    /// The joined channel is the spatial (proximal) one — session id
    /// null, i.e. not a group / ad-hoc call.
    let isSpatialChannel: Bool
    /// The voice session is CONNECTED.
    let voiceConnected: Bool
    /// The current parcel, or nil when no ParcelProperties has arrived yet.
    let parcel: ModerationParcelView?
    /// Godlike — always false in this core (O62.1: no wire source).
    let isGodlike: Bool
    /// From the RegionHandshake `IsEstateManager` flag.
    let isEstateManager: Bool
    /// From the RegionHandshake `SimOwner` field (the region owner's id).
    let regionOwnerId: String?
    let localAgentId: String
    /// Our powers in a group, by group id.
    let hasGroupPower: (String, Int64) -> Bool
}

/// Whether the local user may moderate nearby (spatial) voice right
/// now — the viewer's `isNearbyChatModerator()` in core terms
/// (`llnearbyvoicemoderation.cpp:197-224` @ cf586871), transliterated
/// from `VoiceModeration.isNearbyChatModerator` (`:128-138`): WebRTC
/// region, spatial channel, voice connected, parcel allows voice;
/// then restricted parcels go to the parcel owner, everything else
/// to the estate. With no parcel known yet the viewer falls through
/// to the estate branch, so this does the same.
func isNearbyChatModerator(_ ctx: ModerationContext) -> Bool {
    if !ctx.regionWebRtcEnabled { return false }
    if !ctx.isSpatialChannel { return false }
    if !ctx.voiceConnected { return false }
    guard let parcel = ctx.parcel else { return canManageEstate(ctx) }
    if !parcel.allowsVoice { return false }
    if parcel.voiceRestricted { return isParcelOwnedByAgent(parcel, ctx) }
    return canManageEstate(ctx)
}

/// `LLViewerParcelMgr::canManageEstate` (`llviewerregion.cpp:942-947`
/// @ cf586871): godlike, estate manager, or the region owner.
func canManageEstate(_ ctx: ModerationContext) -> Bool {
    ctx.isGodlike || ctx.isEstateManager ||
        (ctx.regionOwnerId != nil && ctx.regionOwnerId == ctx.localAgentId)
}

/// `LLViewerParcelMgr::isParcelOwnedByAgent`
/// (`llviewerparcelmgr.cpp:2638-2669` @ cf586871): godlike, then the
/// parcel owner, then — for group-owned parcels, where the owner id
/// IS the group id — the `GP_SESSION_MODERATOR` power in that group.
/// Public land (no owner) is false for everyone but gods.
func isParcelOwnedByAgent(_ parcel: ModerationParcelView, _ ctx: ModerationContext) -> Bool {
    if ctx.isGodlike { return true }
    guard let owner = parcel.ownerId else { return false }
    if owner == ctx.localAgentId { return true }
    if owner == "00000000-0000-0000-0000-000000000000" { return false }
    return ctx.hasGroupPower(owner, VoiceModerationFlags.sessionModerator)
}

// MARK: - Voice participants (VoiceTypes.VoiceParticipant, :118-127)

/// One participant of the current voice channel, as the SwiftUI
/// layer sees it. The base `VoiceParticipant` stays behind the
/// bridge; the view consumes this shape and never touches `Uuid`
/// directly. `displayName` is the names-cache name when known, else
/// the short-UUID fallback (first 8 of the canonical id) — the view
/// never invents a name.
struct VoiceParticipantRow: Identifiable {
    /// The participant's full id (canonical UUID string).
    let id: String
    /// Display name, or the short-UUID fallback.
    let displayName: String
    /// UI level in [0,1] on the official viewer's meter curve.
    let level: Float
    /// Whether the participant is speaking now.
    let speaking: Bool
    /// "A moderator (or the local user, via the same frame) muted
    /// this participant" — shown WITHOUT attribution (K3): the row
    /// shows "muted", never "muted by a moderator" or "muted by you".
    let muted: Bool

    /// Localized participant state for the row badge and VoiceOver:
    /// muted wins over speaking, otherwise silent (Android
    /// ParticipantMixerRow precedence, 9d549ec1). Never attributes
    /// the mute to a moderator or to the local user (K3).
    var participantStateKey: AppLocalization.CoreKey {
        if muted {
            return .voiceBadgeMuted
        }
        return speaking ? .voiceBadgeSpeaking : .voiceBadgeSilent
    }

    /// The level as a whole percent for the meter readout.
    var levelPercent: Int { Int((level * 100).rounded()) }
}

// MARK: - Trust ranks (TrustRank.kt)

/// The client-side trust rank — the Swift mirror of core
/// `TrustRank`. VRChat's ladder as a display badge + local
/// defaults, from data the client actually has. The thresholds are
/// LINKPOINT-CHOSEN heuristics, labelled as such — VRChat's inner
/// workings are intentionally hidden, so no threshold here is
/// VRChat's. The rank gates nothing server-side and confers no
/// moderation power; the menu never presents a rank as authority.
enum TrustRankValue: String, CaseIterable {
    case visitor = "Visitor"
    case newUser = "New User"
    case user = "User"
    case knownUser = "Known User"
    case trustedUser = "Trusted User"
    case nuisance = "Nuisance"

    /// The nameplate badge text (`TrustRank.label`).
    var label: String { rawValue }

    /// Map a core `TrustRank.label` string back to the Swift rank.
    /// Unknown labels fall to `.visitor` — an unknown rank must
    /// never be presented as trusted.
    static func fromLabel(_ label: String) -> TrustRankValue {
        TrustRankValue(rawValue: label) ?? .visitor
    }

    /// Days of account age below which an avatar is brand-new.
    static let newUserDays: Int64 = 7
    /// Days of account age below which an avatar is still new.
    static let userDays: Int64 = 30
    /// Days of account age at which an avatar is known.
    static let knownUserDays: Int64 = 180
    /// Days of account age at which an avatar may be trusted (with
    /// a friend or a shared group — see `forAvatar`).
    static let trustedUserDays: Int64 = 365
    /// Participants at or above this count make a parcel "crowded"
    /// for the visitor default-mute.
    static let crowdThreshold: Int = 10

    /// The rank for one avatar, from client-side inputs only
    /// (`TrustRank.forAvatar`, :66-85). `ageDays` is nil when the
    /// account age is unknown (no profile fetched yet) — unknown
    /// age never promotes above Visitor on its own. A friend is at
    /// least a User; Trusted User needs a year of age AND a friend
    /// or a shared group. Locally blocked or muted (our own mute
    /// list) is always Nuisance.
    static func forAvatar(
        ageDays: Int64?,
        isFriend: Bool,
        sharedGroupCount: Int,
        locallyBlockedOrMuted: Bool
    ) -> TrustRankValue {
        if locallyBlockedOrMuted { return .nuisance }
        let base: TrustRankValue
        if ageDays == nil {
            base = .visitor
        } else if ageDays! < newUserDays {
            base = .visitor
        } else if ageDays! < userDays {
            base = .newUser
        } else if ageDays! < knownUserDays {
            base = .user
        } else if ageDays! < trustedUserDays {
            base = .knownUser
        } else if isFriend || sharedGroupCount > 0 {
            base = .trustedUser
        } else {
            base = .knownUser
        }
        if !isFriend { return base }
        // A friend is at least a User, whatever their age.
        if base == .visitor || base == .newUser { return .user }
        return base
    }

    /// Whether the local client should mute this participant by
    /// default (a local mute-list action, applied by the shell via
    /// `setPeerMuted`): always for Nuisance; for a brand-new
    /// stranger only in a crowded parcel. Everything else is left
    /// alone — the rank is a badge, not a ban.
    static func suggestLocalMute(rank: TrustRankValue, participantCount: Int) -> Bool {
        rank == .nuisance || (rank == .visitor && participantCount >= crowdThreshold)
    }
}

// MARK: - Voice-processing settings (VoiceProcessingSettings.kt)

/// The three voice-processing settings — the Swift mirror of core
/// `VoiceProcessingSettings`. The model is the official viewer's,
/// pinned from `llwebrtc.cpp:579-612` @ cf586871 and the viewer
/// `settings.xml` defaults. No DSP lives here; the engine applies
/// these where its platform allows (Apple VoiceProcessingIO is
/// U-32's half).
struct VoiceProcessingSettingsValue: Equatable {
    /// Echo cancellation on (viewer `VoiceEchoCancellation`, default 1).
    var echoCancellation: Bool
    /// Automatic gain control on (viewer `VoiceAutomaticGainControl`, default 1).
    var automaticGainControl: Bool
    /// Noise suppression level, 0..4: None 0 / Low 1 / Moderate 2 /
    /// High 3 / VeryHigh 4 (viewer `VoiceNoiseSuppressionLevel`,
    /// default 4). Out-of-range values clamp on parse.
    var noiseSuppressionLevel: Int

    static let nsNone = 0
    static let nsLow = 1
    static let nsModerate = 2
    static let nsHigh = 3
    static let nsVeryHigh = 4

    /// The viewer defaults (1/1/4 = VeryHigh).
    static let `default` = VoiceProcessingSettingsValue(
        echoCancellation: true,
        automaticGainControl: true,
        noiseSuppressionLevel: nsVeryHigh
    )

    /// The level's display name, in the viewer's words.
    var noiseSuppressionName: String {
        switch noiseSuppressionLevel {
        case 0: return "None"
        case 1: return "Low"
        case 2: return "Moderate"
        case 3: return "High"
        default: return "Very High"
        }
    }

    /// Clamp the noise level into 0..4.
    func clamped() -> VoiceProcessingSettingsValue {
        VoiceProcessingSettingsValue(
            echoCancellation: echoCancellation,
            automaticGainControl: automaticGainControl,
            noiseSuppressionLevel: min(max(noiseSuppressionLevel, Self.nsNone), Self.nsVeryHigh)
        )
    }

    init(echoCancellation: Bool, automaticGainControl: Bool, noiseSuppressionLevel: Int) {
        self.echoCancellation = echoCancellation
        self.automaticGainControl = automaticGainControl
        self.noiseSuppressionLevel = noiseSuppressionLevel
    }

    #if canImport(linkpoint_base)
        /// Convert to the core model for `updateVoiceProcessingSettings`.
        /// All three values are passed explicitly — Kotlin data-class
        /// default arguments do not cross into Swift.
        /// TODO(first-Xcode-build): pin the generated constructor
        /// parameter labels against the built framework.
        func toBase() -> VoiceProcessingSettings {
            VoiceProcessingSettings(
                echoCancellation: echoCancellation,
                automaticGainControl: automaticGainControl,
                noiseSuppressionLevel: Int32(noiseSuppressionLevel)
            )
        }
    #endif

    /// Serializes to the shell's per-account file format — the
    /// core's `# linkpoint-voice-processing-settings v1` text
    /// (`VoiceProcessingSettings.serialize()`), byte-identical by
    /// construction (verified by the round-trip vectors).
    func serialize() -> String {
        "# linkpoint-voice-processing-settings v1\n" +
            "echo_cancellation=\(echoCancellation)\n" +
            "automatic_gain_control=\(automaticGainControl)\n" +
            "noise_suppression_level=\(noiseSuppressionLevel)\n"
    }

    /// Parses the per-account file format (`VoiceProcessingSettings.parse()`).
    /// Tolerant by design: blank lines, `#` comments and unknown
    /// keys are ignored; a missing or unparseable value fails safe
    /// to its default, and a noise level outside 0..4 clamps into
    /// range — a bad file can never silently disable processing.
    static func parse(_ text: String) -> VoiceProcessingSettingsValue {
        var echo = Self.default.echoCancellation
        var agc = Self.default.automaticGainControl
        var ns = Self.default.noiseSuppressionLevel
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            switch key {
            case "echo_cancellation":
                if let parsed = parseBool(value) { echo = parsed }
            case "automatic_gain_control":
                if let parsed = parseBool(value) { agc = parsed }
            case "noise_suppression_level":
                if let parsed = Int(value) {
                    ns = min(max(parsed, nsNone), nsVeryHigh)
                }
            default:
                continue
            }
        }
        return VoiceProcessingSettingsValue(
            echoCancellation: echo, automaticGainControl: agc, noiseSuppressionLevel: ns
        )
    }

    /// "true"/"1" → true, "false"/"0" → false, anything else → nil
    /// (keep the default).
    private static func parseBool(_ value: String) -> Bool? {
        switch value.lowercased() {
        case "true", "1": return true
        case "false", "0": return false
        default: return nil
        }
    }
}

// MARK: - Status lines (voice-moderation-menu-spec §5.3, D-VMM-7)

/// The status line for one moderation action (D-VMM-7 — every
/// action reports, never silently). The row tag updates when the
/// `"m"` echo arrives — not before; the line is the invocation
/// report, never a confirmation of effect.
enum VoiceModerationStatus {
    /// `Muted <name>'s voice.` / `Unmuted <name>'s voice.` /
    /// `Muted all voices on this parcel.` /
    /// `Unmuted all voices on this parcel.`
    static func success(operand: VoiceModerationOperand, displayName: String) -> String {
        switch operand {
        case .mute: return "Muted \(displayName)'s voice."
        case .unmute: return "Unmuted \(displayName)'s voice."
        case .muteAll: return "Muted all voices on this parcel."
        case .unmuteAll: return "Unmuted all voices on this parcel."
        }
    }

    /// The verb returned false with no POST (fail-closed, no throw):
    /// the region never granted the cap — the honest case on
    /// OpenSim (no moderation cap, no voice service) and on any
    /// grid that withholds it. The menu stays shown (the predicate
    /// does not read the cap) and the action reports its failure.
    ///
    /// HONEST CONFLATION: the core returns false both when the cap
    /// was never granted AND when the POST itself failed, with no
    /// signal telling the two apart — so this line covers both
    /// false causes. The POST-failure distinction
    /// (`Voice moderation request failed.`) is a core follow-up,
    /// not a shell guess.
    static let unavailable = "Voice moderation is not available in this region."
}

// MARK: - Self-moderator-mute banner (VoiceEvent.SelfModeratorMuted)

/// The shell side of the self-mute event (`VoiceEvent.SelfModeratorMuted`,
/// `VoiceTypes.kt:146`): a moderator muted / unmuted the LOCAL user
/// on the spatial channel. The core already cut the microphone on
/// mute; it never re-enables it on unmute — the user presses
/// push-to-talk again, exactly as the viewer behaves. The shell
/// NEVER re-enables the mic on unmute: it would speak for a user
/// who never agreed to speak. The notification carries NO moderator
/// name until O-B8.12-7 is answered (the event carries only the
/// bool) — never a guessed one.
enum SelfModeratorMuteBanner {
    /// The banner line for the muted half (the viewer's
    /// `NearbyVoiceMutedByModerator` notification, proximal channel
    /// only — the exact display string comes from the viewer's
    /// `notifications.xml` at implementation time, G2; this line
    /// is Linkpoint's, not the viewer's).
    static let muted = "A moderator muted your voice. Your microphone is off — press push-to-talk again to speak."
    /// The banner line for the unmuted half (the viewer's
    /// `NearbyVoiceUnmutedByModerator` notification). The microphone
    /// stays off until the user presses push-to-talk again.
    static let unmuted = "A moderator unmuted your voice. Your microphone stays off until you press push-to-talk again."

    static func line(muted: Bool) -> String {
        muted ? SelfModeratorMuteBanner.muted : SelfModeratorMuteBanner.unmuted
    }
}
