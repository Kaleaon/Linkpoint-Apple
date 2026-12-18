// Linkpoint for iOS — live inventory streaming, authentic
// CRC32 and hardened buy core (mirror cycle 462, closing the
// cycle-461 iOS residual).
//
// Swift translation of Android PR #117A CORE feature commit
// c99b1162bce17093b26f8553a67c8a32b4bda3db "Stream live
// inventory packets with dedicated shopping sheets and safe
// unpacking" (parent abbdd3dd77388387cfc8e0e6d4cbae73919d3254,
// 12 files +2015/-122; read exactly via PAT gh.py,
// GH_LIMIT=1000000, STATUS 200). CORE files only:
// core/model/Models.kt (+113), core/net/Messages.kt (+231/-42),
// core/net/Wire.kt (+2: BulkUpdateInventory Low 281 const,
// WireReader.s8), core/ViewerSession.kt (+286/-18), core test
// InventoryStreamingAndShoppingTest.kt (+484). The #117B
// shopping-sheet / unpack UI (ObjectBuySheet etc.) is the NEXT
// cycle, not this one.
//
// Credited existing iOS surfaces (not re-derived):
// InventoryItemInfo / InventoryFolderInfo / InventorySnapshot
// (Inventory.swift — item now carries the 117A metadata),
// RadarWireReader / RadarWireWriter / RadarOutgoingMessage
// (RadarParity.swift — s8/bool added below as extensions),
// PaymentNotice / PaymentDirection / PaymentStatus
// (LindenPaymentModal.swift), InventoryShoppingTools (117B
// shell). Missing before this chunk: both live packet
// decoders, live merge + delivery event, buy
// validation/folder/notice core, RezObject authentic-metadata
// packing, AIS permissions/sale parsing, sale-reset merge.
//
// iOS translation, never a macOS/Android copy: pure value/wire
// core in Foundation UUID types; delivery events are values
// the single-window shell fans out on the main actor (Android
// SharedFlow extraBufferCapacity 64 DROP_OLDEST is a session
// concern — the base session owns it, gap G-462-1). Touch,
// safe-area, lifecycle and entitlement parameters do not
// touch this layer; a buy plan is only executed while the app
// is active and connected (caller gates). Swift + SwiftUI,
// Filament Metal, base iosArm64/iosSimulatorArm64 XCFramework.
// No Xcode here: Apple proof pending, UNVERIFIED-ON-APPLE.

import Foundation

// MARK: - Wire reader/writer additions (Android Wire.kt s8)

extension RadarWireReader {
    /// Signed byte (Android `WireReader.s8`, added in 117A;
    /// asset/inv types and folder type travel signed).
    mutating func s8() -> Int? {
        u8().map { Int(Int8(bitPattern: $0)) }
    }

    mutating func bool() -> Bool? {
        u8().map { $0 != 0 }
    }
}

extension RadarWireWriter {
    mutating func bool(_ v: Bool) { u8(v ? 1 : 0) }
}

// MARK: - Decoded live messages / delivery / buy outcome

/// `UpdateCreateInventoryItem` (Low 267) decoded.
struct UpdateCreateInventoryItemMessage: Equatable {
    let agentId: UUID
    let simApproved: Bool
    let transactionId: UUID
    let items: [InventoryItemInfo]
}

/// `BulkUpdateInventory` (Low 281) decoded.
struct BulkUpdateInventoryMessage: Equatable {
    let agentId: UUID
    let transactionId: UUID
    let folders: [InventoryFolderInfo]
    let items: [InventoryItemInfo]
}

/// Live delivery notification (Android `InventoryDeliveryEvent`).
struct InventoryDeliveryEvent: Equatable {
    let folderIds: Set<UUID>
    var folders: [InventoryFolderInfo] = []
    var items: [InventoryItemInfo] = []
}

/// Outcome of buy (Android `BuyObjectResult`).
enum BuyObjectResult {
    case sent(destinationFolderId: UUID, notice: PaymentNotice?)
    case insufficientBalance(balance: Int, price: Int)
    case invalidSale(reason: String)
    case disconnected
}

/// What the session layer must do for a buy: send `sends` in
/// order, surface `errorNotice` / `systemMessage`, prepend the
/// notice (capped, see `prependPaymentNotice`), and — for a
/// synchronous Contents (saleType 3) buy — first create the
/// named folder under `baseFolderId`, then re-plan with
/// `buyObjectAsyncPlan` (Android launches that async and
/// returns Sent(baseFolder, nil) immediately).
struct BuyObjectPlan {
    let result: BuyObjectResult
    var sends: [RadarOutgoingMessage] = []
    var errorNotice: String?
    var systemMessage: String?
    var needsContentsFolderCreation: Bool = false
    var baseFolderId: UUID?
}

