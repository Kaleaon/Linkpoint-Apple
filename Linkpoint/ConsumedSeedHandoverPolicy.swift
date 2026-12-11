// ConsumedSeedHandoverPolicy.swift — Mirror cycle 431 (iOS leg, STAGED).
//
// Contract mirror of Android PR #87 merge
// d51a1c1951203e99bb7db9a1a4cc79b89e9739df "fix(net): avoid
// re-POSTing consumed seed capabilities, fail fast on 4xx, and
// escalate failed UDP rebind cleanly" (9 files, +737/-101: core
// ViewerSession / Caps / ErrorRecoveryManager / Http /
// VoiceController / VoiceSignaling + 2 test files; shell
// ViewerHost), expressed in iOS parameters: touch / single-window /
// safe-area shell, strict app lifecycle and background limits,
// sandbox/entitlements, URLSession + Network framework realities.
// Pure policy only — no networking, no sockets, no session wiring
// yet (see CONSUMED-SEED-HANDOVER-IOS.md). Builds on cycle 430's
// CapsGonePolicy (404/410 seed/ExtEnvironment gone); where the two
// overlap, this cycle's permanent-4xx rule supersedes cycle 430's
// "other statuses stay retryable" for 400...499 except 408/429.
// UNVERIFIED-ON-APPLE (no Xcode here; Apple proof pending).
//
// Semantics pinned from the Android diff, not invented:
//  - Second Life's seed_capability URL is single-use: re-POSTing it
//    returns HTTP 404. Once a seed fetch has succeeded the seed is
//    "consumed" and must never be POSTed again for that region /
//    circuit; already-resolved caps are reused instead.
//  - HttpStatusException carries the status; isPermanentClientError
//    = 400...499 except 408 (Request Timeout) and 429 (Too Many
//    Requests). Permanent failures and permanent 4xx anywhere in a
//    cause chain are non-retryable: one attempt, "<code>_GONE"
//    telemetry, no active-error / bug-report path.
//  - Retry tasks gain reportErrorOnFailure (default true); silent
//    tasks still log "<code>_EXHAUSTED" but raise no active error.
//  - Caps WANTED gains "SimulatorFeatures"; the seed POST can
//    return inline SimulatorFeatures, and voice then uses the
//    prefetched features or a GET on the resolved SimulatorFeatures
//    cap — never a second seed POST.
//  - A network handover rebinds UDP in place, probes briefly
//    (poll every 50 ms for reconnectProbeMs), retries the rebind
//    once in RECONNECTING, and otherwise disconnects cleanly so
//    full-login auto-reconnect acquires a fresh circuit + seed.
//  - Expected handover noise (circuit-request error while
//    RECONNECTING, CIRCUIT_TIMEOUT / TRANSPORT_REBIND active
//    errors, any active error while offline) is breadcrumb-only in
//    the shell: no alert sound, no bug report.
//  - Auto-reconnect waits for connectivity instead of burning its
//    10 attempts while offline.

import Foundation

public enum ConsumedSeedHandoverPolicy {
    // MARK: - Pinned constants (from the Android diff)

    /// Seed POST and SimulatorFeatures cap GET timeout (ms).
    public static let seedFetchTimeoutMs = 30_000
    public static let featuresFetchTimeoutMs = 30_000
    /// Content/Accept type for seed POST and features GET.
    public static let llsdXmlContentType = "application/llsd+xml"
    /// Handover probe poll interval (ms). The probe window itself
    /// (Android `reconnectProbeMs`) is injected by the session —
    /// its production default is not in the PR #87 diff, so this
    /// policy does not invent one (tests used 120 / 200).
    public static let probePollIntervalMs = 50
    /// ErrorRecoveryManager caps every task's maxRetries at 3.
    public static let maxRetryCap = 3
    /// CIRCUIT_TIMEOUT recovery: maxRetries 2 (was 3), silent.
    public static let circuitTimeoutMaxRetries = 2
    /// Shell auto-reconnect attempts (repeat(10)); offline waits do
    /// not consume an attempt.
    public static let autoReconnectAttempts = 10
    /// Capability name added to Caps WANTED by PR #87.
    public static let simulatorFeaturesCapName = "SimulatorFeatures"
    public static let eventQueueCapName = "EventQueueGet"
    public static let extEnvironmentCapName = "ExtEnvironment"

