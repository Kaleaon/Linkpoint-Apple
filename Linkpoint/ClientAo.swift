import Foundation

// MARK: - Client-side Animation Overrider (D261) — iOS shell side

//
// The Android half (Linkpoint-Android remote main `d7557524`,
// feature commit `a60b1d1c`, shipped v2.0.0.106 "Linkpoint
// 2.0.4"): `core/tools/PresenceAndAo.kt` (blob
// `983ef37b…`, 455 lines) — `AoSlot` / `AoAnimEntry` /
// `AoSet` / `AoProfile` / `AoLocomotionState` /
// `AoRuntimeState` / `ClientAoController` / `AoCodec` — plus
// `ui/WorldAoDrawer.kt` (blob `23e1cdb2…`, 507 lines) for
// the drawer UI. This file mirrors the MODEL half in Swift
// and owns only the iOS half: the 24 slots, the named
// multi-sets, the pure evaluate() state machine, and the
// AoCodec line-record format. The store lives in
// `ClientAoStore.swift`; the session adapter in
// `ClientAoSessionAdapter.swift`; the settings sheet in
// `ClientAoSettings.swift`.
//
// The macOS leg of this same cycle (linkpoint-mac remote
// `1c5cac4b`, leg `5322db51` fill, record
// `docs/MIRROR-CYCLE-339.md`, `MacClientAo*.swift`) made
// the fork call this leg follows: fork (b) — a VERBATIM
// port of Android's `ClientAoController`, shell-side,
// SEPARATE from the base U-52 animation-override engine
// (D-D261-7). The decisions D-D261-1…7 in that record are
// mirrored here, adapted to iOS (see the per-decision
// notes below); the controller, codec, slot set, and
// fallback chain are transcribed line-for-line from the
// Kotlin, not re-derived from the macOS Swift.
//
// THIS IS NOT THE U-52 ANIMATION OVERRIDE. iOS already
// cites the core's built-in AO (`Poser.swift` cites
// `BuiltInAnimations`, `AnimationOverride.kt:101-117`,
// and `CmdLinePreferences.swift` has the `cao` command)
// but has NO U-52 adapter or pane — only citations.
// The D261 client-side AO is a SEPARATE, simpler
// overrider the Android trunk landed in a60b1d1c: 24
// locomotion slots, named sets, AoCodec line records,
// folder `ClientAo/`, sheet "Animation Overrider". The
// two AOs share nothing: different folders, different
// formats (line records vs the core's LLSD-XML sets),
// different type names (`ClientAo*` vs the core's
// `AnimationOverride` / `AoEngine`). Do not merge them;
// a resident may run either. This leg is iOS's FIRST AO
// surface.
//
// Deltas vs the s509 D261 port spec (see the macOS
// record, D-D261-*), all verified from the landed trunk
// code, not from the spec:
// - Shape: a drawer (`WorldAoDrawer`, `ActiveWorldTool.AO`,
//   toolbar chip "AO · <slot>"), NOT a layout-registry
//   floating panel. iOS has no Settings-window tabs and no
//   toolbar chip: the entry point is a SwiftUI sheet
//   (`ClientAoSettingsView`) presented from the connected
//   view's settings buttons, following the
//   `WorldInputSettingsView` sheet pattern
//   (`LinkpointApp.swift:516`).
// - Slots: 24 (mirror c829). The trunk later grew from
//   13 to 24 (FLY_SLOW, PRE_JUMP, FALL, LAND, SOFT_LAND,
//   CROUCH_WALK, SWIM_*, TYPING); this file now keeps the
//   trunk's 24 verbatim, in trunk order.
// - Sets: named multi-sets, default "Default AO" with
//   EMPTY slots (the user assigns animations from their
//   own inventory); NO ZHAO defaults. Stand-cycle (5–180 s
//   in the UI; 5–600 s in the codec) + shuffle + override-
//   sits are landed extras with no design counterpart.
// - Enabled default OFF (`AoProfile.enabled = false`),
//   not on.
// - Notify: NOT done — no `ViewerNotice.Info` on the
//   trunk; play feedback is inline ("Playing now" in the
//   row, live subtitle). iOS does the same inline
//   feedback in its sheet; no notice is invented.
// - Live apply: DONE on the trunk — `evaluate()` returns
//   minimal `(assetId, start)` diffs and `ViewerHost`
//   calls `session.sendAnimations(updates)`. See the
//   adapter for the iOS send path (D-D261-6): the proven
//   `SessionBridge.startAnimation` / `stopAnimation` pair.
// - Attachment link: NOT done — no ZHAO AO HUD tint.
// - State ownership: app-held + PERSISTED per account
//   (`Prefs.loadAoProfile` / `saveAoProfile` on Android,
//   AoCodec line records), not session-scoped.
//
// iOS parameters: touch-first single-window UI, SwiftUI
// sheets instead of a Settings window, no menu bar, the
// app sandbox's Application Support container (see
// `ClientAoStore.swift`). No iOS code is copied from the
// macOS leg: macOS has a menu bar, a Settings window, and
// `~/Library/Application Support` in its desktop shape.
// Nothing in this file touches the framework, so it
// compiles without it; the adapter is the only file that
// needs the bridge. No Xcode compile on this VM — Apple
// proof pending.

// MARK: - Slots (trunk verbatim — 24)

/// Avatar locomotion slots supported by the trunk's
/// built-in client-side Animation Overrider (AO).
/// `AoSlot` in `PresenceAndAo.kt`, labels verbatim.
/// Order and labels are the trunk's. A profile file
/// naming an unknown slot decodes with those lines
/// skipped (the codec's `fromKey` returns nil for
/// unknown slots, same as the trunk).
enum ClientAoSlot: String, CaseIterable, Hashable {
    case stand = "STAND"
    case walk = "WALK"
    case run = "RUN"
    case fly = "FLY"
    case flySlow = "FLY_SLOW"
    case hover = "HOVER"
    case flyUp = "FLY_UP"
    case flyDown = "FLY_DOWN"
    case sit = "SIT"
    case groundSit = "GROUND_SIT"
    case preJump = "PRE_JUMP"
    case jump = "JUMP"
    case fall = "FALL"
    case land = "LAND"
    case softLand = "SOFT_LAND"
    case crouch = "CROUCH"
    case crouchWalk = "CROUCH_WALK"
    case turnLeft = "TURN_LEFT"
    case turnRight = "TURN_RIGHT"
    case swimIdle = "SWIM_IDLE"
    case swimForward = "SWIM_FORWARD"
    case swimUp = "SWIM_UP"
    case swimDown = "SWIM_DOWN"
    case typing = "TYPING"

    /// The long label (`AoSlot.label`).
    var label: String {
        switch self {
        case .stand: return "Standing"
        case .walk: return "Walking"
        case .run: return "Running"
        case .fly: return "Flying"
        case .flySlow: return "Flying Slow"
        case .hover: return "Hovering"
        case .flyUp: return "Flying Up"
        case .flyDown: return "Flying Down"
        case .sit: return "Sitting"
        case .groundSit: return "Ground Sit"
        case .preJump: return "Pre-Jumping"
        case .jump: return "Jumping"
        case .fall: return "Falling"
        case .land: return "Landing"
        case .softLand: return "Soft Landing"
        case .crouch: return "Crouching"
        case .crouchWalk: return "Crouch Walking"
        case .turnLeft: return "Turning Left"
        case .turnRight: return "Turning Right"
        case .swimIdle: return "Floating"
        case .swimForward: return "Swimming Forward"
        case .swimUp: return "Swimming Up"
        case .swimDown: return "Swimming Down"
        case .typing: return "Typing"
        }
    }