/// AIS item metadata with Android's defaults applied.
struct AisItemMetadata: Equatable {
    let creatorId: UUID
    let ownerId: UUID
    let lastOwnerId: UUID
    let groupId: UUID
    let groupOwned: Bool
    let baseMask: UInt32
    let ownerMask: UInt32
    let groupMask: UInt32
    let everyoneMask: UInt32
    let nextOwnerMask: UInt32
    let crc32: UInt32
}

enum InventoryStreaming {
    // Android Msg (Wire.kt low(n) = 0xFFFF0000 | n).
    static let objectBuyId: UInt32 = 0xFFFF_0000 | 102
    static let copyInventoryFromNotecardId: UInt32 = 0xFFFF_0000 | 265
    static let updateCreateInventoryItemId: UInt32 = 0xFFFF_0000 | 267
    static let bulkUpdateInventoryId: UInt32 = 0xFFFF_0000 | 281
    static let rezObjectId: UInt32 = 0xFFFF_0000 | 293
    static let moneyBalanceRequestId: UInt32 = 0xFFFF_0000 | 313

    static let nullUuid = UUID(
        uuidString: "00000000-0000-0000-0000-000000000000"
    )!

    /// Android `inventoryDeliveries` SharedFlow buffer
    /// (extraBufferCapacity 64, DROP_OLDEST) — pinned here;
    /// the base session owns the actual flow (G-462-1).
    static let deliveryBufferCapacity = 64

    // MARK: - CRC32 (Models.kt computeCrc32)

    /// `LLUUID::getCRC32()`: sum of the four little-endian
    /// U32 words of the 16-byte big-endian UUID array.
    static func uuidCrc32(_ id: UUID) -> UInt32 {
        let t = id.uuid
        let bytes: [UInt8] = [t.0, t.1, t.2, t.3, t.4, t.5, t.6, t.7,
                              t.8, t.9, t.10, t.11, t.12, t.13, t.14, t.15]
        var sum: UInt32 = 0
        for word in 0 ..< 4 {
            var w: UInt32 = 0
            for i in 0 ..< 4 {
                w |= UInt32(bytes[word * 4 + i]) << (8 * (3 - i))
            }
            sum &+= w.byteSwapped
        }
        return sum
    }

    /// Pure implementation of `LLInventoryItem::getCRC32()`
    /// (`llinventory.cpp`), Android verbatim: wrapping U32
    /// sum of the six UUID CRCs, five masks, asset UUID CRC,
    /// assetType, invType, flags, salePrice,
    /// (saleType & 0xFF) * 0x07073096, creationDate.
    static func computeCrc32(
        itemId: UUID, parentId: UUID, creatorId: UUID,
        ownerId: UUID, lastOwnerId: UUID, groupId: UUID,
        baseMask: UInt32, ownerMask: UInt32,
        everyoneMask: UInt32, groupMask: UInt32,
        nextOwnerMask: UInt32, assetId: UUID,
        assetType: Int, invType: Int, flags: Int,
        salePrice: Int, saleType: Int, creationDate: Int32
    ) -> UInt32 {
        var crc: UInt32 = 0
        crc &+= uuidCrc32(itemId)
        crc &+= uuidCrc32(parentId)
        crc &+= uuidCrc32(creatorId)
        crc &+= uuidCrc32(ownerId)
        crc &+= uuidCrc32(lastOwnerId)
        crc &+= uuidCrc32(groupId)
        crc &+= baseMask
        crc &+= ownerMask
        crc &+= everyoneMask
        crc &+= groupMask
        crc &+= nextOwnerMask
        crc &+= uuidCrc32(assetId)
        crc &+= UInt32(bitPattern: Int32(truncatingIfNeeded: assetType))
        crc &+= UInt32(bitPattern: Int32(truncatingIfNeeded: invType))
        crc &+= UInt32(bitPattern: Int32(truncatingIfNeeded: flags))
        crc &+= UInt32(bitPattern: Int32(truncatingIfNeeded: salePrice))
        crc &+= UInt32(saleType & 0xFF) &* 0x0707_3096
        crc &+= UInt32(bitPattern: creationDate)
        return crc
    }

