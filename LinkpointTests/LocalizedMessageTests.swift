import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 683: base `LocalizedMessage` (1d7b1ed6) descriptor
/// parity — key + named args, template rendering across the
/// shipped en/fr/ja copy, and the protocol-jargon guard.
final class LocalizedMessageTests: XCTestCase {
    func testOfBuildsKeyAndArgs() {
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "Ada Resident")
        )
        XCTAssertEqual(msg.key, "inventory.offer_received")
        XCTAssertEqual(msg.args, ["name": "Ada Resident"])
        XCTAssertEqual(
            msg,
            LocalizedMessage(
                key: "inventory.offer_received",
                args: ["name": "Ada Resident"]
            )
        )
        XCTAssertEqual(LocalizedMessage.of("common.done").args, [:])
    }

    func testRenderedMatchesBaseVectorsAcrossLanguages() {
        // Templates are the base StringsTable copy asserted by
        // base LocalizedMessageTest for INVENTORY_OFFER_RECEIVED.
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "Ada Resident")
        )
        XCTAssertEqual(
            msg.rendered(template: "Inventory offer \u{00B7} {name}"),
            "Inventory offer \u{00B7} Ada Resident"
        )
        XCTAssertEqual(
            msg.rendered(template: "Offre d'inventaire \u{00B7} {name}"),
            "Offre d'inventaire \u{00B7} Ada Resident"
        )
        XCTAssertEqual(
            msg.rendered(
                template: "\u{30A4}\u{30F3}\u{30D9}\u{30F3}"
                    + "\u{30C8}\u{30EA}\u{30AA}\u{30D5}"
                    + "\u{30A1}\u{30FC} \u{00B7} {name}"
            ),
            "\u{30A4}\u{30F3}\u{30D9}\u{30F3}\u{30C8}"
                + "\u{30EA}\u{30AA}\u{30D5}\u{30A1}\u{30FC}"
                + " \u{00B7} Ada Resident"
        )
    }

    func testRenderedKeepsUnknownAndDoesNotRescanArgs() {
        let msg = LocalizedMessage.of(
            "inventory.offer_received",
            ("name", "{status}")
        )
        XCTAssertEqual(
            msg.rendered(template: "{name} / {missing}"),
            "{status} / {missing}"
        )
    }

    func testProtocolJargonGuard() {
        XCTAssertTrue(
            LocalizedMessage.containsProtocolJargon(
                "EventQueueGet failed"
            )
        )
        XCTAssertTrue(
            LocalizedMessage.containsProtocolJargon("WebRTC error")
        )
        XCTAssertFalse(
            LocalizedMessage.containsProtocolJargon(
                "Inventory offer \u{00B7} Ada Resident"
            )
        )
        XCTAssertFalse(
            LocalizedMessage.containsProtocolJargon(
                "Voice chat is unavailable right now."
            )
        )
    }
}