    // Pinned user/telemetry strings.
    public static let circuitRequestErrorText =
        "The simulator did not answer the circuit request"
    public static let simulatorStoppedText =
        "The simulator stopped responding"
    public static let capsExpiredDisconnectedText =
        "The region's capabilities expired and could not be restored"
    public static let eventQueueGoneErrorText =
        "The event queue is gone (HTTP 404)"
    public static let handoverEscalatedCode = "HANDOVER_RECONNECT_ESCALATED"
    public static let handoverEscalatedMessage =
        "Simulator did not answer after network handover; escalating to full reconnect"

    // MARK: - HTTP status classification (Http.kt)

    public static func isOk(status: Int) -> Bool {
        (200 ... 299).contains(status)
    }

    /// 404/410 capability-gone (cycle 430, unchanged).
    public static func isGone(status: Int) -> Bool {
        status == 404 || status == 410
    }

    /// True for 4xx statuses that will not succeed on blind retry
    /// (excludes 408 Request Timeout and 429 Too Many Requests).
    public static func isPermanentClientError(status: Int) -> Bool {
        (400 ... 499).contains(status) && status != 408 && status != 429
    }

    /// Android `HttpStatusException(status, message) : IOException`.
    /// Note 404/410 on seed/ExtEnvironment still throw the typed
    /// CapabilityGoneError first (cycle 430); this type carries the
    /// other non-OK statuses. Its permanent subset is exactly
    /// `isPermanentClientError`.
    public struct HttpStatusError: Error, Equatable {
        public let status: Int
        public let message: String

        public init(status: Int, message: String) {
            self.status = status
            self.message = message
        }

        public var isPermanentClientError: Bool {
            ConsumedSeedHandoverPolicy.isPermanentClientError(status: status)
        }
    }

    public enum SeedFetchOutcome: Equatable {
        case ok
        case gone(status: Int)
        case httpStatus(HttpStatusError)
    }

    /// Caps.fetchWithFeatures classification: 404/410 gone first,
    /// then any other non-OK is an HttpStatusError with message
    /// "Seed capability answered HTTP <status>".
    public static func classifySeedFetch(status: Int) -> SeedFetchOutcome {
        if isGone(status: status) { return .gone(status: status) }
        if isOk(status: status) { return .ok }
        return .httpStatus(HttpStatusError(
            status: status,
            message: "Seed capability answered HTTP \(status)"
        ))
    }

    /// ExtEnvironment fetch classification, message
    /// "ExtEnvironment answered HTTP <status>".
    public static func classifyEnvironmentFetch(status: Int) -> SeedFetchOutcome {
        if isGone(status: status) { return .gone(status: status) }
        if isOk(status: status) { return .ok }
        return .httpStatus(HttpStatusError(
            status: status,
            message: "ExtEnvironment answered HTTP \(status)"
        ))
    }

    // MARK: - Seed result parsing (Caps.fetchWithFeatures)

    /// Policy-level view of one parsed LLSD map entry. The wiring
    /// layer owns the real LLSD values; the policy only needs the
    /// shape Android's parser distinguishes: string values become
    /// caps, a map value under "SimulatorFeatures" is the inline
    /// features payload, everything else is dropped from caps.
    public enum SeedEntryValue: Equatable {
        case string(String)
        case map(keys: [String])
        case other
    }

    public struct SeedResult: Equatable {
        public let caps: [String: String]
        /// Keys of the inline SimulatorFeatures map, or nil when the
        /// seed response carried none. (Android carries the map
        /// itself; presence + keys is the policy-relevant part.)
        public let inlineSimulatorFeatureKeys: [String]?

