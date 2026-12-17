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

    // Mirror cycle 688 (G-687-1): banner-stack routing binding.
    func testBannerRoutingAlertPreemptsBanners() {
        let banner = ViewerNoticeItem(key: "session.circuit.no_answer", message: "b")
        let offer = ViewerNoticeItem(key: "inventory.offer_received", message: "o")
        let alert = ViewerNoticeItem(key: "session.disconnected.no_response", message: "a", isDisconnect: true)
        XCTAssertEqual(LocalizedMessageBannerRouting.visibleBannerItems([banner, offer]), [banner, offer])
        XCTAssertEqual(LocalizedMessageBannerRouting.visibleBannerItems([banner, alert, offer]), [alert])
        XCTAssertEqual(LocalizedMessageBannerRouting.visibleBannerItems([]), [])
    }

    func testNoticeItemPresentationBridge() {
        let alert = ViewerNoticeItem(key: "session.disconnected.by_simulator", message: "a", isDisconnect: true)
        XCTAssertEqual(alert.localizedPresentation?.surface, .blockingAlert)
        XCTAssertEqual(alert.localizedPresentation?.voiceOver, .alertFocus)
        XCTAssertNil(ViewerNoticeItem(message: "raw").localizedPresentation)
        XCTAssertNil(ViewerNoticeItem(key: "unknown.key", message: "u").localizedPresentation)
    }

    // Mirror cycle 689 (G-688-1): banner action controls.
    func testBannerControlsTable() {
        let retry = ViewerNoticeItem(key: "session.caps.unreachable", message: "r").bannerControls
        XCTAssertEqual(retry.primaryAction, .retry)
        XCTAssertEqual(retry.primaryLabelKey, "common.retry")
        XCTAssertTrue(retry.showsDismiss)
        XCTAssertFalse(retry.dismissesOnPrimary)
        let circuit = ViewerNoticeItem(key: "session.circuit.no_answer", message: "r").bannerControls
        XCTAssertEqual(circuit, retry)
        let view = ViewerNoticeItem(key: "inventory.offer_received", message: "v").bannerControls
        XCTAssertEqual(view.primaryAction, .view)
        XCTAssertEqual(view.primaryLabelKey, "common.view")
        XCTAssertTrue(view.showsDismiss)
        XCTAssertTrue(view.dismissesOnPrimary)
    }

    func testAcknowledgeToLoginIsSingleExplicitControl() {
        for key in ["session.disconnected.by_simulator", "session.disconnected.no_response"] {
            let controls = ViewerNoticeItem(key: key, message: "a", isDisconnect: true).bannerControls
            XCTAssertEqual(controls.primaryAction, .acknowledgeToLogin, key)
            XCTAssertEqual(controls.primaryLabelKey, "common.dismiss", key)
            XCTAssertFalse(controls.showsDismiss, key)
            XCTAssertTrue(controls.dismissesOnPrimary, key)
        }
        XCTAssertEqual(LocalizedMessage.sessionDisconnectedNoResponse.presentation?.action, .acknowledgeToLogin)
    }

    // Mirror cycle 711 (G-689-1): transcript host adoption.
    func testInlineTranscriptRouting() {
        let banner = ViewerNoticeItem(key: "session.circuit.no_answer", message: "b")
        let closed = ViewerNoticeItem(key: "chat.session.closed_reason", message: "c")
        let invite = ViewerNoticeItem(key: "chat.invite.failed", message: "i")
        let raw = ViewerNoticeItem(message: "raw")
        let items = [banner, closed, raw, invite]
        XCTAssertEqual(
            LocalizedMessageBannerRouting.visibleBannerItems(items),
            [banner, raw]
        )
        XCTAssertEqual(
            LocalizedMessageTranscriptRouting.inlineTranscriptItems(items),
            [closed, invite]
        )
        XCTAssertEqual(
            LocalizedMessageTranscriptRouting.inlineTranscriptItems([]),
            []
        )
        let alert = ViewerNoticeItem(
            key: "session.disconnected.no_response",
            message: "a", isDisconnect: true
        )
        XCTAssertEqual(
            LocalizedMessageBannerRouting.visibleBannerItems(items + [alert]),
            [alert]
        )
        XCTAssertEqual(
            LocalizedMessageTranscriptRouting
                .inlineTranscriptItems(items + [alert]),
            [closed, invite]
        )
    }

    func testTranscriptAndUnmappedStayDismissOnly() {
        for key in ["chat.session.closed_reason", "chat.invite.failed", "unknown.key"] {
            XCTAssertEqual(ViewerNoticeItem(key: key, message: "t").bannerControls, .dismissOnly, key)
        }
        XCTAssertEqual(ViewerNoticeItem(message: "raw").bannerControls, .dismissOnly)
    }
}
