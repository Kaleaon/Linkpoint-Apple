// InventoryThumbnailSyncTests.swift — Unit tests covering pure-Swift AISv3
// thumbnail LLSD XML encoding/parsing, nil-UUID normalization, target
// eligibility guardrails, CommerceInventoryStore GET/PATCH & overlay sync,
// and OutfitLookbookStore synced asset cache reconciliation.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private final class MockAisThumbnailTransport: CapabilityHTTPTransport, @unchecked Sendable {
    struct RecordedRequest: Sendable {
        let method: String
        let url: String
        let contentType: String?
        let accept: String?
        let body: Data?
    }

    private let lock = NSLock()
    private(set) var requests: [RecordedRequest] = []
    var handler: @Sendable (URLRequest) throws -> (Data, Int)

    init(handler: @escaping @Sendable (URLRequest) throws -> (Data, Int)) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let recorded = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: request.url?.absoluteString ?? "",
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            accept: request.value(forHTTPHeaderField: "Accept"),
            body: request.httpBody
        )
        lock.lock()
        requests.append(recorded)
        lock.unlock()

        let (data, status) = try handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://sim.example.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (data, response)
    }

    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests.count
    }
}

final class InventoryThumbnailSyncTests: XCTestCase {
    private let assetA = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let assetB = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
    private let nilUuid = LlsdXmlCodec.nilUuid

    // MARK: - LLSD Thumbnail Parsing & Nil-UUID Normalization

