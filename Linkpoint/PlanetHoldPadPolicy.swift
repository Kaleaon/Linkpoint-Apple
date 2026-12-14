// Linkpoint for iOS — planet (manifold world) hold pads + themed
// surface guardrails.
//
// Mirror cycle 552: Android PR #574 "fix planet/login UI guardrail
// tests", merge 1f95026fab887464e04ced47535b01ada0b7a48a (the
// newest Android landing after eb0323c8, 5 files +98/-51). The
// Android slice: PlanetScreen hold pads move from a raw
// detectTapGestures Surface to ThemedHoldActionButton with a spoken
// content description per pad, a Held/Released state description,
// and an assistive-activation tap pulse of 180 ms; Leave/Fly become
// outlined ThemedButtons, Jump a filled one; the manifold-world
// login display-name field and Enter button become
// ThemedTextField/ThemedButton; eight group-admin dialogs move from
// raw AlertDialog to ThemedAlertDialog. No protocol behaviour
// changes — this is shell chrome and accessibility only.
//
// Prior iOS credit (not re-mirrored): cycle 511
// HoldJoystickAccessibility already owns the shared hold decision
// (touch/keyboard/assistive sources, 44 pt floor, force-release on
// focus loss/backgrounding) and the joystick step pulse (350 ms);
// cycle 346 DPadHoldGate owns tap-vs-hold suppression. What did not
// exist: the planet pad catalogue (glyph, spoken label, identifier,
// MoveInput axis/value per pad), the 180 ms planet pulse, or any
// record of which surfaces must use themed components.
//
// iOS translation (touch, single-window phone/tablet, safe areas,
// strict lifecycle/background limits, iOS sandbox; never a macOS or
// Android copy):
// - VoiceOver labels/state replace TalkBack content/state
//   descriptions; the assistive activation is the VoiceOver
//   double-tap, answered with the same 180 ms pulse so a pad that
//   needs holding still moves the avatar briefly.
// - Pad frame is Android's 64x56 in points (above the 44 pt HIG
//   floor cycle 511 enforces); identifiers keep Android's
//   planet_* test tags as accessibility identifiers.
// - Scene backgrounding / view disappearance force-releases every
//   pad: iOS may suspend mid-hold and a stuck MoveInput axis must
//   never survive it.
//
// Defects in the Android shape NOT copied:
// - Pulse cancellation race: Android cancels the pulse job on hold
//   start/end/re-activation, but the cancelled coroutine's finally
//   still runs held=false / onHeld(false), which can land AFTER the
//   new hold sets held=true and silently release it. Here every
//   pulse carries a generation token; expiry or cancellation of a
//   superseded generation is a no-op.
// - Shared-axis zeroing: Android writes each axis field directly,
//   so releasing turn-left while turn-right is still held zeroes
//   yawDelta. Here input is derived from the held-pad set, so the
//   surviving pad keeps its value and opposing pads cancel.
// - Hardcoded English labels ("Turn left", "Held") bypass
//   localisation on Android; labels here are catalogue keys the
//   caller resolves, with the Android strings as the en defaults.
//
// Live wiring is NOT claimed: no PlanetScreen exists on iOS yet
// (B0 manifold world is Android-side), and the group-admin/login
// surfaces consume the themed catalogue as a guardrail spec.
// UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize proof owed.

import Foundation

/// MoveInput axes the planet pads drive (Android WorldSession
/// MoveInput fields of the same names).
enum PlanetMoveAxis: Hashable {
    case yawDelta
    case pitchDelta
    case strafe
    case forward
}

/// One planet hold pad: Android PlanetScreen HoldPad call sites,
/// verbatim glyph/label/tag/value.
enum PlanetHoldPad: CaseIterable, Hashable {
    case turnLeft
    case turnRight
    case lookUp
    case lookDown
    case strafeLeft
    case strafeRight
    case forward
    case back

    var glyph: String {
        switch self {
        case .turnLeft: return "⟲"
        case .turnRight: return "⟳"
        case .lookUp: return "Look ↑"
        case .lookDown: return "Look ↓"
        case .strafeLeft: return "◀"
        case .strafeRight: return "▶"
        case .forward: return "▲"
        case .back: return "▼"
        }
    }