    /// The short label (`AoSlot.shortLabel`).
    var shortLabel: String {
        switch self {
        case .stand: return "Stand"
        case .walk: return "Walk"
        case .run: return "Run"
        case .fly: return "Fly"
        case .flySlow: return "Fly Slow"
        case .hover: return "Hover"
        case .flyUp: return "Fly Up"
        case .flyDown: return "Fly Down"
        case .sit: return "Sit"
        case .groundSit: return "Ground Sit"
        case .preJump: return "Pre-Jump"
        case .jump: return "Jump"
        case .fall: return "Fall"
        case .land: return "Land"
        case .softLand: return "Soft Land"
        case .crouch: return "Crouch"
        case .crouchWalk: return "Crouch Walk"
        case .turnLeft: return "Turn L"
        case .turnRight: return "Turn R"
        case .swimIdle: return "Float"
        case .swimForward: return "Swim Fwd"
        case .swimUp: return "Swim Up"
        case .swimDown: return "Swim Down"
        case .typing: return "Typing"
        }
    }

    /// Case-insensitive key lookup (`AoSlot.fromKey`):
    /// trims, matches the enum name, unknown → nil.
    static func fromKey(_ raw: String?) -> ClientAoSlot? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        return allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame }
    }
}

// MARK: - Sets + profile

/// Single animation assigned to a slot (`AoAnimEntry`).
/// `itemId` is the inventory item; `assetId` is the
/// animation asset that actually plays. When an entry is
/// added by UUID (the sheet's text-field path, no
/// inventory item in hand) `itemId == assetId` — the
/// controller only ever plays `assetId`.
struct ClientAoAnimEntry: Equatable {
    var itemId: UUID
    var assetId: UUID
    var name: String
}

/// Per-slot cycling configuration inside a set
/// (`AoSlotConfig`, Android 88a4220f): cycle on/off,
/// shuffle, and interval clamped 5-600 s on read/write.
struct ClientAoSlotConfig: Equatable {
    var cycleEnabled: Bool = false
    var randomize: Bool = false
    var cycleSeconds: Int = ClientAoSlotConfig.defaultCycleSeconds

    static let defaultCycleSeconds = 30
    static let minCycleSeconds = 5
    static let maxCycleSeconds = 600

    var clamped: ClientAoSlotConfig {
        var next = self
        next.cycleSeconds = max(
            Self.minCycleSeconds,
            min(Self.maxCycleSeconds, cycleSeconds)
        )
        return next
    }
}

/// Sit override policy for object/furniture sits
/// (`AoSitOverrideMode`, Android 88a4220f).
enum ClientAoSitOverrideMode: String, Equatable {
    /// Yield to all furniture sits.
    case off = "OFF"
    /// Smart Sit: yield when a foreign in-world script
    /// animates the avatar; otherwise play AO Sit.
    case smart = "SMART"
    /// Always play AO Sit animations when seated.
    case always = "ALWAYS"

    /// Case-insensitive key lookup (`fromKey`): trims,
    /// unknown -> nil.
    static func fromKey(_ raw: String?) -> ClientAoSitOverrideMode? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces),
              !raw.isEmpty
        else { return nil }
        return allCases.first {
            $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame
        }
    }
}

extension ClientAoSitOverrideMode: CaseIterable {}

/// Named collection of locomotion overrides (`AoSet`).
/// `id` is a UUID string (lowercase, the trunk's
/// `UUID.randomUUID().toString()` shape); `name` is the
/// display name. `standCycleSeconds` is the stand-cycle
/// interval (UI 5–180 s; codec 5–600 s — see
/// `ClientAoCodec`).
struct ClientAoSet: Equatable {
    var id: String
    var name: String
    var slots: [ClientAoSlot: [ClientAoAnimEntry]]
    var standCycleSeconds: Int
    var randomizeStands: Bool
    var overrideSits: Bool
    /// Yield to a worn scripted HUD AO (`yieldToHudAo`;
    /// controller yields when a HUD conflict is reported).
    var yieldToHudAo: Bool
    /// Pause Stand overrides in Mouselook
    /// (`mouselookStandDisable`; controller pauses Stand).
    var mouselookStandDisable: Bool
    /// Explicit sit policy; nil derives from `overrideSits`
    /// (legacy sets, `resolvedSitOverrideMode`).
    var sitOverrideMode: ClientAoSitOverrideMode?
    /// Explicit per-slot cycling configs (`slotConfigs`).
    var slotConfigs: [ClientAoSlot: ClientAoSlotConfig]

    init(
        id: String = UUID().uuidString.lowercased(),
        name: String = "Default AO",
        slots: [ClientAoSlot: [ClientAoAnimEntry]] = [:],
        standCycleSeconds: Int = ClientAoSlotConfig.defaultCycleSeconds,
        randomizeStands: Bool = false,
        overrideSits: Bool = false,
        yieldToHudAo: Bool = false,
        mouselookStandDisable: Bool = false,
        sitOverrideMode: ClientAoSitOverrideMode? = nil,
        slotConfigs: [ClientAoSlot: ClientAoSlotConfig] = [:]
    ) {
        self.id = id
        self.name = name
        self.slots = slots
        self.standCycleSeconds = standCycleSeconds
        self.randomizeStands = randomizeStands
        self.overrideSits = overrideSits
        self.yieldToHudAo = yieldToHudAo
        self.mouselookStandDisable = mouselookStandDisable
        self.sitOverrideMode = sitOverrideMode
        self.slotConfigs = slotConfigs
    }

    /// Resolved sit policy (`resolvedSitOverrideMode`):
    /// explicit mode wins, else legacy `overrideSits`
    /// maps to always/off.
    func resolvedSitOverrideMode() -> ClientAoSitOverrideMode {
        sitOverrideMode ?? (overrideSits ? .always : .off)
    }

    /// Effective cycling config for a slot
    /// (`slotConfigFor`): explicit config clamped; STAND
    /// without one derives cycle-on from the legacy
    /// stand fields; other slots default cycle-off.
    func slotConfigFor(_ slot: ClientAoSlot) -> ClientAoSlotConfig {
        if let explicit = slotConfigs[slot] {
            return explicit.clamped
        }
        if slot == .stand {
            return ClientAoSlotConfig(
                cycleEnabled: true,
                randomize: randomizeStands,
                cycleSeconds: max(
                    ClientAoSlotConfig.minCycleSeconds,
                    min(
                        ClientAoSlotConfig.maxCycleSeconds,
                        standCycleSeconds
                    )
                )
            )
        }
        return ClientAoSlotConfig()
    }

    /// Store a slot config (`withSlotConfig`); STAND also
    /// mirrors interval/shuffle into the legacy fields.
    func withSlotConfig(
        slot: ClientAoSlot,
        config: ClientAoSlotConfig
    ) -> ClientAoSet {
        let normalized = config.clamped
        var next = self
        next.slotConfigs[slot] = normalized
        if slot == .stand {
            next.standCycleSeconds = normalized.cycleSeconds
            next.randomizeStands = normalized.randomize
        }
        return next
    }

