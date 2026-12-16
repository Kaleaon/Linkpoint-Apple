// Mirror cycle 653 iOS leg - connect-result retention
// vectors (mac c651 / Linux c652 / Windows c652 contract,
// iOS single-window translation). UNVERIFIED-ON-APPLE:
// no Xcode in this sandbox; these run in CI/Appetize.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ConnectResultRetention653Tests: XCTestCase {
    func testBeginSupersedesPriorFailureAtDispatch() {
        var retention = ConnectResultRetention653()
        let first = retention.begin()
        XCTAssertEqual(
            retention.complete(
                token: first,
                outcome: .failed(code: "bad_password")
            ),
            .applied
        )
        let second = retention.begin()
        XCTAssertGreaterThan(second, first)
        XCTAssertEqual(retention.outcome, .inFlight)
        XCTAssertEqual(retention.attempt, second)
    }

    func testLateTerminalForSupersededTokenDropped() {
        var retention = ConnectResultRetention653()
        let first = retention.begin()
        let second = retention.begin()
        XCTAssertEqual(
            retention.complete(
                token: first,
                outcome: .failed(code: "late")
            ),
            .droppedSuperseded
        )
        XCTAssertEqual(retention.completeSuccess(token: first),
                       .droppedSuperseded)
        XCTAssertEqual(retention.outcome, .inFlight)
        XCTAssertEqual(retention.attempt, second)
    }

    func testMfaPendingSingleOwnerAndResubmitSupersedes() {
        var retention = ConnectResultRetention653()
        let first = retention.begin()
        XCTAssertEqual(
            retention.complete(
                token: first,
                outcome: .mfaPending
            ),
            .applied
        )
        XCTAssertFalse(retention.isTerminal)
        // A second MFA entry for a stale token is refused.
        XCTAssertEqual(
            retention.complete(
                token: first + 99,
                outcome: .mfaPending
            ),
            .droppedSuperseded
        )
        // The MFA resubmit is a new attempt; the pre-MFA
        // token's late terminal can no longer land.
        let resubmit = retention.begin()
        XCTAssertEqual(retention.outcome, .inFlight)
        XCTAssertEqual(
            retention.complete(
                token: first,
                outcome: .failed(code: "mfa_failed")
            ),
            .droppedSuperseded
        )
        XCTAssertEqual(retention.completeSuccess(token: resubmit),
                       .applied)
        XCTAssertEqual(retention.outcome, .none)
    }

    func testInitialFailureIsNotRecovery() {
        var retention = ConnectResultRetention653()
        let token = retention.begin()
        XCTAssertEqual(
            retention.complete(
                token: token,
                outcome: .failed(code: "bad_password")
            ),
            .applied
        )
        XCTAssertTrue(retention.isTerminal)
        XCTAssertFalse(retention.isRecoveryEpisode)
        XCTAssertFalse(retention.recoveryBannerEligible)
    }

    func testSuccessClearsAndDuplicateSuccessDropped() {
        var retention = ConnectResultRetention653()
        let token = retention.begin()
        XCTAssertEqual(retention.completeSuccess(token: token), .applied)
        XCTAssertEqual(retention.outcome, .none)
        XCTAssertEqual(retention.completeSuccess(token: token),
                       .droppedSuperseded)
        XCTAssertEqual(
            retention.complete(
                token: token,
                outcome: .failed(code: "late")
            ),
            .droppedSuperseded
        )
    }

    func testLogoutClearDropsInFlightCallback() {
        var retention = ConnectResultRetention653()
        let token = retention.begin()
        retention.clearForLogout()
        XCTAssertEqual(retention.outcome, .none)
        XCTAssertGreaterThan(retention.attempt, token)
        XCTAssertEqual(retention.completeSuccess(token: token),
                       .droppedSuperseded)
        XCTAssertEqual(
            retention.complete(
                token: token,
                outcome: .mfaPending
            ),
            .droppedSuperseded
        )
    }

    func testCancelOnlyByOwningToken() {
        var retention = ConnectResultRetention653()
        let token = retention.begin()
        XCTAssertEqual(retention.cancel(token: token + 1),
                       .droppedSuperseded)
        XCTAssertEqual(retention.outcome, .inFlight)
        XCTAssertEqual(retention.cancel(token: token), .applied)
        XCTAssertEqual(retention.outcome, .cancelled)
        XCTAssertEqual(retention.completeSuccess(token: token),
                       .droppedSuperseded)
    }

    func testDeliveryExactlyOncePerSeenWatermark() {
        var retention = ConnectResultRetention653()
        XCTAssertEqual(retention.delivery(seenAttempt: 0), .nothing)
        let token = retention.begin()
        XCTAssertEqual(retention.delivery(seenAttempt: 0), .wait)
        _ = retention.complete(
            token: token,
            outcome: .failed(code: "bad_password")
        )
        XCTAssertEqual(retention.delivery(seenAttempt: 0), .deliver)
        XCTAssertEqual(retention.delivery(seenAttempt: token), .nothing)
    }

    func testOnlySanitisedMachineCodeRetained() {
        var retention = ConnectResultRetention653()
        let token = retention.begin()
        _ = retention.complete(
            token: token,
            outcome: .failed(code: "Bad Password: hunter2!")
        )
        XCTAssertEqual(retention.outcome,
                       .failed(code: "login_failed"))
        XCTAssertEqual(
            ConnectResultRetention653.sanitiseCode("mfa_failed"),
            "mfa_failed"
        )
        XCTAssertEqual(
            ConnectResultRetention653.sanitiseCode(""),
            "login_failed"
        )
    }
}
