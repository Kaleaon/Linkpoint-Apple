// Mirror cycle 601 — offline-IM presence ordering (Android
// bb0fb41b). Behavioural assertions only; no source scraping.

import XCTest

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class OfflinePresenceOrderingPolicyTests: XCTestCase {
    private typealias Policy = OfflinePresenceOrderingPolicy

    private func busy() -> Policy.Config {
        Policy.Config(
            status: .busy, busyMessage: "Currently busy",
            busyAutoDeclineTp: true
        )
    }

    func testPreConnectBusyDeferredNotDropped() {
        var state = Policy.State()
        XCTAssertEqual(
            Policy.apply(busy(), to: &state),
            .deferredUntilAfterConnect
        )
        XCTAssertEqual(state.effective.status, .online)
        XCTAssertEqual(state.pendingReapply, busy())
    }

    func testConnectResetsEffectiveToOnline() {
        var state = Policy.State()
        _ = Policy.apply(busy(), to: &state)
        Policy.connect(&state)
        XCTAssertEqual(state.phase, .connected)
        XCTAssertEqual(state.effective.status, .online)
        XCTAssertTrue(state.needsReapplyBanner)
        XCTAssertEqual(
            Policy.reapplyBannerLabel(state),
            "Reapply Busy presence"
        )
    }

    func testExplicitReapplyAfterConnectApplies() {
        var state = Policy.State()
        _ = Policy.apply(busy(), to: &state)
        Policy.connect(&state)
        XCTAssertEqual(
            Policy.apply(busy(), to: &state), .applied
        )
        XCTAssertEqual(state.effective.status, .busy)
        XCTAssertNil(state.pendingReapply)
        XCTAssertFalse(state.needsReapplyBanner)
    }

    func testHistoricalMessageNeverAutoReplies() {
        let decision = Policy.decide(
            origin: .historicalOffline, kind: .message,
            config: busy()
        )
        XCTAssertTrue(decision.deliver)
        XCTAssertNil(decision.autoReplyText)
        XCTAssertFalse(decision.autoDeclineLure)
    }

    func testHistoricalLureNeverAutoDeclines() {
        let decision = Policy.decide(
            origin: .historicalOffline, kind: .lure,
            config: busy()
        )
        XCTAssertTrue(decision.deliver)
        XCTAssertFalse(decision.autoDeclineLure)
    }

    func testLiveBusyMessageAutoReplies() {
        let decision = Policy.decide(
            origin: .live, kind: .message, config: busy()
        )
        XCTAssertEqual(decision.autoReplyText, "Currently busy")
    }

    func testLiveBusyLureAutoDeclinesOnlyWithFlag() {
        XCTAssertTrue(
            Policy.decide(
                origin: .live, kind: .lure, config: busy()
            ).autoDeclineLure
        )
        var noDecline = busy()
        noDecline.busyAutoDeclineTp = false
        XCTAssertFalse(
            Policy.decide(
                origin: .live, kind: .lure, config: noDecline
            ).autoDeclineLure
        )
    }

    func testUnknownOriginFailsClosed() {
        for kind in [Policy.Kind.message, .lure] {
            let decision = Policy.decide(
                origin: .unknown, kind: kind, config: busy()
            )
            XCTAssertTrue(decision.deliver)
            XCTAssertNil(decision.autoReplyText)
            XCTAssertFalse(decision.autoDeclineLure)
        }
    }

    func testOnlineNeverAndEmptyFallsBackToDefault() {
        XCTAssertNil(
            Policy.decide(
                origin: .live, kind: .message,
                config: Policy.Config()
            ).autoReplyText
        )
        var empty = busy()
        empty.busyMessage = "  "
        XCTAssertEqual(
            Policy.decide(
                origin: .live, kind: .message, config: empty
            ).autoReplyText, Policy.Config().busyMessage
        )
    }

    func testLiveAwayMessageAutoReplies() {
        let away = Policy.Config(status: .away)
        let decision = Policy.decide(
            origin: .live, kind: .message, config: away
        )
        XCTAssertEqual(
            decision.autoReplyText, away.awayMessage
        )
    }

    func testDisconnectRetainsPendingAndScenePhaseKeeps() {
        var state = Policy.State()
        Policy.connect(&state)
        _ = Policy.apply(busy(), to: &state)
        Policy.scenePhaseChanged(&state)
        XCTAssertEqual(state.effective.status, .busy)
        Policy.disconnect(&state)
        XCTAssertEqual(state.effective.status, .online)
        XCTAssertEqual(state.pendingReapply, busy())
        Policy.connect(&state)
        XCTAssertTrue(state.needsReapplyBanner)
    }

    func testBannerTouchTargetFloor() {
        XCTAssertGreaterThanOrEqual(
            Policy.reapplyBannerMinHeight, 44
        )
    }
}