    /// Set the sit policy (`withSitOverrideMode`), keeping
    /// the legacy flag in sync (always only).
    func withSitOverrideMode(
        _ mode: ClientAoSitOverrideMode
    ) -> ClientAoSet {
        var next = self
        next.overrideSits = mode == .always
        next.sitOverrideMode = mode
        return next
    }

    func animationsFor(_ slot: ClientAoSlot) -> [ClientAoAnimEntry] {
        slots[slot] ?? []
    }

    func totalAnimationCount() -> Int {
        slots.values.reduce(0) { $0 + $1.count }
    }

    /// Add, deduplicating by asset id (the trunk returns
    /// `this` unchanged on a duplicate asset).
    func withAnimationAdded(slot: ClientAoSlot, entry: ClientAoAnimEntry) -> ClientAoSet {
        let current = slots[slot] ?? []
        if current.contains(where: { $0.assetId == entry.assetId }) { return self }
        var next = self
        next.slots[slot] = current + [entry]
        return next
    }

    func withAnimationRemoved(slot: ClientAoSlot, assetId: UUID) -> ClientAoSet {
        let updated = (slots[slot] ?? []).filter { $0.assetId != assetId }
        var next = self
        if updated.isEmpty {
            next.slots.removeValue(forKey: slot)
        } else {
            next.slots[slot] = updated
        }
        return next
    }

    /// Reorder within a slot (`withAnimationMoved`);
    /// out-of-range or same-index is a no-op.
    func withAnimationMoved(
        slot: ClientAoSlot,
        fromIndex: Int,
        toIndex: Int
    ) -> ClientAoSet {
        let current = slots[slot] ?? []
        guard current.indices.contains(fromIndex),
              current.indices.contains(toIndex),
              fromIndex != toIndex
        else { return self }
        var updated = current
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: toIndex)
        var next = self
        next.slots[slot] = updated
        return next
    }
}

/// Persisted client-side AO profile (`AoProfile`):
/// multiple named sets per account, one active. Enabled
/// defaults OFF (the trunk's default, D-D261-4).
struct ClientAoProfile: Equatable {
    var enabled: Bool
    var activeSetId: String
    var sets: [ClientAoSet]

    static let defaultSetId = "default_ao"

    static let viewerDefaults = ClientAoProfile(
        enabled: false,
        activeSetId: defaultSetId,
        sets: [ClientAoSet(id: defaultSetId, name: "Default AO")]
    )

    init(
        enabled: Bool = false,
        activeSetId: String = defaultSetId,
        sets: [ClientAoSet] = [ClientAoSet(id: defaultSetId, name: "Default AO")]
    ) {
        self.enabled = enabled
        self.activeSetId = activeSetId
        self.sets = sets
    }

    func activeSet() -> ClientAoSet {
        sets.first { $0.id == activeSetId } ?? sets.first ?? ClientAoSet(id: Self.defaultSetId, name: "Default AO")
    }
}

// MARK: - Locomotion + runtime

/// Live avatar locomotion snapshot fed into the
/// controller (`AoLocomotionState`). `forward` / `strafe`
/// / `up` / `turn` are -1 / 0 / +1 (turn: +1 = left).
struct ClientAoLocomotionState: Equatable {
    var forward: Int = 0
    var strafe: Int = 0
    var up: Int = 0
    var turn: Int = 0
    var isFlying: Bool = false
    var isRunning: Bool = false
    var isSeated: Bool = false
    var isGroundSitting: Bool = false
    // Trunk locomotion flags for the 11 slots added in
    // mirror c829. No iOS session source exists for any of
    // them yet; all default false (never faked), so the
    // new slots are assignable/importable/persisted and
    // their detection/fallback is tested, but they cannot
    // fire live until a real source is wired.
    var isFalling: Bool = false
    var isJumping: Bool = false
    var isCrouching: Bool = false
    var isCrouchWalking: Bool = false
    var isPreJumping: Bool = false
    var isLanding: Bool = false
    var isSoftLanding: Bool = false
    var isFlyingSlow: Bool = false
    var isSwimming: Bool = false
    var isTyping: Bool = false
    /// Mouselook camera active (`isMouselook`); no iOS
    /// source yet, defaults false like the other flags.
    var isMouselook: Bool = false

    /// Slot detection (`detectSlot`), trunk precedence
    /// verbatim: ground-sit → sit → swim (up/down/move/
    /// idle) → flying (up/down/slow/move/hover) → fall →
    /// pre-jump → jump → soft-land → land → crouch-walk →
    /// crouch → run/walk → turn → stand. `isTyping` is
    /// carried for parity but, as on the trunk, does not
    /// select a slot by itself.
    func detectSlot() -> ClientAoSlot {
        if isGroundSitting { return .groundSit }
        if isSeated { return .sit }
        if isSwimming {
            if up > 0 { return .swimUp }
            if up < 0 { return .swimDown }
            if forward != 0 || strafe != 0 { return .swimForward }
            return .swimIdle
        }
        if isFlying {
            if up > 0 { return .flyUp }
            if up < 0 { return .flyDown }
            if isFlyingSlow { return .flySlow }
            if forward != 0 || strafe != 0 { return .fly }
            return .hover
        }
        if isFalling { return .fall }
        if isPreJumping { return .preJump }
        if isJumping || up > 0 { return .jump }
        if isSoftLanding { return .softLand }
        if isLanding { return .land }
        if isCrouchWalking
            || ((isCrouching || up < 0)
                && (forward != 0 || strafe != 0)) {
            return .crouchWalk
        }
        if isCrouching || up < 0 { return .crouch }
        if forward != 0 || strafe != 0 { return isRunning ? .run : .walk }
        if turn > 0 { return .turnLeft }
        if turn < 0 { return .turnRight }
        return .stand
    }

    /// Build a locomotion snapshot from the world input
    /// controller's live axes (`WorldInputAxes`,
    /// `WorldInput.swift:887` — the only motion source
    /// that exists in the landed tree). Floats collapse
    /// to -1 / 0 / +1 at the 0.01 deadzone the axes
    /// themselves use (`hasMotion`, `WorldInput.swift:898`).
    ///
    /// HONEST DEGRADATION (no session source exists yet
    /// for the flagged inputs — see the landing note):
    /// - `isFlying` has NO session source on iOS (no
    ///   `isFlying` in `SessionBridge`); pass `false`
    ///   until the world view supplies flight state, so
    ///   FLY / HOVER / FLY_UP / FLY_DOWN can never fire
    ///   yet. Their fallback chain is implemented and
    ///   tested; it simply never runs until then.
    /// - `isRunning` has NO source either (`toggleRun` is
    ///   a discrete action with no held state exposed);
    ///   pass `false`, so RUN degrades to WALK through
    ///   the fallback chain until a run source exists.
    /// - `isSeated` / `isGroundSitting` have no session
    ///   source; the adapter tracks them from the
    ///   `sitOnGround` / `standUp` calls the user issues
    ///   (`ClientAoSessionAdapter.noteSeated` /
    ///   `noteGroundSitting`) — until the world view
    ///   wires those calls, SIT / GROUND_SIT can never
    ///   fire. Nothing here invents a session source.
    static func from(
        axes: WorldInputAxes,
        isFlying: Bool = false,
        isRunning: Bool = false,
        isSeated: Bool = false,
        isGroundSitting: Bool = false,
        isFalling: Bool = false,
        isJumping: Bool = false,
        isCrouching: Bool = false,
        isCrouchWalking: Bool = false,
        isPreJumping: Bool = false,
        isLanding: Bool = false,
        isSoftLanding: Bool = false,
        isFlyingSlow: Bool = false,
        isSwimming: Bool = false,
        isTyping: Bool = false,
        isMouselook: Bool = false
    ) -> ClientAoLocomotionState {
        func sign(_ value: Float) -> Int {
            if value > 0.01 { return 1 }
            if value < -0.01 { return -1 }
            return 0
        }
        return ClientAoLocomotionState(
            forward: sign(axes.moveForward),
            strafe: sign(axes.moveStrafe),
            up: sign(axes.moveUp),
            turn: sign(axes.turnYaw),
            isFlying: isFlying,
            isRunning: isRunning,
            isSeated: isSeated,
            isGroundSitting: isGroundSitting,
            isFalling: isFalling,
            isJumping: isJumping,
            isCrouching: isCrouching,
            isCrouchWalking: isCrouchWalking,
            isPreJumping: isPreJumping,
            isLanding: isLanding,
            isSoftLanding: isSoftLanding,
            isFlyingSlow: isFlyingSlow,
            isSwimming: isSwimming,
            isTyping: isTyping,
            isMouselook: isMouselook
        )
    }
}

