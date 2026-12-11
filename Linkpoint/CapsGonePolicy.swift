// CapsGonePolicy.swift — Mirror cycle 430 (iOS leg, STAGED).
//
// Contract mirror of Android 4fb59a32d6fb8802cef253ec697e024f4da0313d
// "fix(caps): seed/ExtEnvironment 404 is capability-gone, not a
// retryable crash" (5 files: ViewerSession, Caps,
// ErrorRecoveryManager + 2 tests), expressed in iOS parameters:
// touch / single-window / safe-area shell, strict app lifecycle.
// Pure policy only — no networking, no session wiring yet (the iOS
// shell has no caps supervisor surface to wire into; see
// CAPS-GONE-IOS.md). UNVERIFIED-ON-APPLE (no Xcode here).
//
// Semantics pinned from the Android commit, not invented:
//  - Seed cap and ExtEnvironment fetches throw a typed
//    CapabilityGoneException on HTTP 404/410; other non-OK statuses
//    stay ordinary (retryable) IO failures.
//  - PermanentFailureException is non-retryable in
//    ErrorRecoveryManager: one attempt, "<code>_GONE" telemetry,
//    no active-error / bug-report path.
//  - The caps supervisor drops stale caps, re-probes the seed with
//    doubling backoff, and disconnects for auto-relogin if the seed
//    stays gone (MAX_SEED_GONE_PROBES = 6; disconnect on the 7th
//    gone answer, i.e. initial fetch + 6 re-probes in the test).
//  - A gone ExtEnvironment is fetched once, forgotten, and never
//    disconnects; the fallback/fixed environment stays.
//  - Teardown clears capability URLs so a later login cannot reuse
//    a dead session's caps.

import Foundation

// MARK: - Typed failure

/// A failure retrying the same request cannot fix. The error-recovery
/// layer stops after the first attempt for these and does not raise
/// its active-error / bug-report path: a known grid condition is not
/// a crash. (Android: `PermanentFailureException : IOException`.)
public protocol PermanentFailure: Error {
    var message: String { get }
}

/// The simulator answered 404/410 for a capability URL: that
/// capability set no longer exists server-side (region restart,
/// agent re-established elsewhere, or a duplicate login revoked it).
/// Retrying the same dead URL can never succeed; only a fresh seed
/// (re-login / new region entry) or the sim re-creating the caps at
/// the same seed can restore them.
/// (Android: `CapabilityGoneException(status, what)`.)
public struct CapabilityGoneError: PermanentFailure, Equatable {
    public let status: Int
    public let what: String

    public init(status: Int, what: String) {
        self.status = status
        self.what = what
    }

    public var message: String {
        "\(what) answered HTTP \(status) (capability gone)"
    }
}

// MARK: - Status classification

public enum CapsGonePolicy {
    /// The two statuses that mean "capability gone" — exactly these,
    /// no others. 403/5xx/etc. remain ordinary failures.
    public static func isGone(status: Int) -> Bool {
        status == 404 || status == 410
    }

    public enum FetchOutcome: Equatable {
        /// 2xx-class answer: parse the body (caps map / environment).
        case ok
        /// 404/410: typed permanent failure, never retry the URL.
        case gone(CapabilityGoneError)
        /// Any other non-OK status: ordinary retryable IO failure
        /// ("<what> answered HTTP <status>").
        case httpFailure(status: Int, what: String)
    }

    /// Classify a seed-capability fetch answer.
    /// Android: `Caps.fetch` throws CapabilityGoneException(404/410,
    /// "Seed capability") before the generic !ok IOException.
    public static func classifySeedFetch(status: Int) -> FetchOutcome {
        classify(status: status, what: "Seed capability")
    }

    /// Classify an ExtEnvironment fetch answer.
    /// Android: `fetchEnvironmentOnce` throws
    /// CapabilityGoneException(404/410, "ExtEnvironment") before the
    /// generic !ok IOException.
    public static func classifyEnvironmentFetch(status: Int) -> FetchOutcome {
        classify(status: status, what: "ExtEnvironment")
    }

    private static func classify(status: Int, what: String) -> FetchOutcome {
        if isGone(status: status) {
            return .gone(CapabilityGoneError(status: status, what: what))
        }
        if (200 ... 299).contains(status) {
            return .ok
        }
        return .httpFailure(status: status, what: what)
    }
}

