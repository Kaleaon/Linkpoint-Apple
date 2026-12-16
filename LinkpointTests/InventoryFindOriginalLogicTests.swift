// InventoryFindOriginalLogicTests.swift — Unit tests for Inventory "Find Original"
// link eligibility and cycle-safe resolution across My Inventory, Current Outfit,
// Trash, and Library.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryFindOriginalLogicTests: XCTestCase {
    // MARK: - canFindOriginal

    func testCanFindOriginalMatchesAssetLinkAndLinkFolderAcrossContainers() {
        let cofId = UUID()
        let trashId = UUID()
        let libraryFolderId = UUID()

        let cofItemLink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Jacket Link",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: UUID()
        )
        let trashFolderLink = InventoryItemInfo(
            id: UUID(),
            parentId: trashId,
            name: "Trashed Outfit Folder Link",
            assetType: InventoryFindOriginalLogic.assetLinkFolder,
            description: "",
            assetId: UUID()
        )
        let libraryItemLink = InventoryItemInfo(
            id: UUID(),
            parentId: libraryFolderId,
            name: "Library Link",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: UUID()
        )
        let regularClothing = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Original Shirt",
            assetType: 5,
            description: "",
            assetId: UUID()
        )
        let folder = InventoryFolderInfo(
            id: UUID(),
            parentId: nil,
            name: "Clothing",
            typeDefault: -1,
            version: 1
        )

        XCTAssertTrue(InventoryFindOriginalLogic.canFindOriginal(item: cofItemLink))
        XCTAssertTrue(InventoryFindOriginalLogic.canFindOriginal(item: trashFolderLink))
        XCTAssertTrue(InventoryFindOriginalLogic.canFindOriginal(item: libraryItemLink))
        XCTAssertTrue(InventoryFindOriginalLogic.canFindOriginal(target: .item(cofItemLink)))
        XCTAssertFalse(InventoryFindOriginalLogic.canFindOriginal(item: regularClothing))
        XCTAssertFalse(InventoryFindOriginalLogic.canFindOriginal(target: .item(regularClothing)))
        XCTAssertFalse(InventoryFindOriginalLogic.canFindOriginal(target: .folder(folder)))
    }

    // MARK: - Single-Hop & Folder Links

    func testResolveSingleHopItemLink() {
        let rootId = UUID()
        let clothingId = UUID()
        let cofId = UUID()

        let original = InventoryItemInfo(
            id: UUID(),
            parentId: clothingId,
            name: "Leather Jacket",
            assetType: 5,
            description: "",
            assetId: UUID()
        )
        let link = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Leather Jacket",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: original.id
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                clothingId: InventoryFolderInfo(id: clothingId, parentId: rootId, name: "Clothing", typeDefault: 5, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            ],
            items: [
                clothingId: [original],
                cofId: [link],
            ],
            loaded: [rootId, clothingId, cofId]
        )

        let result = InventoryFindOriginalLogic.resolveFindOriginal(item: link, in: snapshot)
        guard case .resolved(let target, let containerId, let path, let isInLibrary) = result else {
            XCTFail("Expected .resolved, got \(result)")
            return
        }
        XCTAssertEqual(target, .item(original))
        XCTAssertEqual(containerId, clothingId)
        XCTAssertEqual(path, [clothingId])
        XCTAssertFalse(isInLibrary)

        let reveal = InventoryFindOriginalLogic.makeRevealRequest(from: result)
        XCTAssertEqual(reveal?.targetId, original.id)
        XCTAssertEqual(reveal?.containerFolderId, clothingId)
        XCTAssertEqual(reveal?.isFolder, false)
    }

    func testResolveSingleHopFolderLink() {
        let rootId = UUID()
        let myOutfitsId = UUID()
        let outfitFolderId = UUID()
        let cofId = UUID()

        let outfitFolder = InventoryFolderInfo(
            id: outfitFolderId,
            parentId: myOutfitsId,
            name: "Summer Look",
            typeDefault: -1,
            version: 1
        )
        let folderLink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Summer Look",
            assetType: InventoryFindOriginalLogic.assetLinkFolder,
            description: "",
            assetId: outfitFolderId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
                outfitFolderId: outfitFolder,
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            ],
            items: [cofId: [folderLink]],
            loaded: [rootId, myOutfitsId, outfitFolderId, cofId]
        )

        let result = InventoryFindOriginalLogic.resolveFindOriginal(item: folderLink, in: snapshot)
        guard case .resolved(let target, let containerId, let path, let isInLibrary) = result else {
            XCTFail("Expected .resolved, got \(result)")
            return
        }
        XCTAssertEqual(target, .folder(outfitFolder))
        XCTAssertEqual(containerId, myOutfitsId)
        XCTAssertEqual(path, [myOutfitsId])
        XCTAssertFalse(isInLibrary)
    }

    // MARK: - Chained & Cyclic Links

    func testResolveChainedLinksFollowsToOriginal() {
        let rootId = UUID()
        let folderId = UUID()

        let original = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Boots",
            assetType: 6,
            description: "",
            assetId: UUID()
        )
        let linkB = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Boots Link B",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: original.id
        )
        let linkA = InventoryItemInfo(
            id: UUID(),
            parentId: folderId,
            name: "Boots Link A",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: linkB.id
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Objects", typeDefault: -1, version: 1),
            ],
            items: [folderId: [original, linkB, linkA]],
            loaded: [rootId, folderId]
        )

        let result = InventoryFindOriginalLogic.resolveFindOriginal(item: linkA, in: snapshot)
        guard case .resolved(let target, _, _, _) = result else {
            XCTFail("Expected .resolved for chained link, got \(result)")
            return
        }
        XCTAssertEqual(target, .item(original))
    }

    func testResolveCyclicLinksReturnsBrokenCyclicLink() {
        let rootId = UUID()
        let folderId = UUID()
        let idA = UUID()
        let idB = UUID()

        let linkA = InventoryItemInfo(
            id: idA,
            parentId: folderId,
            name: "Cycle A",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: idB
        )
        let linkB = InventoryItemInfo(
            id: idB,
            parentId: folderId,
            name: "Cycle B",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: idA
        )
        let selfLinkId = UUID()
        let selfLink = InventoryItemInfo(
            id: selfLinkId,
            parentId: folderId,
            name: "Self Cycle",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: selfLinkId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                folderId: InventoryFolderInfo(id: folderId, parentId: rootId, name: "Links", typeDefault: -1, version: 1),
            ],
            items: [folderId: [linkA, linkB, selfLink]],
            loaded: [rootId, folderId]
        )

        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: linkA, in: snapshot),
            .broken(reason: .cyclicLink)
        )
        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: selfLink, in: snapshot),
            .broken(reason: .cyclicLink)
        )
    }

    // MARK: - Library, Unloaded & Broken Targets

    func testResolveLibraryTargetSetsIsInLibraryTrue() {
        let userRootId = UUID()
        let cofId = UUID()
        let libRootId = UUID()
        let libClothingId = UUID()

        let libraryItem = InventoryItemInfo(
            id: UUID(),
            parentId: libClothingId,
            name: "Classic Avatar Shirt",
            assetType: 5,
            description: "",
            assetId: UUID()
        )
        let cofLink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Classic Avatar Shirt",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: libraryItem.id
        )

        let userSnapshot = InventorySnapshot(
            rootId: userRootId,
            folders: [
                userRootId: InventoryFolderInfo(id: userRootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: userRootId, name: "Current Outfit", typeDefault: 46, version: 1),
            ],
            items: [cofId: [cofLink]],
            loaded: [userRootId, cofId]
        )
        let librarySnapshot = InventorySnapshot(
            rootId: libRootId,
            folders: [
                libRootId: InventoryFolderInfo(id: libRootId, parentId: nil, name: "Library", typeDefault: 5, version: 1),
                libClothingId: InventoryFolderInfo(id: libClothingId, parentId: libRootId, name: "Clothing", typeDefault: -1, version: 1),
            ],
            items: [libClothingId: [libraryItem]],
            loaded: [libRootId, libClothingId]
        )

        let result = InventoryFindOriginalLogic.resolveFindOriginal(
            item: cofLink,
            in: userSnapshot,
            librarySnapshot: librarySnapshot
        )
        guard case .resolved(let target, let containerId, let path, let isInLibrary) = result else {
            XCTFail("Expected .resolved for Library item, got \(result)")
            return
        }
        XCTAssertEqual(target, .item(libraryItem))
        XCTAssertEqual(containerId, libClothingId)
        XCTAssertEqual(path, [libClothingId])
        XCTAssertTrue(isInLibrary)
    }

    func testResolveReturnsNotYetLoadedWhenUnloadedFoldersExist() {
        let rootId = UUID()
        let cofId = UUID()
        let unloadedFolderId = UUID()
        let missingTargetId = UUID()

        let link = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Unloaded Hat",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: missingTargetId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
                unloadedFolderId: InventoryFolderInfo(id: unloadedFolderId, parentId: rootId, name: "Accessories", typeDefault: -1, version: 1),
            ],
            items: [cofId: [link]],
            loaded: [rootId, cofId]
        )

        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: link, in: snapshot),
            .notYetLoaded(targetId: missingTargetId, isFolder: false)
        )
    }

    func testResolveReturnsBrokenWhenAllFoldersLoadedOrAssetIdMissing() {
        let rootId = UUID()
        let cofId = UUID()

        let brokenMissing = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Deleted Shoes",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: UUID()
        )
        let brokenNullUuid = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Null Link",
            assetType: InventoryFindOriginalLogic.assetLink,
            description: "",
            assetId: InventoryFindOriginalLogic.nullUUID
        )
        let notALink = InventoryItemInfo(
            id: UUID(),
            parentId: cofId,
            name: "Plain Item",
            assetType: 5,
            description: "",
            assetId: UUID()
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            ],
            items: [cofId: [brokenMissing, brokenNullUuid, notALink]],
            loaded: [rootId, cofId]
        )

        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: brokenMissing, in: snapshot),
            .broken(reason: .missingTarget)
        )
        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: brokenNullUuid, in: snapshot),
            .broken(reason: .missingTargetId)
        )
        XCTAssertEqual(
            InventoryFindOriginalLogic.resolveFindOriginal(item: notALink, in: snapshot),
            .broken(reason: .notALink)
        )
    }
}
