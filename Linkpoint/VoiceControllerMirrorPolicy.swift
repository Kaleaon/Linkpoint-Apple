import Foundation

// MARK: - VoiceController mirror-job race (cycle 527)

//
// Android ba3b8bc1 (PR #346, shipped v2.0.0.433): the eight
// VoiceController mirror collectors (state, failure,
// participants, hasMicrophoneCapture, listenOnly,
// moderatorMuted, parcelVoice, events) launch UNDISPATCHED
// with a session-identity guard on every emission, and
// leave teardown cancels + joins the mirror jobs before
// resetting state. The ninth channel, audioFocusSuspended
// (Android head, PR #387), is credited separately and
// carried here as audioSessionSuspended. Uniform semantics
// follow cycle-526 Windows ca28662a / Linux 0bff96e0.
//
// iOS translation (never an Android/macOS copy): touch
// single-window shell, strict lifecycle. There is no
// UNDISPATCHED collector here; instead every mirrored
// emission must pass one atomic commit gate before any
// side effect runs, and the caller runs side effects only
// after the gate returns true — never inline inside the
// gate. scenePhase leaving .active and AVAudioSession
// interruption both cut push-to-talk (see PttRearmGate).
// Safe areas/notch do not affect voice mirroring.
// Policy only; live wiring into VoiceSessionCoordinator /
// SessionBridge is catch-up. UNVERIFIED-ON-APPLE.
//
// Defects in the origin slice, recorded, not copied:
// (1) No origin tests — VoiceControllerMirrorPolicyTests
//     covers every rule below.
// (2) Non-volatile session + unsynchronized check-then-act
//     — all gate state here is NSLock-protected and the
//     identity check + token record are one atomic commit.
// (3) Inline UNDISPATCHED side effects — commit returns a
//     verdict; effects run afterwards, outside the lock.
// (4) Unbounded NonCancellable join — teardown join is
//     bounded (default 250 ms, the Linux value); on
//     timeout the identity is quarantined, not awaited.
// (5) Stale collectors relied on teardown cancel —
//     teardown clears the current identity BEFORE joining,
//     so late emissions drop at the gate immediately.
// (6) parcelVoice nil was ignored, leaving a stale channel
//     URI — nil here is an explicit clear that commits.

/// The nine mirrored voice channels. The first eight are
/// Android ba3b8bc1's collectors; audioSessionSuspended is
/// the iOS name for Android's audioFocusSuspended (#387):
/// AVAudioSession interruption / route-loss suspension.
enum VoiceMirrorChannel: String, CaseIterable, Hashable {
    case state
    case failure
    case participants
    case hasMicrophoneCapture
    case listenOnly
    case moderatorMuted
    case parcelVoice
    case events
    case audioSessionSuspended
}

/// ABA-safe session identity: a reused sessionId after
/// teardown is a different identity because generation
/// only ever increases.
struct VoiceMirrorIdentity: Hashable {
    let sessionId: String
    let generation: UInt64
}

enum VoiceMirrorTeardownOutcome: Equatable {
    /// Bounded join finished inside the timeout.
    case joined
    /// Join timed out; identity quarantined, never awaited.
    case quarantined
    /// Identity was not current (stale or already torn down).
    case notCurrent
}

/// Atomic commit gate for mirrored voice emissions.
final class VoiceMirrorGate {
    /// Default bounded-join budget, matching Linux cycle 526.
    static let defaultJoinTimeoutMs = 250

    private let lock = NSLock()
    private var current: VoiceMirrorIdentity?
    private var nextGeneration: UInt64 = 0
    private var lastSequence: [VoiceMirrorChannel: UInt64] = [:]
    private var quarantined: Set<VoiceMirrorIdentity> = []
    private var activeChannelUri: String?

    init() {}

    /// Begin mirroring a session. Returns the new identity,
    /// or nil if the generation space is exhausted (never
    /// wraps — a wrapped generation would break ABA safety).
    /// Any previous current identity stops being current
    /// atomically, so its collectors drop at once.
    func beginSession(sessionId: String) -> VoiceMirrorIdentity? {
        lock.lock()
        defer { lock.unlock() }
        guard nextGeneration < UInt64.max else { return nil }
        nextGeneration += 1
        let identity = VoiceMirrorIdentity(
            sessionId: sessionId, generation: nextGeneration
        )
        current = identity
        lastSequence = [:]
        activeChannelUri = nil
        return identity
    }

