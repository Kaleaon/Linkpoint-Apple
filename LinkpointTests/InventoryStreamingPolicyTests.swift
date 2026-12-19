// Cycle-462 iOS tests — Android PR #117A core
// (c99b1162) streaming/CRC/buy vectors. No Xcode here,
// Apple proof pending, UNVERIFIED-ON-APPLE.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryStreamingPolicyTests: XCTestCase {
    let agent = UUID(uuidString: "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa")!
    let session = UUID(uuidString: "dddddddd-dddd-dddd-dddd-dddddddddddd")!
    let folder = UUID(uuidString: "bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb")!
    let itemId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    let asset = UUID(uuidString: "cccccccc-cccc-cccc-cccc-cccccccccccc")!
    let null = InventoryStreaming.nullUuid

    func makeItem(crc: UInt32 = 0) -> InventoryItemInfo {
        InventoryItemInfo(
            id: itemId, parentId: folder, name: "Widget",
            assetType: 6, description: "Desc", assetId: asset,
            invType: 6, creatorId: agent, ownerId: agent,
            crc32: crc
        )
    }

    func itemBytes(bulkOrder: Bool) -> [UInt8] {
        var w = RadarWireWriter()
        w.uuid(itemId)
        if bulkOrder { w.u32(7); w.uuid(folder) } else { w.uuid(folder); w.u32(7) }
        w.uuid(agent); w.uuid(agent); w.uuid(null)
        w.u32(0x7FFFFFFF); w.u32(0x7FFFFFFF); w.u32(0); w.u32(0)
        w.u32(0x7FFFFFFF); w.bool(false); w.uuid(asset)
        w.u8(6); w.u8(6); w.u32(0); w.u8(2); w.s32(250)
        w.str1("Widget"); w.str1("Desc"); w.s32(1700000000)
        w.u32(0xDEADBEEF)
        return w.bytes
    }

    func testDefaultsAndCrc() {
        let bare = InventoryItemInfo(
            id: itemId, parentId: folder, name: "W",
            assetType: 6, description: "", assetId: nil
        )
        XCTAssertEqual(bare.creatorId, null)
        XCTAssertEqual(bare.baseMask, 0x7FFFFFFF)
        XCTAssertEqual(bare.groupMask, 0)
        XCTAssertEqual(bare.nextOwnerMask, 0x7FFFFFFF)
        XCTAssertEqual(InventoryStreaming.uuidCrc32(null), 0)
        XCTAssertEqual(InventoryStreaming.uuidCrc32(itemId), 0xEEEECCCC)
        // Python-mirrored LLInventoryItem CRC pins.
        XCTAssertEqual(makeItem().computeCrc32(), 0xE6664441)
        XCTAssertEqual(makeItem().effectiveCrc32, 0xE6664441)
        XCTAssertEqual(makeItem(crc: 0x1234).effectiveCrc32, 0x1234)
        var sale = bare
        sale.saleType = 2; sale.salePrice = 250
        sale.creationDate = 1700000000
        XCTAssertEqual(sale.computeCrc32(), 0xD1400EE1)
    }

    func testDecodeUpdateCreate() {
        var w = RadarWireWriter()
        w.uuid(agent); w.bool(true); w.uuid(session); w.u8(1)
        let body = Data(w.bytes + itemBytes(bulkOrder: false))
        XCTAssertEqual(body.count, 188)
        let msg = InventoryStreaming.decodeUpdateCreateInventoryItem(body)
        XCTAssertEqual(msg?.agentId, agent)
        XCTAssertEqual(msg?.simApproved, true)
        XCTAssertEqual(msg?.items.first?.id, itemId)
        XCTAssertEqual(msg?.items.first?.parentId, folder)
        XCTAssertEqual(msg?.items.first?.saleType, 2)
        XCTAssertEqual(msg?.items.first?.salePrice, 250)
        XCTAssertEqual(msg?.items.first?.crc32, 0xDEADBEEF)
        XCTAssertEqual(msg?.items.first?.lastOwnerId, null)
        XCTAssertNil(InventoryStreaming
            .decodeUpdateCreateInventoryItem(Data(body.dropLast())))
    }

    func testDecodeBulk() {
        var w = RadarWireWriter()
        w.uuid(agent); w.uuid(session); w.u8(1)
        w.uuid(folder); w.uuid(null); w.u8(50); w.str1("Received")
        w.u8(1)
        let body = Data(w.bytes + itemBytes(bulkOrder: true))
        XCTAssertEqual(body.count, 231)
        let msg = InventoryStreaming.decodeBulkUpdateInventory(body)
        XCTAssertEqual(msg?.folders.first?.typeDefault, 50)
        XCTAssertNil(msg?.folders.first?.parentId)
        XCTAssertEqual(msg?.folders.first?.version, 0)
        XCTAssertEqual(msg?.items.first?.parentId, folder)
        XCTAssertNil(InventoryStreaming
            .decodeBulkUpdateInventory(Data(body.dropLast(3))))
    }

    func testMergeLive() {
        let root = UUID(uuidString: "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")!
        let snap = InventorySnapshot(
            rootId: root,
            folders: [root: InventoryFolderInfo(
                id: root, parentId: nil, name: "Root",
                typeDefault: 8, version: 3
            )],
            items: [:], loaded: [root]
        )
        XCTAssertNil(InventoryStreaming.mergeLiveInventoryUpdate(
            snap, folders: [], items: []
        ))
        let delivered = InventoryFolderInfo(
            id: folder, parentId: root, name: "Received",
            typeDefault: 50, version: 0
        )
        let merged = InventoryStreaming.mergeLiveInventoryUpdate(
            snap, folders: [delivered], items: [makeItem()]
        )
        XCTAssertEqual(merged?.snapshot.folders[folder]?.name, "Received")
        XCTAssertEqual(merged?.snapshot.items[folder]?.first?.crc32,
                       0xE6664441)
        XCTAssertEqual(merged?.event.folderIds, [folder, root])
        // Move: same item under root leaves the old folder.
        var moved = makeItem(crc: 0x99); moved = InventoryItemInfo(
            id: itemId, parentId: root, name: "Widget",
            assetType: 6, description: "Desc", assetId: asset,
            invType: 6, creatorId: agent, ownerId: agent,
            crc32: 0x99
        )
        let again = InventoryStreaming.mergeLiveInventoryUpdate(
            merged!.snapshot, folders: [], items: [moved]
        )
        XCTAssertEqual(again?.snapshot.items[folder]?.count, 0)
        XCTAssertEqual(again?.snapshot.items[root]?.first?.id, itemId)
        // Null ids skipped.
        let nullItem = InventoryItemInfo(
            id: null, parentId: folder, name: "X",
            assetType: 6, description: "", assetId: nil
        )
        let skipped = InventoryStreaming.mergeLiveInventoryUpdate(
            snap, folders: [], items: [nullItem]
        )
        XCTAssertEqual(skipped?.event.folderIds, [])
    }

    func snapshotWithFolders() -> InventorySnapshot {
        let root = UUID(uuidString: "eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee")!
        let objects = UUID(uuidString: "ffffffff-ffff-ffff-ffff-ffffffffffff")!
        return InventorySnapshot(
            rootId: root,
            folders: [
                root: InventoryFolderInfo(
                    id: root, parentId: nil, name: "Root",
                    typeDefault: 8, version: 1
                ),
                objects: InventoryFolderInfo(
                    id: objects, parentId: root, name: "Objects",
                    typeDefault: 6, version: 1
                ),
                folder: InventoryFolderInfo(
                    id: folder, parentId: root, name: "Received",
                    typeDefault: 50, version: 1
                ),
            ], items: [:], loaded: []
        )
    }

    func testBuyPlans() {
        let snap = snapshotWithFolders()
        XCTAssertEqual(
            InventoryStreaming.receivedItemsOrObjectsFolderId(snap),
            folder
        )
        let broke = InventoryStreaming.buyObjectPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 2,
            salePrice: 250, balance: 100, objectName: "Widget"
        )
        if case .insufficientBalance(let b, let p) = broke.result {
            XCTAssertEqual(b, 100); XCTAssertEqual(p, 250)
        } else { XCTFail("expected insufficientBalance") }
        XCTAssertTrue(broke.sends.isEmpty)
        XCTAssertEqual(broke.errorNotice,
                       "Insufficient L$ balance (need L$250, have L$100).")

        let invalid = InventoryStreaming.buyObjectPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 0,
            salePrice: 0, balance: nil
        )
        if case .invalidSale = invalid.result {} else {
            XCTFail("expected invalidSale")
        }
        let off = InventoryStreaming.buyObjectAsyncPlan(
            connected: false, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 1,
            salePrice: 0, balance: nil
        )
        if case .disconnected = off.result {} else {
            XCTFail("expected disconnected")
        }

        let copy = InventoryStreaming.buyObjectPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 2,
            salePrice: 250, balance: 1000, objectName: "Widget",
            objectId: itemId, noticeId: 9, timestampMs: 123
        )
        XCTAssertEqual(copy.sends.count, 2)
        XCTAssertEqual(copy.sends[0].id, InventoryStreaming.objectBuyId)
        XCTAssertEqual(copy.sends[0].body.count, 74)
        XCTAssertEqual(copy.sends[1].id,
                       InventoryStreaming.moneyBalanceRequestId)
        XCTAssertEqual(copy.sends[1].body.count, 48)
        XCTAssertEqual(copy.systemMessage,
                       "Purchase request sent for Widget (L$250)")
        if case .sent(let dest, let notice) = copy.result {
            // Copy sale goes to Objects (6), not Received.
            XCTAssertNotEqual(dest, folder)
            XCTAssertEqual(notice?.amount, 250)
            XCTAssertEqual(notice?.description,
                           "Object purchase (Copy)")
            XCTAssertEqual(notice?.isResident, false)
        } else { XCTFail("expected sent") }

        // Sync Contents defers to folder creation.
        let contents = InventoryStreaming.buyObjectPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 3,
            salePrice: 10, balance: 100, objectName: "Box"
        )
        XCTAssertTrue(contents.needsContentsFolderCreation)
        XCTAssertEqual(contents.baseFolderId, folder)
        XCTAssertTrue(contents.sends.isEmpty)
        // Async Contents with created folder / failure fallback.
        let created = UUID(
            uuidString: "99999999-9999-9999-9999-999999999999"
        )!
        let asyncBuy = InventoryStreaming.buyObjectAsyncPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 3,
            salePrice: 10, balance: 100, objectName: "Box",
            contentsFolderId: created
        )
        if case .sent(let dest, let notice) = asyncBuy.result {
            XCTAssertEqual(dest, created)
            XCTAssertEqual(notice?.description,
                           "Object purchase (Contents)")
        } else { XCTFail("expected sent") }
        let fallback = InventoryStreaming.buyObjectAsyncPlan(
            connected: true, agentId: agent, sessionId: session,
            snapshot: snap, localId: 42, saleType: 3,
            salePrice: 0, balance: nil, objectName: "Box"
        )
        if case .sent(let dest, let notice) = fallback.result {
            XCTAssertEqual(dest, folder)
            XCTAssertNil(notice)
        } else { XCTFail("expected sent") }
    }

    func testSaleResetAndRez() {
        let reset = InventoryStreaming.saleFieldsAfterObjectUpdate(
            existingSaleType: 2, existingSalePrice: 250,
            incomingSaleType: 0, incomingSalePrice: 0
        )
        XCTAssertEqual(reset.saleType, 0)
        XCTAssertEqual(reset.salePrice, 0)
        let rez = InventoryStreaming.rezInventoryItemMessage(
            agentId: agent, sessionId: session, item: makeItem(),
            rayStart: (1, 2, 3), rayEnd: (1, 2, 1)
        )
        XCTAssertEqual(rez.id, InventoryStreaming.rezObjectId)
        XCTAssertEqual(rez.body.count, 274)
        // Trailing CRC is the item effective CRC, little-endian.
        let tail = [UInt8](rez.body.suffix(4))
        XCTAssertEqual(tail, [0x41, 0x44, 0x66, 0xE6])
    }

    func testAisParsing() {
        XCTAssertEqual(InventoryStreaming.parseSaleType(rawString: "cntn"), 3)
        XCTAssertEqual(InventoryStreaming.parseSaleType(rawString: " Orig "), 1)
        XCTAssertEqual(InventoryStreaming.parseSaleType(rawString: "junk"), 0)
        XCTAssertEqual(InventoryStreaming.parseSaleType(rawNumber: 2), 2)
        XCTAssertEqual(
            InventoryStreaming.parseCreationDate(rawString: "1700000000"),
            1700000000
        )
        XCTAssertEqual(
            InventoryStreaming.parseCreationDate(
                rawString: "2023-11-14T22:13:20Z"
            ), 1700000000
        )
        let meta = InventoryStreaming.aisItemMetadata(
            agentId: agent, itemId: itemId, parentId: folder,
            assetId: asset, assetType: 6, invType: 6
        )
        XCTAssertEqual(meta.ownerId, agent)
        XCTAssertEqual(meta.creatorId, null)
        XCTAssertEqual(meta.baseMask, 0x7FFFFFFF)
        XCTAssertNotEqual(meta.crc32, 0)
        let parsed = InventoryStreaming.aisItemMetadata(
            agentId: agent, itemId: itemId, parentId: folder,
            assetId: asset, assetType: 6, invType: 6,
            parsedCrc: 0xABCD
        )
        XCTAssertEqual(parsed.crc32, 0xABCD)
    }

    func testCopyInventoryFromNotecardPacketSerialization() {
        let notecardId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
        let objectId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
        let embeddedItem1 = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
        let targetFolder1 = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
        let embeddedItem2 = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
        let targetFolder2 = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!

        XCTAssertEqual(InventoryStreaming.copyInventoryFromNotecardId, 0xFFFF_0000 | 265)

        let msg = InventoryStreaming.copyInventoryFromNotecardMessage(
            agentId: agent,
            sessionId: session,
            notecardItemId: notecardId,
            objectId: objectId,
            items: [
                (itemId: embeddedItem1, folderId: targetFolder1),
                (itemId: embeddedItem2, folderId: targetFolder2),
            ]
        )
        XCTAssertEqual(msg.id, InventoryStreaming.copyInventoryFromNotecardId)
        // RadarOutgoingMessage carries id+body only; reliability and
        // zerocoding are wire-layer concerns, not message fields.
        // 4 fixed UUIDs (64 B) + 1 count byte + 2 * (2 UUIDs = 32 B) = 129 bytes.
        XCTAssertEqual(msg.body.count, 129)

        var reader = RadarWireReader(msg.body)
        XCTAssertEqual(reader.uuid(), agent)
        XCTAssertEqual(reader.uuid(), session)
        XCTAssertEqual(reader.uuid(), notecardId)
        XCTAssertEqual(reader.uuid(), objectId)
        XCTAssertEqual(reader.u8(), 2)
        XCTAssertEqual(reader.uuid(), embeddedItem1)
        XCTAssertEqual(reader.uuid(), targetFolder1)
        XCTAssertEqual(reader.uuid(), embeddedItem2)
        XCTAssertEqual(reader.uuid(), targetFolder2)

        let rootId = UUID()
        let texturesId = UUID()
        let inboxId = UUID()
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
                texturesId: InventoryFolderInfo(id: texturesId, parentId: rootId, name: "Textures", typeDefault: 0, version: 1),
                inboxId: InventoryFolderInfo(id: inboxId, parentId: rootId, name: "Received Items", typeDefault: 50, version: 1),
            ],
            items: [:],
            loaded: [rootId, texturesId, inboxId]
        )
        XCTAssertEqual(InventoryStreaming.destinationFolderId(for: 0, in: snapshot), texturesId)
        XCTAssertEqual(InventoryStreaming.destinationFolderId(for: 6, in: snapshot), inboxId)
    }
}