        public init(caps: [String: String],
                    inlineSimulatorFeatureKeys: [String]?) {
            self.caps = caps
            self.inlineSimulatorFeatureKeys = inlineSimulatorFeatureKeys
        }
    }

    /// Parse a seed response map. A body that does not parse to a
    /// map yields empty caps and no inline features (Android:
    /// `SeedResult(emptyMap(), null)`), not an error.
    public static func parseSeedResult(
        entries: [(key: String, value: SeedEntryValue)]?
    ) -> SeedResult {
        guard let entries else {
            return SeedResult(caps: [:], inlineSimulatorFeatureKeys: nil)
        }
        var caps: [String: String] = [:]
        var inlineKeys: [String]?
        for entry in entries {
            switch entry.value {
            case .string(let value):
                caps[entry.key] = value
            case .map(let keys):
                if entry.key == simulatorFeaturesCapName {
                    inlineKeys = keys
                }
            case .other:
                break
            }
        }
        return SeedResult(caps: caps, inlineSimulatorFeatureKeys: inlineKeys)
    }

    // MARK: - Error recovery (ErrorRecoveryManager)

    /// One link of a failure cause chain, at policy level.
    public enum FailureKind: Equatable {
        case permanentFailure
        case httpStatus(Int)
        case other
    }

    /// Android `isNonRetryable`: any cause in the chain that is a
    /// PermanentFailureException, or an HttpStatusException with a
    /// permanent client error, makes the whole failure
    /// non-retryable. Cancellation is handled before this check and
    /// is never classified here.
    public static func isNonRetryable(chain: [FailureKind]) -> Bool {
        chain.contains { kind in
            switch kind {
            case .permanentFailure:
                return true
            case .httpStatus(let status):
                return isPermanentClientError(status: status)
            case .other:
                return false
            }
        }
    }

    /// Every enqueue caps maxRetries at 3 (minOf(maxRetries, 3)).
    public static func cappedMaxRetries(_ maxRetries: Int) -> Int {
        min(maxRetries, maxRetryCap)
    }

    public struct NonRetryableTreatment: Equatable {
        /// Always 1: the task stops after the first attempt.
        public let maxAttempts: Int
        public let telemetryCategory: String
        public let telemetryCode: String
        public let telemetryMessage: String
        /// Never raises the active-error / bug-report path.
        public let raisesActiveError: Bool
    }

    public static func nonRetryableTreatment(
        category: String, code: String, description: String,
        errorMessage: String
    ) -> NonRetryableTreatment {
        NonRetryableTreatment(
            maxAttempts: 1,
            telemetryCategory: category,
            telemetryCode: "\(code)_GONE",
            telemetryMessage: "\(description) cannot succeed by retrying: \(errorMessage)",
            raisesActiveError: false
        )
    }

    public struct ExhaustionTreatment: Equatable {
        public let telemetryCode: String
        public let telemetryMessage: String
        /// The active error is raised only when the task's
        /// reportErrorOnFailure is true (the default). Silent tasks
        /// (ENV_FETCH, EVENT_QUEUE_RECOVERY, CIRCUIT_TIMEOUT) log
        /// "<code>_EXHAUSTED" and raise nothing.
        public let raisesActiveError: Bool
        public let activeErrorMessage: String?
    }

    public static func exhaustionTreatment(
        code: String, description: String, maxRetries: Int,
        reportErrorOnFailure: Bool = true
    ) -> ExhaustionTreatment {
        ExhaustionTreatment(
            telemetryCode: "\(code)_EXHAUSTED",
            telemetryMessage: "Max retries reached for \(description)",
            raisesActiveError: reportErrorOnFailure,
            activeErrorMessage: reportErrorOnFailure
                ? "Operation failed after \(maxRetries) retries"
                : nil
        )
    }

    // MARK: - Consumed-seed state

