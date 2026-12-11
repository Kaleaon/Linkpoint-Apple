// TeleportSession.swift — retry-teleport race hardening, iOS shell-side
// mirror (mirror cycle 15, 2026-12-01).
//
// Mirrors the base/Android landing in Linkpoint-Android remote main
// 37e6d3af (Android sessions 236/237): the teleport-attempt epoch guard
// — every teleport session state is stamped with the id of the attempt
// it started under, so a stale attempt's async failure can neither
// clobber a newer retry's session nor resurrect a session teardown
// already cleared.
//
// This is a pure-Swift model + store. The iOS shell has no live
// teleport session yet: the bridge calls the core's teleport verbs
// (`teleportHome`, `teleportToLandmark`) but does NOT observe the
// core's `teleportSession` StateFlow yet (TODO(first-Xcode-build):
// `session.teleportSession.value` → converter, mirroring
// `refreshCameraState`). Until that observation lands, the store below
// is the shell-side mirror: the bridge stamps it when a teleport verb
// is invoked and publishes it as `teleportSession`. It tracks the
// shell's own attempts only — it never claims to know what the grid
// did. See docs/TELEPORT-SESSION-IOS.md for the full base/Android
// surface table, the test vectors, and the honest gaps.
//
// iOS parameters honoured: no UI is invented here (no teleport overlay
// — the view layer adds one when a live session exists); the store is
// value/state only, safe to drive from the @MainActor bridge.

import Foundation

/// Teleport phases, mirroring the base `TeleportPhase`
/// (`Models.kt:105-115`, remote Linkpoint-Android 37e6d3af).
/// Raw values are the wire names (`wireName` on the Kotlin side).
enum TeleportPhase: String, Equatable {
    case initiating = "initiating"
    case contacting = "contacting"
    case preparing = "preparing"
    case arriving = "arriving"
    case completed = "completed"
    case failed = "failed"
    case cancelled = "cancelled"

    /// The wire name, as the base spells it (`TeleportPhase.wireName`).
    var wireName: String { rawValue }
}

/// Typed teleport target so retries relaunch the exact destination
/// kind (Home, landmark UUID, region handle + coords, or named region /
/// SLurl) rather than falling back to Home.
enum TeleportTarget: Equatable, Hashable {
    case home
    case landmark(id: String, name: String)
    case regionHandle(handle: UInt64, x: Float, y: Float, z: Float, label: String)
    case namedRegion(regionName: String, x: Float, y: Float, z: Float, gridHost: String? = nil)

    /// User-facing destination label for progress UI and logs.
    var displayLabel: String {
        switch self {
        case .home:
            return "Home"
        case .landmark(_, let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Landmark" : trimmed
        case .regionHandle(_, let x, let y, let z, let label):
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return "Region (\(Int(x)), \(Int(y)), \(Int(z)))"
        case .namedRegion(let regionName, let x, let y, let z, _):
            return "\(regionName) (\(Int(x)), \(Int(y)), \(Int(z)))"
        }
    }

    /// Infer a typed target from a legacy string-only destination.
    static func inferred(from destination: String) -> TeleportTarget {
        let trimmed = destination.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased() == "home" {
            return .home
        }
        if let parsed = SlurlParser.parse(trimmed) {
            return .namedRegion(
                regionName: parsed.region,
                x: Float(parsed.x),
                y: Float(parsed.y),
                z: Float(parsed.z),
                gridHost: parsed.gridHost
            )
        }
        return .namedRegion(regionName: trimmed.isEmpty ? "Destination" : trimmed, x: 128, y: 128, z: 30, gridHost: nil)
    }
}

/// One teleport attempt's session state, mirroring the base
/// `TeleportSessionState` (`Models.kt:118-136`, remote
/// Linkpoint-Android 37e6d3af).
///
/// `attemptId` is the monotonic id of the teleport attempt this state
/// belongs to, stamped by `TeleportSessionStore.startTeleportSession`
/// (session 236). Async failures carry the attempt id they belong to
/// and only mark the session FAILED while it still matches. 0 =
/// unstamped (legacy — a state built before the epoch existed).
struct TeleportSessionState: Equatable {
    var active: Bool = true
    var destination: String
    var regionName: String? = nil
    var phase: TeleportPhase = .initiating
    var stepPercent: Int = 10
    var statusText: String = ""
    var error: String? = nil
    /// When this attempt started. The base stores epoch millis
    /// (`System.currentTimeMillis()`); the shell mirror uses `Date`
    /// — the first-Xcode-build converter maps millis to
    /// `Date(timeIntervalSince1970: millis / 1000)`.
    var startedAt: Date = Date()
    var completedAt: Date? = nil
    /// Monotonic id of the teleport attempt this state belongs to.
    var attemptId: Int64 = 0
    /// Typed target for reliable retry (Home, landmark UUID, region
    /// handle, or named region / SLurl).
    var target: TeleportTarget? = nil
}

/// Monotonic teleport-attempt epoch, mirroring the base's
/// `teleportAttemptIds` (`AtomicLong(0)`) + `nextTeleportAttemptId()`
/// (`ViewerSession.kt:85-86`, remote Linkpoint-Android 37e6d3af).
/// The first id handed out is 1 (`incrementAndGet` semantics).
/// Lock-guarded (Swift has no `AtomicLong` in the standard library),
/// so a background feed could stamp ids safely; in practice the
/// store is driven from the @MainActor bridge.
final class TeleportAttemptEpoch {
    private let lock = NSLock()
    private var counter: Int64 = 0

