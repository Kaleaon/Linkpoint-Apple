// Linkpoint for iOS — XR session state machine (U-33, mirror
// cycle 71; design §9, session 274).
//
// The pure-Swift mirror of the controller half of the Android
// trunk's `core/.../xr/XrSession.kt` (Linkpoint-Android session
// 274, Dec 2, 2026 — UNCOMMITTED on the trunk at mirror time:
// local working tree only, blob SHA pinned in the cycle-71
// vectors; cycle 72 re-verifies against the landed trunk).
// Design §9 is the authority; the trunk file is the cross-check,
// not the pin.
//
// Legal edges (only these exist):
// `IDLE --probeRuntime()--> PROBING --> READY | NO_RUNTIME | ERROR`,
// `READY --beginSession()--> SESSION_RUNNING`,
// `SESSION_RUNNING --endSession()--> SESSION_STOPPED`,
// `NO_RUNTIME | SESSION_STOPPED | ERROR --reset()--> IDLE`.
// Anything else is a programmer error. A probe that throws is
// latched as `ERROR` (with `lastError`) instead of propagating —
// the oracle's rule (XR-NOTES.md: `loadLibraries` latches every
// failure and reports it as state).
//
// The controller owns no native handle — the native session
// (bridge step 2) attaches behind it on a device.
//
// NAME COLLISION PIN — read before the first Xcode build: if this
// seam ever lands in linkpoint-base commonMain, the core's Kotlin
// `XrSessionState` / `XrSessionController` WILL be exported into
// Swift under exactly these names when the base XCFramework is
// linked, and these shell types must be renamed or prefixed first.
// The seam is trunk-only today (no base XR surface exists), so the
// trunk names stand here — the same pin the cycle-70 VoiceEngine
// file carries for the voice engine.
//
// TRANSLATION NOTE (Kotlin → Swift): Kotlin `check` throws
// `IllegalStateException` on an illegal edge; Swift has no
// equivalent in this repo's mirrors — the house form is
// `precondition` (EnvironmentLight, PunctualLight, WaterGlint all
// mirror trunk `require` this way). An illegal transition traps
// where Kotlin's check throws — the contract ("only the legal
// edges exist") is identical, the failure mode is the Swift one.

import Foundation

/// Session lifecycle states. Only the edges in
/// `XrSessionController` exist.
enum XrSessionState {
    case idle
    case probing
    case noRuntime
    case ready
    case sessionRunning
    case sessionStopped
    case error
}

/// The session state machine. Legal edges:
/// `idle --probeRuntime()--> probing --> ready | noRuntime | error`,
/// `ready --beginSession()--> sessionRunning`,
/// `sessionRunning --endSession()--> sessionStopped`,
/// `noRuntime | sessionStopped | error --reset()--> idle`.
/// Anything else traps on a failed precondition. A probe that
/// throws is latched as `error` (with `lastError`) instead of
/// propagating.
final class XrSessionController {
    private let probe: XrRuntimeProbe

    private(set) var state: XrSessionState = .idle

    /// Runtime name from the last successful probe, nil before /
    /// after a reset.
    private(set) var runtimeName: String?

    /// The probe error that put the controller in `error`, if any.
    private(set) var lastError: Error?

    init(probe: XrRuntimeProbe) {
        self.probe = probe
    }

    func probeRuntime() {
        precondition(state == .idle, "probeRuntime() requires idle, was \(state)")
        state = .probing
        do {
            switch try probe.probe() {
            case .present(let name):
                runtimeName = name
                state = .ready
            case .absent, .loaderMissing:
                runtimeName = nil
                state = .noRuntime
            }
        } catch {
            lastError = error
            state = .error
        }
    }

    func beginSession() {
        precondition(state == .ready, "beginSession() requires ready, was \(state)")
        state = .sessionRunning
    }

    func endSession() {
        precondition(state == .sessionRunning, "endSession() requires sessionRunning, was \(state)")
        state = .sessionStopped
    }

    func reset() {
        precondition(
            state == .noRuntime || state == .sessionStopped || state == .error,
            "reset() requires noRuntime, sessionStopped or error, was \(state)"
        )
        state = .idle
        runtimeName = nil
        lastError = nil
    }
}