// MARK: - Error-recovery treatment

/// How the retry layer must treat a failed task. Mirrors
/// ErrorRecoveryManager: PermanentFailureException is caught before
/// the generic Exception path, removed from the retry queue, logged
/// as "<code>_GONE" telemetry, and returns — one attempt total, the
/// active error (bug-report path) is never raised.
public struct RetryTreatment: Equatable {
    /// Total attempts allowed, including the first.
    public let maxAttempts: Int
    /// Telemetry code to log, if any.
    public let telemetryCode: String?
    /// Whether the active-error / bug-report path may be raised.
    public let raisesActiveError: Bool

    public static func permanentFailure(taskCode: String) -> RetryTreatment {
        RetryTreatment(
            maxAttempts: 1,
            telemetryCode: "\(taskCode)_GONE",
            raisesActiveError: false
        )
    }

    /// Ordinary failures keep the existing retry budget
    /// (Android callers pass maxRetries = 3 for caps refresh).
    public static func transientFailure(maxRetries: Int) -> RetryTreatment {
        RetryTreatment(
            maxAttempts: maxRetries,
            telemetryCode: nil,
            raisesActiveError: true
        )
    }
}

// MARK: - Seed-gone supervisor

/// Pure state machine for the caps supervisor loop. The shell owns
/// the actual fetch/timer/teardown; this type owns the decisions so
/// they are testable without sockets (no live-socket tests).
///
/// iOS parameters: the supervisor runs as a session-scoped task in
/// the single-window shell. Under strict iOS lifecycle rules the
/// backoff timer is suspended with the app — probe count is
/// preserved across backgrounding (never reset, never burned while
/// suspended), and teardown cancels the task outright. Notices are
/// presented once in the single window, not per retry.
public struct SeedGoneSupervisor: Equatable {
    /// Seed-gone re-probes (backoff doubles each time) before
    /// disconnecting for re-login. Android MAX_SEED_GONE_PROBES.
    public static let maxSeedGoneProbes = 6

    /// Notice shown once, on the first gone answer.
    public static let restoringNotice =
        "The region's capabilities expired; trying to restore them…"
    /// Notice shown when the seed stays gone and we disconnect so
    /// auto-relogin can fetch a fresh seed.
    public static let disconnectedNotice =
        "The region's capabilities expired and could not be restored"

    public enum ConnectionPhase: Equatable {
        case connected
        case disconnected
        case loggingOut
    }

    public enum Action: Equatable {
        /// Stale seed or already disconnecting/logging out: the
        /// supervisor loop exits without touching state.
        case ignore
        /// Drop stale caps + environment base, log CAPS_FETCH_GONE,
        /// wait `backoffMs`, then re-probe the same seed.
        /// `notice` is non-nil only on the first gone answer.
        case dropCapsAndReprobe(probe: Int, backoffMs: Int64, notice: String?)
        /// Seed stayed gone past the probe budget: emit the
        /// disconnected notice and tear down for auto-relogin.
        case disconnectForRelogin(probe: Int)
    }

    /// Consecutive gone answers for the current seed. Reset to 0 by
    /// any successful seed fetch.
    public private(set) var seedGoneProbes: Int = 0

    public init() {}

    /// A successful seed fetch installs fresh caps and resets the
    /// probe budget (Android: `seedGoneProbes = 0` on success).
    public mutating func seedFetchSucceeded() {
        seedGoneProbes = 0
    }

    /// Decide what a gone seed answer means.
    ///
    /// - Parameters:
    ///   - isCurrentSeed: false if a newer seed superseded this one
    ///     (Android: `currentSeedCapability != seed` -> return).
    ///   - phase: disconnected/logging-out supervisors exit quietly.
    ///   - baseBackoffMs: event-queue base backoff; delay is
    ///     `base * 2^probe` (probe counting from 1), and no delay at
    ///     all when the base is 0.
    public mutating func seedFetchGone(
        isCurrentSeed: Bool,
        phase: ConnectionPhase,
        baseBackoffMs: Int64
    ) -> Action {
        guard isCurrentSeed, phase == .connected else {
            return .ignore
        }
        seedGoneProbes += 1
        if seedGoneProbes > Self.maxSeedGoneProbes {
            return .disconnectForRelogin(probe: seedGoneProbes)
        }
        let backoffMs: Int64 = baseBackoffMs > 0
            ? baseBackoffMs * (Int64(1) << Int64(seedGoneProbes))
            : 0
        return .dropCapsAndReprobe(
            probe: seedGoneProbes,
            backoffMs: backoffMs,
            notice: seedGoneProbes == 1 ? Self.restoringNotice : nil
        )
    }

