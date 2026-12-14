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
    /// Android's contentDescription verbatim.
    var accessibilityLabelKey: String {
        switch self {
        case .turnLeft: return "planet.turn_left"
        case .turnRight: return "planet.turn_right"
        case .lookUp: return "planet.look_up"
        case .lookDown: return "planet.look_down"
        case .strafeLeft: return "planet.strafe_left"
        case .strafeRight: return "planet.strafe_right"
        case .forward: return "planet.move_forward"
        case .back: return "planet.move_backward"
        }
    }

    var accessibilityLabelDefault: String {
        switch self {
        case .turnLeft: return "Turn left"
        case .turnRight: return "Turn right"
        case .lookUp: return "Look up"
        case .lookDown: return "Look down"
        case .strafeLeft: return "Strafe left"
        case .strafeRight: return "Strafe right"
        case .forward: return "Move forward"
        case .back: return "Move backward"
        }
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
