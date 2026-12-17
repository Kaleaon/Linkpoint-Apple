// Linkpoint for iOS — Director playback machine (U-66, design §14).
//
// Swift-side mirror of the base `DirectorPlaybackMachine`
// (core/scene/DirectorPlayback.kt, base remote main 63b2ca34).
// idle → 2 s delay → playing → last view held 1 s → idle, plus
// the stop-keyframe hold. Escape/stop ends it; Loop restarts
// (delay included on each loop); a stop keyframe holds until
// resume; teleport / region crossing ends it (the bridge calls
// `endForTeleport`); the RLVa gate is checked at start, on every
// scrub / Go-to / lock, AND on every tick (D66.8) — a restriction
// appearing mid-play ends playback with return to the pre-play
// view.
//
// The machine is time-driven on `DirectorClock` (the clock U-72's
// recorder reuses): the bridge ticks it on a timer (~33 ms) and
// publishes the returned camera state through `driveCamera(to:)` —
// the machine keeps no second camera state. The machine owns no
// rendering; the recorder seam is `DirectorFrameClock`.
//
// The bridge drives the Swift player through the existing
// `updateCameraState` verb until the `lp_director_*` C-ABI verbs
// land (D66.19, proposed-only). The player never calls the core
// machine — there is no call to fake yet.

import Foundation

// MARK: - Clock

/// The Director playback clock: the wall clock the playback
/// machine runs on. U-72's recorder reuses this same clock.
protocol DirectorClock {
    func nowMs() -> Int64
}

/// The real wall clock.
struct SystemDirectorClock: DirectorClock {
    func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}

// MARK: - Lock resolver

/// Resolves lock targets to world positions (the session
/// implements this against the scene). A target that no longer
/// exists resolves to nil — the segment plays FREE, never aborts
/// (spec §6.3).
protocol DirectorLockResolver {
    /// The target's current position (global), or nil when it is gone.
    func resolveTarget(_ target: DirectorLockTargetValue) -> CameraVec3?

    /// True when the target is dancing — the lock snaps per step
    /// rather than lagging. False at v1: no dance-state signal
    /// exists yet (follow-up, recorded in DESIGN.md).
    func isDancing(_ target: DirectorLockTargetValue) -> Bool
}

extension DirectorLockResolver {
    func isDancing(_ target: DirectorLockTargetValue) -> Bool { false }
}

/// The v1 shell resolver: no scene feed exists in the shell yet,
/// so every target resolves to nil and every locked segment plays
/// free — the honest seam, never a fabricated position. The lock
/// target stays stored on the keyframe for the core machine once
/// the C-ABI lands.
struct NilDirectorLockResolver: DirectorLockResolver {
    func resolveTarget(_ target: DirectorLockTargetValue) -> CameraVec3? { nil }
}

// MARK: - Playback states

/// Playback states (spec §9): idle → delay → playing → hold →
/// idle, plus the stop-keyframe hold.
enum DirectorPlaybackStateValue: String, Equatable {
    /// Nothing playing.
    case idle
    /// Holding the first view for the start delay (default 2 s).
    case delay
    /// Playing the track.
    case playing
    /// Holding on a stop keyframe until the user resumes.
    case stopHold
    /// The last view, held 1 s after the track ends.
    case endHold

    var labelKey: L10nKey {
        switch self {
        case .idle: return L10n.Shell.Typed.EnumLabel.directorStateIdle
        case .delay: return L10n.Shell.Typed.EnumLabel.directorStateDelay
        case .playing: return L10n.Shell.Typed.EnumLabel.directorStatePlaying
        case .stopHold: return L10n.Shell.Typed.EnumLabel.directorStateStopHold
        case .endHold: return L10n.Shell.Typed.EnumLabel.directorStateEndHold
        }
    }
}

// MARK: - Recorder frame clock

/// The recorder seam's frame clock (survey (7)): the film keeps
/// real time — a late frame is repeated. Frame `index` covers the
/// wall-time window [index × 1000/fps, (index+1) × 1000/fps), so
/// any present time inside the window re-presents the same frame;
/// frames are never skipped to catch up. Pure, no state.
enum DirectorFrameClock {
    /// The frame index live at `elapsedMs` after playback started,
    /// at `fps`.
    static func frameIndexAt(elapsedMs: Int64, fps: Int) -> Int64 {
        precondition(fps > 0, "fps must be > 0")
        return elapsedMs * Int64(fps) / 1000
    }

