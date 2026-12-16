// Mirror cycle 655 iOS leg - reconnect attempt-token
// vectors (Linux c654 exactly-once / mac c654 attempt
// token, iOS single-window translation).
// UNVERIFIED-ON-APPLE: no Xcode in this sandbox; these
// run in CI/Appetize.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ReconnectAttemptToken655Tests: XCTestCase {
    func testTerminalAppliesExactlyOnce() {
        var token = ReconnectAttemptToken655()
        let attempt = token.begin()
        XCTAssertTrue(token.inFlight)
        XCTAssertEqual(token.complete(token: attempt), .applied)
        XCTAssertFalse(token.inFlight)
        // A duplicate terminal re-runs nothing.
        XCTAssertEqual(token.complete(token: attempt),
                       .droppedStale)
    }

    func testStaleFailureCannotLandOnNewerAttempt() {
        var token = ReconnectAttemptToken655()
        let stale = token.begin()
        let current = token.begin()
        XCTAssertGreaterThan(current, stale)
        XCTAssertEqual(token.complete(token: stale),
                       .droppedStale)
        XCTAssertTrue(token.inFlight)
        XCTAssertEqual(token.complete(token: current), .applied)
    }

    func testInvalidateDropsInFlightCallback() {
        var token = ReconnectAttemptToken655()
        let attempt = token.begin()
        token.invalidate()
        XCTAssertFalse(token.inFlight)
        XCTAssertGreaterThan(token.attempt, attempt)
        XCTAssertEqual(token.complete(token: attempt),
                       .droppedStale)
        // The next episode mints past the watermark.
        let next = token.begin()
        XCTAssertGreaterThan(next, attempt)
        XCTAssertEqual(token.complete(token: next), .applied)
    }

    func testNoAttemptYetDropsEverything() {
        var token = ReconnectAttemptToken655()
        XCTAssertEqual(token.complete(token: 0), .droppedStale)
        XCTAssertEqual(token.complete(token: 1), .droppedStale)
    }

    func testTokensNeverReusedAcrossSettleAndInvalidate() {
        var token = ReconnectAttemptToken655()
        let first = token.begin()
        XCTAssertEqual(token.complete(token: first), .applied)
        token.invalidate()
        let second = token.begin()
        XCTAssertGreaterThan(second, first + 1)
        XCTAssertEqual(token.complete(token: first),
                       .droppedStale)
    }
}
