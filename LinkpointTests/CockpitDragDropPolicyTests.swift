import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CockpitDragDropPolicyTests: XCTestCase {
    private func payload(
        _ kind: CockpitDragDropPolicy.AssetKind,
        name: String = "Item"
    ) -> CockpitDragDropPolicy.Payload {
        CockpitDragDropPolicy.Payload(
            itemId: "item-1",
            assetKind: kind,
            name: name
        )
    }

    func testDragOnlyInSplitCockpitIdleSingleSelect() {
        XCTAssertTrue(
            CockpitDragDropPolicy.dragEnabled(
                inSplitCockpit: true,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.dragEnabled(
                inSplitCockpit: false,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.dragEnabled(
                inSplitCockpit: true,
                isMultiSelectMode: true,
                busy: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.dragEnabled(
                inSplitCockpit: true,
                isMultiSelectMode: false,
                busy: true
            )
        )
    }

    func testWorldDropRoutingAndRlvaGates() {
        let open = CockpitDragDropPolicy.Restrictions()
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.object),
                restrictions: open,
                targetCanModify: false
            ),
            .rez
        )
        var rezBlocked = open
        rezBlocked.rezBlocked = true
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.object),
                restrictions: rezBlocked,
                targetCanModify: true
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.texture),
                restrictions: open,
                targetCanModify: false
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.texture),
                restrictions: open,
                targetCanModify: true
            ),
            .applyTexture
        )
        var attachBlocked = open
        attachBlocked.addAttachBlocked = true
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.wearable),
                restrictions: attachBlocked,
                targetCanModify: true
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.landmark),
                restrictions: open,
                targetCanModify: true
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: payload(.object, name: "  "),
                restrictions: open,
                targetCanModify: true
            ),
            .rejected
        )
    }

    func testChatDropLandmarkShareAndCopyGates() {
        let open = CockpitDragDropPolicy.Restrictions()
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload(.landmark),
                restrictions: open,
                hasActiveThread: true,
                canTransfer: false,
                isCopyable: false
            ),
            .insertLandmarkLink
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload(.object),
                restrictions: open,
                hasActiveThread: true,
                canTransfer: true,
                isCopyable: true
            ),
            .confirmShare
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload(.object),
                restrictions: open,
                hasActiveThread: true,
                canTransfer: true,
                isCopyable: false
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload(.object),
                restrictions: open,
                hasActiveThread: false,
                canTransfer: true,
                isCopyable: true
            ),
            .rejected
        )
        var shareBlocked = open
        shareBlocked.shareBlocked = true
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload(.object),
                restrictions: shareBlocked,
                hasActiveThread: true,
                canTransfer: true,
                isCopyable: true
            ),
            .rejected
        )
    }

    func testConfirmShareRlvaGateFeedback() {
        // Restriction live at confirm time blocks
        // the send with the shared reason.
        var blocked = CockpitDragDropPolicy.Restrictions()
        blocked.shareBlocked = true
        XCTAssertEqual(
            CockpitDragDropPolicy
                .confirmShareBlockedReason(
                    restrictions: blocked
                ),
            CockpitDragDropPolicy.rlvaShareRestrictedReason
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.rlvaShareRestrictedReason,
            "Inventory sharing is restricted by RLVa."
        )
        // Unrestricted (incl. disabled-RLVa
        // allow-all) sends: no reason.
        XCTAssertNil(
            CockpitDragDropPolicy
                .confirmShareBlockedReason(
                    restrictions:
                        CockpitDragDropPolicy.Restrictions()
                )
        )
        // Other verbs' restrictions never block a
        // share confirm.
        var otherVerbs = CockpitDragDropPolicy.Restrictions()
        otherVerbs.rezBlocked = true
        otherVerbs.editBlocked = true
        XCTAssertNil(
            CockpitDragDropPolicy
                .confirmShareBlockedReason(
                    restrictions: otherVerbs
                )
        )
    }

    func testPendingDropClearsOnSessionEnd() {
        XCTAssertTrue(
            CockpitDragDropPolicy.pendingDropSurvives(
                disconnected: false,
                loggedOut: false,
                accountSwitched: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.pendingDropSurvives(
                disconnected: true,
                loggedOut: false,
                accountSwitched: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.pendingDropSurvives(
                disconnected: false,
                loggedOut: false,
                accountSwitched: true
            )
        )
    }

    func testHoverThrottleAndVoiceOverPrecedence() {
        XCTAssertFalse(
            CockpitDragDropPolicy.shouldRetargetHover(
                voiceOverExploring: true,
                elapsedMs: 1000,
                deltaPoints: 100,
                hasTarget: true
            )
        )
        XCTAssertTrue(
            CockpitDragDropPolicy.shouldRetargetHover(
                voiceOverExploring: false,
                elapsedMs: 0,
                deltaPoints: 0,
                hasTarget: false
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.shouldRetargetHover(
                voiceOverExploring: false,
                elapsedMs: 33,
                deltaPoints: 10,
                hasTarget: true
            )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy.shouldRetargetHover(
                voiceOverExploring: false,
                elapsedMs: 34,
                deltaPoints: 2,
                hasTarget: true
            )
        )
        XCTAssertTrue(
            CockpitDragDropPolicy.shouldRetargetHover(
                voiceOverExploring: false,
                elapsedMs: 34,
                deltaPoints: 3,
                hasTarget: true
            )
        )
    }

    func testPrimaryActionRisingEdgeOnly() {
        XCTAssertTrue(
            CockpitDragDropPolicy
                .primaryActionOpensContextMenu(
                    wasPressed: false,
                    isPressed: true
                )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy
                .primaryActionOpensContextMenu(
                    wasPressed: true,
                    isPressed: true
                )
        )
        XCTAssertFalse(
            CockpitDragDropPolicy
                .primaryActionOpensContextMenu(
                    wasPressed: true,
                    isPressed: false
                )
        )
    }
}
