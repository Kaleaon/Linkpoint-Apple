import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 768 (iOS): Android a56dea42 offline ICE
/// recovery park + synchronous ICE-failure decision.
/// UNVERIFIED-ON-APPLE.
final class VoiceOfflineIceRecoveryPolicyTests: XCTestCase {
    private typealias Policy = VoiceOfflineIceRecoveryPolicy

    func testParkOnlyWhenStillOfflineAndCurrent() {
        XCTAssertEqual(
            Policy.parkDecision(
                generationCurrent: true,
                requiredSessionMatches: true,
                isOnlineAtParkInstant: false
            ),
            .parked
        )
    }

    func testParkFailsOpenToImmediateRecoveryWhenBackOnline() {
        XCTAssertEqual(
            Policy.parkDecision(
                generationCurrent: true,
                requiredSessionMatches: true,
                isOnlineAtParkInstant: true
            ),
            .proceedImmediately
        )
    }

    func testParkAbortsOnStaleGenerationOrSession() {
        XCTAssertEqual(
            Policy.parkDecision(
                generationCurrent: false,
                requiredSessionMatches: true,
                isOnlineAtParkInstant: false
            ),
            .abortStale
        )
        XCTAssertEqual(
            Policy.parkDecision(
                generationCurrent: true,
                requiredSessionMatches: false,
                isOnlineAtParkInstant: true
            ),
            .abortStale
        )
    }

    func testStaleSessionIceFailureIgnoredEntirely() {
        let decision = Policy.iceFailureDecision(
            isCurrentSession: false,
            generationCurrent: true,
            isOnlineAtParkInstant: true,
            currentAttempt: 0,
            maxAttempts: 3,
            retryAlreadyTriggered: false,
            startedWithCachedIceServers: false,
            hasCachedIceServers: true
        )
        XCTAssertFalse(decision.shouldEmitIceFailed)
        XCTAssertEqual(decision.action, .ignoreStaleSession)
    }

    func testStaleGenerationEmitsOnceWithoutRecovery() {
        let decision = Policy.iceFailureDecision(
            isCurrentSession: true,
            generationCurrent: false,
            isOnlineAtParkInstant: false,
            currentAttempt: 0,
            maxAttempts: 3,
            retryAlreadyTriggered: false,
            startedWithCachedIceServers: false,
            hasCachedIceServers: true
        )
        XCTAssertTrue(decision.shouldEmitIceFailed)
        XCTAssertEqual(decision.action, .emitOnly)
    }

    func testOfflineParksBeforeBudgetCheck() {
        // Even with the budget exhausted, offline parks.
        let decision = Policy.iceFailureDecision(
            isCurrentSession: true,
            generationCurrent: true,
            isOnlineAtParkInstant: false,
            currentAttempt: 3,
            maxAttempts: 3,
            retryAlreadyTriggered: false,
            startedWithCachedIceServers: false,
            hasCachedIceServers: false
        )
        XCTAssertTrue(decision.shouldEmitIceFailed)
        XCTAssertEqual(decision.action, .parkOffline)
    }

    func testOnlineLaunchesNextAttemptWithTurnShortcut() {
        let first = Policy.iceFailureDecision(
            isCurrentSession: true,
            generationCurrent: true,
            isOnlineAtParkInstant: true,
            currentAttempt: 0,
            maxAttempts: 3,
            retryAlreadyTriggered: false,
            startedWithCachedIceServers: false,
            hasCachedIceServers: true
        )
        XCTAssertEqual(
            first.action,
            .launchRecovery(nextAttempt: 1, immediateTurnRetry: true)
        )
        // No shortcut when started with cached servers, when
        // none are cached now, or past the first attempt.
        for (attempt, startedCached, hasCached) in
            [(0, true, true), (0, false, false), (1, false, true)] {
            let decision = Policy.iceFailureDecision(
                isCurrentSession: true,
                generationCurrent: true,
                isOnlineAtParkInstant: true,
                currentAttempt: attempt,
                maxAttempts: 3,
                retryAlreadyTriggered: false,
                startedWithCachedIceServers: startedCached,
                hasCachedIceServers: hasCached
            )
            XCTAssertEqual(
                decision.action,
                .launchRecovery(
                    nextAttempt: attempt + 1,
                    immediateTurnRetry: false
                )
            )
        }
    }

