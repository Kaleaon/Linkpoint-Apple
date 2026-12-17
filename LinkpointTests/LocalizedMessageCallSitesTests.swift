import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 684: G-683-1 call-site adoption factories —
/// canonical base StringKeys keys/args for the session/chat
/// error surfaces, base en/fr/ja template rendering, and the
/// jargon-guarded user-facing render.
final class LocalizedMessageCallSitesTests: XCTestCase {
    func testSessionFactoriesCarryCanonicalKeysAndArgs() {
        let caps = LocalizedMessage.sessionCapsUnreachable(
            reason: "the region is restarting"
        )
        XCTAssertEqual(caps.key, "session.caps.unreachable")
        XCTAssertEqual(caps.args, ["reason": "the region is restarting"])
        XCTAssertEqual(
            LocalizedMessage.sessionCircuitNoAnswer.key,
            "session.circuit.no_answer"
        )
        XCTAssertEqual(
            LocalizedMessage.sessionCircuitNoAnswer.args, [:]
        )
        XCTAssertEqual(
            LocalizedMessage.sessionDisconnectedBySimulator.key,
            "session.disconnected.by_simulator"
        )
        XCTAssertEqual(
            LocalizedMessage.sessionDisconnectedNoResponse.key,
            "session.disconnected.no_response"
        )
    }

    func testChatAndInventoryFactoriesCarryCanonicalKeys() {
        let closed = LocalizedMessage.chatSessionClosed(
            reason: "the other resident left"
        )
        XCTAssertEqual(closed.key, "chat.session.closed_reason")
        XCTAssertEqual(closed.args, ["reason": "the other resident left"])
        let invite = LocalizedMessage.chatInviteFailed(
            reason: "they are offline"
        )
        XCTAssertEqual(invite.key, "chat.invite.failed")
        XCTAssertEqual(invite.args, ["reason": "they are offline"])
        let offer = LocalizedMessage.inventoryOfferReceived(
            name: "Ada Resident"
        )
        XCTAssertEqual(offer.key, "inventory.offer_received")
        XCTAssertEqual(offer.args, ["name": "Ada Resident"])
    }

    func testRenderedMatchesBaseCopyAcrossLanguages() {
        // Templates are the base StringsTable copy for
        // SESSION_CAPS_UNREACHABLE in en/fr/ja.
        let caps = LocalizedMessage.sessionCapsUnreachable(
            reason: "timeout"
        )
        XCTAssertEqual(
            caps.rendered(
                template: "Could not reach the region's "
                    + "capabilities: {reason}"
            ),
            "Could not reach the region's capabilities: timeout"
        )
        XCTAssertEqual(
            caps.rendered(
                template: "Impossible de joindre les capacités "
                    + "de la région : {reason}"
            ),
            "Impossible de joindre les capacités de la région : timeout"
        )
        XCTAssertEqual(
            caps.rendered(
                template: "リージョンのケイパビリティに到達できませんでした：{reason}"
            ),
            "リージョンのケイパビリティに到達できませんでした：timeout"
        )
    }

    func testUserFacingRenderFallsBackOnProtocolJargon() {
        let caps = LocalizedMessage.sessionCapsUnreachable(
            reason: "EventQueueGet returned 502"
        )
        XCTAssertEqual(
            caps.userFacingRendered(
                template: "Could not reach the region's "
                    + "capabilities: {reason}",
                fallback: "Could not reach the region right now."
            ),
            "Could not reach the region right now."
        )
        let clean = LocalizedMessage.sessionCapsUnreachable(
            reason: "the region is restarting"
        )
        XCTAssertEqual(
            clean.userFacingRendered(
                template: "Could not reach the region's "
                    + "capabilities: {reason}",
                fallback: "Could not reach the region right now."
            ),
            "Could not reach the region's capabilities: "
                + "the region is restarting"
        )
    }

    func testViewerNoticeDescriptorUsesFactories() {
        let caps = ViewerNoticeKey.sessionCapsUnreachable.descriptor(
            substitutions: ["reason": "the region is restarting"]
        )
        XCTAssertEqual(
            caps,
            LocalizedMessage.sessionCapsUnreachable(
                reason: "the region is restarting"
            )
        )
        XCTAssertEqual(
            ViewerNoticeKey.sessionCircuitNoAnswer.descriptor(),
            LocalizedMessage.sessionCircuitNoAnswer
        )
        XCTAssertEqual(
            ViewerNoticeKey.chatInviteFailed.descriptor(
                substitutions: ["reason": "they are offline"]
            ).key,
            "chat.invite.failed"
        )
        let gesture = ViewerNoticeKey.gesturePlayFailed.descriptor(
            substitutions: ["reason": "missing asset"]
        )
        XCTAssertEqual(gesture.key, "gesture.play_failed")
        XCTAssertEqual(gesture.args, ["reason": "missing asset"])
    }

    func testViewerNoticeLocalizedMessageGuardsJargon() {
        let resolver: (String, Locale) -> String? = { _, _ in
            "Could not reach the region's capabilities: {reason}"
        }
        XCTAssertEqual(
            ViewerNoticeKey.sessionCapsUnreachable.localizedMessage(
                locale: Locale(identifier: "en"),
                substitutions: ["reason": "EventQueueGet returned 502"],
                resolver: resolver
            ),
            "Could not reach the region's capabilities"
        )
        XCTAssertEqual(
            ViewerNoticeKey.sessionCapsUnreachable.localizedMessage(
                locale: Locale(identifier: "en"),
                substitutions: ["reason": "the region is restarting"],
                resolver: resolver
            ),
            "Could not reach the region's capabilities: "
                + "the region is restarting"
        )
    }
}