    // MARK: - Live packet decoders (Messages.kt parse)

    /// Shared ItemData block. Field order differs by message:
    /// UpdateCreateInventoryItem is ItemID, FolderID,
    /// CallbackID; BulkUpdateInventory is ItemID, CallbackID,
    /// FolderID. Everything after is identical. Types travel
    /// signed (s8); a null AssetID becomes nil; lastOwnerId
    /// is not on the wire and stays null (Android verbatim).
    private static func readItem(
        _ r: inout RadarWireReader, bulkOrder: Bool
    ) -> InventoryItemInfo? {
        guard let itemId = r.uuid() else { return nil }
        let folderId: UUID
        if bulkOrder {
            guard r.u32() != nil, let f = r.uuid() else { return nil }
            folderId = f
        } else {
            guard let f = r.uuid(), r.u32() != nil else { return nil }
            folderId = f
        }
        guard let creatorId = r.uuid(), let ownerId = r.uuid(),
              let groupId = r.uuid(),
              let baseMask = r.u32(), let ownerMask = r.u32(),
              let groupMask = r.u32(), let everyoneMask = r.u32(),
              let nextOwnerMask = r.u32(), let groupOwned = r.bool(),
              let assetRaw = r.uuid(),
              let assetType = r.s8(), let invType = r.s8(),
              let flagsRaw = r.u32(), let saleType = r.u8(),
              let salePrice = r.s32(),
              let name = r.str1(), let description = r.str1(),
              let creationDate = r.s32(), let crc = r.u32()
        else { return nil }
        return InventoryItemInfo(
            id: itemId, parentId: folderId, name: name,
            assetType: assetType, description: description,
            assetId: assetRaw == nullUuid ? nil : assetRaw,
            invType: invType,
            flags: Int(Int32(bitPattern: flagsRaw)),
            creatorId: creatorId, ownerId: ownerId,
            groupId: groupId, groupOwned: groupOwned,
            baseMask: baseMask, ownerMask: ownerMask,
            groupMask: groupMask, everyoneMask: everyoneMask,
            nextOwnerMask: nextOwnerMask,
            saleType: Int(saleType), salePrice: Int(salePrice),
            creationDate: creationDate, crc32: crc
        )
    }

    /// `UpdateCreateInventoryItem` (Low 267): AgentID,
    /// SimApproved, TransactionID, ItemData count + blocks.
    /// Nil on truncation (Android's reader throws; the shell
    /// drops the packet — same net effect, no partial merge).
    static func decodeUpdateCreateInventoryItem(
        _ body: Data
    ) -> UpdateCreateInventoryItemMessage? {
        var r = RadarWireReader(body)
        guard let agentId = r.uuid(), let simApproved = r.bool(),
              let transactionId = r.uuid(), let count = r.u8()
        else { return nil }
        var items: [InventoryItemInfo] = []
        for _ in 0 ..< Int(count) {
            guard let item = readItem(&r, bulkOrder: false)
            else { return nil }
            items.append(item)
        }
        return UpdateCreateInventoryItemMessage(
            agentId: agentId, simApproved: simApproved,
            transactionId: transactionId, items: items
        )
    }

    /// `BulkUpdateInventory` (Low 281): AgentID,
    /// TransactionID, FolderData count + blocks (FolderID,
    /// ParentID — null becomes nil — Type s8, Name; version
    /// 0), then ItemData count + blocks (bulk field order).
    static func decodeBulkUpdateInventory(
        _ body: Data
    ) -> BulkUpdateInventoryMessage? {
        var r = RadarWireReader(body)
        guard let agentId = r.uuid(),
              let transactionId = r.uuid(), let folderCount = r.u8()
        else { return nil }
        var folders: [InventoryFolderInfo] = []
        for _ in 0 ..< Int(folderCount) {
            guard let folderId = r.uuid(), let parentRaw = r.uuid(),
                  let type = r.s8(), let name = r.str1()
            else { return nil }
            folders.append(InventoryFolderInfo(
                id: folderId,
                parentId: parentRaw == nullUuid ? nil : parentRaw,
                name: name, typeDefault: type, version: 0
            ))
        }
        guard let itemCount = r.u8() else { return nil }
        var items: [InventoryItemInfo] = []
        for _ in 0 ..< Int(itemCount) {
            guard let item = readItem(&r, bulkOrder: true)
            else { return nil }
            items.append(item)
        }
        return BulkUpdateInventoryMessage(
            agentId: agentId, transactionId: transactionId,
            folders: folders, items: items
        )
    }

