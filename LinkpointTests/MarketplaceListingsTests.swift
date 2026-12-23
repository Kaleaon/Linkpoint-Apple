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

final class MarketplaceListingsTests: XCTestCase {
    // MARK: - Helpers

    private func makeHTTPResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
    }

    private func makeMarketplaceInventoryFixture() -> (
        snapshot: InventorySnapshot,
        rootId: UUID,
        trashId: UUID,
        inboxId: UUID,
        outboxId: UUID,
        listingsRootId: UUID,
        listingFolderId: UUID,
        versionFolderId: UUID,
        stockFolderId: UUID,
        regularFolderId: UUID
    ) {
        let rootId = UUID()
        let trashId = UUID()
        let inboxId = UUID()
        let outboxId = UUID()
        let listingsRootId = UUID()
        let listingFolderId = UUID()
        let versionFolderId = UUID()
        let stockFolderId = UUID()
        let regularFolderId = UUID()

        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            inboxId: InventoryFolderInfo(id: inboxId, parentId: rootId, name: "Received Items", typeDefault: 50, version: 1),
            outboxId: InventoryFolderInfo(id: outboxId, parentId: rootId, name: "Merchant Outbox", typeDefault: 51, version: 1),
            listingsRootId: InventoryFolderInfo(id: listingsRootId, parentId: rootId, name: "Marketplace Listings", typeDefault: 53, version: 1),
            listingFolderId: InventoryFolderInfo(id: listingFolderId, parentId: listingsRootId, name: "Cyber Jacket", typeDefault: -1, version: 1),
            versionFolderId: InventoryFolderInfo(id: versionFolderId, parentId: listingFolderId, name: "v1.0", typeDefault: 55, version: 1),
            stockFolderId: InventoryFolderInfo(id: stockFolderId, parentId: versionFolderId, name: "Stock", typeDefault: 54, version: 1),
            regularFolderId: InventoryFolderInfo(id: regularFolderId, parentId: rootId, name: "Objects", typeDefault: -1, version: 1),
        ]

        let copyTransItem = InventoryItemInfo(
            id: UUID(),
            parentId: versionFolderId,
            name: "Jacket Mesh",
            assetType: 6,
            description: "Mesh jacket",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        let noCopyStockItem1 = InventoryItemInfo(
            id: UUID(),
            parentId: stockFolderId,
            name: "Limited Gacha #1",
            assetType: 6,
            description: "Stock item 1",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )
        let noCopyStockItem2 = InventoryItemInfo(
            id: UUID(),
            parentId: stockFolderId,
            name: "Limited Gacha #2",
            assetType: 6,
            description: "Stock item 2",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                versionFolderId: [copyTransItem],
                stockFolderId: [noCopyStockItem1, noCopyStockItem2],
            ],
            loaded: [rootId, listingsRootId, listingFolderId, versionFolderId, stockFolderId]
        )

        return (
            snapshot,
            rootId,
            trashId,
            inboxId,
            outboxId,
            listingsRootId,
            listingFolderId,
            versionFolderId,
            stockFolderId,
            regularFolderId
        )
    }

    // MARK: - 1. Folder-Type Recognition & Caching

    func testSnapshotResolvesMarketplaceSystemFolderTypes() {
        let f = makeMarketplaceInventoryFixture()

        XCTAssertEqual(f.snapshot.inboxFolderId(), f.inboxId)
        XCTAssertEqual(f.snapshot.outboxFolderId(), f.outboxId)
        XCTAssertEqual(f.snapshot.marketplaceListingsFolderId(), f.listingsRootId)
        XCTAssertEqual(f.snapshot.marketplaceStockFolderIds(), [f.stockFolderId])
        XCTAssertEqual(f.snapshot.marketplaceVersionFolderIds(), [f.versionFolderId])

        XCTAssertEqual(InventoryTabsPolicy.receivedItemsFolderId(f.snapshot), f.inboxId)
        XCTAssertEqual(InventoryTabsPolicy.outboxFolderId(f.snapshot), f.outboxId)
        XCTAssertEqual(InventoryTabsPolicy.marketplaceListingsFolderId(f.snapshot), f.listingsRootId)

        XCTAssertTrue(f.snapshot.isMarketplaceSystemFolder(f.listingsRootId))
        XCTAssertTrue(f.snapshot.isMarketplaceSystemFolder(f.outboxId))
        XCTAssertTrue(f.snapshot.isMarketplaceSystemFolder(f.stockFolderId))
        XCTAssertTrue(f.snapshot.isMarketplaceSystemFolder(f.versionFolderId))
        XCTAssertFalse(f.snapshot.isMarketplaceSystemFolder(f.regularFolderId))

        XCTAssertTrue(f.snapshot.isInMarketplaceListings(f.listingsRootId))
        XCTAssertTrue(f.snapshot.isInMarketplaceListings(f.listingFolderId))
        XCTAssertTrue(f.snapshot.isInMarketplaceListings(f.stockFolderId))
        XCTAssertFalse(f.snapshot.isInMarketplaceListings(f.regularFolderId))

        XCTAssertEqual(f.snapshot.marketplaceListingFolders().map(\.id), [f.listingFolderId])
        XCTAssertEqual(f.snapshot.marketplaceVersionFolders(in: f.listingFolderId).map(\.id), [f.versionFolderId])
        XCTAssertEqual(f.snapshot.marketplaceStockFolders(in: f.versionFolderId).map(\.id), [f.stockFolderId])
    }

    // MARK: - 2. Protection & Move Validation Rules

    func testMarketplaceSystemAndActiveVersionFoldersAreProtectedFromBulkDeleteAndInvalidMoves() {
        let f = makeMarketplaceInventoryFixture()
        let customActiveVersionId = UUID()
        var folders = f.snapshot.folders
        folders[customActiveVersionId] = InventoryFolderInfo(
            id: customActiveVersionId,
            parentId: f.listingFolderId,
            name: "v2.0 (untyped)",
            typeDefault: -1,
            version: 1
        )
        let snapshot = InventorySnapshot(
            rootId: f.rootId,
            folders: folders,
            items: f.snapshot.items,
            loaded: f.snapshot.loaded
        )

        let activeVersions: Set<UUID> = [customActiveVersionId]

        // System folders and active version folders are protected
        XCTAssertTrue(snapshot.isProtectedFolder(f.listingsRootId))
        XCTAssertTrue(snapshot.isProtectedFolder(f.outboxId))
        XCTAssertTrue(snapshot.isProtectedFolder(f.stockFolderId))
        XCTAssertTrue(snapshot.isProtectedFolder(f.versionFolderId))
        XCTAssertTrue(
            snapshot.isMarketplaceProtectedFolder(
                customActiveVersionId,
                activeVersionFolderIds: activeVersions
            )
        )

        // Bulk protection blocks deleting FT_MARKETPLACE_LISTINGS, stock, and active version folders
        for protectedId in [f.listingsRootId, f.outboxId, f.stockFolderId, f.versionFolderId, customActiveVersionId] {
            let folder = folders[protectedId]!
            XCTAssertTrue(
                InventoryMultiSelectBulkPolicy.isProtectedForBulk(
                    snapshot: snapshot,
                    folder: folder,
                    activeMarketplaceVersionFolderIds: activeVersions
                )
            )
            let caps = InventoryActionLogic.capabilitiesFor(
                state: snapshot,
                target: .folder(folder),
                activeMarketplaceVersionFolderIds: activeVersions
            )
            XCTAssertFalse(caps.canMoveToTrash)
            XCTAssertFalse(caps.canDeletePermanentlyWithConfirm)
            XCTAssertFalse(caps.canMove)
        }

        // Invalid moves: listings root and outbox cannot move anywhere
        XCTAssertFalse(snapshot.isValidMarketplaceMove(folderId: f.listingsRootId, destinationParentId: f.regularFolderId))
        XCTAssertFalse(snapshot.isValidMarketplaceMove(folderId: f.outboxId, destinationParentId: f.regularFolderId))

        // Stock and active version folders cannot move outside FT_MARKETPLACE_LISTINGS or to Trash
        XCTAssertFalse(
            snapshot.isValidMarketplaceMove(
                folderId: f.stockFolderId,
                destinationParentId: f.regularFolderId,
                activeVersionFolderIds: activeVersions
            )
        )
        XCTAssertFalse(
            snapshot.isValidMarketplaceMove(
                folderId: customActiveVersionId,
                destinationParentId: f.regularFolderId,
                activeVersionFolderIds: activeVersions
            )
        )
        XCTAssertFalse(
            snapshot.isValidMarketplaceMove(
                folderId: customActiveVersionId,
                destinationParentId: f.trashId,
                activeVersionFolderIds: activeVersions
            )
        )
        // Moving within FT_MARKETPLACE_LISTINGS is permitted by hierarchy rule
        XCTAssertTrue(
            snapshot.isValidMarketplaceMove(
                folderId: customActiveVersionId,
                destinationParentId: f.listingFolderId,
                activeVersionFolderIds: activeVersions
            )
        )

        let eligibleForActiveVersion = snapshot.eligibleMoveTargets(
            movingFolderId: customActiveVersionId,
            activeMarketplaceVersionFolderIds: activeVersions
        )
        XCTAssertFalse(eligibleForActiveVersion.contains { $0.id == f.regularFolderId })
        XCTAssertFalse(eligibleForActiveVersion.contains { $0.id == f.trashId })
    }

    // MARK: - 3. Pre-Activation Validation Rules

    func testValidatorPassesForValidListingWithStockFolder() {
        let f = makeMarketplaceInventoryFixture()
        let result = MarketplaceListingValidator.validate(
            listingFolderId: f.listingFolderId,
            versionFolderId: f.versionFolderId,
            in: f.snapshot
        )
        XCTAssertTrue(result.isValid)
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(
            MarketplaceListingValidator.computeStockCount(versionFolderId: f.versionFolderId, in: f.snapshot),
            2
        )
    }

    func testValidatorReportsMissingVersionEmptyFolderAndPermissionErrors() {
        let rootId = UUID()
        let listingsId = UUID()
        let emptyListingId = UUID()
        let badListingId = UUID()
        let badVersionId = UUID()

        let noTransferItem = InventoryItemInfo(
            id: UUID(),
            parentId: badVersionId,
            name: "No-Trans Object",
            assetType: 6,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let noCopyOutsideStock = InventoryItemInfo(
            id: UUID(),
            parentId: badVersionId,
            name: "No-Copy Loose",
            assetType: 6,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )
        let linkItem = InventoryItemInfo(
            id: UUID(),
            parentId: badVersionId,
            name: "Link Item",
            assetType: 24,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "Root", typeDefault: 8, version: 1),
                listingsId: InventoryFolderInfo(id: listingsId, parentId: rootId, name: "Marketplace Listings", typeDefault: 53, version: 1),
                emptyListingId: InventoryFolderInfo(id: emptyListingId, parentId: listingsId, name: "Empty Listing", typeDefault: -1, version: 1),
                badListingId: InventoryFolderInfo(id: badListingId, parentId: listingsId, name: "Bad Listing", typeDefault: -1, version: 1),
                badVersionId: InventoryFolderInfo(id: badVersionId, parentId: badListingId, name: "v1", typeDefault: 55, version: 1),
            ],
            items: [
                badVersionId: [noTransferItem, noCopyOutsideStock, linkItem],
            ],
            loaded: [rootId, listingsId, emptyListingId, badListingId, badVersionId]
        )

        let missingVersion = MarketplaceListingValidator.validate(
            listingFolderId: emptyListingId,
            versionFolderId: nil,
            in: snapshot
        )
        XCTAssertFalse(missingVersion.isValid)
        XCTAssertTrue(missingVersion.errors.contains { $0.code == .missingVersionFolder })

        let badResult = MarketplaceListingValidator.validate(
            listingFolderId: badListingId,
            versionFolderId: badVersionId,
            in: snapshot
        )
        XCTAssertFalse(badResult.isValid)
        let codes = Set(badResult.errors.map(\.code))
        XCTAssertTrue(codes.contains(.noTransferItem))
        XCTAssertTrue(codes.contains(.noCopyItemOutsideStock))
        XCTAssertTrue(codes.contains(.inventoryLinkNotAllowed))

        // Unlimited stock when no FT_MARKETPLACE_STOCK folder exists
        XCTAssertEqual(
            MarketplaceListingValidator.computeStockCount(versionFolderId: badVersionId, in: snapshot),
            -1
        )
    }

    // MARK: - 4. Capability URL Gating & Non-SLM Grid Degradation

    func testCapabilityURLGatingRejectsInsecureAndOpenSimGrids() {
        // Missing capability on OpenSim grid returns nil (never falls back to secondlife.com)
        XCTAssertNil(
            MarketplaceSlmClient.validatedCapabilityURL(
                from: ["InventoryAPIv3": "https://opensim.example/cap/inv"],
                policy: .publicOnly
            )
        )

        // Insecure HTTP rejected under publicOnly
        XCTAssertNil(
            MarketplaceSlmClient.validatedCapabilityURL(
                from: ["DirectDelivery": "http://sim.example.com/cap/slm"],
                policy: .publicOnly
            )
        )

        // Private IP rejected under publicOnly
        XCTAssertNil(
            MarketplaceSlmClient.validatedCapabilityURL(
                from: ["DirectDelivery": "https://127.0.0.1/cap/slm"],
                policy: .publicOnly
            )
        )

        // Valid HTTPS capability accepted
        let valid = MarketplaceSlmClient.validatedCapabilityURL(
            from: ["DirectDelivery": "https://simhost.agni.lindenlab.com/cap/1234"],
            policy: .publicOnly
        )
        XCTAssertEqual(valid?.absoluteString, "https://simhost.agni.lindenlab.com/cap/1234")

        // Web editor URL never falls back to secondlife.com when marketplaceBaseURL is nil
        let listing = MarketplaceListingTuple(
            listingFolderId: UUID(),
            listingId: 98765,
            isListed: true,
            name: "Product"
        )
        XCTAssertNil(MarketplaceSlmClient.webEditorURL(for: listing, marketplaceBaseURL: nil))
        let secondLifeBase = URL(string: "https://marketplace.secondlife.com/")!
        XCTAssertEqual(
            MarketplaceSlmClient.webEditorURL(for: listing, marketplaceBaseURL: secondLifeBase)?.absoluteString,
            "https://marketplace.secondlife.com/merchants/store/products/98765/edit"
        )
    }

    // MARK: - 5. CommerceInventoryStore SLM State Transitions & Cleanup

    func testStoreSlmLifecycleSyncMutationsAndDisconnectCleanup() async throws {
        let f = makeMarketplaceInventoryFixture()
        let unassociatedFolderId = UUID()
        var folders = f.snapshot.folders
        folders[unassociatedFolderId] = InventoryFolderInfo(
            id: unassociatedFolderId,
            parentId: f.listingsRootId,
            name: "Draft Boots",
            typeDefault: -1,
            version: 1
        )
        let snapshot = InventorySnapshot(
            rootId: f.rootId,
            folders: folders,
            items: f.snapshot.items,
            loaded: f.snapshot.loaded
        )

        let store = await MainActor.run {
            let s = CommerceInventoryStore()
            s.bindSession(
                hasActiveSession: true,
                selfId: UUID(),
                activeGridKey: "agni",
                activeSessionId: UUID(),
                marketplaceUrl: MarketplacePolicy.secondLifeMarketplaceURLString
            )
            s.applyCapabilities(["DirectDelivery": "https://simhost.agni.lindenlab.com/cap/slm"])
            s.applyInventorySnapshot(snapshot)
            return s
        }

        let isSupported = await MainActor.run { store.isMarketplaceSlmSupported }
        XCTAssertTrue(isSupported)

        // Track HTTP requests made through the store's transport
        final class RequestRecorder: @unchecked Sendable {
            var calls: [(method: String, path: String)] = []
        }
        let recorder = RequestRecorder()

        await MainActor.run {
            store.onPerformMarketplaceSlmRequest = { request in
                let url = request.url!
                let method = request.httpMethod ?? "GET"
                recorder.calls.append((method, url.path))

                if method == "GET" && url.path.hasSuffix("/merchant") {
                    let data = Data(#"{"is_merchant": true}"#.utf8)
                    return (data, self.makeHTTPResponse(url: url, statusCode: 200))
                }
                if method == "GET" && url.path.hasSuffix("/listings") {
                    let json = """
                    {
                      "listings": [
                        {
                          "id": 4201,
                          "listing_folder_id": "\(f.listingFolderId.uuidString.lowercased())",
                          "version_folder_id": "\(f.versionFolderId.uuidString.lowercased())",
                          "is_listed": false,
                          "count_on_hand": 2,
                          "name": "Cyber Jacket"
                        }
                      ]
                    }
                    """
                    return (json.data(using: .utf8)!, self.makeHTTPResponse(url: url, statusCode: 200))
                }
                if method == "POST" && url.path.hasSuffix("/listings") {
                    let json = """
                    {
                      "listing": {
                        "id": 4202,
                        "listing_folder_id": "\(unassociatedFolderId.uuidString.lowercased())",
                        "is_listed": false,
                        "count_on_hand": -1,
                        "name": "Draft Boots"
                      }
                    }
                    """
                    return (json.data(using: .utf8)!, self.makeHTTPResponse(url: url, statusCode: 201))
                }
                if method == "PUT" && url.path.hasSuffix("/listing/4201") {
                    let bodyObj = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]) ?? [:]
                    let inner = (bodyObj["listing"] as? [String: Any]) ?? [:]
                    let listed = (inner["is_listed"] as? Bool) ?? true
                    let count = (inner["count_on_hand"] as? Int) ?? 2
                    let json = """
                    {
                      "listing": {
                        "id": 4201,
                        "listing_folder_id": "\(f.listingFolderId.uuidString.lowercased())",
                        "version_folder_id": "\(f.versionFolderId.uuidString.lowercased())",
                        "is_listed": \(listed ? "true" : "false"),
                        "count_on_hand": \(count),
                        "name": "Cyber Jacket"
                      }
                    }
                    """
                    return (json.data(using: .utf8)!, self.makeHTTPResponse(url: url, statusCode: 200))
                }
                if method == "PUT" && url.path.hasSuffix("/listing/9999") {
                    let json = """
                    {
                      "listing": {
                        "id": 9999,
                        "listing_folder_id": "\(unassociatedFolderId.uuidString.lowercased())",
                        "is_listed": false,
                        "count_on_hand": -1,
                        "name": "Draft Boots"
                      }
                    }
                    """
                    return (json.data(using: .utf8)!, self.makeHTTPResponse(url: url, statusCode: 200))
                }
                if method == "DELETE" && url.path.hasSuffix("/listing/4202") {
                    return (Data(), self.makeHTTPResponse(url: url, statusCode: 204))
                }
                return (Data(), self.makeHTTPResponse(url: url, statusCode: 404))
            }
        }

        // 1. Initialize merchant
        let status = await store.initializeMarketplaceSLM()
        XCTAssertEqual(status, .merchant)

        // 2. Fetch listings & verify tab filtering (All=2, Inactive=1, Unassociated=1, Active=0)
        _ = try await store.fetchMarketplaceListings()
        let countsBefore = await MainActor.run {
            (
                all: store.marketplaceListings(matching: .all).count,
                active: store.marketplaceListings(matching: .active).count,
                inactive: store.marketplaceListings(matching: .inactive).count,
                unassociated: store.marketplaceListings(matching: .unassociated).count
            )
        }
        XCTAssertEqual(countsBefore.all, 2)
        XCTAssertEqual(countsBefore.active, 0)
        XCTAssertEqual(countsBefore.inactive, 1)
        XCTAssertEqual(countsBefore.unassociated, 1)

        // 3. Activate valid listing -> moves from Inactive to Active and protects version folder
        let activated = try await store.activateMarketplaceListing(folderId: f.listingFolderId, isListed: true)
        XCTAssertTrue(activated.isActive)
        let activeVersions = await MainActor.run { store.activeMarketplaceVersionFolderIds }
        XCTAssertEqual(activeVersions, [f.versionFolderId])

        // 4. Sync stock count & set version folder
        let syncedStock = try await store.syncMarketplaceStockCount(listingFolderId: f.listingFolderId)
        XCTAssertEqual(syncedStock.countOnHand, 2)
        let updatedVersion = try await store.setMarketplaceVersionFolder(
            listingFolderId: f.listingFolderId,
            versionFolderId: f.versionFolderId
        )
        XCTAssertEqual(updatedVersion.versionFolderId, f.versionFolderId)

        // 5. Create listing for unassociated folder, fail activation due to missing version folder, then delete
        let created = try await store.createMarketplaceListing(folderId: unassociatedFolderId, name: "Draft Boots")
        XCTAssertEqual(created.listingId, 4202)
        do {
            _ = try await store.activateMarketplaceListing(folderId: unassociatedFolderId, isListed: true)
            XCTFail("Expected validation failure for listing without version folder")
        } catch let err as MarketplaceSlmError {
            guard case .validationFailed(let issues) = err else {
                return XCTFail("Expected validationFailed, got \(err)")
            }
            XCTAssertTrue(issues.contains { $0.code == .missingVersionFolder })
        }

        try await store.deleteMarketplaceListing(folderId: unassociatedFolderId)
        let afterDelete = await MainActor.run { store.marketplaceListingsByFolderId[unassociatedFolderId] }
        XCTAssertNil(afterDelete)

        // 6. Associate existing listing ID
        let associated = try await store.associateMarketplaceListing(folderId: unassociatedFolderId, listingId: 9999)
        XCTAssertEqual(associated.listingId, 9999)

        // 7. Deactivate listing
        let deactivated = try await store.activateMarketplaceListing(folderId: f.listingFolderId, isListed: false)
        XCTAssertFalse(deactivated.isListed)

        // 8. Disconnect / clearPaymentState clears all cached merchant & listing state
        await MainActor.run {
            store.clearPaymentState()
            store.applyCapabilities([:])
        }
        let afterClear = await MainActor.run {
            (
                status: store.marketplaceMerchantStatus,
                listingsCount: store.marketplaceListingsByFolderId.count,
                error: store.marketplaceSyncError,
                validation: store.lastMarketplaceValidation,
                supported: store.isMarketplaceSlmSupported
            )
        }
        XCTAssertEqual(afterClear.status, .unknown)
        XCTAssertEqual(afterClear.listingsCount, 0)
        XCTAssertNil(afterClear.error)
        XCTAssertNil(afterClear.validation)
        XCTAssertFalse(afterClear.supported)
    }
}

