import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 767 (iOS): Android 609e42cc disconnected
/// group-notice send guard. UNVERIFIED-ON-APPLE.
final class GroupNoticeSendGuardPolicyTests: XCTestCase {
    func testEmptySubjectCheckedFirstEvenWhileDisconnected() {
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.decision(subject: "", isConnected: false),
            .emptySubject
        )
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.decision(subject: "  \n ", isConnected: true),
            .emptySubject
        )
    }

    func testDisconnectedWithSubjectSurfacesReconnecting() {
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.decision(subject: "Party", isConnected: false),
            .disconnected
        )
    }

    func testConnectedWithSubjectAttemptsSend() {
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.decision(subject: " Party ", isConnected: true),
            .attemptSend
        )
    }

    func testDisconnectRaceFailureMapsToReconnecting() {
        let copy = "Reconnecting — try again in a moment."
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.failurePresentation(
                errorMessage: copy, reconnectingMessage: copy
            ),
            .reconnecting
        )
    }

    func testOtherFailuresStayGeneric() {
        let copy = "Reconnecting — try again in a moment."
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.failurePresentation(
                errorMessage: "Not connected to Second Life.",
                reconnectingMessage: copy
            ),
            .generic
        )
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.failurePresentation(
                errorMessage: nil, reconnectingMessage: copy
            ),
            .generic
        )
        // A missing/blank localization never matches.
        XCTAssertEqual(
            GroupNoticeSendGuardPolicy.failurePresentation(
                errorMessage: "", reconnectingMessage: "  "
            ),
            .generic
        )
    }

    func testDismissOnlyOnSuccess() {
        XCTAssertTrue(GroupNoticeSendGuardPolicy.shouldDismiss(sendSucceeded: true))
        XCTAssertFalse(GroupNoticeSendGuardPolicy.shouldDismiss(sendSucceeded: false))
    }
}