    /// The presentation time of frame `index` at `fps` (ms after
    /// playback start).
    static func presentationTimeMs(frameIndex: Int64, fps: Int) -> Int64 {
        precondition(fps > 0, "fps must be > 0")
        return frameIndex * 1000 / Int64(fps)
    }
}

// MARK: - Player

/// The Director playback machine — the Swift mirror of core
/// `DirectorPlaybackMachine`. The bridge owns one instance and
/// ticks it while a track is playing.
final class DirectorPlayer {
    /// Start delay default: 2 s.
    static let defaultStartDelayMs: Int64 = 2000
    /// Last view held: 1 s.
    static let endHoldMs: Int64 = 1000
    /// Lock smoothing time constant: 0.15 s (per-frame factor
    /// 0.1052 at 60 fps).
    static let lockSmoothingSeconds: Double = 0.15

    private let clock: DirectorClock
    private let lockResolver: DirectorLockResolver

    /// The enforcement gate, read live (U-42 plugs the real gate
    /// here later; allow-all until then). Replaceable — the bridge
    /// owns the closure.
    var gate: DirectorGate

    /// The track being played (a snapshot at play start; edits
    /// publish a new track).
    private(set) var track: DirectorTrackValue?

    private(set) var state: DirectorPlaybackStateValue = .idle

    /// The playhead in track seconds.
    private(set) var trackTimeSeconds: Double = 0.0

    /// Why the last playback ended (gate denial reason, or nil).
    private(set) var lastDenial: String?

    /// True while the machine is driving the camera (any state but
    /// IDLE).
    var isActive: Bool { state != .idle }

    /// Wall time the current play started (the frame clock's
    /// origin).
    private var playStartedAtMs: Int64 = 0
    private var delayUntilMs: Int64 = 0
    private var endHoldUntilMs: Int64 = 0
    private var loop: Bool = false
    private var startDelayMs: Int64 = DirectorPlayer.defaultStartDelayMs
    private var returnView: CameraStateValue?
    private var lastTickMs: Int64 = 0
    private var currentRotation: CameraQuat = .identity
    private var wasLocked: Bool = false
    private var liveLock: DirectorLockTargetValue?
    /// True until the first live-lock tick seeds the blend from the
    /// live camera.
    private var liveLockArmed: Bool = false

    init(
        clock: DirectorClock = SystemDirectorClock(),
        gate: @escaping DirectorGate = { _ in .allow },
        lockResolver: DirectorLockResolver = NilDirectorLockResolver()
    ) {
        self.clock = clock
        self.gate = gate
        self.lockResolver = lockResolver
    }

    /// Publishes `newTrack` as the current track. Stops playback
    /// first (returning the view).
    func setTrack(_ newTrack: DirectorTrackValue) -> CameraStateValue? {
        let ret = isActive ? stopInternal() : nil
        track = newTrack
        return ret
    }

    /// Starts playback of the current track from `view` (the
    /// pre-play view, restored on any end). Returns false (and does
    /// not start) when the RLVa gate refuses, the track is missing,
    /// empty, unnamed, or invalid.
    func play(view: CameraStateValue, loop: Bool = false, startDelayMs: Int64 = DirectorPlayer.defaultStartDelayMs) -> Bool {
        guard let t = track else { return false }
        guard !t.keyframes.isEmpty, !t.name.trimmingCharacters(in: .whitespaces).isEmpty, t.isValid() else { return false }
        guard gateAction("director-playback") else { return false }
        lastDenial = nil
        self.loop = loop
        self.startDelayMs = startDelayMs
        returnView = view
        liveLock = nil
        trackTimeSeconds = 0.0
        playStartedAtMs = clock.nowMs()
        delayUntilMs = playStartedAtMs + startDelayMs
        lastTickMs = playStartedAtMs
        guard let first = DirectorSampler.sampleAt(track: t, timeSeconds: 0.0, resolveLock: resolveLock) else { return false }
        currentRotation = first.rotation
        wasLocked = false
        state = .delay
        return true
    }

    /// Ends playback and returns the pre-play view (or nil when
    /// idle).
    func stop() -> CameraStateValue? {
        stopInternal()
    }

    /// Ends playback for a teleport / region crossing (D66.1): same
    /// as `stop`, the reason is recorded.
    func endForTeleport() -> CameraStateValue? {
        stopInternal()
    }