// Session 1743: MarketplaceSlmError -> DirectDelivery banner
// mapping (c900 seam caller). Mappable cases use the localized
// labels; specific cases keep their own text; raw network prose
// never reaches the banner.
final class MarketplaceSlmErrorBannerTests: XCTestCase {
    func testMappableCasesUseDirectDeliveryLabels() {
        let labels = DirectDeliveryErrorLabels.english
        XCTAssertEqual(
            MarketplaceSlmError.capabilityUnavailable
                .bannerMessage(labels: labels),
            "Direct Delivery is not available on this region."
        )
        XCTAssertEqual(
            MarketplaceSlmError.invalidCapabilityURL
                .bannerMessage(labels: labels),
            "Direct Delivery Marketplace is not supported "
                + "on this grid."
        )
        XCTAssertEqual(
            MarketplaceSlmError.httpStatus(503)
                .bannerMessage(labels: labels),
            "Marketplace request failed (HTTP 503)."
        )
        XCTAssertEqual(
            MarketplaceSlmError.invalidResponse
                .bannerMessage(labels: labels),
            "Received an invalid response from Marketplace."
        )
    }

    func testNetworkErrorSuppressesRawProse() {
        let message = MarketplaceSlmError
            .networkError("NSURLErrorDomain -1009 secret host")
            .bannerMessage(labels: .english)
        XCTAssertEqual(
            message, "Failed to load Marketplace listings."
        )
        XCTAssertFalse(message.contains("NSURLErrorDomain"))
    }

    func testSpecificCasesKeepOwnText() {
        let labels = DirectDeliveryErrorLabels.english
        XCTAssertNil(
            MarketplaceSlmError.noActiveSession
                .directDeliveryFailure
        )
        XCTAssertNil(
            MarketplaceSlmError.notMerchant
                .directDeliveryFailure
        )
        XCTAssertNil(
            MarketplaceSlmError.listingNotAssociated
                .directDeliveryFailure
        )
        XCTAssertNil(
            MarketplaceSlmError.invalidListingId
                .directDeliveryFailure
        )
        XCTAssertEqual(
            MarketplaceSlmError.noActiveSession
                .bannerMessage(labels: labels),
            "Connect to a Second Life grid to manage "
                + "Marketplace listings."
        )
        XCTAssertEqual(
            MarketplaceSlmError.invalidListingId
                .bannerMessage(labels: labels),
            "Enter a valid positive Marketplace listing ID."
        )
    }
}
