#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// XCTest mirror of BackgroundSessionVectors.py (cycle 426,
// STAGED). Apple proof pending — no Xcode on this VM.
import XCTest

final class BackgroundSessionPolicyTests: XCTestCase {
    typealias P = BackgroundSessionPolicy

    func testDefaultsExact() {
        let s = P.Settings()
        XCTAssertTrue(s.autoReconnect)
        XCTAssertTrue(s.notifyImGroup)
        XCTAssertFalse(s.notifyLocalChat)
        XCTAssertTrue(s.keepConnection)
        XCTAssertEqual(P.toggleRows.count, 3)
        XCTAssertEqual(P.maxAutoReloginAttempts, 10)
        XCTAssertEqual(P.autoReloginDelayMs, 3_000)
        XCTAssertEqual(P.reloginStartLocation, "last")
    }

    func testRetainedClearedOnLogoutAndAltSwitch() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        r.wasConnected = true
        XCTAssertEqual(r.effectiveSecret(savedPassword: "saved"), "pw")
        r.clearForLogoutOrAltSwitch()
        XCTAssertFalse(r.userWantsConnected)
        XCTAssertEqual(r.secret, "")
        XCTAssertEqual(r.effectiveSecret(savedPassword: "saved"), "saved")
    }

    func testReloginDecisionGates() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        r.wasConnected = true
        let s = P.Settings()
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: false,
            savedPassword: "", scene: .active
        ), .schedule)
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: true,
            savedPassword: "", scene: .active
        ), .alreadyRunning)
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: s, jobAlreadyRunning: false,
            savedPassword: "", scene: .background
        ), .deferUntilActive)
        var off = P.Settings(); off.autoReconnect = false
        XCTAssertEqual(P.reloginDecision(
            retained: r, settings: off, jobAlreadyRunning: false,
            savedPassword: "", scene: .active
        ), .notEligible)
    }

    func testAttemptGatesAndGiveUp() {
        var r = P.RetainedLogin()
        r.recordLogin(gridKey: "agni", name: "Resident", secret: "pw")
        let s = P.Settings()
        XCTAssertEqual(P.attemptGate(
            attempt: 9, retained: r, settings: s,
            state: .disconnected, scene: .active
        ), .waitDelayThenLogin)
        XCTAssertEqual(P.attemptGate(
            attempt: 10, retained: r, settings: s,
            state: .disconnected, scene: .active
        ), .giveUp)
        XCTAssertEqual(P.afterDelayGate(
            retained: r, state: .reconnecting, scene: .active
        ),
        .stopNotDisconnected)
        XCTAssertEqual(P.resolveOutcome(
            state: .disconnected, needsMfa: true, loginFailed: false,
            waitedMs: 0, userWantsConnected: true
        ), .stopMfa)
        XCTAssertNil(P.resolveOutcome(
            state: .connecting, needsMfa: false, loginFailed: false,
            waitedMs: 1_000, userWantsConnected: true
        ))
    }

    func testNotificationMatrix() {
        let s = P.Settings()
        XCTAssertTrue(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertTrue(P.shouldNotify(
            kind: .objectIm, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .local, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .system, outgoing: false, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: true, settings: s, scene: .background
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .active
        ))
        XCTAssertFalse(P.shouldNotify(
            kind: .im, outgoing: false, settings: s, scene: .inactive
        ))
        XCTAssertTrue(P.shouldNotifyGroup(
            outgoing: false, settings: s, scene: .background
        ))
    }

    func testFreshnessSuppressesHistory() {
        var cf = P.ChatFreshness()
        XCTAssertEqual(cf.freshIDs([1, 2, 3]), [])
        XCTAssertEqual(cf.freshIDs([1, 2, 3, 4, 5]), [4, 5])
        XCTAssertEqual(cf.freshIDs([4, 5]), [])
        var gf = P.GroupFreshness()
        XCTAssertEqual(gf.freshRange(groupID: "g1", size: 5), 5 ..< 5)
        XCTAssertEqual(gf.freshRange(groupID: "g1", size: 7), 5 ..< 7)
        XCTAssertEqual(gf.freshRange(groupID: "g1", size: 7), 7 ..< 7)
    }

    func testNotificationContentShaping() {
        let c = P.NotificationContent(
            title: "  ", text: String(repeating: "x", count: 500),
            rawID: 0xFFFF
        )
        XCTAssertEqual(c.title, "Linkpoint")
        XCTAssertEqual(c.body.count, 240)
        XCTAssertEqual(c.expandedBody.count, 500)
        XCTAssertEqual(c.requestID, 2000 + 0x3FF)
        XCTAssertEqual(P.groupTitle(groupName: nil, fromName: "Alice"),
                       "Group · Alice")
        XCTAssertEqual(P.groupTitle(groupName: "Builders", fromName: "Alice"),
                       "Builders · Alice")
    }

    func testBackgroundPromiseHonesty() {
        let s = P.Settings()
        XCTAssertEqual(P.backgroundPromise(scene: .active, settings: s),
                       .fullSession)
        XCTAssertEqual(P.backgroundPromise(scene: .background, settings: s),
                       .finiteGraceThenSuspend)
        var off = P.Settings(); off.keepConnection = false
        XCTAssertEqual(P.backgroundPromise(scene: .background, settings: off),
                       .suspendPromptly)
    }
}
