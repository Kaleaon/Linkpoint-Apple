// Linkpoint for iOS — voice gate (base 5569886f, mirror cycle 6).
//
// Swift-side mirror of linkpoint-base `VoiceAvailability.fromFeatures`
// (base remote main 5569886f, "Voice gate: default to WebRTC like
// official viewer 26.5.1"). Following the official viewer at release
// 26.5.1 — where Vivox is fully removed and WebRTC is the only voice
// module — every region selects WebRTC: an explicit "webrtc", an
// empty/absent VoiceServerType, and any legacy value ("vivox") alike,
// because no second stack exists to select. Only a region that never
// answered at all (null features) stays Unknown.
//
// THE GATE IS A POLICY RULE, NOT A CALL. This file builds no voice
// engine, starts no session, and joins no channel. It answers one
// question — "may voice initialise in this region?" — so the session
// UI can surface it. The strictness lives per-parcel at JOIN time
// (core `VoiceChannelSession.join`, untouched): a parcel whose
// ParcelVoiceInfo reports a non-WebRTC server type, or no channel,
// refuses the join there. See docs/VOICE-GATE-IOS.md.
//
// This file is pure Swift (Foundation only) — it bridges nothing and
// compiles standalone. The live value comes from the core, not from
// here: `ViewerSession.voice.availability` (a StateFlow the core
// drives from SimulatorFeatures on every region entry) is read by
// `SessionBridge.refreshVoiceAvailability()` and mapped through
// `init(core:)` — the shell NEVER re-fetches SimulatorFeatures
// itself, and `fromFeatures` below is the parity mirror (and the
// test-vector target), not a second fetch path.
//
// NAME NOTE: this enum is deliberately named `VoiceAvailability`,
// the same as the core's sealed interface — it is the Swift mirror
// of that type, and the bridge refers to the core type qualified as
// `linkpoint_base.VoiceAvailability` wherever both names meet.
// The Kotlin/Native spelling of the core's nested cases
// (`VoiceAvailabilityUnknown` / `VoiceAvailabilityWebRtc` /
// `VoiceAvailabilityUnavailable`) is a first-Xcode-build pin —
// see `SessionBridge.mapCoreAvailability`.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): no Xcode, macOS SDK or iOS simulator
// exists on the Linux VM where this was written. The mapping in
// `SessionBridge` pins the generated nested-class names and the
// `StateFlow.value` read against the built framework; this file
// itself needs no framework and is the part that can be checked
// here (brace/paren scan + the doc's test vectors).

import Foundation

/// Whether voice may be initialised in the current region, from the
/// SimulatorFeatures `VoiceServerType` gate — the Swift mirror of
/// core `VoiceAvailability` (`VoiceTypes.kt:91-99` at base 5569886f).
enum VoiceAvailability: Equatable {
    /// SimulatorFeatures have not been fetched for this region yet.
    case unknown
    /// The WebRTC stack may initialise (any fetched features map).
    case webRTC
    /// Voice is forced off (kept for callers / parcel-level
    /// refusals; the features gate no longer produces it).
    case unavailable(reason: String)

    /// The gate (`VoiceTypes.kt:110-113`): the official viewer
    /// (26.5.1) has exactly one voice module, so any fetched
    /// features map selects WebRTC — "webrtc", empty and absent
    /// alike, and any legacy value ("vivox") has no stack left to
    /// select and defaults to WebRTC the same way the viewer's
    /// mismatch path does. Only a region that never answered at
    /// all (null) stays `.unknown`. The map's CONTENTS are
    /// deliberately not inspected: no value in it can select a
    /// second stack, because there is not one.
    static func fromFeatures(_ features: [String: Any?]?) -> VoiceAvailability {
        guard features != nil else { return .unknown }
        return .webRTC
    }

    /// One-line status for the session UI. Never claims a live
    /// voice session: `.webRTC` means the gate allows voice, not
    /// that a call is up (no engine is installed in this shell
    /// yet — see docs/VOICE-GATE-IOS.md).
    var statusText: String {
        switch self {
        case .unknown:
            return "Voice: status unknown — the region has not answered yet"
        case .webRTC:
            return "Voice: available (WebRTC)"
        case .unavailable(let reason):
            return "Voice unavailable: \(reason)"
        }
    }

    /// Whether a join may be attempted. `.unknown` PROCEEDS: the
    /// join's per-parcel check decides (`VoiceSession.kt:108-117`
    /// — "Unknown proceeds and lets the parcel check (and
    /// ultimately the provision POST) decide, for grids that never
    /// answer SimulatorFeatures"). Only `.unavailable` refuses.
    var permitsJoin: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

/// Live WebRTC voice call lifecycle state mirrored from
/// `linkpoint_base.VoiceSessionState` for the session UI.
enum VoiceCallState: Equatable {
    case idle
    case connecting
    case connected
    case closing
    case closed
    case failed(String)

    var isActive: Bool {
        switch self {
        case .connecting, .connected, .closing:
            return true
        case .idle, .closed, .failed:
            return false
        }
    }

    var statusText: String {
        switch self {
        case .idle:
            return "Voice call: not connected"
        case .connecting:
            return "Voice call: connecting…"
        case .connected:
            return "Voice call: connected"
        case .closing:
            return "Voice call: leaving…"
        case .closed:
            return "Voice call: disconnected"
        case .failed(let message):
            return "Voice call failed: \(message)"
        }
    }
}