    /// Localisation key for the VoiceOver label; the en default is
    /// Android's contentDescription verbatim. Both resolve through
    /// the ONE label table (cycle 555, D625) — never blank.
    var accessibilityLabelKey: String {
        PlanetPadLabelTable.label(for: self).key
    }

    var accessibilityLabelDefault: String {
        PlanetPadLabelTable.label(for: self).enDefault
    }

    /// Android testTag, kept as the accessibility identifier.
    var identifier: String {
        switch self {
        case .turnLeft: return "planet_turn_left"
        case .turnRight: return "planet_turn_right"
        case .lookUp: return "planet_look_up"
        case .lookDown: return "planet_look_down"
        case .strafeLeft: return "planet_strafe_left"
        case .strafeRight: return "planet_strafe_right"
        case .forward: return "planet_forward"
        case .back: return "planet_back"
        }
    }

    var axis: PlanetMoveAxis {
        switch self {
        case .turnLeft, .turnRight: return .yawDelta
        case .lookUp, .lookDown: return .pitchDelta
        case .strafeLeft, .strafeRight: return .strafe
        case .forward, .back: return .forward
        }
    }

    /// Axis value while held (Android literals); 0 when released.
    var heldValue: Double {
        switch self {
        case .turnLeft: return 0.03
        case .turnRight: return -0.03
        case .lookUp: return 0.02
        case .lookDown: return -0.02
        case .strafeLeft: return -1.0
        case .strafeRight: return 1.0
        case .forward: return 1.0
        case .back: return -1.0
        }
    }

    /// Pad frame in points (Android 64x56 dp).
    static let frameWidth: Double = 64
    static let frameHeight: Double = 56
}

/// Derived MoveInput axis values for a held-pad set. Opposing pads
/// on one axis cancel; releasing one of two held pads leaves the
/// other's value standing (the Android shared-field defect, fixed).
struct PlanetMoveInput: Equatable {
    var yawDelta: Double = 0
    var pitchDelta: Double = 0
    var strafe: Double = 0
    var forward: Double = 0

    static func derive(heldPads: Set<PlanetHoldPad>) -> PlanetMoveInput {
        var input = PlanetMoveInput()
        for pad in heldPads {
            switch pad.axis {
            case .yawDelta: input.yawDelta += pad.heldValue
            case .pitchDelta: input.pitchDelta += pad.heldValue
            case .strafe: input.strafe += pad.heldValue
            case .forward: input.forward += pad.heldValue
            }
        }
        return input
    }
}

/// Pure planet-pad hold/pulse decision state. The caller owns the
/// timer and views; this type owns held pads and pulse generations.
struct PlanetHoldPadState: Equatable {
    /// Android HOLD_PAD_TAP_PULSE_MS.
    static let tapPulseMs: Int64 = 180

    private(set) var heldPads: Set<PlanetHoldPad> = []
    private(set) var pulseGeneration: Int = 0
    private(set) var pulsingPad: PlanetHoldPad?

    enum Effect: Equatable {
        /// Caller should (re)start the pulse timer for this pad and
        /// report its expiry back with the same generation.
        case startPulse(pad: PlanetHoldPad, generation: Int, durationMs: Int64)
        case none
    }

    var input: PlanetMoveInput { PlanetMoveInput.derive(heldPads: heldPads) }

    func isHeld(_ pad: PlanetHoldPad) -> Bool { heldPads.contains(pad) }

    /// VoiceOver state description (Android "Held"/"Released").
    func stateDescriptionKey(for pad: PlanetHoldPad) -> String {
        isHeld(pad) ? "planet.held" : "planet.released"
    }

    /// Touch/keyboard hold began. Supersedes any pulse: its later
    /// expiry or cancellation must not release this hold.
    mutating func holdStart(_ pad: PlanetHoldPad) -> Effect {
        pulseGeneration += 1
        pulsingPad = nil
        heldPads.insert(pad)
        return .none
    }

    /// Hold ended. Idempotent; also supersedes a pulse for the pad.
    mutating func holdEnd(_ pad: PlanetHoldPad) -> Effect {
        if pulsingPad == pad {
            pulseGeneration += 1
            pulsingPad = nil
        }
        heldPads.remove(pad)
        return .none
    }