/// Built-in client-side Pose Stand fitting preset modeled on Firestorm's
/// `posestand.xml` catalog so residents can hold a steady fitting pose
/// on any parcel without rezzing an in-world prim.
struct ClientAoPoseStandPreset: Identifiable, Hashable, Sendable {
    let assetId: UUID
    let firestormKey: String
    let name: String

    var id: String { assetId.uuidString.lowercased() }

    private static func preset(
        uuid: String,
        firestormKey: String,
        name: String
    ) -> ClientAoPoseStandPreset {
        ClientAoPoseStandPreset(
            assetId: UUID(uuidString: uuid)!,
            firestormKey: firestormKey,
            name: name
        )
    }

    static let tPose = preset(
        uuid: "3481ccd5-cc6c-65ca-c466-dc9df1bf3944",
        firestormKey: "PS_T_Pose",
        name: "T-Pose"
    )
    static let armsDownLegsTogether = preset(
        uuid: "0b4ee516-5dfd-ef4b-4ab6-300bb44cb045",
        firestormKey: "PS_Arms_Down_Legs_together",
        name: "Arms Down, Legs Together"
    )
    static let armsDownSitting = preset(
        uuid: "b23c52ef-0b15-11f2-852d-8fbd33417847",
        firestormKey: "PS_Arms_down_sitting",
        name: "Arms Down (Sitting)"
    )
    static let armsDownwardLegsApart = preset(
        uuid: "e14fee5f-3735-a236-2e26-94f92f366d81",
        firestormKey: "PS_Arms_downward_Legs_apart",
        name: "Arms Downward, Legs Apart"
    )
    static let armsDownwardLegsTogether = preset(
        uuid: "2029d88f-4efc-d72d-18d1-274caf9e9bc0",
        firestormKey: "PS_Arms_downward_Legs_together",
        name: "Arms Downward, Legs Together"
    )
    static let armsForwardLegsApart = preset(
        uuid: "cff5559e-c915-0b5e-d587-f789b5cc299a",
        firestormKey: "PS_Arms_forward_Legs_apart",
        name: "Arms Forward, Legs Apart"
    )
    static let armsForwardLegsTogether = preset(
        uuid: "23f3163c-183b-dac0-0cdd-7811bcc3b5f1",
        firestormKey: "PS_Arms_forward_Legs_together",
        name: "Arms Forward, Legs Together"
    )
    static let armsStraightLegsApart = preset(
        uuid: "b2f312aa-2c1e-27b8-50fe-a0fa4ff3df4e",
        firestormKey: "PS_Arms_straight_Legs_apart",
        name: "Arms Straight, Legs Apart"
    )
    static let armsStraightSitting = preset(
        uuid: "c17677b8-9fb2-8d6e-bbbe-219edce64ef4",
        firestormKey: "PS_Arms_straight_sitting",
        name: "Arms Straight (Sitting)"
    )
    static let armsUpwardLegsApart = preset(
        uuid: "2cfeed25-04f9-caff-f3d2-776cddea5771",
        firestormKey: "PS_Arms_upward_Legs_apart",
        name: "Arms Upward, Legs Apart"
    )
    static let armsUpwardLegsTogether = preset(
        uuid: "6e83f685-2f53-278f-6758-b529327cce09",
        firestormKey: "PS_Arms_upward_Legs_together",
        name: "Arms Upward, Legs Together"
    )

    static let defaultPreset: ClientAoPoseStandPreset = .tPose

    /// All 11 built-in Firestorm `posestand.xml` standing and sitting fitting poses.
    static let catalog: [ClientAoPoseStandPreset] = [
        .tPose,
        .armsDownLegsTogether,
        .armsDownSitting,
        .armsDownwardLegsApart,
        .armsDownwardLegsTogether,
        .armsForwardLegsApart,
        .armsForwardLegsTogether,
        .armsStraightLegsApart,
        .armsStraightSitting,
        .armsUpwardLegsApart,
        .armsUpwardLegsTogether,
    ]
}

/// Live UI telemetry for the sheet (`AoRuntimeState`).
struct ClientAoRuntimeState: Equatable {
    var enabled: Bool = false
    var activeSetId: String = ClientAoProfile.defaultSetId
    var activeSetName: String = "Default AO"
    var detectedSlot: ClientAoSlot = .stand
    var playingAssetId: UUID?
    var playingName: String?
    var hudAoConflictDetected: Bool = false
    var hudAoConflictSourceName: String?
    var yieldedToHudAo: Bool = false
    var mouselookSuppressed: Bool = false
    var yieldedToFurnitureSit: Bool = false
    var furnitureSitSourceName: String?
    var poseStandActive: Bool = false
    var poseStandPreset: ClientAoPoseStandPreset?

    /// Android `smartSitYielded` alias.
    var smartSitYielded: Bool { yieldedToFurnitureSit }
}

/// Manual stepping direction for AO transport controls
/// (`AoStepDirection`).
enum ClientAoStepDirection: Equatable {
    case next
    case previous
}

// MARK: - Controller (trunk verbatim)

/// Pure state machine for the client-side Animation
/// Overrider (`ClientAoController`). Translates
/// locomotion state changes and stand-cycle intervals
/// into minimal `(assetId, start)` diffs so the adapter
/// never spams redundant packets or leaks stuck
/// animations. No framework, no I/O — the adapter owns
/// the send.
///
/// `randomIndex` picks the next stand when shuffling:
/// the trunk's `Random.nextInt(count)` with the
/// no-immediate-repeat rule (a pick equal to the current
/// index advances one). Inject a deterministic closure
/// for tests; the default is the system RNG.
final class ClientAoController {
    private var playingAssetId: UUID?
    private var playingName: String?
    private var lastSlot: ClientAoSlot = .stand
    private var slotIndices: [ClientAoSlot: Int] = [:]
    private var lastSlotSwitchMs: [ClientAoSlot: Int64] = [:]
    private var poseStandSuspended: Bool = false
    private var activePoseStandPreset: ClientAoPoseStandPreset?