    /// Events that reset `seedCapabilityConsumed` (and, where
    /// noted, `lastRebindStartedAt`) back to false / 0.
    public enum ConsumedSeedReset: Equatable {
        /// A fresh circuit is installed: consumed = false,
        /// lastRebindStartedAt = 0.
        case newCircuit
        /// startCaps for a new region (not preserveEnvironment and
        /// not reuseExistingCaps): consumed = false.
        case newRegionCaps
        /// Teardown: consumed = false, lastRebindStartedAt = 0,
        /// seed/circuit/caps cleared (cycle 430 teardown).
        case teardown
    }

    public static func resetsConsumedSeed(_ event: ConsumedSeedReset) -> Bool {
        switch event {
        case .newCircuit, .newRegionCaps, .teardown:
            return true
        }
    }

    public static func resetsLastRebindStartedAt(
        _ event: ConsumedSeedReset
    ) -> Bool {
        switch event {
        case .newCircuit, .teardown:
            return true
        case .newRegionCaps:
            return false
        }
    }

    /// The seed is marked consumed only when a seed fetch succeeds
    /// (Android `.also { seedCapabilityConsumed = true }` after
    /// fetchWithFeatures / Caps.fetch returns). A gone / permanent /
    /// transient failure does not consume it — the supervisor probe
    /// path (cycle 430) may still re-probe an unconsumed seed.
    public static func marksSeedConsumed(fetchSucceeded: Bool) -> Bool {
        fetchSucceeded
    }

    // MARK: - Rebind caps decision (rebindActiveTransport)

    public enum RebindCapsDecision: Equatable {
        /// Caps already resolved: keep them, POST nothing, and the
        /// event-queue supervisor is still running — do nothing.
        case keepExistingCaps
        /// Caps already resolved but the caps job died and an
        /// EventQueueGet URL exists: restart the supervisor
        /// reusing existing caps (preserveEnvironment + reuse).
        case restartSupervisorReusingCaps
        /// No caps yet, seed present and unconsumed, no caps job
        /// running: the one allowed seed POST (preserveEnvironment).
        case fetchSeedOnce
        /// No caps and (seed blank, seed already consumed, or a
        /// caps job is already in flight): POST nothing.
        case doNothing
    }

    public static func rebindCapsDecision(
        existingCaps: [String: String],
        capsJobActive: Bool,
        seedIsBlank: Bool,
        seedConsumed: Bool
    ) -> RebindCapsDecision {
        if !existingCaps.isEmpty {
            if !capsJobActive && existingCaps[eventQueueCapName] != nil {
                return .restartSupervisorReusingCaps
            }
            return .keepExistingCaps
        }
        if !seedIsBlank && !seedConsumed && !capsJobActive {
            return .fetchSeedOnce
        }
        return .doNothing
    }

    /// startCaps entry guard: with reuse, non-empty existing caps
    /// are the initial caps and a blank seed is fine; without
    /// initial caps a blank seed returns immediately. A reused
    /// first iteration publishes nothing (no caps republish, no
    /// ObjectMedia dirty, no gesture fetch, no voice region entry,
    /// no ExtEnvironment request) — it only (re)enters the
    /// event-queue loop with the existing EventQueueGet URL, and
    /// returns if there is none.
    public enum StartCapsEntry: Equatable {
        case returnImmediately
        case reuseExistingCaps
        case fetchSeed
    }

    public static func startCapsEntry(
        seedIsBlank: Bool,
        reuseExistingCaps: Bool,
        existingCapsIsEmpty: Bool
    ) -> StartCapsEntry {
        let hasInitialCaps = reuseExistingCaps && !existingCapsIsEmpty
        if seedIsBlank && !hasInitialCaps { return .returnImmediately }
        return hasInitialCaps ? .reuseExistingCaps : .fetchSeed
    }

    // MARK: - Event-queue gone recovery

