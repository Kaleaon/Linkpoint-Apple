import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 518 vectors for Android PR #393 (presence
/// widget + quick-settings tiles, iOS WidgetKit/controls
/// translation). UNVERIFIED-ON-APPLE until Appetize/Xcode.
final class PresenceWidgetPolicyTests: XCTestCase {
    typealias P = PresenceWidgetPolicy

    private func snap(
        connected: Bool = true, region: String? = "Ahern",
        friends: Int = 3, unread: Int = 0,
        voice: Bool = false, muted: Bool = false,
        status: P.PresenceStatus = .online
    ) -> P.Snapshot {
        P.Snapshot(connected: connected, regionName: region,
                   onlineFriendsCount: friends, unreadImCount: unread,
                   voiceActive: voice, voiceMuted: muted,
                   presenceStatus: status)
    }

    func testNormalization() {
        XCTAssertEqual(snap(connected: false, region: "Ahern",
                            friends: 5).normalized(), .offline)
        let n = snap(region: "  ", friends: -2, unread: -1,
                     voice: false, muted: true).normalized()
        XCTAssertNil(n.regionName)
        XCTAssertEqual(n.onlineFriendsCount, 0)
        XCTAssertEqual(n.unreadImCount, 0)
        XCTAssertFalse(n.voiceMuted)
        XCTAssertTrue(snap(status: .busy).isAway)
        XCTAssertFalse(snap(connected: false, status: .away).isAway)
    }

    func testThrottlerDedupesAndCoalescesFriendChurn() {
        var t = P.Throttler()
        XCTAssertEqual(t.submit(snap(friends: 1), nowMs: 1_000),
                       snap(friends: 1).normalized())
        XCTAssertNil(t.submit(snap(friends: 1), nowMs: 1_100))
        // Friend-count churn inside 750 ms defers, latest wins.
        XCTAssertNil(t.submit(snap(friends: 2), nowMs: 1_200))
        XCTAssertNil(t.submit(snap(friends: 4), nowMs: 1_300))
        XCTAssertTrue(t.hasPending)
        XCTAssertNil(t.flushIfDue(nowMs: 1_749))
        XCTAssertEqual(t.flushIfDue(nowMs: 1_750),
                       snap(friends: 4).normalized())
        XCTAssertFalse(t.hasPending)
    }

    func testThrottlerImmediatePriorityBypasses() {
        var t = P.Throttler()
        _ = t.submit(snap(), nowMs: 0)
        XCTAssertNotNil(t.submit(snap(region: "Dore"), nowMs: 10))
        XCTAssertNotNil(t.submit(snap(region: "Dore", unread: 1),
                                 nowMs: 20))
        // Unread decrease is not immediate.
        XCTAssertNil(t.submit(snap(region: "Dore", unread: 0),
                              nowMs: 30))
        XCTAssertNotNil(t.submit(snap(region: "Dore", status: .away),
                                 nowMs: 40))
        XCTAssertNotNil(t.submit(snap(connected: false), nowMs: 50))
    }

    func testStalePersistedSnapshotPresentsOffline() {
        let live = snap()
        XCTAssertEqual(P.presentableSnapshot(
            live, publishedAtMs: 1_000, nowMs: 2_000
        ),
        live.normalized())
        XCTAssertEqual(P.presentableSnapshot(
            live, publishedAtMs: 0,
            nowMs: P.maxSnapshotAgeMs + 1
        ), .offline)
        XCTAssertEqual(P.presentableSnapshot(
            live, publishedAtMs: nil, nowMs: 0
        ), .offline)
        XCTAssertEqual(P.presentableSnapshot(
            .offline, publishedAtMs: nil, nowMs: 0
        ), .offline)
    }

    func testWidgetModel() {
        let offline = P.widgetModel(.offline)
        XCTAssertEqual(offline.regionTitle, "Offline")
        XCTAssertEqual(offline.friendsSummary, "—")
        XCTAssertNil(offline.unreadImBadge)
        let one = P.widgetModel(snap(friends: 1, unread: 99))
        XCTAssertEqual(one.friendsSummary, "1 friend online")
        XCTAssertEqual(one.unreadImBadge, "99")
        let many = P.widgetModel(snap(region: nil, friends: 0,
                                      unread: 100, status: .away))
        XCTAssertEqual(many.regionTitle, "—")
        XCTAssertEqual(many.statusBadge, "Away")
        XCTAssertEqual(many.friendsSummary, "0 friends online")
        XCTAssertEqual(many.unreadImBadge, "99+")
        XCTAssertTrue(many.isAway)
    }

    func testDestinationsAndDeepLinks() {
        XCTAssertEqual(P.Destination.allCases.map(\.label),
                       ["World", "Chat", "People"])
        for destination in P.Destination.allCases {
            XCTAssertEqual(P.Destination.parse(
                deepLink: destination.deepLink
            ), destination)
        }
        XCTAssertNil(P.Destination.parse(deepLink: "linkpoint://widget/nope"))
        XCTAssertNil(P.Destination.parse(deepLink: "https://example.com"))
    }

    func testVoiceAndAwayControls() {
        XCTAssertEqual(P.voiceControl(.offline).subtitle, "Offline")
        XCTAssertEqual(P.voiceControl(snap()).subtitle, "Voice off")
        XCTAssertEqual(P.voiceControl(snap(voice: true)).state, .active)
        XCTAssertEqual(P.voiceControl(snap(voice: true)).subtitle,
                       "Mic live")
        XCTAssertEqual(P.voiceControl(snap(voice: true, muted: true)).state,
                       .inactive)
        XCTAssertEqual(P.awayControl(.offline).state, .unavailable)
        XCTAssertEqual(P.awayControl(snap()).subtitle, "Online")
        XCTAssertEqual(P.awayControl(snap(status: .away)).state, .active)
        XCTAssertEqual(P.awayControl(snap(status: .busy)).label,
                       "Linkpoint Busy")
    }

    func testControlTaps() {
        XCTAssertFalse(P.voiceTapDispatchesToggle(.offline))
        XCTAssertFalse(P.voiceTapDispatchesToggle(snap()))
        XCTAssertTrue(P.voiceTapDispatchesToggle(snap(voice: true)))
        XCTAssertNil(P.awayTapTarget(.offline))
        XCTAssertEqual(P.awayTapTarget(snap()), .away)
        XCTAssertEqual(P.awayTapTarget(snap(status: .away)), .online)
        XCTAssertEqual(P.awayTapTarget(snap(status: .busy)), .online)
    }
}