    /// VoiceOver double-tap: hold the pad for one 180 ms pulse.
    /// Re-activation restarts the pulse under a new generation.
    mutating func accessibleActivate(_ pad: PlanetHoldPad) -> Effect {
        pulseGeneration += 1
        pulsingPad = pad
        heldPads.insert(pad)
        return .startPulse(
            pad: pad, generation: pulseGeneration,
            durationMs: Self.tapPulseMs
        )
    }

    /// Pulse timer fired (or was cancelled). Only the current
    /// generation releases its pad; a superseded generation is the
    /// Android finally-race and is ignored.
    mutating func pulseFinished(generation: Int) -> Effect {
        guard generation == pulseGeneration, let pad = pulsingPad else {
            return .none
        }
        pulsingPad = nil
        heldPads.remove(pad)
        return .none
    }

    /// Scene backgrounded / view disappeared: release everything.
    mutating func forceReleaseAll() -> Effect {
        pulseGeneration += 1
        pulsingPad = nil
        heldPads.removeAll()
        return .none
    }
}

/// Themed-component guardrail catalogue from PR #574: surfaces that
/// must use the themed component, never the raw platform one.
/// iOS reading: themed SwiftUI chrome (look-pack shape/typography)
/// instead of stock .alert / unstyled Button/TextField on these
/// surfaces.
enum ThemedComponentKind: Hashable {
    case alertDialog
    case textField
    case button
    case holdButton
}

enum ThemedButtonVariant: Hashable {
    case filled
    case outlined
    case none
}

struct ThemedSurfaceRequirement: Equatable {
    let surfaceID: String
    let kind: ThemedComponentKind
    let variant: ThemedButtonVariant
    /// Raw component this surface must not use (Android name; the
    /// iOS stock equivalent is what the guardrail audit rejects).
    let forbiddenRawComponent: String
}

enum ThemedSurfaceCatalogue {
    static let requirements: [ThemedSurfaceRequirement] = [
        // Group-admin dialogs: AlertDialog -> ThemedAlertDialog.
        .init(surfaceID: "group.role_editor", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.delete_role_confirm", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.ban_confirm", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.ban_resident", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.assign_member_roles", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.edit_info", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.create", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        .init(surfaceID: "group.create_fee_confirm", kind: .alertDialog, variant: .none, forbiddenRawComponent: "AlertDialog"),
        // Manifold-world login: no password/MFA/ToS, themed chrome.
        .init(surfaceID: "login.manifold_display_name", kind: .textField, variant: .none, forbiddenRawComponent: "OutlinedTextField"),
        .init(surfaceID: "login.manifold_enter", kind: .button, variant: .filled, forbiddenRawComponent: "Button"),
        // Planet screen chrome.
        .init(surfaceID: "planet.leave", kind: .button, variant: .outlined, forbiddenRawComponent: "OutlinedButton"),
        .init(surfaceID: "planet.jump", kind: .button, variant: .filled, forbiddenRawComponent: "Button"),
        .init(surfaceID: "planet.fly", kind: .button, variant: .outlined, forbiddenRawComponent: "OutlinedButton"),
        .init(surfaceID: "planet.hold_pads", kind: .holdButton, variant: .none, forbiddenRawComponent: "Surface+detectTapGestures"),
    ]

    static func requirement(forSurfaceID id: String) -> ThemedSurfaceRequirement? {
        requirements.first { $0.surfaceID == id }
    }

    /// Guardrail audit: given raw components found on catalogued
    /// surfaces (surfaceID -> raw component used), return the
    /// violating surface IDs, sorted. Uncatalogued surfaces and
    /// themed components pass.
    static func violations(rawUsageBySurface: [String: String]) -> [String] {
        requirements
            .filter { rawUsageBySurface[$0.surfaceID] == $0.forbiddenRawComponent }
            .map(\.surfaceID)
            .sorted()
    }
}

// MARK: - Cycle 555: design D625 total-release + polite status

//
// Design follow-up D625 (linkpoint-design 95bfa0a3,
// DESIGN_LANGUAGE Appendix C.7) improves the planet hold pads over
// Android PR #574; this section lands that contract in iOS
// parameters, extending the cycle-552 policy above rather than
// duplicating it:
// (1) TOTAL release — touch up / drag-exit (leave) / cancel, key
//     up (key repeat ignored), focus loss (blur), scene
//     backgrounding (minimise), panel close, view dispose, and
//     LEAVE/FLY/JUMP activation all release; no pad sticks held.
//     iOS has no window minimise: scenePhase .background /
//     .inactive and view disappearance are the equivalents, and
//     strict lifecycle limits mean release must happen on the
//     transition, not on return.
// (2) Polite atomic live-region status "Held: <pad>" /
//     "Released: <pad>": posted as a UIAccessibility announcement
//     at polite priority — routine hold state is never assertive
//     (the priority type has no assertive case to emit). The
//     status region exists before its first change, so the first
//     announcement is not swallowed by region creation.
// (3) Every pad is named (accessibilityLabel from the one label
//     table) and shows a visible HELD sublabel while held; the
//     pressed state mirrors aria-pressed via the selected trait.
// (4) All labels live in ONE table (PlanetPadLabelTable): pad
//     names, Held/Released, the HELD sublabel, status formats and
//     Leave/Fly/Jump — no scattered hardcoded English, no blank
//     name (a missing entry falls back to the pad identifier,
//     never to an empty label).
// Values unchanged from cycle 552: yaw ±0.03, pitch ±0.02,
// strafe/forward ±1, 180 ms assistive pulse, Leave/Fly outlined,
// Jump filled. Defects not copied: the finally-cancel race
// (generation tokens, above), no-dispose-release (viewDisposed
// is a total-release trigger), scattered hardcoded English (one
// table), blank-name/focus-loss (named pads, focusLost releases
// everything). Announcements fire only on an actual held-set
// change, in catalogue order — key repeat and duplicate
// touch-down/up events announce nothing.

/// One localisable label: catalogue key + en default.
struct PlanetPadLabelEntry: Equatable {
    let key: String
    let enDefault: String
}

/// The action pads beside the hold pads. Leave/Fly outlined, Jump
/// filled (theme tokens at the call site; variant pinned here and
/// in ThemedSurfaceCatalogue).
enum PlanetActionPad: CaseIterable, Hashable {
    case leave
    case fly
    case jump