    public enum EventQueueRecoveryDecision: Equatable {
        /// goneRefreshes reached MAX_CAP_REFRESHES (value lives
        /// outside the PR #87 diff — injected, not invented) or the
        /// seed is blank: Error "The event queue is gone (HTTP
        /// 404)" and the supervisor returns.
        case giveUpWithError
        /// Enqueue EVENT_QUEUE_RECOVERY (silent:
        /// reportErrorOnFailure = false). Inside it, guarded by
        /// currentSeed == seed and not DISCONNECTED/LOGGING_OUT:
        /// consumed seed + existing EventQueueGet restarts reusing
        /// caps with no POST; otherwise one seed fetch (marks
        /// consumed on success) then reuse-restart; a gone answer
        /// hands back to the supervisor probe path.
        case enqueueSilentRecovery
    }

    public static func eventQueueRecoveryDecision(
        goneRefreshesAfterIncrement: Int,
        maxCapRefreshes: Int,
        seedIsBlank: Bool
    ) -> EventQueueRecoveryDecision {
        if goneRefreshesAfterIncrement >= maxCapRefreshes || seedIsBlank {
            return .giveUpWithError
        }
        return .enqueueSilentRecovery
    }

    public enum EventQueueRecoveryInner: Equatable {
        case restartReusingCapsNoPost
        case fetchSeedThenReuse
        case handBackToSupervisorProbe
        case guardedOut
    }

    public static func eventQueueRecoveryInner(
        seedIsCurrent: Bool,
        sessionDisconnectedOrLoggingOut: Bool,
        seedConsumed: Bool,
        capsContainEventQueueGet: Bool,
        seedFetchOutcome: SeedFetchOutcome?
    ) -> EventQueueRecoveryInner {
        if !seedIsCurrent || sessionDisconnectedOrLoggingOut {
            return .guardedOut
        }
        if seedConsumed && capsContainEventQueueGet {
            return .restartReusingCapsNoPost
        }
        if let seedFetchOutcome, case .gone = seedFetchOutcome {
            return .handBackToSupervisorProbe
        }
        return .fetchSeedThenReuse
    }

    // MARK: - Caps supervisor failure decisions

    public enum SeedGoneSupervisorDecision: Equatable {
        /// Stale seed, or DISCONNECTED/LOGGING_OUT: exit quietly
        /// (checked before anything is dropped).
        case exitQuietly
        /// EventQueueGet already 404/410'd (goneRefreshes > 0) and
        /// the seed was consumed: the sim evicted this session's
        /// caps. Drop caps + environment base, telemetry
        /// caps/CAPS_FETCH_GONE "Region capabilities expired
        /// (<msg>); disconnecting for re-login", then Disconnected
        /// notice + teardown when a recovery manager exists, else
        /// Error "The event queue is gone (HTTP 404)". No probe
        /// loop, no CAPS_FETCH_EXHAUSTED.
        case disconnectForRelogin
        /// Otherwise the cycle-430 probe path: drop stale caps,
        /// re-probe with doubling backoff, max 6 probes, disconnect
        /// on the 7th gone answer.
        case probePath
    }

    public static func seedGoneSupervisorDecision(
        seedIsCurrent: Bool,
        sessionDisconnectedOrLoggingOut: Bool,
        goneRefreshes: Int,
        seedConsumed: Bool
    ) -> SeedGoneSupervisorDecision {
        if !seedIsCurrent || sessionDisconnectedOrLoggingOut {
            return .exitQuietly
        }
        if goneRefreshes > 0 && seedConsumed {
            return .disconnectForRelogin
        }
        return .probePath
    }

    public enum GenericCapsFailureDecision: Equatable {
        /// Non-retryable (permanent failure / permanent 4xx in the
        /// chain): telemetry caps/CAPS_FETCH_GONE "Seed capability
        /// unavailable: <msg>"; Error "Could not reach the
        /// region's capabilities: <msg>" only when there is no
        /// recovery manager; supervisor returns. No retry, no
        /// disconnect.
        case failFast
        /// Transient, recovery manager present, seed unconsumed,
        /// session live: enqueue CAPS_FETCH (reportErrorOnFailure
        /// defaults true); inside, re-guarded on current +
        /// unconsumed, one fetchWithFeatures (marks consumed,
        /// publishes caps/ObjectMedia/gestures/voice/ExtEnvironment)
        /// then reuse-restart; gone hands back to the probe path.
        case enqueueCapsFetchRetry
        /// Transient but no recovery manager, seed already
        /// consumed, or session ending: no retry is enqueued (a
        /// consumed seed is never re-POSTed by the retry layer).
        case noRetry
    }