    private let randomIndex: (Int) -> Int

    init(randomIndex: @escaping (Int) -> Int = { Int.random(in: 0 ..< $0) }) {
        self.randomIndex = randomIndex
    }

    func currentPlayingAssetId() -> UUID? { playingAssetId }

    var isPoseStandSuspended: Bool { poseStandSuspended }

    var poseStandPreset: ClientAoPoseStandPreset? { activePoseStandPreset }

    /// Temporarily pause AO evaluation while Pose Stand holds a fitting pose.
    /// Does not modify the persisted `ClientAoProfile.enabled` setting.
    @discardableResult
    func suspendForPoseStand(preset: ClientAoPoseStandPreset) -> [(UUID, Bool)] {
        poseStandSuspended = true
        activePoseStandPreset = preset
        return stopCurrent()
    }

    /// Update the active Pose Stand fitting pose while suspended.
    func updatePoseStandPreset(_ preset: ClientAoPoseStandPreset) {
        guard poseStandSuspended else { return }
        activePoseStandPreset = preset
    }

    /// Clear Pose Stand suspension so the next `evaluate` resumes an enabled AO.
    func resumeFromPoseStand() {
        poseStandSuspended = false
        activePoseStandPreset = nil
    }

    func selectedIndexForSlot(_ slot: ClientAoSlot) -> Int {
        slotIndices[slot] ?? 0
    }

    /// Record the selected index for `slot` without
    /// emitting packets (`selectSlotIndex`); false when
    /// `assetId` is not assigned to the slot.
    @discardableResult
    func selectSlotIndex(
        set: ClientAoSet,
        slot: ClientAoSlot,
        assetId: UUID,
        nowMs: Int64
    ) -> Bool {
        let candidates = set.animationsFor(slot)
        guard let idx = candidates.firstIndex(where: {
            $0.assetId == assetId
        }) else { return false }
        slotIndices[slot] = idx
        lastSlotSwitchMs[slot] = nowMs
        return true
    }

    private func runtime(
        enabled: Bool,
        set: ClientAoSet,
        slot: ClientAoSlot,
        hudConflict: Bool = false,
        hudSource: String? = nil,
        yieldedToHud: Bool = false,
        mouselookSuppressed: Bool = false,
        yieldedToFurniture: Bool = false,
        furnitureSource: String? = nil,
        playing: Bool = false,
        poseStandActive: Bool = false,
        poseStandPreset: ClientAoPoseStandPreset? = nil
    ) -> ClientAoRuntimeState {
        ClientAoRuntimeState(
            enabled: enabled,
            activeSetId: set.id,
            activeSetName: set.name,
            detectedSlot: slot,
            playingAssetId: playing ? playingAssetId : nil,
            playingName: playing ? playingName : nil,
            hudAoConflictDetected: hudConflict,
            hudAoConflictSourceName: hudSource,
            yieldedToHudAo: yieldedToHud,
            mouselookSuppressed: mouselookSuppressed,
            yieldedToFurnitureSit: yieldedToFurniture,
            furnitureSitSourceName: furnitureSource,
            poseStandActive: poseStandActive,
            poseStandPreset: poseStandPreset
        )
    }

    /// Evaluate `profile` against `locomotion` at `nowMs`
    /// and return the `(assetId, start)` diffs plus the
    /// updated runtime state. Mirrors Android
    /// `ClientAoController.evaluate`: HUD-AO yield,
    /// mouselook stand disable, three-mode sit override,
    /// per-slot cycling and transport stepping. The
    /// conflict/seat signals default false/nil — no iOS
    /// source exists yet, so nothing is faked; the
    /// adapter passes them through when a source lands.
    func evaluate(
        profile: ClientAoProfile,
        locomotion: ClientAoLocomotionState,
        nowMs: Int64,
        forceNextStand: Bool = false,
        hudAoConflictDetected: Bool = false,
        hudAoConflictSourceName: String? = nil,
        worldAnimationSourceActive: Bool = false,
        worldAnimationSourceName: String? = nil,
        foreignSeatAnimationActive: Bool = false,
        forceStepDirection: ClientAoStepDirection? = nil,
        selectSlot: ClientAoSlot? = nil,
        selectAssetId: UUID? = nil
    ) -> (updates: [(UUID, Bool)], runtime: ClientAoRuntimeState) {
        let activeSet = profile.activeSet()
        let slot = locomotion.detectSlot()
        lastSlot = slot

        if let selectSlot, let selectAssetId {
            selectSlotIndex(
                set: activeSet, slot: selectSlot,
                assetId: selectAssetId, nowMs: nowMs
            )
        }

        if poseStandSuspended {
            return ([], runtime(
                enabled: profile.enabled,
                set: activeSet,
                slot: slot,
                hudConflict: hudAoConflictDetected,
                hudSource: hudAoConflictSourceName,
                poseStandActive: true,
                poseStandPreset: activePoseStandPreset
            ))
        }

        if !profile.enabled {
            return (stopCurrent(), runtime(
                enabled: false, set: activeSet, slot: slot,
                hudConflict: hudAoConflictDetected,
                hudSource: hudAoConflictSourceName
            ))
        }

        if hudAoConflictDetected && activeSet.yieldToHudAo {
            return (stopCurrent(), runtime(
                enabled: true, set: activeSet, slot: slot,
                hudConflict: true,
                hudSource: hudAoConflictSourceName,
                yieldedToHud: true
            ))
        }

        if slot == .stand && locomotion.isMouselook
            && activeSet.mouselookStandDisable {
            return (stopCurrent(), runtime(
                enabled: true, set: activeSet, slot: slot,
                hudConflict: hudAoConflictDetected,
                hudSource: hudAoConflictSourceName,
                mouselookSuppressed: true
            ))
        }

        // Three-mode sit override: off always pauses on
        // sit; smart yields when an in-world object
        // animates the avatar, plays on unscripted seats;
        // always plays. Ground sit is unaffected. Legacy
        // sets resolve off/always from `overrideSits`, so
        // pre-s1650 behaviour is unchanged.
        let seatSourceActive = worldAnimationSourceActive
            || foreignSeatAnimationActive
        if slot == .sit {
            switch activeSet.resolvedSitOverrideMode() {
            case .off:
                return (stopCurrent(), runtime(
                    enabled: true, set: activeSet, slot: slot,
                    hudConflict: hudAoConflictDetected,
                    hudSource: hudAoConflictSourceName
                ))
            case .smart where seatSourceActive:
                return (stopCurrent(), runtime(
                    enabled: true, set: activeSet, slot: slot,
                    hudConflict: hudAoConflictDetected,
                    hudSource: hudAoConflictSourceName,
                    yieldedToFurniture: true,
                    furnitureSource: worldAnimationSourceName
                ))
            case .smart, .always:
                break
            }
        }

        let step = forceStepDirection
            ?? (forceNextStand ? .next : nil)
        let (resolvedSlot, candidates) =
            resolveFallbackSlotAndCandidates(activeSet, slot: slot)
        let explicitId = selectSlot == resolvedSlot
            ? selectAssetId : nil
        let desired = selectAnimationForSlot(
            set: activeSet,
            resolvedSlot: resolvedSlot,
            candidates: candidates,
            nowMs: nowMs,
            stepDirection: step,
            explicitAssetId: explicitId
        )
        var updates: [(UUID, Bool)] = []
        if let desired {
            if desired.assetId != playingAssetId {
                if let prev = playingAssetId {
                    updates.append((prev, false))
                }
                updates.append((desired.assetId, true))
                playingAssetId = desired.assetId
                playingName = desired.name
                lastSlotSwitchMs[resolvedSlot] = nowMs
            }
        } else {
            updates += stopCurrent()
        }

        return (updates, runtime(
            enabled: true, set: activeSet, slot: slot,
            hudConflict: hudAoConflictDetected,
            hudSource: hudAoConflictSourceName,
            playing: true
        ))
    }