    // MARK: - Live merge (ViewerSession.mergeLiveInventoryUpdate)

    /// Merge live folders/items into a snapshot and produce
    /// the delivery event. Android verbatim: empty update is
    /// a no-op with NO event (nil here); null-id folders and
    /// null id/parent items are skipped; folder typeDefault
    /// -1 / blank name / version 0 / nil parent keep the
    /// prior values; item crc32 0 is computed; an item that
    /// moved is removed from its previous folder; each
    /// touched folder's items re-sort by lowercased name;
    /// touched set = folder ids + their parents + item
    /// parents. The event carries the RAW folders/items.
    static func mergeLiveInventoryUpdate(
        _ snapshot: InventorySnapshot,
        folders: [InventoryFolderInfo],
        items: [InventoryItemInfo]
    ) -> (snapshot: InventorySnapshot, event: InventoryDeliveryEvent)? {
        if folders.isEmpty && items.isEmpty { return nil }
        var touched: Set<UUID> = []
        var nextFolders = snapshot.folders
        for folder in folders {
            if folder.id == nullUuid { continue }
            let prior = nextFolders[folder.id]
            let effectiveType = folder.typeDefault != -1
                ? folder.typeDefault : (prior?.typeDefault ?? -1)
            let effectiveParent = folder.parentId ?? prior?.parentId
            nextFolders[folder.id] = InventoryFolderInfo(
                id: folder.id, parentId: effectiveParent,
                name: folder.name.isEmpty
                    ? (prior?.name ?? "") : folder.name,
                typeDefault: effectiveType,
                version: folder.version != 0
                    ? folder.version : (prior?.version ?? 0)
            )
            touched.insert(folder.id)
            if let effectiveParent { touched.insert(effectiveParent) }
        }
        var nextItems = snapshot.items
        for raw in items {
            if raw.id == nullUuid || raw.parentId == nullUuid { continue }
            var item = raw
            if item.crc32 == 0 { item.crc32 = item.computeCrc32() }
            for (fid, list) in nextItems where fid != item.parentId {
                if list.contains(where: { $0.id == item.id }) {
                    nextItems[fid] = list.filter { $0.id != item.id }
                }
            }
            let existing = nextItems[item.parentId] ?? []
            nextItems[item.parentId] =
                (existing.filter { $0.id != item.id } + [item])
                    .sorted { $0.name.lowercased() < $1.name.lowercased() }
            touched.insert(item.parentId)
        }
        let next = InventorySnapshot(
            rootId: snapshot.rootId, folders: nextFolders,
            items: nextItems, loaded: snapshot.loaded
        )
        return (next, InventoryDeliveryEvent(
            folderIds: touched, folders: folders, items: items
        ))
    }

    // MARK: - Buy core (ViewerSession.buyObject/buyObjectAsync)

    /// Preferred shopping delivery parent: Received Items
    /// (typeDefault 50), else Objects (6), else root, else
    /// null. (Android `receivedItemsOrObjectsFolderId`.)
    static func receivedItemsOrObjectsFolderId(
        _ snapshot: InventorySnapshot
    ) -> UUID {
        if let f = snapshot.folders.values.first(
            where: { $0.typeDefault == 50 }
        ) { return f.id }
        if let f = snapshot.folders.values.first(
            where: { $0.typeDefault == 6 }
        ) { return f.id }
        return snapshot.rootId ?? nullUuid
    }

