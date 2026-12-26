// Mirror cycle 496 (iOS): Android PR #232 (merge cc6ee392,
// feature 0ea57787, 15f +346/-241) — hover height single
// source + AgentPreferences capability sync.
//
// What #232 actually changed (patch, not PR body — the body
// claims a 254-param table; the landed patch keeps
// STANDARD_PARAM_COUNT = 249 and IDX_HOVER = 248 / id 11001,
// the table having landed earlier):
//   * AvatarShapeMorph.extraHoverZ removed; AvatarRig
//     resolvedHover = finite hoverZ clamped to [-2, 2], else
//     0 — AppearanceHover is the ONLY vertical hover source,
//     VisualParam bytes never contribute hover again.
//   * ViewerSession.setLocalHoverHeight clamps to
//     [-0.50, +0.50], applies locally, and persists via POST
//     {"hover_height": <real>} LLSD XML to the
//     AgentPreferences capability (LLVOAvatarSelf::
//     sendHoverHeight), cancelling any in-flight POST.
//     It never mutates VisualParam bytes and never sends
//     AgentSetAppearance (the old IDX_HOVER byte write is
//     gone — byte 50 is Hair Sides, not hover).
//   * Caps.WANTED gains "AgentPreferences".
//   * AgentSetAppearance bounding size: scene scale when
//     finite and > 0.01 per axis, else computed size, else
//     (0.45, 0.6, 1.75); Messages guards the same way.
//   * SceneStore authoritative flag +
//     serverVisualParamsReceived (monotonic once true).
//   * Teardown cancels the hover POST job and clears the
//     local override.
//
// iOS credit: cycle 344 Quick-Prefs hover (clamp +/-0.50,
// snap/dead-zone epsilons, per-avatar persistence, slider +
// reset in WorldBottomEndCluster) and cycle 488/489
// AppearanceWire148 (AppearanceHover 12 B decode guards)
// already exist; iOS never wrote a hover VisualParam byte,
// so there is no double-source to remove. The gap was the
// grid sync itself: setQuickPrefsHoverHeight recorded
// syncImmediately and acted on nothing (base verb U-67).
// This policy is that decision layer, in iOS parameters:
// touch slider drags coalesce (only the newest generation
// may POST — a drag must not queue a POST per touch-move),
// single-window lifecycle (backgrounding/teardown cancels
// and clears, foreground does not replay a stale value),
// no macOS window/menu assumptions. Live wiring (caps map
// + URLSession POST in SessionBridge) is the follow-up;
// this file is pure and testable without a session.
//
// Defects in #232 not copied: NaN input passes Kotlin
// coerceIn undefinedly (here: rejected, local value kept);
// best-effort POST failure is swallowed with no signal
// (here: typed outcome the shell can surface/log); a POST
// superseded mid-flight can still land after a newer one
// (here: generation ticket checked before send and on
// completion); teardown clearing the override also drops
// it on mere disconnect (here: disconnect keeps the local
// value for reconnect, only full teardown clears).
//
// UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed).
import Foundation

/// Decision layer for hover-height grid sync (PR #232).
public enum HoverHeightSyncPolicy {
    /// Capability added to Caps.WANTED by PR #232.
    public static let agentPreferencesCapName = "AgentPreferences"
    /// Local hover clamp, metres (Firestorm `-3.0` m to `+3.0` m parity).
    public static let hoverMin: Float = -3.0
    public static let hoverMax: Float = 3.0
    /// Rig-side resolved-hover clamp (AvatarRig, metres).
    public static let resolvedHoverLimit: Float = 3.0
    /// Active-hover clamp, metres (Android MIN/MAX_HOVER_HEIGHT
    /// -2/+2, extracted cycle 1089). Distinct from the touch
    /// slider entry range above: slider/stepper/numeric hosts
    /// keep nil-rejecting entry via clampedHover, while the
    /// active/read path mirrors Android's shape handler, which
    /// clamps the resolved value instead of rejecting it.
    public static let activeHoverMin: Float = -2.0
    public static let activeHoverMax: Float = 2.0
    /// AgentPreferences POST timeout (Android: 15 s).
    public static let postTimeoutMs: Int64 = 15_000
    /// Fallback avatar bounding size (Messages/SceneStore).
    public static let defaultBoundingSize: (x: Float, y: Float, z: Float) =
        (0.45, 0.6, 1.75)
    /// Minimum sane bounding-size axis (strictly greater).
    public static let minBoundingAxis: Float = 0.01

