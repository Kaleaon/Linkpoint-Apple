// Mirror cycle 648 (iOS) tests: base recoveryState snapshot ->
// c646 banner mapping. No fabricated state: unknown/idle/stray
// recovered snapshots never raise the banner.
// UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SessionRecoveryBaseBridge648Tests: XCTestCase {
    private func snap(
        _ phase: String, attempts: Int = 0, maxRetries: Int = 3,
        isOnline: Bool = true, canRetry: Bool = false
    ) -> SessionRecoveryBaseBridge648.Snapshot {
        SessionRecoveryBaseBridge648.Snapshot(
            phaseName: phase, attempts: attempts,
            maxRetries: maxRetries, isOnline: isOnline,
            canRetry: canRetry
        )
    }

    func testIdleReplayAndUnknownNeverRaise() {
        var mapper = SessionRecoveryBaseMapper648()
        XCTAssertEqual(mapper.decide(snap("IDLE")), .ignore)
        XCTAssertEqual(mapper.decide(snap("SOMETHING_ELSE")), .ignore)
        XCTAssertFalse(mapper.baseFeedActive)
    }

    func testDetectingReconnectingFailedApplyWithClamps() {
        var mapper = SessionRecoveryBaseMapper648()
        XCTAssertEqual(
            mapper.decide(snap("DETECTING")),
            .apply(phase: .detecting, attempt: 0, maxRetries: 3,
                   baseCanRetry: false)
        )
        XCTAssertTrue(mapper.baseFeedActive)
        XCTAssertEqual(
            mapper.decide(snap("RECONNECTING", attempts: -2)),
            .apply(phase: .reconnecting, attempt: 0, maxRetries: 3,
                   baseCanRetry: false)
        )
        XCTAssertEqual(
            mapper.decide(snap("FAILED", attempts: 3, canRetry: true)),
            .apply(phase: .failed, attempt: 3, maxRetries: 3,
                   baseCanRetry: true)
        )
    }

    func testDuplicatesDroppedAndIdleClearsOnlyBaseRaised() {
        var mapper = SessionRecoveryBaseMapper648()
        let failed = snap("FAILED", attempts: 3, canRetry: true)
        _ = mapper.decide(failed)
        XCTAssertEqual(mapper.decide(failed), .ignore)
        XCTAssertEqual(mapper.decide(snap("IDLE")), .clear)
        XCTAssertFalse(mapper.baseFeedActive)
        XCTAssertEqual(mapper.decide(snap("IDLE", attempts: 1)), .ignore)
    }

    func testRecoveredOnlyAfterBaseRaisedPhase() {
        var mapper = SessionRecoveryBaseMapper648()
        XCTAssertEqual(mapper.decide(snap("RECOVERED")), .ignore)
        _ = mapper.decide(snap("RECONNECTING", attempts: 1))
        XCTAssertEqual(
            mapper.decide(snap("RECOVERED", attempts: 1)),
            .apply(phase: .recovered, attempt: 1, maxRetries: 3,
                   baseCanRetry: false)
        )
        XCTAssertFalse(mapper.baseFeedActive)
    }

    func testQualifiedAndLowercaseNamesNormalize() {
        var mapper = SessionRecoveryBaseMapper648()
        XCTAssertEqual(
            mapper.decide(snap("RecoveryPhase.reconnecting", attempts: 2)),
            .apply(phase: .reconnecting, attempt: 2, maxRetries: 3,
                   baseCanRetry: false)
        )
    }

    @MainActor
    func testControllerBaseFeedWinsOverShellFeed() {
        let c = SessionRecoveryLiveController646()
        c.applyBaseSnapshot648(snap("FAILED", attempts: 3, canRetry: true))
        XCTAssertEqual(c.phase, .failed)
        XCTAssertTrue(c.canRetry)
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        XCTAssertEqual(c.phase, .failed)
        c.noteRecovered()
        XCTAssertEqual(c.phase, .failed)
        c.applyBaseSnapshot648(snap("IDLE"))
        XCTAssertNil(c.phase)
        c.noteReconnecting(attempt: 1, maxRetries: 3)
        XCTAssertEqual(c.phase, .reconnecting)
    }
}
