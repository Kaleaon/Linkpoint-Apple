// ConsumedSeedHandoverPolicyTests.swift — Mirror cycle 431 (iOS
// leg, STAGED). XCTest mirror of Android PR #87 (d51a1c19)
// semantics (ErrorRecoveryTest permanent-4xx / transient / silent
// tests + MobileNetworkRecoveryTest consumed-seed / ExtEnvironment
// 404 / EQ-404 escalation / watchdog / handover-probe tests), at
// policy level: no sockets, no live sim. UNVERIFIED-ON-APPLE (no
// Xcode here; Apple proof pending).

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class ConsumedSeedHandoverPolicyTests: XCTestCase {
    private typealias P = ConsumedSeedHandoverPolicy

    // MARK: Permanent 4xx classification

    func testPermanentClientErrorRange() {
        for status in [400, 401, 403, 404, 410, 422, 499] {
            XCTAssertTrue(P.isPermanentClientError(status: status),
                          "\(status) must be permanent")
        }
        for status in [200, 204, 301, 408, 429, 500, 503] {
            XCTAssertFalse(P.isPermanentClientError(status: status),
                           "\(status) must stay retryable")
        }
    }

    func testSeedAndEnvironmentClassification() {
        XCTAssertEqual(P.classifySeedFetch(status: 404), .gone(status: 404))
        XCTAssertEqual(P.classifySeedFetch(status: 410), .gone(status: 410))
        XCTAssertEqual(P.classifySeedFetch(status: 200), .ok)
        XCTAssertEqual(
            P.classifySeedFetch(status: 403),
            .httpStatus(P.HttpStatusError(
                status: 403, message: "Seed capability answered HTTP 403"
            ))
        )
        XCTAssertEqual(
            P.classifyEnvironmentFetch(status: 500),
            .httpStatus(P.HttpStatusError(
                status: 500, message: "ExtEnvironment answered HTTP 500"
            ))
        )
        XCTAssertTrue(P.HttpStatusError(status: 404, message: "x")
            .isPermanentClientError)
        XCTAssertFalse(P.HttpStatusError(status: 429, message: "x")
            .isPermanentClientError)
    }

    func testSeedResultParsing() {
        let result = P.parseSeedResult(entries: [
            (key: "EventQueueGet", value: .string("https://caps.test/eq")),
            (key: "SimulatorFeatures", value: .map(keys: ["MeshUpload"])),
            (key: "ExtEnvironment", value: .other),
        ])
        XCTAssertEqual(result.caps, ["EventQueueGet": "https://caps.test/eq"])
        XCTAssertEqual(result.inlineSimulatorFeatureKeys, ["MeshUpload"])
        let unparseable = P.parseSeedResult(entries: nil)
        XCTAssertTrue(unparseable.caps.isEmpty)
        XCTAssertNil(unparseable.inlineSimulatorFeatureKeys)
    }

    // MARK: Error recovery

    func testNonRetryableChain() {
        XCTAssertTrue(P.isNonRetryable(chain: [.httpStatus(404)]))
        XCTAssertTrue(P.isNonRetryable(chain: [.other, .permanentFailure]))
        XCTAssertTrue(P.isNonRetryable(chain: [.other, .httpStatus(410)]))
        XCTAssertFalse(P.isNonRetryable(chain: [.httpStatus(429)]))
        XCTAssertFalse(P.isNonRetryable(chain: [.httpStatus(503), .other]))
        XCTAssertFalse(P.isNonRetryable(chain: []))
    }

    func testNonRetryableTreatmentFailsFast() {
        let t = P.nonRetryableTreatment(
            category: "caps", code: "CAPS_FETCH",
            description: "Refresh region capabilities",
            errorMessage: "Seed capability answered HTTP 404"
        )
        XCTAssertEqual(t.maxAttempts, 1)
        XCTAssertEqual(t.telemetryCode, "CAPS_FETCH_GONE")
        XCTAssertEqual(
            t.telemetryMessage,
            "Refresh region capabilities cannot succeed by retrying: "
                + "Seed capability answered HTTP 404"
        )
        XCTAssertFalse(t.raisesActiveError)
    }

    func testExhaustionReportingAndSilentTasks() {
        let loud = P.exhaustionTreatment(
            code: "CAPS_FETCH", description: "Refresh region capabilities",
            maxRetries: 3
        )
        XCTAssertTrue(loud.raisesActiveError)
        XCTAssertEqual(loud.activeErrorMessage,
                       "Operation failed after 3 retries")
        XCTAssertEqual(loud.telemetryCode, "CAPS_FETCH_EXHAUSTED")
        let silent = P.exhaustionTreatment(
            code: "CIRCUIT_TIMEOUT",
            description: "Reconnecting to region simulator",
            maxRetries: P.circuitTimeoutMaxRetries,
            reportErrorOnFailure: false
        )
        XCTAssertFalse(silent.raisesActiveError)
        XCTAssertNil(silent.activeErrorMessage)
        XCTAssertEqual(silent.telemetryCode, "CIRCUIT_TIMEOUT_EXHAUSTED")
        XCTAssertEqual(P.circuitTimeoutMaxRetries, 2)
        XCTAssertEqual(P.cappedMaxRetries(5), 3)
        XCTAssertEqual(P.cappedMaxRetries(2), 2)
    }

    // MARK: Consumed seed / rebind caps decision

    func testConsumedSeedResets() {
        XCTAssertTrue(P.resetsConsumedSeed(.newCircuit))
        XCTAssertTrue(P.resetsConsumedSeed(.newRegionCaps))
        XCTAssertTrue(P.resetsConsumedSeed(.teardown))
        XCTAssertTrue(P.resetsLastRebindStartedAt(.newCircuit))
        XCTAssertTrue(P.resetsLastRebindStartedAt(.teardown))
        XCTAssertFalse(P.resetsLastRebindStartedAt(.newRegionCaps))
        XCTAssertTrue(P.marksSeedConsumed(fetchSucceeded: true))
        XCTAssertFalse(P.marksSeedConsumed(fetchSucceeded: false))
    }

    func testRebindNeverRePostsConsumedSeed() {
        let caps = ["EventQueueGet": "https://caps.test/eq"]
        // Caps resolved + supervisor running: keep, POST nothing.
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: caps, capsJobActive: true,
                                 seedIsBlank: false, seedConsumed: true),
            .keepExistingCaps
        )
        // Caps resolved, supervisor dead, EQ URL present: reuse.
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: caps, capsJobActive: false,
                                 seedIsBlank: false, seedConsumed: true),
            .restartSupervisorReusingCaps
        )
        // Caps resolved without EQ URL: still keep, never POST.
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: ["ChatSessionRequest": "u"],
                                 capsJobActive: false,
                                 seedIsBlank: false, seedConsumed: true),
            .keepExistingCaps
        )
        // No caps, unconsumed seed, idle: the one allowed POST.
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: [:], capsJobActive: false,
                                 seedIsBlank: false, seedConsumed: false),
            .fetchSeedOnce
        )
        // No caps but consumed / blank / in flight: nothing.
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: [:], capsJobActive: false,
                                 seedIsBlank: false, seedConsumed: true),
            .doNothing
        )
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: [:], capsJobActive: false,
                                 seedIsBlank: true, seedConsumed: false),
            .doNothing
        )
        XCTAssertEqual(
            P.rebindCapsDecision(existingCaps: [:], capsJobActive: true,
                                 seedIsBlank: false, seedConsumed: false),
            .doNothing
        )
    }

    func testStartCapsEntry() {
        XCTAssertEqual(
            P.startCapsEntry(seedIsBlank: true, reuseExistingCaps: false,
                             existingCapsIsEmpty: true),
            .returnImmediately
        )
        XCTAssertEqual(
            P.startCapsEntry(seedIsBlank: true, reuseExistingCaps: true,
                             existingCapsIsEmpty: false),
            .reuseExistingCaps
        )
        XCTAssertEqual(
            P.startCapsEntry(seedIsBlank: false, reuseExistingCaps: true,
                             existingCapsIsEmpty: true),
            .fetchSeed
        )
        XCTAssertEqual(
            P.startCapsEntry(seedIsBlank: false, reuseExistingCaps: false,
                             existingCapsIsEmpty: false),
            .fetchSeed
        )
    }

    // MARK: Event queue / supervisor

    func testEventQueueRecoveryDecision() {
        XCTAssertEqual(
            P.eventQueueRecoveryDecision(goneRefreshesAfterIncrement: 1,
                                         maxCapRefreshes: 3,
                                         seedIsBlank: false),
            .enqueueSilentRecovery
        )
        XCTAssertEqual(
            P.eventQueueRecoveryDecision(goneRefreshesAfterIncrement: 3,
                                         maxCapRefreshes: 3,
                                         seedIsBlank: false),
            .giveUpWithError
        )
        XCTAssertEqual(
            P.eventQueueRecoveryDecision(goneRefreshesAfterIncrement: 1,
                                         maxCapRefreshes: 3,
                                         seedIsBlank: true),
            .giveUpWithError
        )
    }

    func testEventQueueRecoveryInner() {
        XCTAssertEqual(
            P.eventQueueRecoveryInner(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: false,
                seedConsumed: true, capsContainEventQueueGet: true,
                seedFetchOutcome: nil
            ),
            .restartReusingCapsNoPost
        )
        XCTAssertEqual(
            P.eventQueueRecoveryInner(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: false,
                seedConsumed: false, capsContainEventQueueGet: true,
                seedFetchOutcome: .ok
            ),
            .fetchSeedThenReuse
        )
        XCTAssertEqual(
            P.eventQueueRecoveryInner(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: false,
                seedConsumed: false, capsContainEventQueueGet: false,
                seedFetchOutcome: .gone(status: 404)
            ),
            .handBackToSupervisorProbe
        )
        XCTAssertEqual(
            P.eventQueueRecoveryInner(
                seedIsCurrent: false, sessionDisconnectedOrLoggingOut: false,
                seedConsumed: true, capsContainEventQueueGet: true,
                seedFetchOutcome: nil
            ),
            .guardedOut
        )
    }

    func testSeedGoneSupervisorDecision() {
        // EQ gone + consumed seed gone: disconnect for re-login.
        XCTAssertEqual(
            P.seedGoneSupervisorDecision(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: false,
                goneRefreshes: 1, seedConsumed: true
            ),
            .disconnectForRelogin
        )
        // Seed gone without a prior EQ failure: cycle-430 probes.
        XCTAssertEqual(
            P.seedGoneSupervisorDecision(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: false,
                goneRefreshes: 0, seedConsumed: true
            ),
            .probePath
        )
        XCTAssertEqual(
            P.seedGoneSupervisorDecision(
                seedIsCurrent: false, sessionDisconnectedOrLoggingOut: false,
                goneRefreshes: 1, seedConsumed: true
            ),
            .exitQuietly
        )
        XCTAssertEqual(
            P.seedGoneSupervisorDecision(
                seedIsCurrent: true, sessionDisconnectedOrLoggingOut: true,
                goneRefreshes: 1, seedConsumed: true
            ),
            .exitQuietly
        )
    }

    func testGenericCapsFailureDecision() {
        XCTAssertEqual(
            P.genericCapsFailureDecision(
                chain: [.httpStatus(403)], hasRecoveryManager: true,
                seedConsumed: false, sessionDisconnectedOrLoggingOut: false
            ),
            .failFast
        )
        XCTAssertEqual(
            P.genericCapsFailureDecision(
                chain: [.httpStatus(503)], hasRecoveryManager: true,
                seedConsumed: false, sessionDisconnectedOrLoggingOut: false
            ),
            .enqueueCapsFetchRetry
        )
        // A consumed seed is never re-POSTed by the retry layer.
        XCTAssertEqual(
            P.genericCapsFailureDecision(
                chain: [.httpStatus(503)], hasRecoveryManager: true,
                seedConsumed: true, sessionDisconnectedOrLoggingOut: false
            ),
            .noRetry
        )
        XCTAssertEqual(
            P.genericCapsFailureDecision(
                chain: [.other], hasRecoveryManager: false,
                seedConsumed: false, sessionDisconnectedOrLoggingOut: false
            ),
            .noRetry
        )
    }

    // MARK: ExtEnvironment

    func testEnvironmentFailureDecision() {
        XCTAssertEqual(P.environmentFailureDecision(status: 404),
                       .goneForgetBase)
        XCTAssertEqual(P.environmentFailureDecision(status: 403),
                       .permanentForgetBase(status: 403))
        XCTAssertEqual(P.environmentFailureDecision(status: 429),
                       .enqueueSilentRetry)
        XCTAssertEqual(P.environmentFailureDecision(status: 503),
                       .enqueueSilentRetry)
        XCTAssertEqual(P.environmentFailureDecision(status: nil),
                       .enqueueSilentRetry)
        XCTAssertEqual(
            P.environmentGoneTelemetryMessage(.permanentForgetBase(status: 403)),
            "ExtEnvironment unavailable (HTTP 403); "
                + "keeping the current environment"
        )
        XCTAssertTrue(P.forgetsEnvironmentBase(
            currentBase: "https://caps.test/env",
            failedBase: "https://caps.test/env"
        ))
        XCTAssertFalse(P.forgetsEnvironmentBase(
            currentBase: "https://caps.test/env2",
            failedBase: "https://caps.test/env"
        ))
    }

    // MARK: Voice

    func testVoiceFeaturesSourcePriority() {
        XCTAssertEqual(
            P.voiceFeaturesSource(seedIsBlank: true,
                                  hasPrefetchedFeatures: false,
                                  featuresCapUrlIsBlank: true,
                                  seedAlreadyFetched: true),
            .returnEarly
        )
        XCTAssertEqual(
            P.voiceFeaturesSource(seedIsBlank: false,
                                  hasPrefetchedFeatures: true,
                                  featuresCapUrlIsBlank: false,
                                  seedAlreadyFetched: true),
            .prefetched
        )
        XCTAssertEqual(
            P.voiceFeaturesSource(seedIsBlank: false,
                                  hasPrefetchedFeatures: false,
                                  featuresCapUrlIsBlank: false,
                                  seedAlreadyFetched: true),
            .featuresCapUrl
        )
        XCTAssertEqual(
            P.voiceFeaturesSource(seedIsBlank: false,
                                  hasPrefetchedFeatures: false,
                                  featuresCapUrlIsBlank: true,
                                  seedAlreadyFetched: true),
            .noneSeedAlreadyFetched
        )
        XCTAssertEqual(
            P.voiceFeaturesSource(seedIsBlank: false,
                                  hasPrefetchedFeatures: false,
                                  featuresCapUrlIsBlank: true,
                                  seedAlreadyFetched: false),
            .seedPost
        )
        XCTAssertTrue(P.voiceFetchFailureYieldsNil(isCancellation: false))
        XCTAssertFalse(P.voiceFetchFailureYieldsNil(isCancellation: true))
    }

    // MARK: Handover probe / escalation

    func testHandoverFirstProbe() {
        XCTAssertEqual(
            P.handoverFirstProbe(phaseAtStart: .connected, hasCircuit: true,
                                 rebindSucceeded: true,
                                 receivedAfterWatermark: true,
                                 phaseAfterProbe: .connected),
            .recoveredOrSuperseded
        )
        XCTAssertEqual(
            P.handoverFirstProbe(phaseAtStart: .connected, hasCircuit: true,
                                 rebindSucceeded: true,
                                 receivedAfterWatermark: false,
                                 phaseAfterProbe: .connected),
            .enterReconnectingSecondProbe
        )
        XCTAssertEqual(
            P.handoverFirstProbe(phaseAtStart: .reconnecting,
                                 hasCircuit: true, rebindSucceeded: true,
                                 receivedAfterWatermark: false,
                                 phaseAfterProbe: .reconnecting),
            .returnWithoutEscalation
        )
        XCTAssertEqual(
            P.handoverFirstProbe(phaseAtStart: .connected, hasCircuit: true,
                                 rebindSucceeded: false,
                                 receivedAfterWatermark: false,
                                 phaseAfterProbe: .connected),
            .returnWithoutEscalation
        )
        XCTAssertTrue(P.handoverMayStart(alreadyInProgress: false))
        XCTAssertFalse(P.handoverMayStart(alreadyInProgress: true))
    }

    func testHandoverSecondProbe() {
        XCTAssertEqual(
            P.handoverSecondProbe(receivedAfterSecondWatermark: true,
                                  phaseAfterProbe: .reconnecting),
            .recoveredClearActiveError
        )
        XCTAssertEqual(
            P.handoverSecondProbe(receivedAfterSecondWatermark: false,
                                  phaseAfterProbe: .connected),
            .recoveredClearActiveError
        )
        XCTAssertEqual(
            P.handoverSecondProbe(receivedAfterSecondWatermark: false,
                                  phaseAfterProbe: .reconnecting),
            .escalateDisconnect
        )
        XCTAssertEqual(
            P.handoverSecondProbe(receivedAfterSecondWatermark: false,
                                  phaseAfterProbe: .disconnected),
            .alreadyEnding
        )
        XCTAssertEqual(P.simulatorStoppedText,
                       "The simulator stopped responding")
        XCTAssertEqual(P.handoverEscalatedCode,
                       "HANDOVER_RECONNECT_ESCALATED")
    }

    func testProbeLoopAndRebindGuards() {
        XCTAssertEqual(P.probePollIntervalMs, 50)
        XCTAssertTrue(P.probeShouldKeepWaiting(
            nowMs: 100, deadlineMs: 220, phase: .connected,
            probePhase: .connected, lastReceivedAt: 90, watermark: 90
        ))
        XCTAssertFalse(P.probeShouldKeepWaiting(
            nowMs: 220, deadlineMs: 220, phase: .connected,
            probePhase: .connected, lastReceivedAt: 90, watermark: 90
        ))
        XCTAssertFalse(P.probeShouldKeepWaiting(
            nowMs: 100, deadlineMs: 220, phase: .connected,
            probePhase: .connected, lastReceivedAt: 91, watermark: 90
        ))
        XCTAssertTrue(P.rebindMayProceed(phase: .connected, hasCircuit: true,
                                         rebindSucceeded: true))
        XCTAssertTrue(P.rebindMayProceed(phase: .reconnecting,
                                         hasCircuit: true,
                                         rebindSucceeded: true))
        XCTAssertFalse(P.rebindMayProceed(phase: .disconnected,
                                          hasCircuit: true,
                                          rebindSucceeded: true))
    }

    func testCircuitRequestErrorSuppression() {
        XCTAssertTrue(P.emitsCircuitRequestError(
            isUseCircuitCodeLost: true, teleportRetryPending: false,
            phase: .connected, lastRebindStartedAt: 0
        ))
        XCTAssertFalse(P.emitsCircuitRequestError(
            isUseCircuitCodeLost: true, teleportRetryPending: false,
            phase: .reconnecting, lastRebindStartedAt: 0
        ))
        XCTAssertFalse(P.emitsCircuitRequestError(
            isUseCircuitCodeLost: true, teleportRetryPending: false,
            phase: .connected, lastRebindStartedAt: 12345
        ))
        XCTAssertFalse(P.emitsCircuitRequestError(
            isUseCircuitCodeLost: true, teleportRetryPending: true,
            phase: .connected, lastRebindStartedAt: 0
        ))
    }

    // MARK: Shell

    func testShellHandoverTriggerOnlyFromConnected() {
        XCTAssertEqual(
            P.shellHandoverTrigger(generationAdvanced: true, isOnline: true,
                                   phase: .connected),
            .probeActiveTransport
        )
        XCTAssertEqual(
            P.shellHandoverTrigger(generationAdvanced: true, isOnline: true,
                                   phase: .reconnecting),
            .ignore
        )
        XCTAssertEqual(
            P.shellHandoverTrigger(generationAdvanced: true, isOnline: false,
                                   phase: .connected),
            .ignore
        )
        XCTAssertEqual(
            P.shellHandoverTrigger(generationAdvanced: false, isOnline: true,
                                   phase: .connected),
            .ignore
        )
    }

    func testShellNoiseSuppression() {
        XCTAssertTrue(P.suppressesErrorNotice(
            phase: .reconnecting, text: P.circuitRequestErrorText
        ))
        XCTAssertFalse(P.suppressesErrorNotice(
            phase: .connected, text: P.circuitRequestErrorText
        ))
        XCTAssertFalse(P.suppressesErrorNotice(
            phase: .reconnecting, text: "Some other error"
        ))
        XCTAssertTrue(P.suppressesActiveErrorCapture(
            isOnline: false, code: "CAPS_FETCH"
        ))
        XCTAssertTrue(P.suppressesActiveErrorCapture(
            isOnline: true, code: "CIRCUIT_TIMEOUT"
        ))
        XCTAssertTrue(P.suppressesActiveErrorCapture(
            isOnline: true, code: "TRANSPORT_REBIND"
        ))
        XCTAssertFalse(P.suppressesActiveErrorCapture(
            isOnline: true, code: "CAPS_FETCH"
        ))
    }

    func testAutoReconnectWaitsForConnectivity() {
        XCTAssertEqual(P.autoReconnectAttempts, 10)
        XCTAssertEqual(
            P.autoReconnectGate(userWantsConnected: true,
                                autoReconnect: true, phase: .disconnected,
                                isOnline: false),
            .waitForConnectivity
        )
        XCTAssertEqual(
            P.autoReconnectGate(userWantsConnected: true,
                                autoReconnect: true, phase: .disconnected,
                                isOnline: true),
            .attemptNow
        )
        XCTAssertEqual(
            P.autoReconnectGate(userWantsConnected: true,
                                autoReconnect: true, phase: .connected,
                                isOnline: false),
            .stop
        )
        XCTAssertEqual(
            P.autoReconnectGate(userWantsConnected: false,
                                autoReconnect: true, phase: .disconnected,
                                isOnline: true),
            .stop
        )
    }
}