    /// Clamp a requested hover value; nil for non-finite
    /// input (caller keeps the current local value).
    public static func clampedHover(_ metres: Float) -> Float? {
        guard metres.isFinite else { return nil }
        return min(max(metres, hoverMin), hoverMax)
    }

    /// The single vertical hover source: AppearanceHover
    /// hoverZ, finite-clamped to [-2, 2], else 0. VisualParam
    /// bytes (incl. IDX_HOVER 248) never contribute.
    public static func resolvedHover(hoverZ: Float) -> Float {
        guard hoverZ.isFinite else { return 0 }
        return min(max(hoverZ, -resolvedHoverLimit),
                   resolvedHoverLimit)
    }

    /// Android clampAvatarHoverZ (0a6567a1 extraction): clamp a
    /// raw hover height to the active range; non-finite input
    /// reads as no hover (0), never a rejected entry. This is
    /// the read/setter path (activeAvatarHoverZ /
    /// setLocalHoverHeight), not touch entry: a VoiceOver
    /// adjustable action, long-press stepper, or slider drag
    /// still enters through clampedHover above, so a garbage
    /// gesture value keeps the current local value instead of
    /// snapping the avatar to the ground.
    public static func clampAvatarHoverZ(_ raw: Float) -> Float {
        guard raw.isFinite else { return 0 }
        return min(max(raw, activeHoverMin), activeHoverMax)
    }

    /// Android activeAvatarHoverZ selection: the local override
    /// wins over the appearance hover, absence of both is no
    /// hover, and the winner is clampAvatarHoverZ-clamped. The
    /// shell owns where the override/appearance values live
    /// (single-window lifecycle: backgrounding must not replay
    /// a stale override); this is only the selection+clamp.
    public static func activeAvatarHoverZ(
        localOverride: Float?,
        appearanceHoverZ: Float?
    ) -> Float {
        clampAvatarHoverZ(localOverride ?? appearanceHoverZ ?? 0)
    }

    /// Android resolveAvatarBoundingSize (0a6567a1 extraction):
    /// self bounding size from computed visual params when a
    /// non-empty payload is present, otherwise the scene
    /// object's scale when every axis is finite and > 0.01,
    /// otherwise the default avatar size. The closures keep
    /// Android's short-circuit: sceneScale is only consulted
    /// when there are no visual params (a negative count is
    /// garbage and reads as empty), and computed is only
    /// evaluated when params exist. Unlike boundingSize above
    /// (AgentSetAppearance: scene first, computed sanity-
    /// checked), the computed size here is returned verbatim,
    /// matching Android trusting computeAvatarSize.
    public static func resolveAvatarBoundingSize(
        visualParamCount: Int,
        computed: () -> (x: Float, y: Float, z: Float),
        sceneScale: () -> (x: Float, y: Float, z: Float)?
    ) -> (x: Float, y: Float, z: Float) {
        if visualParamCount > 0 { return computed() }
        if let scale = sceneScale(), isSane(scale) { return scale }
        return defaultBoundingSize
    }

    /// LLSD XML body for the AgentPreferences POST:
    /// {"hover_height": <real>} (sendHoverHeight parity).
    public static func agentPreferencesPayload(
        hoverMetres: Float
    ) -> String? {
        guard let clamped = clampedHover(hoverMetres) else {
            return nil
        }
        let real = String(format: "%.6f", locale:
            Locale(identifier: "en_US_POSIX"), Double(clamped))
        return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
            + "<llsd><map><key>hover_height</key>"
            + "<real>\(real)</real></map></llsd>"
    }

