import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 758 (iOS), landed session 1537. Android 21d097e0 parity.
final class ToastCoalescePolicyTests: XCTestCase {
    private func alert(
        id: String, kind: NotificationKind = .simulatorAlert,
        senderId: String? = nil, title: String = "Hi", body: String = "There"
    ) -> FloatingToastItem {
        FloatingToastItem(simulatorAlert: NotificationRecord(
            id: id, category: .alerts, kind: kind, title: title,
            body: body, timestampMs: 0, senderId: senderId))
    }

    func testInWindowWithVisibleMatchCoalesces() {
        XCTAssertEqual(
            ToastCoalescePolicy.decision(
                lastShownMs: 1_000, nowMs: 2_000, windowMs: 3_000,
                visibleMatchId: "a", toastId: "b"),
            .coalesce(intoVisibleToastId: "a"))
    }

    func testInWindowWithoutVisibleMatchPresents() {
        // Dismissed / evicted / auto-expired: must not be swallowed.
        XCTAssertEqual(
            ToastCoalescePolicy.decision(
                lastShownMs: 1_000, nowMs: 2_000, windowMs: 3_000,
                visibleMatchId: nil, toastId: "b"),
            .present)
    }

    func testOutsideWindowAndFirstShowPresent() {
        XCTAssertEqual(
            ToastCoalescePolicy.decision(
                lastShownMs: 1_000, nowMs: 4_000, windowMs: 3_000,
                visibleMatchId: "a", toastId: "b"),
            .present)
        XCTAssertEqual(
            ToastCoalescePolicy.decision(
                lastShownMs: nil, nowMs: 0, windowMs: 3_000,
                visibleMatchId: nil, toastId: "b"),
            .present)
    }

    func testVisibleMatchIsSelfPresents() {
        XCTAssertEqual(
            ToastCoalescePolicy.decision(
                lastShownMs: 0, nowMs: 1, windowMs: 3_000,
                visibleMatchId: "a", toastId: "a"),
            .present)
    }

    func testKeyDistinguishesKindAndSender() {
        XCTAssertNotEqual(
            ToastCoalescePolicy.key(for: alert(id: "1", senderId: "s1")),
            ToastCoalescePolicy.key(for: alert(id: "2", senderId: "s2")))
        XCTAssertNotEqual(
            ToastCoalescePolicy.key(for: alert(id: "1", kind: .offer)),
            ToastCoalescePolicy.key(for: alert(id: "2")))
        XCTAssertEqual(
            ToastCoalescePolicy.key(for: alert(id: "1", senderId: " s1 ")),
            ToastCoalescePolicy.key(for: alert(id: "2", senderId: "s1")))
    }

    func testKeyDistinguishesDmPartnerAndGroup() {
        let a = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let b = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let dmA = FloatingToastItem(
            id: "1", title: "Hi", body: "There", timestampMs: 0,
            target: .directMessage(partnerId: a, partnerName: "A"))
        let dmB = FloatingToastItem(
            id: "2", title: "Hi", body: "There", timestampMs: 0,
            target: .directMessage(partnerId: b, partnerName: "B"))
        let group = FloatingToastItem(
            id: "3", title: "Hi", body: "There", timestampMs: 0,
            target: .groupMessage(groupId: a, groupName: "G", senderName: "A"))
        XCTAssertNotEqual(ToastCoalescePolicy.key(for: dmA),
                          ToastCoalescePolicy.key(for: dmB))
        XCTAssertNotEqual(ToastCoalescePolicy.key(for: dmA),
                          ToastCoalescePolicy.key(for: group))
    }
}