    var variant: ThemedButtonVariant {
        switch self {
        case .leave, .fly: return .outlined
        case .jump: return .filled
        }
    }

    var identifier: String {
        switch self {
        case .leave: return "planet_leave"
        case .fly: return "planet_fly"
        case .jump: return "planet_jump"
        }
    }
}

/// THE one label table for the planet pads (D625 rule 4). Every
/// spoken/visible string resolves through here.
enum PlanetPadLabelTable {
    static let padLabels: [PlanetHoldPad: PlanetPadLabelEntry] = [
        .turnLeft: .init(key: "planet.turn_left", enDefault: "Turn left"),
        .turnRight: .init(key: "planet.turn_right", enDefault: "Turn right"),
        .lookUp: .init(key: "planet.look_up", enDefault: "Look up"),
        .lookDown: .init(key: "planet.look_down", enDefault: "Look down"),
        .strafeLeft: .init(key: "planet.strafe_left", enDefault: "Strafe left"),
        .strafeRight: .init(key: "planet.strafe_right", enDefault: "Strafe right"),
        .forward: .init(key: "planet.move_forward", enDefault: "Move forward"),
        .back: .init(key: "planet.move_backward", enDefault: "Move backward"),
    ]

    static let actionLabels: [PlanetActionPad: PlanetPadLabelEntry] = [
        .leave: .init(key: "planet.leave", enDefault: "Leave"),
        .fly: .init(key: "planet.fly", enDefault: "Fly"),
        .jump: .init(key: "planet.jump", enDefault: "Jump"),
    ]

    static let held = PlanetPadLabelEntry(key: "planet.held", enDefault: "Held")
    static let released = PlanetPadLabelEntry(
        key: "planet.released", enDefault: "Released"
    )
    /// Visible sublabel shown on a pad while it is held.
    static let heldSublabel = PlanetPadLabelEntry(
        key: "planet.held_sublabel", enDefault: "HELD"
    )
    static let heldStatusFormat = PlanetPadLabelEntry(
        key: "planet.status.held", enDefault: "Held: %@"
    )
    static let releasedStatusFormat = PlanetPadLabelEntry(
        key: "planet.status.released", enDefault: "Released: %@"
    )

