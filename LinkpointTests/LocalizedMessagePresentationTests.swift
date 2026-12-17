// Mirror cycle 687 (G-686-1): presentation mapping vectors from
// the c686 staged spec — table completeness, alert preemption,
// banner coalescing, transcript persistence, offer dismissal.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalizedMessagePresentationTests: XCTestCase {
    func testAllSevenFactoryKeysMapToOneSurface() {
        let factories: [LocalizedMessage] = [
            .sessionCapsUnreachable(reason: "offline"),
            .sessionCircuitNoAnswer,
            .sessionDisconnectedBySimulator,
            .sessionDisconnectedNoResponse,
            .chatSessionClosed(reason: "ended"),
            .chatInviteFailed(reason: "refused"),
            .inventoryOfferReceived(name: "Hat"),
        ]
        XCTAssertEqual(factories.count, LocalizedMessagePresentation.mappedKeys.count)
        for message in factories {
            XCTAssertNotNil(message.presentation, message.key)
            XCTAssertTrue(LocalizedMessagePresentation.mappedKeys.contains(message.key))
        }
        XCTAssertNil(LocalizedMessagePresentation.presentation(forKey: "unknown.key"))
    }

    func testSurfaceTable() {
        XCTAssertEqual(LocalizedMessage.sessionCapsUnreachable(reason: "x").presentation?.surface, .safeAreaBanner)
        XCTAssertEqual(LocalizedMessage.sessionCapsUnreachable(reason: "x").presentation?.action, .retry)
        XCTAssertEqual(LocalizedMessage.sessionDisconnectedBySimulator.presentation?.surface, .blockingAlert)
        XCTAssertEqual(LocalizedMessage.sessionDisconnectedNoResponse.presentation?.voiceOver, .alertFocus)
        XCTAssertEqual(LocalizedMessage.sessionDisconnectedNoResponse.presentation?.dismissal, .explicitOKToLogin)
        XCTAssertEqual(LocalizedMessage.chatSessionClosed(reason: "x").presentation?.surface, .inlineTranscript)
        XCTAssertEqual(LocalizedMessage.chatInviteFailed(reason: "x").presentation?.dismissal, .persistsInTranscript)
        XCTAssertEqual(LocalizedMessage.inventoryOfferReceived(name: "Hat").presentation?.surface, .nonBlockingBanner)
        XCTAssertEqual(LocalizedMessage.inventoryOfferReceived(name: "Hat").presentation?.action, .view)
    }

    func testDisconnectPreemptsBannerAndBannerDoesNotPreemptAlert() {
        var state = LocalizedMessagePresentationState()
        XCTAssertTrue(state.present(.sessionCapsUnreachable(reason: "offline")))
        XCTAssertEqual(state.bannerKey, "session.caps.unreachable")
        XCTAssertTrue(state.present(.sessionDisconnectedNoResponse))
        XCTAssertEqual(state.alertKey, "session.disconnected.no_response")
        XCTAssertNil(state.bannerKey)
        XCTAssertFalse(state.present(.sessionCapsUnreachable(reason: "offline")))
        XCTAssertNil(state.bannerKey)
        state.dismissAlert()
        XCTAssertTrue(state.present(.sessionCircuitNoAnswer))
        XCTAssertEqual(state.bannerKey, "session.circuit.no_answer")
    }

    func testDuplicateBannerCoalesces() {
        var state = LocalizedMessagePresentationState()
        state.present(.sessionCapsUnreachable(reason: "first"))
        state.present(.sessionCapsUnreachable(reason: "second"))
        XCTAssertEqual(state.bannerKey, "session.caps.unreachable")
        state.present(.inventoryOfferReceived(name: "Hat"))
        XCTAssertEqual(state.bannerKey, "inventory.offer_received")
    }

    func testTranscriptNoticesSurviveBannerDismissal() {
        var state = LocalizedMessagePresentationState()
        state.present(.chatSessionClosed(reason: "ended"))
        state.present(.chatInviteFailed(reason: "refused"))
        state.present(.sessionCircuitNoAnswer)
        state.dismissBanner()
        XCTAssertEqual(state.transcriptKeys, ["chat.session.closed_reason", "chat.invite.failed"])
    }

    func testOfferDismissalLeavesNoAlertOrTranscriptResidue() {
        var state = LocalizedMessagePresentationState()
        state.present(.inventoryOfferReceived(name: "Hat"))
        state.dismissBanner()
        XCTAssertNil(state.bannerKey)
        XCTAssertNil(state.alertKey)
        XCTAssertTrue(state.transcriptKeys.isEmpty)
    }
}
