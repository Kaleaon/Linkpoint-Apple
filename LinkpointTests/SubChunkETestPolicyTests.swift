// SubChunkETestPolicyTests.swift — STAGED cycle 449 (iOS).
// Android 5959400e sub-chunk E assertions. UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif

final class SubChunkETestPolicyTests: XCTestCase {
    func testOutfitDecisions() {
        let shape = UUID(), skin = UUID(), under = UUID()
        let tattoo = UUID(), ring = UUID(), hud = UUID()
        let worn = OutfitWearablesE449.wornByType([
            (shape, UUID(), 0), (skin, UUID(), 1),
            (under, UUID(), 10),
        ])
        XCTAssertEqual(worn.count, 3)
        XCTAssertEqual(OutfitWearablesE449.detachTargets(
            cofAttachments: [(UUID(), hud)],
            cofWearableLinkIds: [UUID()]
        ), [hud])
        let rez = OutfitWearablesE449.rezAttachment(linkTarget: ring)
        XCTAssertEqual(rez.item, ring)
        XCTAssertEqual(rez.attachPoint, 0x80)
        XCTAssertEqual(OutfitWearablesE449.wearingAfterReplace(
            current: worn, outfit: [14: tattoo]
        ),
        [0: shape, 1: skin, 14: tattoo])
        XCTAssertFalse(OutfitWearablesE449.canTakeOff(code: 0))
        XCTAssertTrue(OutfitWearablesE449.canTakeOff(code: 14))
        XCTAssertEqual(Set(OutfitWearablesE449.wearingAfterTakeOff(
            current: [0: shape, 1: skin, 14: tattoo],
            code: 14
        ).keys), [0, 1])
        let link = UUID()
        XCTAssertEqual(OutfitWearablesE449.saveOutfitLinkTargets(
            cof: [(link, shape)]
        ), [shape])
    }

    func testMeshAndHudAndScene() {
        XCTAssertEqual(OutfitWearablesE449.validTriangles(
            indices: [0, 99, 2, 0, 1, 2], vertexCount: 3
        ), [0, 1, 2])
        let n = OutfitWearablesE449.decodeNormal(
            (32768 + 6553, 32768 + 6553, 32768 + 26214)
        )
        let len = sqrt(n.0 * n.0 + n.1 * n.1 + n.2 * n.2)
        XCTAssertEqual(len, 1, accuracy: 1e-3)
        let skin = OutfitWearablesE449.skinRetained(
            altElementCounts: [3]
        )
        XCTAssertTrue(skin.skin)
        XCTAssertFalse(skin.alt)
        XCTAssertEqual(OutfitWearablesE449.hudScenarioHitLocalId, 2)
        XCTAssertEqual(OutfitWearablesE449.descendants(
            root: 10, parentOf: [11: 10, 12: 11]
        ), [10, 11, 12])
        XCTAssertEqual(OutfitWearablesE449.attachmentPick(
            attachment: 101, avatar: 100, ignore: nil,
            hasTransform: true
        ), 101)
        XCTAssertNil(OutfitWearablesE449.attachmentPick(
            attachment: 101, avatar: 100, ignore: 100,
            hasTransform: true
        ))
    }

    func testPrefsMigrationAndCatalog() {
        XCTAssertEqual(McpPrefsE449.migratedScope(
            saved: nil, legacyLan: true
        ), "LAN")
        XCTAssertEqual(McpPrefsE449.migratedScope(
            saved: nil, legacyLan: false
        ), "LOOPBACK")
        XCTAssertEqual(McpPrefsE449.migratedScope(
            saved: "bogus", legacyLan: true
        ), "LAN")
        XCTAssertFalse(McpPrefsE449.legacyLanFlag(
            scope: "INTERNET_RELAY"
        ))
        XCTAssertTrue(McpPrefsE449.legacyLanFlag(
            scope: "REMOTE_PUBLIC"
        ))
        XCTAssertEqual(McpPrefsE449.storedUrl(
            "  https://linkpoint.example.com/mcp  "
        ),
        "https://linkpoint.example.com/mcp")
        XCTAssertEqual(McpPrefsE449.storedUrl(
            "  wss://relay.example.com/ws  "
        ),
        "wss://relay.example.com/ws")
        XCTAssertEqual(McpPrefsE449.requiredTools.count, 13)
        XCTAssertEqual(McpPrefsE449.requiredResources.count, 3)
    }

    func testMatScans() {
        XCTAssertNil(MatScanE449.firstViolation(
            code: "void main() { dropActive(); }",
            banned: MatScanE449.reservedKeywords
        ))
        XCTAssertEqual(MatScanE449.firstViolation(
            code: "float active;",
            banned: MatScanE449.reservedKeywords
        ), "active")
        XCTAssertNil(MatScanE449.firstViolation(
            code: "// getUV0()\nvoid main() {}",
            banned: MatScanE449.fragmentOnlyHelpers
        ))
        XCTAssertEqual(MatScanE449.firstViolation(
            code: "getWorldPosition();",
            banned: MatScanE449.fragmentOnlyHelpers
        ),
        "getWorldPosition")
        XCTAssertFalse(MatScanE449.weatherPrecipFlipUV)
    }

    func testRemainingPins() {
        XCTAssertEqual(RemainingPinsE449.assetLink, 24)
        XCTAssertEqual(RemainingPinsE449.linkLabels.count, 5)
        XCTAssertEqual(RemainingPinsE449.bannerTags.count, 8)
        XCTAssertEqual(RemainingPinsE449.declutterTags.count, 2)
        XCTAssertEqual(McpServerResidualE449.statusSequence,
                       [200, 403, 401, 401, 401, 401, 401, 429, 200])
        XCTAssertEqual(RemainingPinsE449.socketTestsPending.count, 2)
    }
}
