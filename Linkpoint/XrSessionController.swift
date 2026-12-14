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
#if os(visionOS) && canImport(ARKit)
    import ARKit
    import QuartzCore
#endif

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

    /// Latest head position in SL Z-up metres.
    private(set) var latestHeadPosition: [Double] = [0.0, 0.0, 0.0]

    /// Latest head orientation quaternion `[x, y, z, w]` in SL Z-up frame.
    private(set) var latestHeadOrientation: [Double] = [0.0, 0.0, 0.0, 1.0]

    /// Optional observer invoked whenever a new head pose is delivered.
    var onHeadPoseUpdated: ((_ position: [Double], _ orientation: [Double]) -> Void)?

    #if os(visionOS) && canImport(ARKit)
        private var arkitSession: ARKitSession?
        private var worldTrackingProvider: WorldTrackingProvider?
        private var posePollingTask: Task<Void, Never>?
    #endif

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
        #if os(visionOS) && canImport(ARKit)
            startVisionOsSpatialTracking()
        #endif
    }

    func endSession() {
        precondition(state == .sessionRunning, "endSession() requires sessionRunning, was \(state)")
        #if os(visionOS) && canImport(ARKit)
            stopVisionOsSpatialTracking()
        #endif
        state = .sessionStopped
    }

    func reset() {
        precondition(
            state == .noRuntime || state == .sessionStopped || state == .error,
            "reset() requires noRuntime, sessionStopped or error, was \(state)"
        )
        #if os(visionOS) && canImport(ARKit)
            stopVisionOsSpatialTracking()
        #endif
        state = .idle
        runtimeName = nil
        lastError = nil
        latestHeadPosition = [0.0, 0.0, 0.0]
        latestHeadOrientation = [0.0, 0.0, 0.0, 1.0]
    }

    /// Feeds a validated SL Z-up head pose into the controller and notifies observers.
    func updateHeadPose(position: [Double], orientation: [Double]) {
        guard position.count == 3,
              orientation.count == 4,
              position.allSatisfy(\.isFinite),
              orientation.allSatisfy(\.isFinite) else {
            return
        }
        latestHeadPosition = position
        latestHeadOrientation = orientation
        onHeadPoseUpdated?(position, orientation)
    }

    /// Computes stereo eye views from the latest tracked head pose.
    func currentEyeViews(
        ipdMeters: Double = XrCameraRig.defaultIPDMeters
    ) -> (left: XrCameraRig.EyeView, right: XrCameraRig.EyeView) {
        let left = XrCameraRig.eyeView(
            headPosition: latestHeadPosition,
            headOrientation: latestHeadOrientation,
            eye: .left,
            ipdMeters: ipdMeters
        )
        let right = XrCameraRig.eyeView(
            headPosition: latestHeadPosition,
            headOrientation: latestHeadOrientation,
            eye: .right,
            ipdMeters: ipdMeters
        )
        return (left: left, right: right)
    }

    #if os(visionOS) && canImport(ARKit)
        private func startVisionOsSpatialTracking() {
            guard WorldTrackingProvider.isSupported else { return }
            stopVisionOsSpatialTracking()
            let session = ARKitSession()
            let tracking = WorldTrackingProvider()
            arkitSession = session
            worldTrackingProvider = tracking
            posePollingTask = Task { [weak self] in
                do {
                    try await session.run([tracking])
                } catch {
                    return
                }
                while !Task.isCancelled {
                    if tracking.state == .running,
                       let anchor = tracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()),
                       anchor.isTracked {
                        let t = anchor.originFromAnchorTransform
                        let cols: [[Double]] = [
                            [Double(t.columns.0.x), Double(t.columns.0.y), Double(t.columns.0.z), Double(t.columns.0.w)],
                            [Double(t.columns.1.x), Double(t.columns.1.y), Double(t.columns.1.z), Double(t.columns.1.w)],
                            [Double(t.columns.2.x), Double(t.columns.2.y), Double(t.columns.2.z), Double(t.columns.2.w)],
                            [Double(t.columns.3.x), Double(t.columns.3.y), Double(t.columns.3.z), Double(t.columns.3.w)],
                        ]
                        let pose = XrCameraRig.headPoseFromYUpTransform(cols)
                        self?.updateHeadPose(position: pose.position, orientation: pose.orientation)
                    }
                    try? await Task.sleep(for: .nanoseconds(11_111_111)) // ~90 Hz head-pose poll
                }
            }
        }

        private func stopVisionOsSpatialTracking() {
            posePollingTask?.cancel()
            posePollingTask = nil
            arkitSession?.stop()
            arkitSession = nil
            worldTrackingProvider = nil
        }
    #endif
}