    func testAlreadyTriggeredRetryLeftAlone() {
        let decision = Policy.iceFailureDecision(
            isCurrentSession: true,
            generationCurrent: true,
            isOnlineAtParkInstant: true,
            currentAttempt: 1,
            maxAttempts: 3,
            retryAlreadyTriggered: true,
            startedWithCachedIceServers: false,
            hasCachedIceServers: true
        )
        XCTAssertTrue(decision.shouldEmitIceFailed)
        XCTAssertEqual(decision.action, .alreadyRetrying)
    }

    func testExhaustedBudgetOnlineTerminatesContinuity() {
        let decision = Policy.iceFailureDecision(
            isCurrentSession: true,
            generationCurrent: true,
            isOnlineAtParkInstant: true,
            currentAttempt: 3,
            maxAttempts: 3,
            retryAlreadyTriggered: false,
            startedWithCachedIceServers: false,
            hasCachedIceServers: true
        )
        XCTAssertTrue(decision.shouldEmitIceFailed)
        XCTAssertEqual(decision.action, .terminateContinuity)
    }

    func testCollectorNeverRehandlesIceFailure() {
        XCTAssertFalse(Policy.shouldForwardCollectedEvent(
            isCurrentSession: true, isIceConnectionFailed: true
        ))
        XCTAssertTrue(Policy.shouldForwardCollectedEvent(
            isCurrentSession: true, isIceConnectionFailed: false
        ))
        XCTAssertFalse(Policy.shouldForwardCollectedEvent(
            isCurrentSession: false, isIceConnectionFailed: false
        ))
    }

    // MARK: - Coordinator wiring (mirror cycle 779 landing)

    func testCoordinatorParksAndHandsOverSpecOnce() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertEqual(
            coordinator.parkOfflineRecovery(
                spec: .multiagent,
                expectedGeneration: coordinator.generation,
                requiredSessionMatches: true,
                isOnlineAtParkInstant: false
            ),
            .parked
        )
        XCTAssertEqual(coordinator.takePendingOfflineRecoverySpec(), .multiagent)
        XCTAssertNil(coordinator.takePendingOfflineRecoverySpec())
    }

    func testCoordinatorParkOnlineProceedsImmediatelyAndStoresNothing() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertEqual(
            coordinator.parkOfflineRecovery(
                spec: .local(parcelLocalId: 7),
                expectedGeneration: coordinator.generation,
                requiredSessionMatches: true,
                isOnlineAtParkInstant: true
            ),
            .proceedImmediately
        )
        XCTAssertNil(coordinator.pendingOfflineRecoverySpec)
    }

    func testCoordinatorIceFailureLaunchLatchesRetryOnce() {
        let coordinator = VoiceParityCoordinator()
        let first = coordinator.offlineIceFailureDecision(
            sessionIsCurrent: true,
            expectedGeneration: coordinator.generation,
            isOnlineAtParkInstant: true,
            currentAttempt: 0,
            maxAttempts: 3
        )
        XCTAssertTrue(first.shouldEmitIceFailed)
        XCTAssertEqual(
            first.action,
            .launchRecovery(nextAttempt: 1, immediateTurnRetry: false)
        )
        let second = coordinator.offlineIceFailureDecision(
            sessionIsCurrent: true,
            expectedGeneration: coordinator.generation,
            isOnlineAtParkInstant: true,
            currentAttempt: 1,
            maxAttempts: 3
        )
        XCTAssertEqual(second.action, .alreadyRetrying)
    }

    func testCoordinatorExhaustedBudgetClearsParkedSpec() {
        let coordinator = VoiceParityCoordinator()
        coordinator.parkOfflineRecovery(
            spec: .multiagent,
            expectedGeneration: coordinator.generation,
            requiredSessionMatches: true,
            isOnlineAtParkInstant: false
        )
        let decision = coordinator.offlineIceFailureDecision(
            sessionIsCurrent: true,
            expectedGeneration: coordinator.generation,
            isOnlineAtParkInstant: true,
            currentAttempt: 3,
            maxAttempts: 3
        )
        XCTAssertEqual(decision.action, .terminateContinuity)
        XCTAssertNil(coordinator.pendingOfflineRecoverySpec)
    }

    func testCoordinatorCollectorSkipsIceFailedAndStale() {
        let coordinator = VoiceParityCoordinator()
        XCTAssertFalse(coordinator.shouldForwardCollectedVoiceEvent(
            sessionIsCurrent: true, isIceConnectionFailed: true
        ))
        XCTAssertFalse(coordinator.shouldForwardCollectedVoiceEvent(
            sessionIsCurrent: false, isIceConnectionFailed: false
        ))
        XCTAssertTrue(coordinator.shouldForwardCollectedVoiceEvent(
            sessionIsCurrent: true, isIceConnectionFailed: false
        ))
    }
}