    public static func genericCapsFailureDecision(
        chain: [FailureKind],
        hasRecoveryManager: Bool,
        seedConsumed: Bool,
        sessionDisconnectedOrLoggingOut: Bool
    ) -> GenericCapsFailureDecision {
        if isNonRetryable(chain: chain) { return .failFast }
        if hasRecoveryManager && !seedConsumed
            && !sessionDisconnectedOrLoggingOut {
            return .enqueueCapsFetchRetry
        }
        return .noRetry
    }

    // MARK: - ExtEnvironment permanent failure

    public enum EnvironmentFailureDecision: Equatable {
        /// 404/410 gone (cycle 430): forget the base if still
        /// current, telemetry environment/ENV_FETCH_GONE
        /// "ExtEnvironment capability is gone; keeping the current
        /// environment", never retry, never disconnect.
        case goneForgetBase
        /// Other permanent 4xx: same forget-if-current, telemetry
        /// environment/ENV_FETCH_GONE "ExtEnvironment unavailable
        /// (HTTP <status>); keeping the current environment",
        /// never retry, never disconnect.
        case permanentForgetBase(status: Int)
        /// Transient (408/429/5xx/other): enqueue ENV_FETCH with
        /// reportErrorOnFailure = false; the retry re-checks
        /// generation + not DISCONNECTED, and a gone/permanent
        /// answer inside the retry forgets-if-current then
        /// rethrows into the non-retryable path.
        case enqueueSilentRetry
    }

    public static func environmentFailureDecision(
        status: Int?
    ) -> EnvironmentFailureDecision {
        guard let status else { return .enqueueSilentRetry }
        if isGone(status: status) { return .goneForgetBase }
        if isPermanentClientError(status: status) {
            return .permanentForgetBase(status: status)
        }
        return .enqueueSilentRetry
    }

    public static func environmentGoneTelemetryMessage(
        _ decision: EnvironmentFailureDecision
    ) -> String? {
        switch decision {
        case .goneForgetBase:
            return "ExtEnvironment capability is gone; keeping the current environment"
        case .permanentForgetBase(let status):
            return "ExtEnvironment unavailable (HTTP \(status)); keeping the current environment"
        case .enqueueSilentRetry:
            return nil
        }
    }

    /// Forget the environment base only if it still equals the
    /// failed base — a newer base from a caps refresh is never
    /// clobbered (cycle 430 rule, kept for permanent 4xx too).
    public static func forgetsEnvironmentBase(
        currentBase: String?, failedBase: String
    ) -> Bool {
        currentBase == failedBase
    }

    // MARK: - Voice region entry (VoiceController / VoiceSignaling)

    public enum VoiceFeaturesSource: Equatable {
        /// Blank seed, no prefetched features, no features cap URL:
        /// return before any fetch.
        case returnEarly
        /// Inline SimulatorFeatures from the seed POST win first —
        /// even an empty map counts as present.
        case prefetched
        /// GET the resolved SimulatorFeatures cap URL (Accept
        /// application/llsd+xml, 30 s; non-OK or unparseable
        /// yields nil features; a root map's "SimulatorFeatures"
        /// entry wins, else the root itself). No seed re-POST.
        case featuresCapUrl
        /// Seed already fetched and nothing prefetched / no cap
        /// URL: features are nil; the seed is NOT re-POSTed.
        case noneSeedAlreadyFetched
        /// Legacy path only: POST the (unconsumed) seed via
        /// simulatorFeatures(seedUrl).
        case seedPost
    }