    /// Bounding size for AgentSetAppearance: scene scale if
    /// sane, else computed-from-params if sane, else the
    /// (0.45, 0.6, 1.75) default. Sane = finite, > 0.01/axis.
    public static func boundingSize(
        sceneScale: (x: Float, y: Float, z: Float)?,
        computed: (x: Float, y: Float, z: Float)?
    ) -> (x: Float, y: Float, z: Float) {
        if let s = sceneScale, isSane(s) { return s }
        if let c = computed, isSane(c) { return c }
        return defaultBoundingSize
    }

    public static func isSane(
        _ size: (x: Float, y: Float, z: Float)
    ) -> Bool {
        size.x.isFinite && size.x > minBoundingAxis
            && size.y.isFinite && size.y > minBoundingAxis
            && size.z.isFinite && size.z > minBoundingAxis
    }

    /// serverVisualParamsReceived is monotonic: once an
    /// authoritative non-empty payload lands it stays true;
    /// non-authoritative or empty updates never set it.
    public static func serverVisualParamsReceived(
        previous: Bool, authoritative: Bool,
        visualParamCount: Int
    ) -> Bool {
        previous || (authoritative && visualParamCount > 0)
    }
}

/// What a hover change should do about the grid.
public enum HoverSyncDecision: Equatable {
    /// Apply locally only (drag in progress, offline, or
    /// the AgentPreferences cap is absent). Never mutates
    /// VisualParam bytes, never AgentSetAppearance.
    case localOnly(reason: HoverLocalOnlyReason)
    /// POST the payload to the cap URL under this ticket;
    /// any older in-flight POST is superseded/cancelled.
    case post(capURL: String, payload: String, ticket: Int64)
    /// Non-finite input: keep the current local value.
    case rejected
}

public enum HoverLocalOnlyReason: Equatable {
    case syncNotRequested
    case disconnected
    case capUnavailable
}

/// Generation gate: touch drags and steppers mint tickets;
/// only the newest ticket may send or complete, so a slow
/// POST can never overwrite a newer hover value server-side
/// after the fact. Lifecycle: `disconnect()` supersedes
/// in-flight work but keeps the local value for reconnect;
/// `teardown()` also clears the local override (#232).
public struct HoverSyncGate {
    public private(set) var localHover: Float = 0
    public private(set) var generation: Int64 = 0
    public private(set) var inFlightTicket: Int64?

    public init() {}

    /// Record a hover change and decide grid sync.
    /// `syncImmediately` mirrors the cycle-344 signature:
    /// reset/steppers pass true, slider drags false.
    public mutating func setHover(
        _ metres: Float, syncImmediately: Bool,
        connected: Bool, capURL: String?
    ) -> HoverSyncDecision {
        guard let clamped = HoverHeightSyncPolicy
            .clampedHover(metres) else { return .rejected }
        localHover = clamped
        generation += 1
        guard syncImmediately else {
            return .localOnly(reason: .syncNotRequested)
        }
        guard connected else {
            return .localOnly(reason: .disconnected)
        }
        guard let capURL, !capURL.isEmpty,
              let payload = HoverHeightSyncPolicy
                  .agentPreferencesPayload(hoverMetres: clamped)
        else { return .localOnly(reason: .capUnavailable) }
        inFlightTicket = generation
        return .post(capURL: capURL, payload: payload,
                     ticket: generation)
    }

    /// True only for the newest, still-current ticket.
    public func maySend(ticket: Int64) -> Bool {
        ticket == generation && ticket == inFlightTicket
    }

    /// Complete a POST: stale tickets are ignored (their
    /// result must not clear a newer in-flight POST).
    /// Returns true when this completion was current.
    @discardableResult
    public mutating func complete(ticket: Int64) -> Bool {
        guard maySend(ticket: ticket) else { return false }
        inFlightTicket = nil
        return true
    }

    /// Disconnect/background: cancel in-flight sync, keep
    /// the local value; nothing replays on reconnect (the
    /// next explicit change re-syncs).
    public mutating func disconnect() {
        generation += 1
        inFlightTicket = nil
    }

    /// Full teardown (#232): cancel + clear local override.
    public mutating func teardown() {
        disconnect()
        localHover = 0
    }
}