    /// `ObjectBuy` (Low 102) body: AgentData, GroupID,
    /// CategoryID, SaleType-present flag 1, LocalID,
    /// SaleType, SalePrice.
    static func objectBuyBody(
        agentId: UUID, sessionId: UUID, localId: UInt32,
        saleType: Int, salePrice: Int, categoryId: UUID,
        groupId: UUID = nullUuid
    ) -> Data {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId)
        w.uuid(groupId); w.uuid(categoryId)
        w.u8(1); w.u32(localId)
        w.u8(saleType & 0xFF); w.s32(Int32(salePrice))
        return Data(w.bytes)
    }

    /// `MoneyBalanceRequest` (Low 313) body: AgentData +
    /// null TransactionID.
    static func moneyBalanceRequestBody(
        agentId: UUID, sessionId: UUID
    ) -> Data {
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId); w.uuid(nullUuid)
        return Data(w.bytes)
    }

    /// `CopyInventoryFromNotecard` (Low 265) body:
    /// - `AgentData` (Single): `AgentID`, `SessionID`
    /// - `NotecardData` (Single): `NotecardItemID`, `ObjectID`
    /// - `InventoryData` (Variable, u8 count): `ItemID`, `FolderID`
    private static func copyInventoryFromNotecardBody(
        agentId: UUID,
        sessionId: UUID,
        notecardItemId: UUID,
        objectId: UUID = nullUuid,
        items: [(itemId: UUID, folderId: UUID)]
    ) -> Data {
        var w = RadarWireWriter()
        w.uuid(agentId)
        w.uuid(sessionId)
        w.uuid(notecardItemId)
        w.uuid(objectId)
        let clamped = Array(items.prefix(255))
        w.u8(clamped.count)
        for entry in clamped {
            w.uuid(entry.itemId)
            w.uuid(entry.folderId)
        }
        return Data(w.bytes)
    }

    /// Outgoing `CopyInventoryFromNotecard` (Low 265) UDP packet (reliable, zerocoded).
    static func copyInventoryFromNotecardMessage(
        agentId: UUID,
        sessionId: UUID,
        notecardItemId: UUID,
        objectId: UUID = nullUuid,
        items: [(itemId: UUID, folderId: UUID)]
    ) -> RadarOutgoingMessage {
        RadarOutgoingMessage(
            id: copyInventoryFromNotecardId,
            body: copyInventoryFromNotecardBody(
                agentId: agentId,
                sessionId: sessionId,
                notecardItemId: notecardItemId,
                objectId: objectId,
                items: items
            ),
            reliable: true,
            zerocoded: true
        )
    }

    /// Resolves the best destination folder for an item copied out of a notecard:
    /// matching system folder (`typeDefault == assetType`), else Received Items /
    /// Objects / inventory root / null UUID.
    static func destinationFolderId(
        for assetType: Int,
        in snapshot: InventorySnapshot
    ) -> UUID {
        if assetType >= 0 {
            let matches = snapshot.folders.values
                .filter { $0.typeDefault == assetType }
                .sorted { ($0.name.lowercased(), $0.id.uuidString) < ($1.name.lowercased(), $1.id.uuidString) }
            if let match = matches.first {
                return match.id
            }
        }
        return receivedItemsOrObjectsFolderId(snapshot)
    }

    /// Android prepends the buy notice and caps the list at
    /// MAX_PAYMENT_NOTICES (caller passes its cap).
    static func prependPaymentNotice(
        _ notice: PaymentNotice, to notices: [PaymentNotice],
        cap: Int
    ) -> [PaymentNotice] {
        Array(([notice] + notices).prefix(max(cap, 0)))
    }

    private static func buyPlan(
        connected: Bool, agentId: UUID, sessionId: UUID,
        snapshot: InventorySnapshot, localId: UInt32,
        saleType: Int, salePrice: Int, balance: Int?,
        objectName: String, objectId: UUID?, ownerName: String?,
        noticeId: Int64, timestampMs: Int64,
        contentsFolderId: UUID?, asyncContents: Bool
    ) -> BuyObjectPlan {
        // Android async returns Disconnected; sync throws via
        // requireConnected. The plan value is the iOS form —
        // the caller surfaces it in the sheet, never sends.
        if !connected { return BuyObjectPlan(result: .disconnected) }
        if !(1 ... 3).contains(saleType) || salePrice < 0 {
            return BuyObjectPlan(result: .invalidSale(
                reason: "Object is not validly listed for sale."
            ))
        }
        if salePrice > 0, let balance, balance < salePrice {
            return BuyObjectPlan(
                result: .insufficientBalance(
                    balance: balance, price: salePrice
                ),
                errorNotice: "Insufficient L$ balance (need L$\(salePrice), have L$\(balance))."
            )
        }
        let resolvedName = objectName.isEmpty ? "Object" : objectName
        let baseFolder = receivedItemsOrObjectsFolderId(snapshot)
        if saleType == 3 && !asyncContents {
            // Sync Contents: Android launches the async buy
            // and reports Sent(baseFolder, nil) at once.
            return BuyObjectPlan(
                result: .sent(destinationFolderId: baseFolder,
                              notice: nil),
                needsContentsFolderCreation: true,
                baseFolderId: baseFolder
            )
        }
        let destFolderId: UUID
        if saleType == 3 && baseFolder != nullUuid {
            // Async Contents: created folder, or base on
            // failure (caller passes nil when creation failed).
            destFolderId = contentsFolderId ?? baseFolder
        } else {
            destFolderId = snapshot.folders.values.first(
                where: { $0.typeDefault == 6 }
            )?.id ?? baseFolder
        }
        let notice: PaymentNotice? = salePrice > 0
            ? PaymentNotice(
                id: noticeId, direction: .outgoing, status: .sent,
                targetId: objectId, targetName: resolvedName,
                isResident: false, ownerName: ownerName,
                amount: salePrice,
                description: "Object purchase (\(saleType == 1 ? "Original" : saleType == 2 ? "Copy" : saleType == 3 ? "Contents" : "Sale"))",
                simulatorMessage: "", balanceAfter: nil,
                timestampMs: timestampMs
            )
            : nil
        return BuyObjectPlan(
            result: .sent(destinationFolderId: destFolderId,
                          notice: notice),
            sends: [
                RadarOutgoingMessage(
                    id: objectBuyId,
                    body: objectBuyBody(
                        agentId: agentId, sessionId: sessionId,
                        localId: localId, saleType: saleType,
                        salePrice: salePrice,
                        categoryId: destFolderId
                    )
                ),
                RadarOutgoingMessage(
                    id: moneyBalanceRequestId,
                    body: moneyBalanceRequestBody(
                        agentId: agentId, sessionId: sessionId
                    )
                ),
            ],
            systemMessage: "Purchase request sent for \(resolvedName) (L$\(salePrice))",
            baseFolderId: baseFolder
        )
    }

    /// Synchronous buy (Android `buyObject`). `objectName` is
    /// the caller-resolved scene/property name; blank becomes
    /// "Object" exactly as Android's fallback chain ends.
    static func buyObjectPlan(
        connected: Bool, agentId: UUID, sessionId: UUID,
        snapshot: InventorySnapshot, localId: UInt32,
        saleType: Int, salePrice: Int, balance: Int?,
        objectName: String = "", objectId: UUID? = nil,
        ownerName: String? = nil,
        noticeId: Int64 = 0, timestampMs: Int64 = 0
    ) -> BuyObjectPlan {
        buyPlan(connected: connected, agentId: agentId,
                sessionId: sessionId, snapshot: snapshot,
                localId: localId, saleType: saleType,
                salePrice: salePrice, balance: balance,
                objectName: objectName, objectId: objectId,
                ownerName: ownerName, noticeId: noticeId,
                timestampMs: timestampMs, contentsFolderId: nil,
                asyncContents: false)
    }

    /// Async buy (Android `buyObjectAsync`): for Contents
    /// the caller first creates a folder named for the
    /// object under the base folder and passes its id, or
    /// nil on failure (Android falls back to the base).
    static func buyObjectAsyncPlan(
        connected: Bool, agentId: UUID, sessionId: UUID,
        snapshot: InventorySnapshot, localId: UInt32,
        saleType: Int, salePrice: Int, balance: Int?,
        objectName: String = "", objectId: UUID? = nil,
        ownerName: String? = nil,
        noticeId: Int64 = 0, timestampMs: Int64 = 0,
        contentsFolderId: UUID? = nil
    ) -> BuyObjectPlan {
        buyPlan(connected: connected, agentId: agentId,
                sessionId: sessionId, snapshot: snapshot,
                localId: localId, saleType: saleType,
                salePrice: salePrice, balance: balance,
                objectName: objectName, objectId: objectId,
                ownerName: ownerName, noticeId: noticeId,
                timestampMs: timestampMs,
                contentsFolderId: contentsFolderId,
                asyncContents: true)
    }

    /// 117A sale-field merge fix: an object update's
    /// saleType / salePrice overwrite unconditionally — a
    /// reset to not-for-sale (0/0) must not resurrect the
    /// old listing (the pre-117A zero-preserving merge did).
    /// Applied at both Android merge sites (ObjectProperties
    /// and ObjectUpdate paths).
    static func saleFieldsAfterObjectUpdate(
        existingSaleType: Int, existingSalePrice: Int,
        incomingSaleType: Int, incomingSalePrice: Int
    ) -> (saleType: Int, salePrice: Int) {
        _ = (existingSaleType, existingSalePrice)
        return (incomingSaleType, incomingSalePrice)
    }

    // MARK: - RezObject (Messages.rezObject / rezInventoryItem)

    /// `RezObject` (Low 293) with authentic metadata. Null
    /// creator/owner substitute the agent; crc32 0 computes
    /// over the effective ids; a non-zero crc32 is packed
    /// verbatim. Name/description cap at 254 characters
    /// (Android `take(254)`).
    static func rezObjectMessage(
        agentId: UUID, sessionId: UUID, itemId: UUID,
        folderId: UUID, assetId: UUID, invType: Int,
        assetType: Int, rayStart: (Float, Float, Float),
        rayEnd: (Float, Float, Float), name: String,
        description: String = "",
        groupId: UUID = nullUuid,
        creatorId: UUID? = nil, ownerId: UUID? = nil,
        lastOwnerId: UUID = nullUuid,
        baseMask: UInt32 = 0x7FFFFFFF,
        ownerMask: UInt32 = 0x7FFFFFFF, groupMask: UInt32 = 0,
        everyoneMask: UInt32 = 0,
        nextOwnerMask: UInt32 = 0x7FFFFFFF,
        groupOwned: Bool = false, flags: Int = 0,
        saleType: Int = 0, salePrice: Int = 0,
        creationDate: Int32 = 0, crc32: UInt32 = 0
    ) -> RadarOutgoingMessage {
        let effectiveCreator = (creatorId == nil || creatorId == nullUuid)
            ? agentId : creatorId!
        let effectiveOwner = (ownerId == nil || ownerId == nullUuid)
            ? agentId : ownerId!
        let effectiveCrc = crc32 != 0 ? crc32
            : computeCrc32(
                itemId: itemId, parentId: folderId,
                creatorId: effectiveCreator,
                ownerId: effectiveOwner,
                lastOwnerId: lastOwnerId, groupId: groupId,
                baseMask: baseMask, ownerMask: ownerMask,
                everyoneMask: everyoneMask, groupMask: groupMask,
                nextOwnerMask: nextOwnerMask, assetId: assetId,
                assetType: assetType, invType: invType,
                flags: flags, salePrice: salePrice,
                saleType: saleType, creationDate: creationDate
            )
        var w = RadarWireWriter()
        w.uuid(agentId); w.uuid(sessionId); w.uuid(groupId)
        // RezData
        w.uuid(nullUuid) // FromTaskID
        w.u8(1) // BypassRaycast
        w.vec3(rayStart.0, rayStart.1, rayStart.2)
        w.vec3(rayEnd.0, rayEnd.1, rayEnd.2)
        w.uuid(nullUuid) // RayTargetID
        w.u8(0) // RayEndIsIntersection
        w.u8(1) // RezSelected
        w.u8(0) // RemoveItem
        w.u32(UInt32(bitPattern: Int32(truncatingIfNeeded: flags)))
        w.u32(groupMask); w.u32(everyoneMask); w.u32(nextOwnerMask)
        // InventoryData
        w.uuid(itemId); w.uuid(folderId)
        w.uuid(effectiveCreator); w.uuid(effectiveOwner)
        w.uuid(groupId)
        w.u32(baseMask); w.u32(ownerMask); w.u32(groupMask)
        w.u32(everyoneMask); w.u32(nextOwnerMask)
        w.bool(groupOwned)
        w.uuid(assetId) // TransactionID
        w.u8(assetType & 0xFF); w.u8(invType & 0xFF)
        w.u32(UInt32(bitPattern: Int32(truncatingIfNeeded: flags)))
        w.u8(saleType & 0xFF); w.s32(Int32(salePrice))
        w.str1(String(name.prefix(254)))
        w.str1(String(description.prefix(254)))
        w.s32(creationDate); w.u32(effectiveCrc)
        return RadarOutgoingMessage(id: rezObjectId, body: Data(w.bytes))
    }

    /// Rez an inventory item with its authentic metadata
    /// (Android `rezInventoryItem`): null creator/owner
    /// become the agent on the wire, while the packed CRC
    /// is the item's `effectiveCrc32` computed BEFORE that
    /// substitution — Android passes it explicitly, verbatim.
    static func rezInventoryItemMessage(
        agentId: UUID, sessionId: UUID, item: InventoryItemInfo,
        rayStart: (Float, Float, Float),
        rayEnd: (Float, Float, Float)
    ) -> RadarOutgoingMessage {
        rezObjectMessage(
            agentId: agentId, sessionId: sessionId,
            itemId: item.id, folderId: item.parentId,
            assetId: item.assetId ?? nullUuid,
            invType: item.invType, assetType: item.assetType,
            rayStart: rayStart, rayEnd: rayEnd, name: item.name,
            description: item.description,
            groupId: item.groupId,
            creatorId: item.creatorId == nullUuid
                ? agentId : item.creatorId,
            ownerId: item.ownerId == nullUuid
                ? agentId : item.ownerId,
            lastOwnerId: item.lastOwnerId,
            baseMask: item.baseMask, ownerMask: item.ownerMask,
            groupMask: item.groupMask,
            everyoneMask: item.everyoneMask,
            nextOwnerMask: item.nextOwnerMask,
            groupOwned: item.groupOwned, flags: item.flags,
            saleType: item.saleType, salePrice: item.salePrice,
            creationDate: item.creationDate,
            crc32: item.effectiveCrc32
        )
    }

    // MARK: - AIS metadata parsing (ViewerSession fetch parse)

    /// Android `parseSaleType`: number passes through;
    /// strings not/none/0, orig/original/1, copy/2,
    /// cntn/contents/3 (trimmed, lowercased), else integer
    /// parse, else 0.
    static func parseSaleType(rawNumber: Int?) -> Int {
        rawNumber ?? 0
    }

    static func parseSaleType(rawString: String?) -> Int {
        guard let raw = rawString else { return 0 }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        switch trimmed.lowercased() {
        case "not", "none", "0": return 0
        case "orig", "original", "1": return 1
        case "copy", "2": return 2
        case "cntn", "contents", "3": return 3
        default: return Int(trimmed) ?? 0
        }
    }

    /// Android `parseCreationDate`: epoch number, Date,
    /// integer string, or ISO-8601 instant string; else 0.
    static func parseCreationDate(epochSeconds: Int?) -> Int32 {
        Int32(truncatingIfNeeded: epochSeconds ?? 0)
    }

    static func parseCreationDate(date: Date?) -> Int32 {
        guard let date else { return 0 }
        return Int32(truncatingIfNeeded:
            Int(date.timeIntervalSince1970))
    }

    static func parseCreationDate(rawString: String?) -> Int32 {
        guard let raw = rawString else { return 0 }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if let value = Int(trimmed) {
            return Int32(truncatingIfNeeded: value)
        }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: trimmed) {
            return Int32(truncatingIfNeeded:
                Int(date.timeIntervalSince1970))
        }
        return 0
    }

    /// AIS item metadata with Android's defaults: creator
    /// null, owner the agent, last-owner/group null,
    /// groupOwned false, base/owner/next masks 0x7FFFFFFF,
    /// group/everyone 0; crc is the parsed value when
    /// non-zero, else computed over the assembled fields.
    static func aisItemMetadata(
        agentId: UUID, itemId: UUID, parentId: UUID,
        assetId: UUID?, assetType: Int, invType: Int,
        flags: Int = 0,
        creatorId: UUID? = nil, ownerId: UUID? = nil,
        lastOwnerId: UUID? = nil, groupId: UUID? = nil,
        groupOwned: Bool? = nil,
        baseMask: UInt32? = nil, ownerMask: UInt32? = nil,
        groupMask: UInt32? = nil, everyoneMask: UInt32? = nil,
        nextOwnerMask: UInt32? = nil,
        saleType: Int = 0, salePrice: Int = 0,
        creationDate: Int32 = 0, parsedCrc: UInt32 = 0
    ) -> AisItemMetadata {
        let creator = creatorId ?? nullUuid
        let owner = ownerId ?? agentId
        let lastOwner = lastOwnerId ?? nullUuid
        let group = groupId ?? nullUuid
        let base = baseMask ?? 0x7FFFFFFF
        let own = ownerMask ?? 0x7FFFFFFF
        let grp = groupMask ?? 0
        let every = everyoneMask ?? 0
        let next = nextOwnerMask ?? 0x7FFFFFFF
        let crc = parsedCrc != 0 ? parsedCrc
            : computeCrc32(
                itemId: itemId, parentId: parentId,
                creatorId: creator, ownerId: owner,
                lastOwnerId: lastOwner, groupId: group,
                baseMask: base, ownerMask: own,
                everyoneMask: every, groupMask: grp,
                nextOwnerMask: next,
                assetId: assetId ?? nullUuid,
                assetType: assetType, invType: invType,
                flags: flags, salePrice: salePrice,
                saleType: saleType, creationDate: creationDate
            )
        return AisItemMetadata(
            creatorId: creator, ownerId: owner,
            lastOwnerId: lastOwner, groupId: group,
            groupOwned: groupOwned ?? false,
            baseMask: base, ownerMask: own, groupMask: grp,
            everyoneMask: every, nextOwnerMask: next, crc32: crc
        )
    }
}
