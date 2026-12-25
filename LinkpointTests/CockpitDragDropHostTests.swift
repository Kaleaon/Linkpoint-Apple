import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CockpitDragDropHostTests: XCTestCase {
    func testAssetTypeMappingNeverGuesses() {
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 0),
            .texture
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 3),
            .landmark
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 5),
            .wearable
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 13),
            .wearable
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 6),
            .object
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 7),
            .other
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.assetKind(forAssetType: 49),
            .other
        )
    }

    func testPayloadCodableRoundTrip() throws {
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-1",
            assetKind: .landmark,
            name: "Home"
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(
            CockpitDragDropPolicy.Payload.self,
            from: data
        )
        XCTAssertEqual(decoded, payload)
        XCTAssertTrue(decoded.isValid)
    }

    func testDragGateWidthMultiSelectBusy() {
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 839,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertTrue(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 840,
                isMultiSelectMode: false,
                busy: false
            )
        )
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 1024,
                isMultiSelectMode: true,
                busy: false
            )
        )
        XCTAssertFalse(
            AdaptiveSplitCockpitGeometry.inventoryDragEnabled(
                availableWidth: 1024,
                isMultiSelectMode: false,
                busy: true
            )
        )
    }

    func testPayloadPermissionsRoundTripAndRouteChatDrop() throws {
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-2",
            assetKind: .object,
            name: "Chair",
            canTransfer: true,
            isCopyable: true
        )
        let decoded = try JSONDecoder().decode(
            CockpitDragDropPolicy.Payload.self,
            from: JSONEncoder().encode(payload)
        )
        XCTAssertEqual(decoded, payload)
        let open = CockpitDragDropPolicy.Restrictions()
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: decoded,
                restrictions: open,
                hasActiveThread: true
            ),
            .confirmShare
        )
        var noCopy = decoded
        noCopy.isCopyable = false
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: noCopy,
                restrictions: open,
                hasActiveThread: true
            ),
            .rejected
        )
        let legacy = CockpitDragDropPolicy.Payload(
            itemId: "item-3",
            assetKind: .object,
            name: "Chair"
        )
        XCTAssertFalse(legacy.canTransfer)
        XCTAssertFalse(legacy.isCopyable)
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: legacy,
                restrictions: open,
                hasActiveThread: true
            ),
            .rejected
        )
    }

    func testRlvaStoreMapsToDropRestrictions() throws {
        let collarId = try XCTUnwrap(
            UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")
        )
        var store = RlvaRestrictionStore(enabled: true)
        for behaviour in ["share", "rez", "edit", "addattach"] {
            _ = store.handle(
                object: collarId,
                behaviour: behaviour,
                option: "",
                param: "n"
            )
        }
        _ = store.handle(
            object: collarId,
            behaviour: "addoutfit",
            option: "",
            param: "n"
        )
        let blocked = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: store
        )
        XCTAssertTrue(blocked.shareBlocked)
        XCTAssertTrue(blocked.rezBlocked)
        XCTAssertTrue(blocked.editBlocked)
        XCTAssertTrue(blocked.addAttachBlocked)
        XCTAssertTrue(blocked.addOutfitBlocked)
        let payload = CockpitDragDropPolicy.Payload(
            itemId: "item-4",
            assetKind: .object,
            name: "Chair",
            canTransfer: true,
            isCopyable: true
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.chatDropAction(
                payload: payload,
                restrictions: blocked,
                hasActiveThread: true
            ),
            .rejected
        )
        var disabled = store
        disabled.enabled = false
        XCTAssertEqual(
            CockpitDragDropPolicy.restrictions(
                fromRlvaStore: disabled
            ),
            CockpitDragDropPolicy.Restrictions()
        )
    }

    func testWorldDropRlvaStoreGatesRezAndWear() throws {
        let collarId = try XCTUnwrap(
            UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")
        )
        var store = RlvaRestrictionStore(enabled: true)
        _ = store.handle(
            object: collarId,
            behaviour: "rez",
            option: "",
            param: "n"
        )
        _ = store.handle(
            object: collarId,
            behaviour: "addoutfit",
            option: "",
            param: "n"
        )
        let blocked = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: store
        )
        let object = CockpitDragDropPolicy.Payload(
            itemId: "item-5",
            assetKind: .object,
            name: "Chair"
        )
        let wearable = CockpitDragDropPolicy.Payload(
            itemId: "item-6",
            assetKind: .wearable,
            name: "Shirt"
        )
        let texture = CockpitDragDropPolicy.Payload(
            itemId: "item-7",
            assetKind: .texture,
            name: "Wood"
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: object,
                restrictions: blocked,
                targetCanModify: false
            ),
            .rejected
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: wearable,
                restrictions: blocked,
                targetCanModify: false
            ),
            .rejected
        )
        // No picked-face modify seam: texture rejects
        // even with no restrictions (cycle 705 host).
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: texture,
                restrictions: CockpitDragDropPolicy.Restrictions(),
                targetCanModify: false
            ),
            .rejected
        )
        var disabled = store
        disabled.enabled = false
        let open = CockpitDragDropPolicy.restrictions(
            fromRlvaStore: disabled
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: object,
                restrictions: open,
                targetCanModify: false
            ),
            .rez
        )
        XCTAssertEqual(
            CockpitDragDropPolicy.worldDropAction(
                payload: wearable,
                restrictions: open,
                targetCanModify: false
            ),
            .wear
        )
    }

    func testShellPostRailSplit1942() {
        typealias P = ShellPostRailSplitPolicy
        let canonical = P.Geometry(
            widthPt: 1024, isLandscape: true,
            isRegularWidth: true)
        // Matching geometry reuses the measured width.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 906)
        // Width drift inside the 0.5 pt tolerance holds.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024.5, isLandscape: true,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 906)
        // Past tolerance, rotation, or size-class change
        // falls back to the canonical width.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024.6, isLandscape: true,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 1024.6)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 768, isLandscape: false,
                    isRegularWidth: true),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 768)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: P.Geometry(
                    widthPt: 1024, isLandscape: true,
                    isRegularWidth: false),
                measuredGeometry: canonical,
                measuredPostRailWidthPt: 906), 1024)
        // Garbage measured widths never propagate.
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: .nan), 1024)
        XCTAssertEqual(
            P.effectivePostRailWidth(
                canonical: canonical,
                measuredGeometry: canonical,
                measuredPostRailWidthPt: -10), 1024)
    }
}