    func next() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        return counter
    }
}

/// The shell-side teleport session store: the epoch-guarded session
/// state machine, mirroring `ViewerSession`'s teleport-session verbs
/// (`ViewerSession.kt:290-374`, remote Linkpoint-Android 37e6d3af).
/// Pure state — no network, no coroutines, no timers. The bridge owns
/// one instance and publishes `session` as `teleportSession`.
final class TeleportSessionStore {
    private let epoch = TeleportAttemptEpoch()

    /// The current teleport session, or nil when none is active.
    /// Mirrors the base's `_teleportSession` StateFlow value.
    private(set) var session: TeleportSessionState?

    /// Start a session for a typed `TeleportTarget`:
    /// INITIATING at 15%, stamped with a fresh attempt id.
    @discardableResult
    func startTeleportSession(target: TeleportTarget) -> TeleportSessionState {
        let label = target.displayLabel
        let state = TeleportSessionState(
            active: true,
            destination: label,
            phase: .initiating,
            stepPercent: 15,
            statusText: "Resolving \(label)...",
            startedAt: Date(),
            attemptId: epoch.next(),
            target: target
        )
        session = state
        return state
    }

    /// Start a session for `destination` (`ViewerSession.kt:290-301`):
    /// INITIATING at 15%, stamped with a fresh attempt id.
    @discardableResult
    func startTeleportSession(destination: String, target: TeleportTarget? = nil) -> TeleportSessionState {
        let state = TeleportSessionState(
            active: true,
            destination: destination,
            phase: .initiating,
            stepPercent: 15,
            statusText: "Resolving \(destination)...",
            startedAt: Date(),
            attemptId: epoch.next(),
            target: target ?? TeleportTarget.inferred(from: destination)
        )
        session = state
        return state
    }

    /// Advance the session (`ViewerSession.kt:303-330`): a nil session
    /// starts a fresh stamped one (destination `regionName` or
    /// "Destination"); an existing session is copied forward, keeping
    /// its attempt id and target, with the percent clamped to 0...100.
    func updateTeleportProgress(
        phase: TeleportPhase,
        stepPercent: Int,
        statusText: String,
        regionName: String? = nil
    ) {
        let validPercent = min(max(stepPercent, 0), 100)
        if let current = session {
            session = TeleportSessionState(
                active: current.active,
                destination: current.destination,
                regionName: regionName ?? current.regionName,
                phase: phase,
                stepPercent: validPercent,
                statusText: statusText.isEmpty ? current.statusText : statusText,
                error: current.error,
                startedAt: current.startedAt,
                completedAt: current.completedAt,
                attemptId: current.attemptId,
                target: current.target
            )
        } else {
            session = TeleportSessionState(
                active: true,
                destination: regionName ?? "Destination",
                regionName: regionName,
                phase: phase,
                stepPercent: validPercent,
                statusText: statusText,
                startedAt: Date(),
                attemptId: epoch.next(),
                target: regionName.map { TeleportTarget.inferred(from: $0) }
            )
        }
    }