    func testParseThumbnailIdFromMapAndDirectValues() {
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(fromRawValue: ["asset_id": assetA.uuidString]),
            assetA
        )
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(fromRawValue: ["asset_id": assetA]),
            assetA
        )
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(fromRawValue: "  \(assetA.uuidString.uppercased())  "),
            assetA
        )
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(fromRawValue: assetA),
            assetA
        )
    }

    func testParseThumbnailIdNormalizesNilUuidEmptyAndMalformedToNil() {
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: nil))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: [String: Any]()))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: ["asset_id": nilUuid.uuidString]))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: ["asset_id": nilUuid]))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: nilUuid.uuidString))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: ""))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: "not-a-uuid"))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(fromRawValue: 42))
    }

    // MARK: - LLSD XML PATCH Encoding

    func testEncodeThumbnailPatchWithUuidAndClear() {
        let setBytes = LlsdXmlCodec.encodeThumbnailPatch(thumbnailId: assetA)
        let setXml = String(data: setBytes, encoding: .utf8) ?? ""
        XCTAssertTrue(setXml.contains("<key>thumbnail</key>"))
        XCTAssertTrue(setXml.contains("<key>asset_id</key><uuid>\(assetA.uuidString.lowercased())</uuid>"))

        let clearNilBytes = LlsdXmlCodec.encodeThumbnailPatch(thumbnailId: nil)
        let clearNilXml = String(data: clearNilBytes, encoding: .utf8) ?? ""
        XCTAssertTrue(clearNilXml.contains("<key>thumbnail</key><map></map>"))
        XCTAssertFalse(clearNilXml.contains("asset_id"))

        let clearZeroBytes = LlsdXmlCodec.encodeThumbnailPatch(thumbnailId: nilUuid)
        let clearZeroXml = String(data: clearZeroBytes, encoding: .utf8) ?? ""
        XCTAssertTrue(clearZeroXml.contains("<key>thumbnail</key><map></map>"))
        XCTAssertFalse(clearZeroXml.contains("asset_id"))
    }

    // Session 1880: BoM sentinel thumbnail ids mask like
    // the null UUID (Android fd4dbea4); blank/invisible
    // stay real thumbnail textures.
    func testThumbnailBoMSentinelMasksLikeNilUuid() {
        XCTAssertNil(LlsdXmlCodec.normalizeThumbnailId(
            AvatarTextureSlots.bomHead))
        XCTAssertNil(LlsdXmlCodec.normalizeThumbnailId(
            AvatarTextureSlots.bomUpper))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(
            fromRawValue: ["asset_id":
                AvatarTextureSlots.bomHead.uuidString]))
        XCTAssertNil(LlsdXmlCodec.parseThumbnailId(
            fromRawValue: AvatarTextureSlots.bomUpper))
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(
                fromRawValue: ["asset_id":
                    AvatarTextureSlots.blankId.uuidString]),
            AvatarTextureSlots.blankId)
        XCTAssertEqual(
            LlsdXmlCodec.parseThumbnailId(
                fromRawValue: ["asset_id":
                    AvatarTextureSlots.imgInvisible.uuidString]),
            AvatarTextureSlots.imgInvisible)
        let clearBomXml = String(
            data: LlsdXmlCodec.encodeThumbnailPatch(
                thumbnailId: AvatarTextureSlots.bomHead),
            encoding: .utf8) ?? ""
        XCTAssertTrue(
            clearBomXml.contains("<key>thumbnail</key><map></map>"))
        XCTAssertFalse(clearBomXml.contains("asset_id"))
    }

    // MARK: - AISv3 GET Category Thumbnail Parsing

    func testParseAisCategoryThumbnailsXmlEmbedded() {
        let catId = UUID()
        let childFolderId = UUID()
        let clearedFolderId = UUID()
        let itemId = UUID()
        let nilThumbItemId = UUID()

        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>category_id</key><uuid>\(catId.uuidString.lowercased())</uuid>
            <key>thumbnail</key><map><key>asset_id</key><uuid>\(assetA.uuidString.lowercased())</uuid></map>
            <key>_embedded</key><map>
                <key>categories</key><map>
                    <key>\(childFolderId.uuidString.lowercased())</key><map>
                        <key>category_id</key><uuid>\(childFolderId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map><key>asset_id</key><uuid>\(assetB.uuidString.lowercased())</uuid></map>
                    </map>
                    <key>\(clearedFolderId.uuidString.lowercased())</key><map>
                        <key>category_id</key><uuid>\(clearedFolderId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map/>
                    </map>
                </map>
                <key>items</key><map>
                    <key>\(itemId.uuidString.lowercased())</key><map>
                        <key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map><key>asset_id</key><uuid>\(assetA.uuidString.lowercased())</uuid></map>
                    </map>
                    <key>\(nilThumbItemId.uuidString.lowercased())</key><map>
                        <key>item_id</key><uuid>\(nilThumbItemId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map><key>asset_id</key><uuid>\(nilUuid.uuidString.lowercased())</uuid></map>
                    </map>
                </map>
            </map>
        </map></llsd>
        """

        let parsed = LlsdXmlCodec.parseAisCategoryThumbnails(Data(xml.utf8))
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.categoryId, catId)
        XCTAssertEqual(parsed?.hasCategoryThumbnail, true)
        XCTAssertEqual(parsed?.categoryThumbnailId, assetA)
        XCTAssertEqual(parsed?.childFolderThumbnails[childFolderId] ?? nil, assetB)
        XCTAssertTrue(parsed?.childFolderThumbnails.keys.contains(clearedFolderId) == true)
        XCTAssertNil(parsed?.childFolderThumbnails[clearedFolderId] ?? assetA)
        XCTAssertEqual(parsed?.itemThumbnails[itemId] ?? nil, assetA)
        XCTAssertTrue(parsed?.itemThumbnails.keys.contains(nilThumbItemId) == true)
        XCTAssertNil(parsed?.itemThumbnails[nilThumbItemId] ?? assetA)
    }

    // MARK: - Target Eligibility Guardrails

    func testThumbnailEligibilityGuardrails() {
        let rootId = UUID()
        let libraryRootId = UUID()
        let librarySubfolderId = UUID()
        let trashId = UUID()
        let trashSubfolderId = UUID()
        let cofId = UUID()
        let regularFolderId = UUID()

        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            libraryRootId: InventoryFolderInfo(id: libraryRootId, parentId: nil, name: "Library", typeDefault: 8, version: 1),
            librarySubfolderId: InventoryFolderInfo(id: librarySubfolderId, parentId: libraryRootId, name: "Textures", typeDefault: -1, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            trashSubfolderId: InventoryFolderInfo(id: trashSubfolderId, parentId: trashId, name: "Old Outfit", typeDefault: -1, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            regularFolderId: InventoryFolderInfo(id: regularFolderId, parentId: rootId, name: "Casual Outfit", typeDefault: -1, version: 1),
        ]

        let libraryItem = InventoryItemInfo(id: UUID(), parentId: librarySubfolderId, name: "LibTex", assetType: 0, description: "", assetId: assetA)
        let trashItem = InventoryItemInfo(id: UUID(), parentId: trashSubfolderId, name: "Trashed", assetType: 0, description: "", assetId: assetA)
        let cofItem = InventoryItemInfo(id: UUID(), parentId: cofId, name: "Worn Shirt", assetType: 5, description: "", assetId: assetA)
        let linkItem = InventoryItemInfo(id: UUID(), parentId: regularFolderId, name: "Shirt Link", assetType: 24, description: "", assetId: assetA)
        let regularItem = InventoryItemInfo(id: UUID(), parentId: regularFolderId, name: "Jacket", assetType: 5, description: "", assetId: assetA)

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                librarySubfolderId: [libraryItem],
                trashSubfolderId: [trashItem],
                cofId: [cofItem],
                regularFolderId: [linkItem, regularItem],
            ],
            loaded: [rootId, librarySubfolderId, trashSubfolderId, cofId, regularFolderId]
        )

        XCTAssertEqual(
            InventoryThumbnailLogic.folderRejectionReason(folderId: librarySubfolderId, in: snapshot),
            .libraryFolderReadOnly
        )
        XCTAssertEqual(
            InventoryThumbnailLogic.folderRejectionReason(folderId: trashId, in: snapshot),
            .folderInTrash
        )
        XCTAssertEqual(
            InventoryThumbnailLogic.folderRejectionReason(folderId: trashSubfolderId, in: snapshot),
            .folderInTrash
        )
        XCTAssertNil(
            InventoryThumbnailLogic.folderRejectionReason(folderId: regularFolderId, in: snapshot)
        )

        XCTAssertEqual(
            InventoryThumbnailLogic.itemRejectionReason(item: libraryItem, in: snapshot),
            .libraryItemReadOnly
        )
        XCTAssertEqual(
            InventoryThumbnailLogic.itemRejectionReason(item: trashItem, in: snapshot),
            .itemInTrash
        )
        XCTAssertEqual(
            InventoryThumbnailLogic.itemRejectionReason(item: cofItem, in: snapshot),
            .itemInCurrentOutfit
        )
        XCTAssertEqual(
            InventoryThumbnailLogic.itemRejectionReason(item: linkItem, in: snapshot),
            .inventoryLinkReadOnly
        )
        XCTAssertNil(
            InventoryThumbnailLogic.itemRejectionReason(item: regularItem, in: snapshot)
        )
        XCTAssertTrue(
            InventoryThumbnailLogic.canEditThumbnail(target: .item(regularItem), in: snapshot)
        )
        XCTAssertFalse(
            InventoryThumbnailLogic.canEditThumbnail(target: .item(linkItem), in: snapshot)
        )
    }

    // MARK: - CommerceInventoryStore AISv3 GET, PATCH & Fallback

    @MainActor
    func testCommerceInventoryStoreHydratesAndPatchesThumbnails() async throws {
        let rootId = UUID()
        let folderId = UUID()
        let itemId = UUID()

        let xmlResponse = """
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>category_id</key><uuid>\(rootId.uuidString.lowercased())</uuid>
            <key>_embedded</key><map>
                <key>categories</key><map>
                    <key>\(folderId.uuidString.lowercased())</key><map>
                        <key>category_id</key><uuid>\(folderId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map><key>asset_id</key><uuid>\(assetA.uuidString.lowercased())</uuid></map>
                    </map>
                </map>
                <key>items</key><map>
                    <key>\(itemId.uuidString.lowercased())</key><map>
                        <key>item_id</key><uuid>\(itemId.uuidString.lowercased())</uuid>
                        <key>thumbnail</key><map><key>asset_id</key><uuid>\(assetB.uuidString.lowercased())</uuid></map>
                    </map>
                </map>
            </map>
        </map></llsd>
        """

        let transport = MockAisThumbnailTransport { request in
            if request.httpMethod == "GET" {
                return (Data(xmlResponse.utf8), 200)
            }
            return (Data("<llsd><map></map></llsd>".utf8), 200)
        }

        let store = CommerceInventoryStore(aisLinkTransport: transport)
        store.bindSession(gridKey: "test-grid", name: "Tester", agentId: nil)
        store.applyCapabilities(["InventoryAPIv3": "https://sim.example.com/cap/ais3"])

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Evening Look", typeDefault: -1, version: 1),
            ],
            items: [
                folderId: [
                    InventoryItemInfo(id: itemId, parentId: folderId, name: "Coat", assetType: 5, description: "", assetId: assetA),
                ],
            ],
            loaded: [rootId, folderId]
        )
        store.applyInventorySnapshot(snapshot)

        let hydrated = await store.hydrateCategoryThumbnails(folderId: rootId)
        XCTAssertTrue(hydrated)
        XCTAssertEqual(store.inventorySnapshot.folders[folderId]?.thumbnailId, assetA)
        XCTAssertEqual(store.inventorySnapshot.findItem(id: itemId)?.thumbnailId, assetB)

        // Overlay persists across subsequent snapshot refreshes from base.
        store.applyInventorySnapshot(snapshot)
        XCTAssertEqual(store.inventorySnapshot.folders[folderId]?.thumbnailId, assetA)
        XCTAssertEqual(store.inventorySnapshot.findItem(id: itemId)?.thumbnailId, assetB)

        // PATCH folder thumbnail to assetB.
        let patchedFolder = try await store.updateInventoryFolderThumbnail(folderId: folderId, thumbnailId: assetB)
        XCTAssertTrue(patchedFolder)
        XCTAssertEqual(store.inventorySnapshot.folders[folderId]?.thumbnailId, assetB)

        // Clear item thumbnail with nil.
        let clearedItem = try await store.updateInventoryItemThumbnail(itemId: itemId, thumbnailId: nil)
        XCTAssertTrue(clearedItem)
        XCTAssertNil(store.inventorySnapshot.findItem(id: itemId)?.thumbnailId)

        let methods = transport.requests.map(\.method)
        XCTAssertEqual(methods, ["GET", "PATCH", "PATCH"])
        XCTAssertEqual(transport.requests[1].contentType, LlsdXmlCodec.llsdXmlContentType)
        XCTAssertTrue(transport.requests[1].url.hasSuffix("/category/\(folderId.uuidString.lowercased())"))
        XCTAssertTrue(transport.requests[2].url.hasSuffix("/item/\(itemId.uuidString.lowercased())"))
        let clearBody = String(data: transport.requests[2].body ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(clearBody.contains("<key>thumbnail</key><map></map>"))
    }

    @MainActor
    func testCommerceInventoryStoreFallsBackWhenAisUnavailableAndRejectsIneligibleBeforeHttp() async throws {
        let rootId = UUID()
        let trashId = UUID()
        let regularFolderId = UUID()
        let transport = MockAisThumbnailTransport { _ in
            (Data(), 200)
        }

        let store = CommerceInventoryStore(aisLinkTransport: transport)
        store.bindSession(gridKey: "test-grid", name: "Tester", agentId: nil)
        // No InventoryAPIv3 capability (OpenSim / legacy grid).
        store.applyCapabilities([:])
        store.applyInventorySnapshot(
            InventorySnapshot(
                rootId: rootId,
                folders: [
                    rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                    trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
                    regularFolderId: InventoryFolderInfo(id: regularFolderId, parentId: rootId, name: "My Outfit", typeDefault: -1, version: 1),
                ],
                items: [:],
                loaded: [rootId]
            )
        )

        XCTAssertFalse(store.isAisThumbnailSupported)
        let persisted = try await store.updateInventoryFolderThumbnail(folderId: regularFolderId, thumbnailId: assetA)
        XCTAssertFalse(persisted)
        XCTAssertEqual(transport.requestCount, 0)

        // Guardrail still rejects Trash folder before checking transport.
        do {
            _ = try await store.updateInventoryFolderThumbnail(folderId: trashId, thumbnailId: assetA)
            XCTFail("Expected Trash folder rejection")
        } catch let error as InventoryThumbnailError {
            XCTAssertEqual(error, .ineligible(.folderInTrash))
        }
        XCTAssertEqual(transport.requestCount, 0)
    }

    // MARK: - OutfitLookbookStore Synced Cache Reconciliation

    @MainActor
    func testOutfitLookbookStoreSyncedThumbnailReconciliation() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lookbook-sync-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "lookbook.sync.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = OutfitLookbookStore(defaults: defaults, rootDirectory: tempDir)
        store.bindAccount(gridKey: "agni", name: "Test Resident")

        let folderId = UUID()
        let sampleBytes = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])

        XCTAssertTrue(store.needsSyncedThumbnailDownload(for: folderId, remoteAssetId: assetA))
        XCTAssertTrue(store.saveSyncedThumbnailData(sampleBytes, assetId: assetA, for: folderId))
        XCTAssertEqual(store.syncedThumbnailAssetId(for: folderId), assetA)

        // Matching cached asset does not trigger redundant download.
        XCTAssertFalse(store.needsSyncedThumbnailDownload(for: folderId, remoteAssetId: assetA))

        // Different remote asset triggers re-download.
        XCTAssertTrue(store.needsSyncedThumbnailDownload(for: folderId, remoteAssetId: assetB))

        // Remote clear removes previously synced thumbnail & sidecar.
        XCTAssertTrue(store.clearSyncedThumbnailIfRemovedRemotely(for: folderId, remoteAssetId: nil))
        XCTAssertFalse(store.hasThumbnail(for: folderId))
        XCTAssertNil(store.syncedThumbnailAssetId(for: folderId))

        // Local-only thumbnail is preserved when server reports nil.
        XCTAssertTrue(store.saveThumbnailData(sampleBytes, for: folderId))
        XCTAssertNil(store.syncedThumbnailAssetId(for: folderId))
        XCTAssertFalse(store.clearSyncedThumbnailIfRemovedRemotely(for: folderId, remoteAssetId: nil))
        XCTAssertTrue(store.hasThumbnail(for: folderId))
    }
}

/// Mirror cycle 1016 (Android 4a689822): BoM sentinel
/// outfit thumbnail ids skipped in both slots, legacy
/// fall-through, blank/invisible preserved.
final class Mirror1016OutfitRemoteTextureTests: XCTestCase {
    private let outfitId = UUID(
        uuidString: "00000000-0000-4000-8000-000000000d01")!
    private let legacyId = UUID(
        uuidString: "55555555-5555-4555-8555-555555555555")!

    private func folder(_ thumbnailId: UUID?)
        -> InventoryFolderInfo {
        InventoryFolderInfo(
            id: outfitId, parentId: nil, name: "Sentinel Outfit",
            typeDefault: 47, version: 1,
            thumbnailId: thumbnailId)
    }

    private func snapshot(
        legacy: [(assetType: Int, assetId: UUID?)]
    ) -> InventorySnapshot {
        let items = legacy.enumerated().map { index, entry in
            InventoryItemInfo(
                id: UUID(uuidString:
                    "00000000-0000-4000-8000-000000000d1\(index)")!,
                parentId: outfitId, name: "Legacy \(index)",
                assetType: entry.assetType, description: "",
                assetId: entry.assetId)
        }
        return InventorySnapshot(items: [outfitId: items])
    }

    func testBomSyncedFallsThroughToLegacy() {
        XCTAssertEqual(
            OutfitRemoteTexturePolicy.resolveRemoteTextureId(
                folder: folder(AvatarTextureSlots.bomHead),
                snapshot: snapshot(legacy: [(0, legacyId)])),
            legacyId)
    }

    func testBomInBothSlotsResolvesNil() {
        XCTAssertNil(
            OutfitRemoteTexturePolicy.resolveRemoteTextureId(
                folder: folder(AvatarTextureSlots.bomUpper),
                snapshot: snapshot(legacy: [
                    (0, AvatarTextureSlots.bomAux3)])))
    }

    func testBomLegacyContinuesScanToRealTexture() {
        XCTAssertEqual(
            OutfitRemoteTexturePolicy.resolveRemoteTextureId(
                folder: folder(nil),
                snapshot: snapshot(legacy: [
                    (3, legacyId),
                    (0, AvatarTextureSlots.bomHead),
                    (0, legacyId)])),
            legacyId)
    }

    func testBlankAndInvisibleSyncedStayReal() {
        for sentinel in [AvatarTextureSlots.blankId,
                         AvatarTextureSlots.imgInvisible] {
            XCTAssertEqual(
                OutfitRemoteTexturePolicy
                    .resolveRemoteTextureId(
                        folder: folder(sentinel),
                        snapshot: snapshot(
                            legacy: [(0, legacyId)])),
                sentinel)
            XCTAssertEqual(
                OutfitRemoteTexturePolicy
                    .normalizedRemoteId(sentinel),
                sentinel)
        }
        XCTAssertNil(OutfitRemoteTexturePolicy
            .normalizedRemoteId(AvatarTextureSlots.bomHead))
        XCTAssertNil(OutfitRemoteTexturePolicy
            .normalizedRemoteId(AvatarTextureSlots.nullId))
    }
}
