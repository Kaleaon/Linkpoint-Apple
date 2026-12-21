import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 759 (iOS), landed cycle 760. Android 55f6db85 parity.
final class TypingPeerExpiryPolicyTests: XCTestCase {
    private let peer = "11111111-1111-1111-1111-111111111111"
    private let other = "22222222-2222-2222-2222-222222222222"

    func testStartExpiresAfterTimeoutWithoutStop() {
        var policy = TypingPeerExpiryPolicy()
        XCTAssertEqual(policy.noteStart(peer: peer, nowMs: 1_000), 21_000)
        XCTAssertTrue(policy.expireDue(nowMs: 20_999).isEmpty)
        XCTAssertEqual(policy.expireDue(nowMs: 21_000), [peer])
        XCTAssertTrue(policy.expireDue(nowMs: 99_000).isEmpty)
    }

    func testRepeatedStartRefreshesDeadline() {
        var policy = TypingPeerExpiryPolicy()
        policy.noteStart(peer: peer, nowMs: 0)
        policy.noteStart(peer: peer, nowMs: 15_000)
        XCTAssertTrue(policy.expireDue(nowMs: 20_000).isEmpty)
        XCTAssertEqual(policy.expireDue(nowMs: 35_000), [peer])
    }

    func testStopForgetsPeerBeforeExpiry() {
        var policy = TypingPeerExpiryPolicy()
        policy.noteStart(peer: peer, nowMs: 0)
        policy.noteStop(peer: peer)
        XCTAssertTrue(policy.expireDue(nowMs: 99_000).isEmpty)
        XCTAssertNil(policy.nextDeadlineMs)
    }

    func testPeersExpireIndependentlyAndClearForgetsAll() {
        var policy = TypingPeerExpiryPolicy()
        policy.noteStart(peer: peer, nowMs: 0)
        policy.noteStart(peer: other, nowMs: 10_000)
        XCTAssertEqual(policy.nextDeadlineMs, 20_000)
        XCTAssertEqual(policy.expireDue(nowMs: 20_000), [peer])
        policy.clear()
        XCTAssertTrue(policy.expireDue(nowMs: 99_000).isEmpty)
        XCTAssertTrue(policy.trackedPeers.isEmpty)
    }

    func testNullUUIDNeverTracked() {
        var policy = TypingPeerExpiryPolicy()
        XCTAssertNil(policy.noteStart(
            peer: TypingPeerExpiryPolicy.nullUUIDString, nowMs: 0
        ))
        XCTAssertTrue(policy.trackedPeers.isEmpty)
    }
}