    /// Moves the playhead to `timeSeconds` (GO TO / hold-playhead /
    /// GO TO START). RLVa-gated ("director-scrub"), clamped to [0,
    /// totalDuration]. While idle it publishes the scrubbed view at
    /// once; while playing it continues from there. Returns the view
    /// to publish, or nil on gate denial / no track.
    func scrubTo(_ timeSeconds: Double, currentCamera: CameraStateValue) -> CameraStateValue? {
        guard let t = track else { return nil }
        guard gateAction("director-scrub") else { return nil }
        let clamped = min(max(timeSeconds, 0.0), t.totalDuration())
        trackTimeSeconds = clamped
        lastTickMs = clock.nowMs()
        guard let frame = DirectorSampler.sampleAt(track: t, timeSeconds: clamped, resolveLock: resolveLock) else { return nil }
        currentRotation = frame.rotation
        wasLocked = frame.lock != nil
        var out = frame.cameraState
        out.rotation = currentRotation
        out.focus = frame.focus
        return out
    }

    /// Resumes from a stop-keyframe hold. Returns false when not
    /// holding.
    func resume() -> Bool {
        guard state == .stopHold else { return false }
        guard gateAction("director-playback") else { return false }
        lastTickMs = clock.nowMs()
        state = .playing
        return true
    }

    /// Sets the LIVE lock: with no keyframe, the lock turns the
    /// user's own camera. RLVa-gated ("director-lock"). Nil clears
    /// it. Returns false on gate denial.
    func setLiveLock(_ target: DirectorLockTargetValue?) -> Bool {
        if target != nil && !gateAction("director-lock") { return false }
        liveLock = target
        liveLockArmed = target != nil
        return true
    }

    /// The live lock target, if one is set.
    func currentLiveLock() -> DirectorLockTargetValue? { liveLock }

    /// Advances the machine one step. The bridge calls this on a
    /// timer (~33 ms) and publishes the returned state through
    /// `driveCamera(to:)`. Returns nil when nothing changes (idle
    /// with no live lock). The returned state is the view to
    /// publish — the pre-play view on any end.
    func tick(currentCamera: CameraStateValue) -> CameraStateValue? {
        let now = clock.nowMs()
        let t = track
        switch state {
        case .idle:
            guard let lock = liveLock else { return nil }
            guard let targetPos = lockResolver.resolveTarget(lock) else { return nil }
            // Live lock: steer the user's own camera (position stays).
            if liveLockArmed {
                currentRotation = currentCamera.rotation
                liveLockArmed = false
                lastTickMs = now
            }
            let desired = CameraQuat.lookAt(eye: currentCamera.position, target: targetPos)
            let dt = Double(max(now - lastTickMs, 0)) / 1000.0
            lastTickMs = now
            let factor = lockResolver.isDancing(lock) ? 1.0 : 1.0 - exp(-dt / DirectorPlayer.lockSmoothingSeconds)
            currentRotation = DirectorSampler.nlerp(currentRotation, desired, Float(factor))
            var out = currentCamera
            out.rotation = currentRotation
            out.focus = targetPos
            return out
        case .delay:
            guard let t = t else { return nil }
            if now >= delayUntilMs {
                state = .playing
                playStartedAtMs = now
                lastTickMs = now
                // The core re-enters tick here, so the PLAYING
                // branch's gate check runs on this same tick.
                if !gateAction("director-playback") {
                    return stopInternal()
                }
                return playFrame(t, dtSeconds: 0.0)
            }
            guard let first = DirectorSampler.sampleAt(track: t, timeSeconds: 0.0, resolveLock: resolveLock) else { return nil }
            currentRotation = first.rotation
            return first.cameraState
        case .playing:
            guard let t = t else { return nil }
            if !gateAction("director-playback") {
                return stopInternal()
            }
            let dtMs = max(now - lastTickMs, 0)
            lastTickMs = now
            let before = trackTimeSeconds
            trackTimeSeconds += Double(dtMs) / 1000.0
            // A stop keyframe in (before, now] holds the camera until resume.
            if let stopKf = t.keyframes.first(where: { $0.stop && $0.timeSeconds > before && $0.timeSeconds <= trackTimeSeconds }) {
                trackTimeSeconds = stopKf.timeSeconds
                state = .stopHold
                guard let frame = DirectorSampler.sampleAt(track: t, timeSeconds: trackTimeSeconds, resolveLock: resolveLock) else { return nil }
                currentRotation = frame.rotation
                wasLocked = frame.lock != nil
                return frame.cameraState
            }
            if trackTimeSeconds >= t.totalDuration() {
                trackTimeSeconds = t.totalDuration()
                state = .endHold
                endHoldUntilMs = now + DirectorPlayer.endHoldMs
                guard let frame = DirectorSampler.sampleAt(track: t, timeSeconds: trackTimeSeconds, resolveLock: resolveLock) else { return nil }
                currentRotation = frame.rotation
                wasLocked = frame.lock != nil
                return frame.cameraState
            }
            return playFrame(t, dtSeconds: Double(dtMs) / 1000.0)
        case .stopHold:
            guard let t = t else { return nil }
            if !gateAction("director-playback") {
                return stopInternal()
            }
            // Hold the stop keyframe's view (the camera waits for resume).
            guard let frame = DirectorSampler.sampleAt(track: t, timeSeconds: trackTimeSeconds, resolveLock: resolveLock) else { return nil }
            var out = frame.cameraState
            out.rotation = currentRotation
            return out
        case .endHold:
            guard let t = t else { return nil }
            if now >= endHoldUntilMs {
                if loop {
                    trackTimeSeconds = 0.0
                    delayUntilMs = now + startDelayMs
                    lastTickMs = now
                    state = .delay
                    guard let first = DirectorSampler.sampleAt(track: t, timeSeconds: 0.0, resolveLock: resolveLock) else { return nil }
                    currentRotation = first.rotation
                    return first.cameraState
                }
                return stopInternal()
            }
            guard let frame = DirectorSampler.sampleAt(track: t, timeSeconds: trackTimeSeconds, resolveLock: resolveLock) else { return nil }
            var out = frame.cameraState
            out.rotation = currentRotation
            return out
        }
    }