    public static func voiceFeaturesSource(
        seedIsBlank: Bool,
        hasPrefetchedFeatures: Bool,
        featuresCapUrlIsBlank: Bool,
        seedAlreadyFetched: Bool
    ) -> VoiceFeaturesSource {
        if seedIsBlank && !hasPrefetchedFeatures && featuresCapUrlIsBlank {
            return .returnEarly
        }
        if hasPrefetchedFeatures { return .prefetched }
        if !featuresCapUrlIsBlank { return .featuresCapUrl }
        if seedAlreadyFetched { return .noneSeedAlreadyFetched }
        return .seedPost
    }

    /// Fetch failures in the cap-URL and seed paths yield nil
    /// features, except cancellation, which always rethrows. A
    /// region-generation change during the fetch discards the
    /// result. (Policy flags; the wiring layer owns the fetch.)
    public static func voiceFetchFailureYieldsNil(isCancellation: Bool) -> Bool {
        !isCancellation
    }

    // MARK: - Handover probe / escalation (probeOrReconnectAfterHandover)

    public enum SessionPhase: Equatable {
        case connected
        case reconnecting
        case disconnected
        case loggingOut
        case other
    }

    /// Single-flight: a second handover while one is in progress
    /// returns immediately; the flag always clears on exit.
    public static func handoverMayStart(alreadyInProgress: Bool) -> Bool {
        !alreadyInProgress
    }

    public enum HandoverFirstProbe: Equatable {
        /// Not CONNECTED, no circuit, or the rebind itself failed:
        /// return with no state change and no escalation.
        case returnWithoutEscalation
        /// A packet arrived after the pre-rebind watermark, or the
        /// state left CONNECTED during the probe: stay / let the
        /// new state own recovery.
        case recoveredOrSuperseded
        /// Silence for the whole probe window while still
        /// CONNECTED: enter RECONNECTING and rebind once more.
        case enterReconnectingSecondProbe
    }

    public static func handoverFirstProbe(
        phaseAtStart: SessionPhase,
        hasCircuit: Bool,
        rebindSucceeded: Bool,
        receivedAfterWatermark: Bool,
        phaseAfterProbe: SessionPhase
    ) -> HandoverFirstProbe {
        if phaseAtStart != .connected || !hasCircuit || !rebindSucceeded {
            return .returnWithoutEscalation
        }
        if receivedAfterWatermark || phaseAfterProbe != .connected {
            return .recoveredOrSuperseded
        }
        return .enterReconnectingSecondProbe
    }

    public enum HandoverSecondProbe: Equatable {
        /// Packet arrived after the second watermark, or the state
        /// is CONNECTED again: set CONNECTED, clear the active
        /// error, return.
        case recoveredClearActiveError
        /// Still silent and not DISCONNECTED/LOGGING_OUT: telemetry
        /// session/HANDOVER_RECONNECT_ESCALATED, Disconnected
        /// notice "The simulator stopped responding", teardown —
        /// auto-relogin then acquires a fresh circuit + seed.
        /// (A failed second rebind skips the wait and lands here
        /// too, unless a packet arrived meanwhile.)
        case escalateDisconnect
        /// Already DISCONNECTED/LOGGING_OUT: no duplicate notice,
        /// no second teardown.
        case alreadyEnding
    }

    public static func handoverSecondProbe(
        receivedAfterSecondWatermark: Bool,
        phaseAfterProbe: SessionPhase
    ) -> HandoverSecondProbe {
        if receivedAfterSecondWatermark || phaseAfterProbe == .connected {
            return .recoveredClearActiveError
        }
        if phaseAfterProbe == .disconnected
            || phaseAfterProbe == .loggingOut {
            return .alreadyEnding
        }
        return .escalateDisconnect
    }

    /// Probe loop condition, both probes: poll every 50 ms while
    /// clock < deadline (start + reconnectProbeMs), the phase is
    /// the probe's phase, and nothing has been received past the
    /// watermark (lastReceivedAt <= before).
    public static func probeShouldKeepWaiting(
        nowMs: Int64, deadlineMs: Int64,
        phase: SessionPhase, probePhase: SessionPhase,
        lastReceivedAt: Int64, watermark: Int64
    ) -> Bool {
        nowMs < deadlineMs && phase == probePhase
            && lastReceivedAt <= watermark
    }