    /// Mark the teleport session FAILED (`ViewerSession.kt:340-361`).
    /// When `attemptId` is given, the failure belongs to that attempt
    /// and is applied only while it is still the current one: a stale
    /// attempt's async failure must not clobber a newer retry's
    /// session, and it must not resurrect a session teardown already
    /// cleared (a nil session with a guarded id returns early instead
    /// of fabricating a FAILED state). Callers without an id (message
    /// handlers, timeouts) keep the legacy unguarded behaviour,
    /// including fabricating a FAILED state when the session is nil.
    func failTeleportSession(reason: String, attemptId: Int64? = nil) {
        if let attemptId, session?.attemptId != attemptId { return }
        if let current = session {
            session = TeleportSessionState(
                active: current.active,
                destination: current.destination,
                regionName: current.regionName,
                phase: .failed,
                stepPercent: current.stepPercent,
                statusText: "Teleport failed: \(reason)",
                error: reason,
                startedAt: current.startedAt,
                completedAt: current.completedAt,
                attemptId: current.attemptId,
                target: current.target
            )
        } else {
            session = TeleportSessionState(
                active: true,
                destination: "Destination",
                phase: .failed,
                stepPercent: 0,
                statusText: "Teleport failed: \(reason)",
                error: reason,
                startedAt: Date(),
                attemptId: epoch.next()
            )
        }
    }

    /// Mark the session COMPLETED (`ViewerSession.kt:363-375`): 100%,
    /// "Arrived at destination", `completedAt` stamped. The base then
    /// clears the session after a 500 ms delay from its own scope;
    /// the shell mirror does NOT fake that timer — the bridge clears
    /// via `clearSession()` (or the core flow, once observed).
    func completeTeleportSession(regionName: String? = nil) {
        guard let current = session else { return }
        session = TeleportSessionState(
            active: current.active,
            destination: current.destination,
            regionName: regionName ?? current.regionName,
            phase: .completed,
            stepPercent: 100,
            statusText: "Arrived at destination",
            error: current.error,
            startedAt: current.startedAt,
            completedAt: Date(),
            attemptId: current.attemptId,
            target: current.target
        )
    }

    /// Clear the session (`ViewerSession.kt:377-382`, teardown half).
    /// The core also resets its `teleportAskedAt` / retry bookkeeping
    /// here; the shell has no such bookkeeping yet.
    func cancelTeleportSession() {
        session = nil
    }

    /// Clear the session after completion (the shell-side half of the
    /// base's 500 ms delayed clear in `completeTeleportSession`).
    func clearSession() {
        session = nil
    }

    /// Retry the current teleport (`ViewerSession.kt:385-418`, session
    /// 236). Synchronous when disconnected: fails the session with
    /// "Not connected to Second Life" and returns WITHOUT launching
    /// any async work, so the post-call state is deterministic — this
    /// is the s203 flake fix (the old shape launched an async attempt
    /// that threw at `requireConnected()` and failed the freshly
    /// started INITIATING session before the caller could observe it).
    /// On the connected path a fresh session is started and its
    /// attempt id captured; `launch` is the caller's async launcher
    /// (e.g. a Task in the bridge) and receives the destination plus
    /// the new attempt id, so work that throws before starting can
    /// fail under that id (`failTeleportSession(reason:attemptId:)`).
    /// The base's `teleport()` already fails under its own attempt
    /// id, so the guarded catch only fires when it throws before
    /// starting (e.g. a logout raced the retry). The base's `home`
    /// branch calls `teleportHome()` directly rather than in a
    /// coroutine — the bridge's launcher does the same by dispatching
    /// on the destination. When `launch` is nil the fresh INITIATING
    /// session is left in place for the live leg to drive.
    /// Replace the store's mirror from an external core state while
    /// preserving the last known typed `TeleportTarget` if the core
    /// state has none.
    func adoptCoreSession(_ core: TeleportSessionState?) {
        guard var core else {
            session = nil
            return
        }
        if core.target == nil {
            core.target = session?.target ?? TeleportTarget.inferred(from: core.destination)
        }
        session = core
    }

    /// Retry the current teleport (`ViewerSession.kt:385-418`, session
    /// 236) using the stored typed `TeleportTarget`. Preserves the
    /// synchronous disconnected failure rule and monotonic attempt id.
    func retryTeleportTarget(isConnected: Bool, launch: ((TeleportTarget, Int64) -> Void)? = nil) {
        guard let current = session else { return }
        let target = current.target ?? TeleportTarget.inferred(from: current.destination)
        if !isConnected {
            failTeleportSession(reason: "Not connected to Second Life")
            return
        }
        let attempt = startTeleportSession(target: target).attemptId
        launch?(target, attempt)
    }

    /// Legacy string-based retry wrapper kept for existing callers and tests.
    func retryTeleport(isConnected: Bool, launch: ((String, Int64) -> Void)? = nil) {
        guard let current = session else { return }
        let destination = current.destination
        let target = current.target ?? TeleportTarget.inferred(from: destination)
        if !isConnected {
            failTeleportSession(reason: "Not connected to Second Life")
            return
        }
        let attempt = startTeleportSession(destination: destination, target: target).attemptId
        launch?(destination, attempt)
    }
}