    /// The recorder seam (survey (7)): the frame index live at
    /// `nowMs` at `fps`, on the playback clock (wall time since
    /// play started; the film keeps real time, a late frame is
    /// repeated). -1 when not playing.
    func frameIndexAt(nowMs: Int64, fps: Int) -> Int64 {
        guard isActive else { return -1 }
        return DirectorFrameClock.frameIndexAt(elapsedMs: nowMs - playStartedAtMs, fps: fps)
    }

    /// Clears the machine (disconnect): idle, no track, no live lock.
    func reset() {
        state = .idle
        track = nil
        liveLock = nil
        liveLockArmed = false
        trackTimeSeconds = 0.0
        returnView = nil
        lastDenial = nil
        currentRotation = .identity
        wasLocked = false
    }

    private func resolveLock(_ target: DirectorLockTargetValue) -> CameraVec3? {
        lockResolver.resolveTarget(target)
    }

    private func gateAction(_ action: String) -> Bool {
        switch gate(action) {
        case .allow:
            return true
        case .deny(let reason):
            lastDenial = reason
            return false
        }
    }

    private func stopInternal() -> CameraStateValue? {
        guard isActive else { return nil }
        let ret = returnView
        state = .idle
        returnView = nil
        liveLock = nil
        return ret
    }

    /// One playing frame: sampled position/fov, rotation blended
    /// toward the lock (D66.14).
    private func playFrame(_ t: DirectorTrackValue, dtSeconds: Double) -> CameraStateValue? {
        guard let sampled = DirectorSampler.sampleAt(track: t, timeSeconds: trackTimeSeconds, resolveLock: resolveLock) else { return nil }
        let lock = sampled.lock
        let targetPos = lock.map { lockResolver.resolveTarget($0) } ?? nil
        if let lock = lock, let targetPos = targetPos {
            let desired = CameraQuat.lookAt(eye: sampled.position, target: targetPos)
            let factor = lockResolver.isDancing(lock) ? 1.0
                : 1.0 - exp(-dtSeconds / DirectorPlayer.lockSmoothingSeconds)
            currentRotation = DirectorSampler.nlerp(currentRotation, desired, Float(factor))
            wasLocked = true
            var out = sampled.cameraState
            out.rotation = currentRotation
            out.focus = targetPos
            return out
        }
        if wasLocked {
            // Locked → free transition: turn smoothly back onto the
            // path (D66.14).
            let factor = 1.0 - exp(-dtSeconds / DirectorPlayer.lockSmoothingSeconds)
            currentRotation = DirectorSampler.nlerp(currentRotation, sampled.rotation, Float(factor))
            wasLocked = false
        } else {
            currentRotation = sampled.rotation
        }
        let forward = currentRotation.rotate(CameraVec3(x: 1, y: 0, z: 0))
        let d = sampled.focusDistance
        let focus: CameraVec3
        if let d = d {
            focus = sampled.position + forward * d
        } else {
            focus = sampled.position + forward * DirectorSampler.defaultFocusDistanceMetres
        }
        var out = sampled.cameraState
        out.rotation = currentRotation
        out.focus = focus
        return out
    }
}