    func isCurrent(_ identity: VoiceMirrorIdentity) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return current == identity && !quarantined.contains(identity)
    }

    /// Atomic token+generation commit: the emission is
    /// accepted only if `identity` is still current, not
    /// quarantined, and `sequence` is newer than the last
    /// committed sequence on that channel. Check and record
    /// happen under one lock hold; the caller performs the
    /// side effect only after this returns true.
    func commit(
        _ identity: VoiceMirrorIdentity,
        channel: VoiceMirrorChannel,
        sequence: UInt64
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard current == identity,
              !quarantined.contains(identity) else { return false }
        if let last = lastSequence[channel], sequence <= last {
            return false
        }
        lastSequence[channel] = sequence
        return true
    }

    /// parcelVoice with explicit nil semantics: a nil URI
    /// clears the active channel (origin defect 6) instead
    /// of being ignored. Commits through the same gate.
    func commitParcelVoice(
        _ identity: VoiceMirrorIdentity,
        sequence: UInt64,
        channelUri: String?
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard current == identity,
              !quarantined.contains(identity) else { return false }
        if let last = lastSequence[.parcelVoice], sequence <= last {
            return false
        }
        lastSequence[.parcelVoice] = sequence
        activeChannelUri = (channelUri?.isEmpty == true) ? nil : channelUri
        return true
    }

    func currentChannelUri() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return activeChannelUri
    }

    func isQuarantined(_ identity: VoiceMirrorIdentity) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return quarantined.contains(identity)
    }

    /// Teardown: clear current identity FIRST (late
    /// emissions drop immediately, defect 5), then run the
    /// caller's bounded join outside the lock. `join`
    /// receives the timeout in milliseconds and returns
    /// true iff every mirror task finished within it; on
    /// false the identity is quarantined (defect 4) and
    /// its emissions are rejected forever, while a fresh
    /// beginSession with the same sessionId gets a new
    /// generation and works normally.
    func teardown(
        _ identity: VoiceMirrorIdentity,
        joinTimeoutMs: Int = VoiceMirrorGate.defaultJoinTimeoutMs,
        join: (Int) -> Bool
    ) -> VoiceMirrorTeardownOutcome {
        lock.lock()
        guard current == identity else {
            lock.unlock()
            return .notCurrent
        }
        current = nil
        lastSequence = [:]
        activeChannelUri = nil
        lock.unlock()

        if join(max(0, joinTimeoutMs)) {
            return .joined
        }
        lock.lock()
        quarantined.insert(identity)
        lock.unlock()
        return .quarantined
    }
}

/// Push-to-talk rearm gate, iOS form: the hold-to-talk
/// touch control may activate only from a fresh press.
/// Any cut — teardown, audio-session suspension, scene
/// leaving .active, moderator mute — forces PTT off and
/// requires the finger to fully release and press again;
/// a still-held finger never silently rearms.
final class PttRearmGate {
    private let lock = NSLock()
    private var held = false
    private var needsRelease = false
    private var active = false

    init() {}

    var isActive: Bool {
        lock.lock()
        defer { lock.unlock() }
        return active
    }

    /// Touch down. Returns true iff PTT became active.
    /// A press while a cut still awaits release is ignored.
    @discardableResult
    func press() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if held { return active }
        held = true
        guard !needsRelease else { return false }
        active = true
        return true
    }

    /// Touch up: always deactivates and rearms for the
    /// next fresh press.
    func release() {
        lock.lock()
        defer { lock.unlock() }
        held = false
        needsRelease = false
        active = false
    }

    /// Forced cut (teardown / suspension / background /
    /// moderator mute): PTT off now; if the finger is
    /// still down it must release before any rearm.
    func cut() {
        lock.lock()
        defer { lock.unlock() }
        active = false
        if held { needsRelease = true }
    }
}