    /// Never blank: a missing/blank entry falls back to the pad's
    /// identifier so VoiceOver always has a name to speak.
    static func label(for pad: PlanetHoldPad) -> PlanetPadLabelEntry {
        if let entry = padLabels[pad], !entry.enDefault.isEmpty {
            return entry
        }
        return PlanetPadLabelEntry(key: pad.identifier, enDefault: pad.identifier)
    }

    static func label(for action: PlanetActionPad) -> PlanetPadLabelEntry {
        if let entry = actionLabels[action], !entry.enDefault.isEmpty {
            return entry
        }
        return PlanetPadLabelEntry(
            key: action.identifier, enDefault: action.identifier
        )
    }

    static var allEntries: [PlanetPadLabelEntry] {
        PlanetHoldPad.allCases.map { label(for: $0) }
            + PlanetActionPad.allCases.map { label(for: $0) }
            + [held, released, heldSublabel, heldStatusFormat, releasedStatusFormat]
    }

    static var allEntriesNonBlank: Bool {
        allEntries.allSatisfy { !$0.key.isEmpty && !$0.enDefault.isEmpty }
            && padLabels.count == PlanetHoldPad.allCases.count
            && actionLabels.count == PlanetActionPad.allCases.count
    }

    static func statusMessage(held: Bool, pad: PlanetHoldPad) -> PlanetPadLabelEntry {
        let format = held ? heldStatusFormat : releasedStatusFormat
        return PlanetPadLabelEntry(
            key: format.key,
            enDefault: format.enDefault.replacingOccurrences(
                of: "%@", with: label(for: pad).enDefault
            )
        )
    }
}

/// Announcement priority for routine hold state. Deliberately no
/// assertive case: Held/Released must never interrupt (D625).
enum PlanetPadAnnouncementPriority: Equatable {
    case polite
}

/// One polite atomic status announcement for the pre-existing
/// live region. The caller posts it via
/// UIAccessibility.post(notification: .announcement, argument:)
/// and mirrors it into the visible status line.
struct PlanetPadStatusAnnouncement: Equatable {
    let message: PlanetPadLabelEntry
    let priority: PlanetPadAnnouncementPriority = .polite
    let isAtomic: Bool = true
    /// The region is in the hierarchy before this change.
    let regionPreexists: Bool = true
    let notificationName: String = "UIAccessibility.Notification.announcement"
}

/// The status region contract: present from panel creation
/// (before any hold), atomic, polite.
enum PlanetPadStatusRegion {
    static let existsBeforeFirstChange = true
    static let isAtomic = true
    static let priority = PlanetPadAnnouncementPriority.polite
}

/// Every way a hold can end (D625 rule 1). Per-pad triggers
/// release that pad; total triggers release every pad.
enum PlanetPadReleaseTrigger: Equatable {
    case touchUp
    case touchDragExit
    case touchCancel
    case keyUp
    case focusLoss
    case sceneBackground
    case panelClose
    case viewDispose
    case actionPad

    var releasesAllPads: Bool {
        switch self {
        case .touchUp, .touchDragExit, .touchCancel, .keyUp:
            return false
        case .focusLoss, .sceneBackground, .panelClose, .viewDispose,
             .actionPad:
            return true
        }
    }
}

/// Input/lifecycle events the planet panel feeds the state.
enum PlanetPadEvent: Equatable {
    case touchDown(PlanetHoldPad)
    case touchUp(PlanetHoldPad)
    case touchDragExit(PlanetHoldPad)
    case touchCancel(PlanetHoldPad)
    /// Hardware-keyboard hold; repeats are ignored entirely.
    case keyDown(PlanetHoldPad, isRepeat: Bool)
    case keyUp(PlanetHoldPad)
    case focusLost
    case sceneBackgrounded
    case panelClosed
    case viewDisposed
    case actionActivated(PlanetActionPad)
    case assistiveActivate(PlanetHoldPad)
    case pulseFinished(generation: Int)
}

enum PlanetPadEventEffect: Equatable {
    case startPulse(pad: PlanetHoldPad, generation: Int, durationMs: Int64)
    case announce(PlanetPadStatusAnnouncement)
}

extension PlanetHoldPadState {
    /// VoiceOver name — always non-blank (one label table).
    func accessibilityLabel(for pad: PlanetHoldPad) -> PlanetPadLabelEntry {
        PlanetPadLabelTable.label(for: pad)
    }