    /// Telemetry for every gone seed answer, including the final
    /// disconnecting one (Android logs before the budget check):
    /// category "caps", code "CAPS_FETCH_GONE",
    /// "Seed capability is gone (probe <n>/6)".
    public static func goneTelemetry(probe: Int) -> (category: String, code: String, detail: String) {
        (
            category: "caps",
            code: "CAPS_FETCH_GONE",
            detail: "Seed capability is gone (probe \(probe)/\(maxSeedGoneProbes))"
        )
    }
}

// MARK: - ExtEnvironment gone

/// A gone ExtEnvironment is optional-environment loss, never a
/// session loss: fetched once, forgotten, fallback/fixed
/// environment stays, session stays connected, no retry enqueued,
/// no active error. A later caps refresh may install a fresh one.
public enum EnvironmentGonePolicy {
    public static let telemetryCategory = "environment"
    public static let telemetryCode = "ENV_FETCH_GONE"
    public static let telemetryDetail =
        "ExtEnvironment capability is gone; keeping the current environment"

    public struct Decision: Equatable {
        /// Forget the environment base URL — only if it is still the
        /// base that just answered gone (a newer base installed by a
        /// caps refresh must not be clobbered).
        public let forgetEnvironmentBase: Bool
        /// Always false: environment alone never disconnects.
        public let disconnectsSession: Bool
        /// Always false: the dead URL is never retried.
        public let enqueuesRetry: Bool
        /// Always false: no active-error / bug-report path.
        public let raisesActiveError: Bool
    }

    public static func decide(
        currentEnvironmentBase: String?,
        goneBase: String
    ) -> Decision {
        Decision(
            forgetEnvironmentBase: currentEnvironmentBase == goneBase,
            disconnectsSession: false,
            enqueuesRetry: false,
            raisesActiveError: false
        )
    }
}

// MARK: - Refresh hand-back

/// The two inner refresh paths (event-queue restart refresh and the
/// generic caps-refresh retry) must not retry a gone seed
/// themselves: they swallow CapabilityGoneError and hand back to
/// the supervisor, which probes then disconnects for re-login.
/// `startCaps(seed, preserveEnvironment: true)` still runs.
public enum CapsRefreshHandBack {
    public enum Outcome: Equatable {
        case installedFreshCaps
        case handedBackToSupervisor
        case retryableFailure
    }

    public static func outcome(for fetch: CapsGonePolicy.FetchOutcome) -> Outcome {
        switch fetch {
        case .ok:
            return .installedFreshCaps
        case .gone:
            return .handedBackToSupervisor
        case .httpFailure:
            return .retryableFailure
        }
    }

    /// Both refresh paths restart caps with the environment
    /// preserved, gone or not.
    public static let preserveEnvironmentOnRestart = true
}

// MARK: - Teardown

/// Capability URLs belong to the dead sim session; teardown clears
/// them so a later login (or a still-running fetch) cannot reuse
/// them before fresh caps arrive. Cancellation of the supervisor /
/// environment tasks is part of the same teardown — a cancelled
/// fetch rethrows, it is never classified as gone or retried.
public struct CapsTeardownState: Equatable {
    public var capabilities: [String: String]
    public var environmentBaseUrl: String?
    public var currentSeedCapability: String

    public init(
        capabilities: [String: String],
        environmentBaseUrl: String?,
        currentSeedCapability: String
    ) {
        self.capabilities = capabilities
        self.environmentBaseUrl = environmentBaseUrl
        self.currentSeedCapability = currentSeedCapability
    }

    public mutating func teardown() {
        currentSeedCapability = ""
        capabilities = [:]
        environmentBaseUrl = nil
    }
}
