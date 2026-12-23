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
    case initiating
    case contacting
    case preparing
    case arriving
    case completed
    case failed
    case cancelled

    /// The wire name, as the base spells it (`TeleportPhase.wireName`).
    var wireName: String { rawValue }

    /// Terminal phases: the teleport is over (COMPLETED, FAILED,
    /// CANCELLED). Only terminal states offer Dismiss; only FAILED
    /// offers Retry. Defined here, not in TeleportProgressView's
    /// extension: that file is excluded from the SwiftPM core
    /// target, while NavigationCoordinator (included) reads this.
    var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        case .initiating, .contacting, .preparing, .arriving: return false
        }
    }
}

/// Typed teleport target so retries relaunch the exact destination
/// kind (Home, landmark UUID, SLurl, region handle + coords, or named
/// region) rather than falling back to Home.
enum TeleportTarget: Equatable, Hashable {
    case home
    case landmark(id: String, name: String)
    case slurl(SlurlDestination)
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
        case .slurl(let destination):
            return destination.toDisplayLabel()
        case .regionHandle(_, let x, let y, let z, let label):
            let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return "Region (\(Int(x)), \(Int(y)), \(Int(z)))"
        case .namedRegion(let regionName, let x, let y, let z, _):
            return "\(regionName) (\(Int(x)), \(Int(y)), \(Int(z)))"
        }
    }

    /// Alias for `displayLabel` used by shell callers.
    var displayDestination: String { displayLabel }
    var destinationLabel: String { displayDestination }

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
    /// Shell-side typed destination retained across core progress
    /// refreshes so `retryTeleport` can re-launch home, landmark,
    /// or SLurl targets without losing the landmark UUID or SLurl
    /// coordinates.
    var target: TeleportTarget?
    var regionName: String?
    var phase: TeleportPhase = .initiating
    var stepPercent: Int = 10
    var statusText: String = ""
    var error: String?
    /// Canonical teleport-failure reason code (mirror
    /// cycle 612, Android PR #851), nil when unclassified.
    var reasonCode: String?
    /// Expected server rejection: friendly text, never
    /// eligible for automatic bug reports.
    var expectedUserError: Bool = false
    /// When this attempt started. The base stores epoch millis
    /// (`System.currentTimeMillis()`); the shell mirror uses `Date`
    /// — the first-Xcode-build converter maps millis to
    /// `Date(timeIntervalSince1970: millis / 1000)`.
    var startedAt: Date = Date()
    var completedAt: Date?
    /// Monotonic id of the teleport attempt this state belongs to.
    var attemptId: Int64 = 0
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

    /// Active UI locale provider (configured by `SessionBridge` to read
    /// `appLocale` so local teleport states render in the active in-app
    /// language without restarting).
    var localeProvider: () -> Locale = { .current }

    /// Optional catalog lookup override used by unit tests (SwiftPM has no
    /// compiled `.xcstrings` app bundle). When nil, resolves through
    /// `String(localized:defaultValue:bundle:locale:)`.
    var stringResolver: ((_ key: String, _ defaultValue: String, _ locale: Locale) -> String)?

    /// The current teleport session, or nil when none is active.
    /// Mirrors the base's `_teleportSession` StateFlow value.
    private(set) var session: TeleportSessionState?

    private func localizedTemplate(
        _ key: StaticString,
        defaultValue: String.LocalizationValue,
        fallback: String
    ) -> String {
        let locale = localeProvider()
        let keyString = String(describing: key)
        if let stringResolver {
            return stringResolver(keyString, fallback, locale)
        }
        return LocalizedStrings.resolve(L10nKey(rawValue: keyString), locale: locale)
    }

    private func resolvingStatusText(destination: String) -> String {
        localizedTemplate(
            "session.teleport.resolving",
            defaultValue: "Resolving {destination}...",
            fallback: "Resolving {destination}..."
        ).replacingOccurrences(of: "{destination}", with: destination)
    }

    private func failedStatusText(reason: String) -> String {
        localizedTemplate(
            "session.teleport.failed",
            defaultValue: "Teleport failed: {reason}",
            fallback: "Teleport failed: {reason}"
        ).replacingOccurrences(of: "{reason}", with: reason)
    }

    /// Localized canonical failure message (cycle 612):
    /// resolves session.teleport.error.<code> in the active
    /// locale, falling back to English until fr/ja catalog
    /// entries land (G-612-1).
    private func classifiedMessage(
        _ classified: TeleportClassifiedFailure
    ) -> String {
        guard let key = classified.localizationKey else {
            return classified.message
        }
        let resolved: String
        if let stringResolver {
            resolved = stringResolver(
                key, classified.message, localeProvider()
            )
        } else {
            resolved = LocalizedStrings.resolve(
                L10nKey(rawValue: key), locale: localeProvider()
            )
        }
        return (resolved.isEmpty || resolved == key)
            ? classified.message : resolved
    }

    /// True when the active teleport session failed because the destination
    /// explicitly blocked teleport arrival.
    var isBlockedTeleportFailure: Bool {
        session?.reasonCode == TeleportFailurePolicy.codeBlocked
    }

    /// Classify a failed state in place so raw simulator
    /// tokens never reach the sheet (cycle 612).
    private func classifyFailed(
        _ state: inout TeleportSessionState
    ) {
        guard state.phase == .failed else { return }
        let classified = TeleportFailurePolicy.classifyFailure(
            state.error ?? state.statusText
        )
        let message = classifiedMessage(classified)
        state.error = message
        state.statusText = failedStatusText(reason: message)
        state.reasonCode = classified.reasonCode
        state.expectedUserError = classified.expectedUserError
    }

    private func arrivedStatusText() -> String {
        localizedTemplate(
            "session.teleport.arrived",
            defaultValue: "Arrived at destination",
            fallback: "Arrived at destination"
        )
    }

    private func fallbackDestinationText() -> String {
        localizedTemplate(
            "session.teleport.destination",
            defaultValue: "Destination",
            fallback: "Destination"
        )
    }

    /// Start a session for a typed `target` (`ViewerSession.kt:290-301`):
    /// INITIATING at 15%, stamped with a fresh attempt id.
    @discardableResult
    func startTeleportSession(target: TeleportTarget) -> TeleportSessionState {
        startTeleportSession(destination: target.displayLabel, target: target)
    }

    /// Start a session for `destination` (`ViewerSession.kt:290-301`):
    /// INITIATING at 15%, stamped with a fresh attempt id.
    @discardableResult
    func startTeleportSession(
        destination: String,
        target: TeleportTarget? = nil
    ) -> TeleportSessionState {
        let state = TeleportSessionState(
            active: true,
            destination: destination,
            target: target,
            phase: .initiating,
            stepPercent: 15,
            statusText: resolvingStatusText(destination: destination),
            startedAt: Date(),
            attemptId: epoch.next()
        )
        session = state
        return state
    }

    /// Advance the session (`ViewerSession.kt:303-330`): a nil session
    /// starts a fresh stamped one (destination `regionName` or
    /// localized "Destination"); an existing session is copied forward, keeping
    /// its attempt id and typed target, with the percent clamped to 0...100.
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
                target: current.target,
                regionName: regionName ?? current.regionName,
                phase: phase,
                stepPercent: validPercent,
                statusText: statusText.isEmpty ? current.statusText : statusText,
                error: current.error,
                startedAt: current.startedAt,
                completedAt: current.completedAt,
                attemptId: current.attemptId
            )
        } else {
            session = TeleportSessionState(
                active: true,
                destination: regionName ?? fallbackDestinationText(),
                target: regionName.map { TeleportTarget.inferred(from: $0) },
                regionName: regionName,
                phase: phase,
                stepPercent: validPercent,
                statusText: statusText,
                startedAt: Date(),
                attemptId: epoch.next()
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
        let classified = TeleportFailurePolicy.classifyFailure(reason)
        let message = classifiedMessage(classified)
        let statusText = failedStatusText(reason: message)
        if let current = session {
            session = TeleportSessionState(
                active: current.active,
                destination: current.destination,
                target: current.target,
                regionName: current.regionName,
                phase: .failed,
                stepPercent: current.stepPercent,
                statusText: statusText,
                error: message,
                reasonCode: classified.reasonCode,
                expectedUserError: classified.expectedUserError,
                startedAt: current.startedAt,
                completedAt: current.completedAt,
                attemptId: current.attemptId
            )
        } else {
            session = TeleportSessionState(
                active: true,
                destination: fallbackDestinationText(),
                phase: .failed,
                stepPercent: 0,
                statusText: statusText,
                error: message,
                reasonCode: classified.reasonCode,
                expectedUserError: classified.expectedUserError,
                startedAt: Date(),
                attemptId: epoch.next()
            )
        }
    }

    /// Returns `true` when `state` is a shell-stamped `.failed` session
    /// (`attemptId > 0`) that must not be cleared when the core
    /// `teleportSession` StateFlow is `nil` (for example, an unbacked
    /// SLurl teleport whose failure was stamped shell-side). Core-owned
    /// states carry `attemptId == 0`, so a `nil` core flow still clears
    /// completed or cancelled core sessions.
    static func shouldPreserveWhenCoreIsNil(_ state: TeleportSessionState?) -> Bool {
        guard let state else { return false }
        return state.phase == .failed && state.attemptId > 0
    }

    /// Mark the session COMPLETED (`ViewerSession.kt:363-375`): 100%,
    /// localized "Arrived at destination", `completedAt` stamped. The base then
    /// clears the session after a 500 ms delay from its own scope;
    /// the shell mirror does NOT fake that timer — the bridge clears
    /// via `clearSession()` (or the core flow, once observed).
    func completeTeleportSession(regionName: String? = nil) {
        guard let current = session else { return }
        session = TeleportSessionState(
            active: current.active,
            destination: current.destination,
            target: current.target,
            regionName: regionName ?? current.regionName,
            phase: .completed,
            stepPercent: 100,
            statusText: arrivedStatusText(),
            error: current.error,
            startedAt: current.startedAt,
            completedAt: Date(),
            attemptId: current.attemptId
        )
    }

    /// Synchronize the store with a snapshot mapped from the core's
    /// `teleportSession` flow. A nil snapshot clears the store; a
    /// non-nil snapshot updates phase, progress, region, status, and
    /// error while retaining the previously recorded typed `target`
    /// when the incoming snapshot does not carry one.
    @discardableResult
    func syncFromCore(_ coreState: TeleportSessionState?) -> TeleportSessionState? {
        guard var incoming = coreState else {
            session = nil
            return nil
        }
        if incoming.target == nil {
            incoming.target = session?.target
        }
        classifyFailed(&incoming)
        session = incoming
        return incoming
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

    /// Delayed completed clear (cycle 612, Android
    /// 6fbd5698): only clears the attempt that completed;
    /// a newer attempt inside the dismiss delay survives.
    func clearCompletedSession(completedAttemptId: Int64) {
        if TeleportFailurePolicy.shouldClearCompleted(
            currentAttemptId: session?.attemptId,
            completedAttemptId: completedAttemptId
        ) {
            session = nil
        }
    }

    /// Retry the current teleport (`ViewerSession.kt:385-418`, session
    /// 236). Synchronous when disconnected: fails the session with
    /// "Not connected to Second Life" and returns WITHOUT launching
    /// any async work, so the post-call state is deterministic — this
    /// is the s203 flake fix (the old shape launched an async attempt
    /// that threw at `requireConnected()` and failed the freshly
    /// started INITIATING session before the caller could observe it).
    /// On the connected path a fresh session is started and its
    /// attempt id captured; `launch` is the caller's launcher
    /// (e.g. the bridge) and receives the stored typed target plus
    /// the new attempt id, so work that throws before starting can
    /// fail under that id (`failTeleportSession(reason:attemptId:)`).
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
        classifyFailed(&core)
        session = core
    }

    /// Retry the current teleport (`ViewerSession.kt:385-418`, session
    /// 236) using the stored typed `TeleportTarget` (inferring one if
    /// legacy). Preserves the synchronous disconnected failure rule and
    /// monotonic attempt id.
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

    /// When `launch` is nil the fresh INITIATING session is left in
    /// place for the live leg to drive.
    func retryTeleport(isConnected: Bool, launch: ((TeleportTarget?, Int64) -> Void)? = nil) {
        guard let current = session else { return }
        let destination = current.destination
        let target = current.target
        if !isConnected {
            failTeleportSession(reason: "Not connected to Second Life")
            return
        }
        let attempt = startTeleportSession(destination: destination, target: target).attemptId
        launch?(target, attempt)
    }
}