    /// aria-pressed equivalent: the selected accessibility trait
    /// is present exactly while the pad is held.
    func hasPressedTrait(_ pad: PlanetHoldPad) -> Bool { isHeld(pad) }

    /// Visible HELD sublabel entry while held, nil when released.
    func visibleHeldSublabel(for pad: PlanetHoldPad) -> PlanetPadLabelEntry? {
        isHeld(pad) ? PlanetPadLabelTable.heldSublabel : nil
    }

    private func announcement(
        held: Bool, pad: PlanetHoldPad
    ) -> PlanetPadEventEffect {
        .announce(PlanetPadStatusAnnouncement(
            message: PlanetPadLabelTable.statusMessage(held: held, pad: pad)
        ))
    }

    /// Superseding a pulse on a different pad releases that pad
    /// first — otherwise it would stay held with no timer and no
    /// finger on it (a stuck hold).
    private mutating func releaseSupersededPulse(
        keeping pad: PlanetHoldPad
    ) -> [PlanetPadEventEffect] {
        guard let pulsing = pulsingPad, pulsing != pad, isHeld(pulsing) else {
            return []
        }
        _ = holdEnd(pulsing)
        return [announcement(held: false, pad: pulsing)]
    }

    private mutating func beginHold(
        _ pad: PlanetHoldPad
    ) -> [PlanetPadEventEffect] {
        var effects = releaseSupersededPulse(keeping: pad)
        guard !isHeld(pad) else { return effects }
        _ = holdStart(pad)
        effects.append(announcement(held: true, pad: pad))
        return effects
    }

    private mutating func endHold(
        _ pad: PlanetHoldPad
    ) -> [PlanetPadEventEffect] {
        guard isHeld(pad) else { return [] }
        _ = holdEnd(pad)
        return [announcement(held: false, pad: pad)]
    }

    /// Total release: every held pad, announced in catalogue
    /// order (never Set order), pulse generation superseded so a
    /// late timer cannot re-release or resurrect anything.
    mutating func totalRelease() -> [PlanetPadEventEffect] {
        let released = PlanetHoldPad.allCases.filter { isHeld($0) }
        _ = forceReleaseAll()
        return released.map { announcement(held: false, pad: $0) }
    }

    /// D625 event entry point. Announcements fire only on actual
    /// held-set changes; duplicates and key repeats are silent.
    mutating func handle(_ event: PlanetPadEvent) -> [PlanetPadEventEffect] {
        switch event {
        case .touchDown(let pad):
            return beginHold(pad)
        case .touchUp(let pad), .touchDragExit(let pad),
             .touchCancel(let pad), .keyUp(let pad):
            return endHold(pad)
        case .keyDown(let pad, let isRepeat):
            return isRepeat ? [] : beginHold(pad)
        case .focusLost, .sceneBackgrounded, .panelClosed, .viewDisposed:
            return totalRelease()
        case .actionActivated(let action):
            var effects = totalRelease()
            effects.append(.announce(PlanetPadStatusAnnouncement(
                message: PlanetPadLabelTable.label(for: action)
            )))
            return effects
        case .assistiveActivate(let pad):
            var effects = releaseSupersededPulse(keeping: pad)
            let wasHeld = isHeld(pad)
            if case .startPulse(let p, let generation, let durationMs) =
                accessibleActivate(pad) {
                effects.append(.startPulse(
                    pad: p, generation: generation, durationMs: durationMs
                ))
            }
            if !wasHeld {
                effects.append(announcement(held: true, pad: pad))
            }
            return effects
        case .pulseFinished(let generation):
            guard generation == pulseGeneration, let pad = pulsingPad else {
                return []
            }
            _ = pulseFinished(generation: generation)
            return [announcement(held: false, pad: pad)]
        }
    }
}
