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
}