    /// rebindActiveTransport guards: only CONNECTED/RECONNECTING
    /// with a live circuit whose rebind() succeeds;
    /// lastRebindStartedAt is stamped only after a successful
    /// rebind. The shell triggers this only from CONNECTED (see
    /// shellHandoverTrigger); RECONNECTING is the second probe.
    public static func rebindMayProceed(
        phase: SessionPhase, hasCircuit: Bool, rebindSucceeded: Bool
    ) -> Bool {
        (phase == .connected || phase == .reconnecting)
            && hasCircuit && rebindSucceeded
    }

    /// UseCircuitCode-lost notice suppression: emit "The simulator
    /// did not answer the circuit request" only when no teleport
    /// retry is pending, the phase is not RECONNECTING, and no
    /// rebind has ever started on this circuit
    /// (lastRebindStartedAt == 0).
    public static func emitsCircuitRequestError(
        isUseCircuitCodeLost: Bool,
        teleportRetryPending: Bool,
        phase: SessionPhase,
        lastRebindStartedAt: Int64
    ) -> Bool {
        isUseCircuitCodeLost && !teleportRetryPending
            && phase != .reconnecting && lastRebindStartedAt == 0
    }

    // MARK: - Shell (ViewerHost) translation

    public enum ShellHandoverTrigger: Equatable {
        /// Generation advanced, online, CONNECTED: breadcrumb
        /// "Network handover (gen=<gen>); probing active
        /// transport" and launch probeOrReconnectAfterHandover.
        /// (Was: CONNECTED or RECONNECTING enqueueing a
        /// TRANSPORT_REBIND retry — both halves changed.)
        case probeActiveTransport
        case ignore
    }

    public static func shellHandoverTrigger(
        generationAdvanced: Bool, isOnline: Bool, phase: SessionPhase
    ) -> ShellHandoverTrigger {
        if generationAdvanced && isOnline && phase == .connected {
            return .probeActiveTransport
        }
        return .ignore
    }

    /// Error-notice handling: the exact circuit-request text while
    /// RECONNECTING is breadcrumb-only ("Suppressed transient
    /// rebind error: <text>") — no alert sound, no NON_FATAL_ERROR
    /// capture. Everything else keeps sound + capture (title
    /// "Session error: " + first 80 chars).
    public static func suppressesErrorNotice(
        phase: SessionPhase, text: String
    ) -> Bool {
        phase == .reconnecting && text == circuitRequestErrorText
    }

    /// Active-error handling: offline, CIRCUIT_TIMEOUT, and
    /// TRANSPORT_REBIND are expected handover recovery —
    /// breadcrumb "Transient recovery notice [<code>]: <message>
    /// (attempts=<n>)" in the error's category, no NETWORK_ERROR
    /// capture. Everything else captures as before (title
    /// "[<code>] <category>: " + first 72 chars of message).
    public static func suppressesActiveErrorCapture(
        isOnline: Bool, code: String
    ) -> Bool {
        !isOnline || code == "CIRCUIT_TIMEOUT" || code == "TRANSPORT_REBIND"
    }

    public enum AutoReconnectGate: Equatable {
        /// User no longer wants connection, auto-reconnect off, or
        /// already CONNECTED: stop the loop.
        case stop
        /// Offline: breadcrumb "Auto-reconnect waiting for network
        /// connectivity", suspend until online, then re-check
        /// wants/auto/CONNECTED before spending an attempt.
        case waitForConnectivity
        case attemptNow
    }

    public static func autoReconnectGate(
        userWantsConnected: Bool, autoReconnect: Bool,
        phase: SessionPhase, isOnline: Bool
    ) -> AutoReconnectGate {
        if !userWantsConnected || !autoReconnect || phase == .connected {
            return .stop
        }
        if !isOnline { return .waitForConnectivity }
        return .attemptNow
    }
}
