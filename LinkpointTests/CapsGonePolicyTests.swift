// CapsGonePolicyTests.swift — Mirror cycle 430 (iOS leg, STAGED).
// XCTest mirror of Android 4fb59a32 semantics (ErrorRecoveryTest
// permanent-failure test + SessionRobustnessTest seed/ExtEnvironment
// tests), at policy level: no sockets, no live sim.
// UNVERIFIED-ON-APPLE (no Xcode here).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CapsGonePolicyTests: XCTestCase {
    // MARK: Classification

    func testSeed404And410AreCapabilityGone() {
        XCTAssertEqual(
            CapsGonePolicy.classifySeedFetch(status: 404),
            .gone(CapabilityGoneError(status: 404, what: "Seed capability"))
        )
        XCTAssertEqual(
            CapsGonePolicy.classifySeedFetch(status: 410),
            .gone(CapabilityGoneError(status: 410, what: "Seed capability"))
        )
    }

    func testEnvironment404And410AreCapabilityGone() {
        XCTAssertEqual(
            CapsGonePolicy.classifyEnvironmentFetch(status: 404),
            .gone(CapabilityGoneError(status: 404, what: "ExtEnvironment"))
        )
        XCTAssertEqual(
            CapsGonePolicy.classifyEnvironmentFetch(status: 410),
            .gone(CapabilityGoneError(status: 410, what: "ExtEnvironment"))
        )
    }

    func testOtherStatusesAreNotGone() {
        XCTAssertEqual(CapsGonePolicy.classifySeedFetch(status: 200), .ok)
        XCTAssertEqual(
            CapsGonePolicy.classifySeedFetch(status: 500),
            .httpFailure(status: 500, what: "Seed capability")
        )
        XCTAssertEqual(
            CapsGonePolicy.classifyEnvironmentFetch(status: 403),
            .httpFailure(status: 403, what: "ExtEnvironment")
        )
        XCTAssertFalse(CapsGonePolicy.isGone(status: 499))
    }

    func testGoneMessageMatchesAndroid() {
        let error = CapabilityGoneError(status: 404, what: "Seed capability")
        XCTAssertEqual(
            error.message,
            "Seed capability answered HTTP 404 (capability gone)"
        )
    }

    // MARK: Error recovery

    func testPermanentFailureStopsAfterOneAttemptWithoutActiveError() {
        let treatment = RetryTreatment.permanentFailure(taskCode: "CAPS_FETCH")
        XCTAssertEqual(treatment.maxAttempts, 1)
        XCTAssertEqual(treatment.telemetryCode, "CAPS_FETCH_GONE")
        XCTAssertFalse(treatment.raisesActiveError)
    }

    func testTransientFailureKeepsRetryBudget() {
        let treatment = RetryTreatment.transientFailure(maxRetries: 3)
        XCTAssertEqual(treatment.maxAttempts, 3)
        XCTAssertNil(treatment.telemetryCode)
        XCTAssertTrue(treatment.raisesActiveError)
    }

    // MARK: Seed supervisor

    func testGoneSeedDisconnectsAfterInitialFetchPlusSixReprobes() {
        var supervisor = SeedGoneSupervisor()
        var actions: [SeedGoneSupervisor.Action] = []
        for _ in 0 ..< 7 {
            actions.append(supervisor.seedFetchGone(
                isCurrentSeed: true, phase: .connected, baseBackoffMs: 5
            ))
        }
        // Probes 1...6 re-probe with doubling backoff 10,20,...,320.
        for probe in 1 ... 6 {
            XCTAssertEqual(
                actions[probe - 1],
                .dropCapsAndReprobe(
                    probe: probe,
                    backoffMs: Int64(5 * (1 << probe)),
                    notice: probe == 1 ? SeedGoneSupervisor.restoringNotice : nil
                )
            )
        }
        // 7th gone answer disconnects for auto-relogin.
        XCTAssertEqual(actions[6], .disconnectForRelogin(probe: 7))
        XCTAssertTrue(
            SeedGoneSupervisor.disconnectedNotice.contains("capabilities expired")
        )
    }

    func testZeroBaseBackoffMeansNoDelay() {
        var supervisor = SeedGoneSupervisor()
        XCTAssertEqual(
            supervisor.seedFetchGone(
                isCurrentSeed: true, phase: .connected, baseBackoffMs: 0
            ),
            .dropCapsAndReprobe(
                probe: 1, backoffMs: 0,
                notice: SeedGoneSupervisor.restoringNotice
            )
        )
    }

    func testSuccessfulFetchResetsProbeBudget() {
        var supervisor = SeedGoneSupervisor()
        _ = supervisor.seedFetchGone(
            isCurrentSeed: true, phase: .connected, baseBackoffMs: 5
        )
        supervisor.seedFetchSucceeded()
        XCTAssertEqual(supervisor.seedGoneProbes, 0)
    }

    func testStaleSeedAndDisconnectingPhasesAreIgnored() {
        var supervisor = SeedGoneSupervisor()
        XCTAssertEqual(
            supervisor.seedFetchGone(
                isCurrentSeed: false, phase: .connected, baseBackoffMs: 5
            ),
            .ignore
        )
        XCTAssertEqual(
            supervisor.seedFetchGone(
                isCurrentSeed: true, phase: .disconnected, baseBackoffMs: 5
            ),
            .ignore
        )
        XCTAssertEqual(
            supervisor.seedFetchGone(
                isCurrentSeed: true, phase: .loggingOut, baseBackoffMs: 5
            ),
            .ignore
        )
        XCTAssertEqual(supervisor.seedGoneProbes, 0)
    }

    func testGoneTelemetryShape() {
        let telemetry = SeedGoneSupervisor.goneTelemetry(probe: 3)
        XCTAssertEqual(telemetry.category, "caps")
        XCTAssertEqual(telemetry.code, "CAPS_FETCH_GONE")
        XCTAssertEqual(
            telemetry.detail,
            "Seed capability is gone (probe 3/6)"
        )
    }

    // MARK: ExtEnvironment

    func testGoneEnvironmentForgottenOnceAndNeverDisconnects() {
        let decision = EnvironmentGonePolicy.decide(
            currentEnvironmentBase: "https://caps.test/env",
            goneBase: "https://caps.test/env"
        )
        XCTAssertTrue(decision.forgetEnvironmentBase)
        XCTAssertFalse(decision.disconnectsSession)
        XCTAssertFalse(decision.enqueuesRetry)
        XCTAssertFalse(decision.raisesActiveError)
        XCTAssertEqual(EnvironmentGonePolicy.telemetryCode, "ENV_FETCH_GONE")
    }

    func testGoneEnvironmentDoesNotClobberNewerBase() {
        let decision = EnvironmentGonePolicy.decide(
            currentEnvironmentBase: "https://caps.test/env2",
            goneBase: "https://caps.test/env"
        )
        XCTAssertFalse(decision.forgetEnvironmentBase)
        XCTAssertFalse(decision.disconnectsSession)
    }

    // MARK: Refresh hand-back + teardown

    func testRefreshGoneHandsBackToSupervisor() {
        XCTAssertEqual(
            CapsRefreshHandBack.outcome(
                for: CapsGonePolicy.classifySeedFetch(status: 410)
            ),
            .handedBackToSupervisor
        )
        XCTAssertEqual(
            CapsRefreshHandBack.outcome(
                for: CapsGonePolicy.classifySeedFetch(status: 200)
            ),
            .installedFreshCaps
        )
        XCTAssertTrue(CapsRefreshHandBack.preserveEnvironmentOnRestart)
    }

    func testTeardownClearsCapabilityUrls() {
        var state = CapsTeardownState(
            capabilities: ["EventQueueGet": "https://caps.test/eq"],
            environmentBaseUrl: "https://caps.test/env",
            currentSeedCapability: "https://caps.test/seed"
        )
        state.teardown()
        XCTAssertTrue(state.capabilities.isEmpty)
        XCTAssertNil(state.environmentBaseUrl)
        XCTAssertEqual(state.currentSeedCapability, "")
    }
}