    /// Clear simulator playback tracking after a teleport
    /// or region crossing without a stop packet
    /// (`invalidateSimulatorState`); the next evaluate
    /// re-starts on the destination simulator.
    func invalidateSimulatorState() {
        playingAssetId = nil
        playingName = nil
    }

    /// Clear tracked playback only when `assetId` matches
    /// (`clearPlayingAsset`), e.g. a single-animation
    /// stop elsewhere. No packet, profile untouched.
    @discardableResult
    func clearPlayingAsset(_ assetId: UUID) -> Bool {
        guard playingAssetId == assetId else { return false }
        playingAssetId = nil
        playingName = nil
        return true
    }

    /// Milliseconds until the next cycle for `slot`,
    /// bounded `[0, cycleMs]` (`remainingSlotCycleMs`).
    func remainingSlotCycleMs(
        set: ClientAoSet, slot: ClientAoSlot, nowMs: Int64
    ) -> Int64 {
        let (resolvedSlot, _) =
            resolveFallbackSlotAndCandidates(set, slot: slot)
        let config = set.slotConfigFor(resolvedSlot)
        let cycleMs = Int64(config.clamped.cycleSeconds) * 1_000
        let lastSwitch = lastSlotSwitchMs[resolvedSlot] ?? 0
        if lastSwitch <= 0 { return cycleMs }
        let elapsed = max(0, nowMs - lastSwitch)
        return max(0, cycleMs - elapsed)
    }

    func remainingStandCycleMs(
        set: ClientAoSet, nowMs: Int64
    ) -> Int64 {
        remainingSlotCycleMs(set: set, slot: .stand, nowMs: nowMs)
    }

    /// Stop any active override cleanly (disconnect or
    /// logout). The adapter sends the diff while a
    /// session is still attached.
    func reset() -> [(UUID, Bool)] {
        poseStandSuspended = false
        activePoseStandPreset = nil
        return stopCurrent()
    }

    private func stopCurrent() -> [(UUID, Bool)] {
        guard let prev = playingAssetId else { return [] }
        playingAssetId = nil
        playingName = nil
        return [(prev, false)]
    }

    private func selectAnimationForSlot(
        set: ClientAoSet,
        resolvedSlot: ClientAoSlot,
        candidates: [ClientAoAnimEntry],
        nowMs: Int64,
        stepDirection: ClientAoStepDirection?,
        explicitAssetId: UUID?
    ) -> ClientAoAnimEntry? {
        if candidates.isEmpty { return nil }
        if candidates.count == 1 {
            slotIndices[resolvedSlot] = 0
            if candidates[0].assetId != playingAssetId {
                lastSlotSwitchMs[resolvedSlot] = nowMs
            }
            return candidates[0]
        }

        if let explicitAssetId,
           let explicitIdx = candidates.firstIndex(where: {
               $0.assetId == explicitAssetId
           }) {
            slotIndices[resolvedSlot] = explicitIdx
            lastSlotSwitchMs[resolvedSlot] = nowMs
            return candidates[explicitIdx]
        }

        let config = set.slotConfigFor(resolvedSlot)
        let cycleMs = Int64(config.clamped.cycleSeconds) * 1_000
        let curIdx = candidates.firstIndex {
            $0.assetId == playingAssetId
        } ?? -1
        let lastSwitch = lastSlotSwitchMs[resolvedSlot] ?? 0

        if let stepDirection {
            let baseIdx = curIdx >= 0 ? curIdx
                : min(
                    max(slotIndices[resolvedSlot] ?? 0, 0),
                    candidates.count - 1
                )
            let nextIdx: Int
            switch stepDirection {
            case .previous:
                nextIdx = (baseIdx - 1 + candidates.count)
                    % candidates.count
            case .next where config.randomize:
                var pick = randomIndex(candidates.count)
                if pick == baseIdx {
                    pick = (pick + 1) % candidates.count
                }
                nextIdx = pick
            case .next:
                nextIdx = (baseIdx + 1) % candidates.count
            }
            slotIndices[resolvedSlot] = nextIdx
            lastSlotSwitchMs[resolvedSlot] = nowMs
            return candidates[nextIdx]
        }

        if curIdx >= 0 {
            if !config.cycleEnabled
                || (nowMs - lastSwitch) < cycleMs {
                return candidates[curIdx]
            }
            let nextIdx: Int
            if config.randomize {
                var pick = randomIndex(candidates.count)
                if pick == curIdx {
                    pick = (pick + 1) % candidates.count
                }
                nextIdx = pick
            } else {
                nextIdx = (curIdx + 1) % candidates.count
            }
            slotIndices[resolvedSlot] = nextIdx
            lastSlotSwitchMs[resolvedSlot] = nowMs
            return candidates[nextIdx]
        }

        let savedIdx = min(
            max(slotIndices[resolvedSlot] ?? 0, 0),
            candidates.count - 1
        )
        slotIndices[resolvedSlot] = savedIdx
        lastSlotSwitchMs[resolvedSlot] = nowMs
        return candidates[savedIdx]
    }

    /// Fallback chain (`resolveFallbackSlotAndCandidates`,
    /// trunk verbatim for the 24 slots): RUN -> WALK;
    /// CROUCH_WALK -> CROUCH; FLY_UP / FLY_DOWN / FLY_SLOW
    /// -> FLY else HOVER; HOVER -> FLY; SWIM_FORWARD ->
    /// SWIM_IDLE; SWIM_UP / SWIM_DOWN -> SWIM_FORWARD else
    /// SWIM_IDLE; SOFT_LAND -> LAND; PRE_JUMP -> JUMP;
    /// TURN_LEFT / TURN_RIGHT -> STAND. The resolved slot
    /// owns the cycle config and index.
    func resolveFallbackSlotAndCandidates(
        _ set: ClientAoSet, slot: ClientAoSlot
    ) -> (ClientAoSlot, [ClientAoAnimEntry]) {
        let direct = set.animationsFor(slot)
        if !direct.isEmpty { return (slot, direct) }
        let fallbackSlot: ClientAoSlot?
        switch slot {
        case .run:
            fallbackSlot = .walk
        case .crouchWalk:
            fallbackSlot = .crouch
        case .flyUp, .flyDown, .flySlow:
            fallbackSlot = set.animationsFor(.fly).isEmpty
                ? .hover : .fly
        case .hover:
            fallbackSlot = .fly
        case .swimForward:
            fallbackSlot = .swimIdle
        case .swimUp, .swimDown:
            fallbackSlot = set.animationsFor(.swimForward).isEmpty
                ? .swimIdle : .swimForward
        case .softLand:
            fallbackSlot = .land
        case .preJump:
            fallbackSlot = .jump
        case .turnLeft, .turnRight:
            fallbackSlot = .stand
        default:
            fallbackSlot = nil
        }
        guard let fallbackSlot else { return (slot, []) }
        let fallback = set.animationsFor(fallbackSlot)
        return fallback.isEmpty
            ? (slot, []) : (fallbackSlot, fallback)
    }
}

// MARK: - Codec (AoCodec, byte-compatible)

/// Compact, dependency-free wire codec for persisting
/// `ClientAoProfile` (`AoCodec` in
/// `PresenceAndAo.kt`). Structured line records:
///
///     v=1
///     enabled=<true|false>
///     active=<set id>
///     set|<id>|<name>|<standCycleSeconds>|<randomizeStands>|<overrideSits>|<yieldToHudAo>|<sitOverrideMode>|<mouselookStandDisable>
///     slotcfg|<set id>|<SLOT>|<cycleEnabled>|<randomize>|<cycleSeconds>
///     anim|<set id>|<SLOT>|<itemId>|<assetId>|<name>
///
/// The trailing set fields and `slotcfg|` lines are the
/// Android 88a4220f extension; older files without them
/// decode with legacy defaults (sit mode from
/// `overrideSits`, no explicit slot configs).
///
/// Escaping is verbatim: `\` → `\\`, `|` → `\p`,
/// newline → `\n`, carriage return dropped on encode.
/// The format is IDENTICAL to the trunk's — a profile
/// file copied from Android decodes as-is (set ids stay
/// lowercase there; they are opaque strings here), and
/// a file written here decodes on Android. The iOS home
/// for the file is Application Support/Linkpoint/
/// ClientAo/<account>/ao_profile.txt (see
/// `ClientAoFile`); the trunk keeps the same string in
/// SharedPreferences under
/// `ao_profile_<sanitized-account>`.
///
/// ENCODE ORDER NOTE: the trunk iterates the set's slot
/// map in insertion order; this port iterates
/// `ClientAoSlot.allCases` for a deterministic byte
/// order. The format is line-based and the decoder is
/// order-insensitive, so a file written here decodes on
/// Android (and vice versa) with the same profile — the
/// `encode`/`decode` round-trips are pinned in
/// `ClientAoTests`.
enum ClientAoCodec {
    private static func esc(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "|": out += "\\p"
            case "\n": out += "\\n"
            case "\r": break
            default: out.append(ch)
            }
        }
        return out
    }

    private static func unesc(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        var idx = s.startIndex
        while idx < s.endIndex {
            let ch = s[idx]
            if ch == "\\" {
                let next = s.index(after: idx)
                if next < s.endIndex {
                    switch s[next] {
                    case "\\": out.append("\\")
                    case "p": out.append("|")
                    case "n": out.append("\n")
                    default: out.append(s[next])
                    }
                    idx = s.index(after: next)
                } else {
                    idx = next
                }
            } else {
                out.append(ch)
                idx = s.index(after: idx)
            }
        }
        return out
    }

    static func encode(_ profile: ClientAoProfile) -> String {
        var lines: [String] = []
        lines.append("v=1")
        lines.append("enabled=\(profile.enabled)")
        lines.append("active=\(esc(profile.activeSetId))")
        for set in profile.sets {
            let standConfig = set.slotConfigFor(.stand)
            let sitMode = set.resolvedSitOverrideMode()
            let legacyOverrideSits = sitMode == .always
            lines.append("set|\(esc(set.id))|\(esc(set.name))|\(standConfig.cycleSeconds)|\(standConfig.randomize)|\(legacyOverrideSits)|\(set.yieldToHudAo)|\(sitMode.rawValue)|\(set.mouselookStandDisable)")
            for slot in ClientAoSlot.allCases {
                if let cfg = set.slotConfigs[slot] {
                    lines.append("slotcfg|\(esc(set.id))|\(slot.rawValue)|\(cfg.cycleEnabled)|\(cfg.randomize)|\(cfg.clamped.cycleSeconds)")
                }
            }
            for slot in ClientAoSlot.allCases {
                for entry in set.animationsFor(slot) {
                    lines.append("anim|\(esc(set.id))|\(slot.rawValue)|\(entry.itemId.uuidString.lowercased())|\(entry.assetId.uuidString.lowercased())|\(esc(entry.name))")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Decode; malformed lines are skipped, never fatal
    /// (the trunk's rule). Empty / blank input → the
    /// viewer defaults. Unknown slots are skipped; a set
    /// id that never appears in a `set|` line drops its
    /// `anim|` lines.
    static func decode(_ raw: String?) -> ClientAoProfile {
        guard let raw, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .viewerDefaults
        }
        var enabled = false
        var activeId = ClientAoProfile.defaultSetId
        var setOrder: [String] = []
        var setsById: [String: ClientAoSet] = [:]

        for line in raw.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(line)
            if line.hasPrefix("enabled=") {
                let value = String(line.dropFirst("enabled=".count)).trimmingCharacters(in: .whitespaces)
                enabled = (value == "true")
            } else if line.hasPrefix("active=") {
                activeId = unesc(String(line.dropFirst("active=".count)))
            } else if line.hasPrefix("set|") {
                let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 6 else { continue }
                let rawId = unesc(parts[1])
                let id = rawId.trimmingCharacters(in: .whitespaces).isEmpty ? UUID().uuidString.lowercased() : rawId
                let rawName = unesc(parts[2])
                let name = rawName.trimmingCharacters(in: .whitespaces).isEmpty ? "AO Set" : rawName
                let cycle = Int(parts[3]).map {
                    max(
                        ClientAoSlotConfig.minCycleSeconds,
                        min(ClientAoSlotConfig.maxCycleSeconds, $0)
                    )
                } ?? ClientAoSlotConfig.defaultCycleSeconds
                let rand = (parts[4] == "true")
                let sits = (parts[5] == "true")
                let yieldHud = parts.count > 6 && parts[6] == "true"
                // Trunk field order (s1657): yield | sitMode |
                // mouselookStandDisable. Files written by older
                // iOS builds swapped the last two; like the
                // trunk decoder, accept both: a sit-mode key in
                // field 7 means trunk order, a boolean there
                // means the legacy iOS order.
                let field7 = parts.count > 7 ? parts[7] : nil
                let field8 = parts.count > 8 ? parts[8] : nil
                let mouselookDisable: Bool
                let parsedSitMode: ClientAoSitOverrideMode
                if let trunkSitMode =
                    ClientAoSitOverrideMode.fromKey(field7) {
                    parsedSitMode = trunkSitMode
                    mouselookDisable = field8 == "true"
                } else if field7 == "true" || field7 == "false" {
                    mouselookDisable = field7 == "true"
                    parsedSitMode =
                        ClientAoSitOverrideMode.fromKey(field8)
                            ?? (sits ? .always : .off)
                } else {
                    mouselookDisable = false
                    parsedSitMode = sits ? .always : .off
                }
                // Canonical form: `.off` / `.always` are exactly
                // what the legacy `overrideSits` boolean derives,
                // so they decode back to a nil explicit mode.
                // Only `.smart` (not derivable from the boolean)
                // stays explicit. Without this, encoding a
                // legacy set (nil mode) and decoding it back
                // produced an explicit mode and broke profile
                // round-trip equality (simulator CI on
                // eddad618: testStoreFileRoundTrip +
                // testStoreLegacyUppercaseFallbackAndMigrationOnSave).
                // The wire format is unchanged.
                setsById[id] = ClientAoSet(
                    id: id,
                    name: name,
                    standCycleSeconds: cycle,
                    randomizeStands: rand,
                    overrideSits: parsedSitMode == .always,
                    yieldToHudAo: yieldHud,
                    mouselookStandDisable: mouselookDisable,
                    sitOverrideMode: parsedSitMode == .smart
                        ? .smart : nil
                )
                setOrder.append(id)
            } else if line.hasPrefix("slotcfg|") {
                let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 6 else { continue }
                let setId = unesc(parts[1])
                guard let slot = ClientAoSlot.fromKey(parts[2]) else { continue }
                guard parts[3] == "true" || parts[3] == "false",
                      parts[4] == "true" || parts[4] == "false"
                else { continue }
                let cycleSeconds = Int(parts[5]).map {
                    max(
                        ClientAoSlotConfig.minCycleSeconds,
                        min(ClientAoSlotConfig.maxCycleSeconds, $0)
                    )
                } ?? ClientAoSlotConfig.defaultCycleSeconds
                guard let existing = setsById[setId] else { continue }
                setsById[setId] = existing.withSlotConfig(
                    slot: slot,
                    config: ClientAoSlotConfig(
                        cycleEnabled: parts[3] == "true",
                        randomize: parts[4] == "true",
                        cycleSeconds: cycleSeconds
                    )
                )
            } else if line.hasPrefix("anim|") {
                let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 6 else { continue }
                let setId = unesc(parts[1])
                guard let slot = ClientAoSlot.fromKey(parts[2]) else { continue }
                guard let itemId = UUID(uuidString: parts[3]) else { continue }
                guard let assetId = UUID(uuidString: parts[4]) else { continue }
                let rawName = unesc(parts[5])
                let name = rawName.trimmingCharacters(in: .whitespaces).isEmpty ? "Animation" : rawName
                guard var existing = setsById[setId] else { continue }
                existing = existing.withAnimationAdded(slot: slot, entry: ClientAoAnimEntry(itemId: itemId, assetId: assetId, name: name))
                setsById[setId] = existing
            }
        }

        var sets = setOrder.compactMap { setsById[$0] }
        if sets.isEmpty {
            sets = [ClientAoSet(id: ClientAoProfile.defaultSetId, name: "Default AO")]
        }
        let resolvedActive = sets.contains { $0.id == activeId } ? activeId : sets[0].id
        return ClientAoProfile(enabled: enabled, activeSetId: resolvedActive, sets: sets)
    }
}

// MARK: - Typing override (s1760)

/// Client-AO TYPING slot override for the local typing
/// producer (Android 546aec92 ViewerHost bind of
/// `typingAnimationOverrideProvider`): enabled AO and
/// not yielded to a HUD AO -> the active set's TYPING
/// animation at the selected index, else the first
/// entry; nil keeps the built-in ANIM_AGENT_TYPE
/// (LocalTypingWire.defaultAnimationId, s1750).
enum ClientAoTypingOverridePolicy {
    static func animationId(
        profile: ClientAoProfile,
        yieldedToHudAo: Bool,
        selectedIndex: Int
    ) -> UUID? {
        guard profile.enabled, !yieldedToHudAo else {
            return nil
        }
        let animations = profile.activeSet()
            .animationsFor(.typing)
        if animations.indices.contains(selectedIndex) {
            return animations[selectedIndex].assetId
        }
        return animations.first?.assetId
    }
}

// MARK: - Simulator reconcile (s1930)

// Session 1930: client-AO desync reconcile decision
// layer (Android 53f3391c). Android reconciles the
// tracked AO clip against simulator-authoritative
// active animations: a clip seen active is confirmed;
// a confirmed clip (or one past the 1.5 s start grace
// window) missing from the simulator set was stopped
// externally, and restarts back off exponentially
// (immediate, 1 s, 2 s) then pause after 3 retries
// so a fighting script is not spammed. A manually
// stopped clip is not restarted for the same slot
// unless restart is allowed or the user acts. This
// is the pure decision layer; feeding simulator
// active animations into evaluate() is host wiring.
// UNVERIFIED-ON-APPLE.

enum ClientAoReconcilePolicy {
    static let startGraceWindowMs: Int64 = 1_500
    static let retryBaseBackoffMs: Int64 = 1_000
    static let maxRestartRetries = 3

    enum PlaybackVerdict: Equatable {
        /// Simulator reports the tracked clip active.
        case confirmed
        /// Missing but unconfirmed and inside the
        /// start grace window: keep waiting.
        case withinGrace
        /// Confirmed-then-missing, or missing past
        /// the grace window: stopped externally.
        case externallyStopped
    }

    /// Nil when there is nothing to reconcile (no
    /// simulator data, or no tracked clip) — Android
    /// only reconciles when both are present.
    static func verdict(
        playingAssetId: UUID?,
        simulatorActiveAnimations: Set<UUID>?,
        playbackConfirmed: Bool,
        startEmittedAtMs: Int64,
        nowMs: Int64
    ) -> PlaybackVerdict? {
        guard let playingAssetId,
              let simulatorActiveAnimations
        else { return nil }
        if simulatorActiveAnimations.contains(playingAssetId) {
            return .confirmed
        }
        let graceElapsedMs = max(nowMs - startEmittedAtMs, 0)
        if playbackConfirmed
            || graceElapsedMs >= startGraceWindowMs {
            return .externallyStopped
        }
        return .withinGrace
    }

    /// Restart delay after `consecutiveExternalStops`
    /// external stops of the same clip/slot: first
    /// stop restarts immediately, then exponential
    /// backoff from the 1 s base. Nil means paused —
    /// more stops than the retry budget allows.
    static func backoffMs(
        consecutiveExternalStops: Int
    ) -> Int64? {
        if consecutiveExternalStops <= 1 { return 0 }
        if consecutiveExternalStops > maxRestartRetries {
            return nil
        }
        let shift = min(consecutiveExternalStops - 2, 10)
        return retryBaseBackoffMs << Int64(shift)
    }

    /// Whether a restart may be emitted now: not
    /// paused, and the backoff since the last
    /// external stop has elapsed.
    static func retryAllowed(
        consecutiveExternalStops: Int,
        lastExternalStopMs: Int64,
        nowMs: Int64
    ) -> Bool {
        guard let backoff = backoffMs(
            consecutiveExternalStops:
                consecutiveExternalStops)
        else { return false }
        return max(nowMs - lastExternalStopMs, 0) >= backoff
    }

    /// A clip the user stopped manually (e.g. in
    /// Animation Explorer) stays stopped for that
    /// slot until restart is allowed or the user
    /// takes an explicit action (host clears it).
    static func suppressedByManualStop(
        allowManualStopRestart: Bool,
        manuallyStoppedAssetId: UUID?,
        manuallyStoppedSlot: ClientAoSlot?,
        desiredAssetId: UUID,
        slot: ClientAoSlot
    ) -> Bool {
        !allowManualStopRestart
            && manuallyStoppedAssetId == desiredAssetId
            && manuallyStoppedSlot == slot
    }
}
