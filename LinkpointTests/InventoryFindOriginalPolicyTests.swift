// Mirror cycle 675 (iOS): Find Original resolution tests.
// Android origin PR #1086 (head 1b80152c). UNVERIFIED-ON-APPLE.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryFindOriginalPolicyTests: XCTestCase {
    private let rootId = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    private let userId = UUID(uuidString: "10000000-0000-4000-8000-000000000002")!
    private let childId = UUID(uuidString: "10000000-0000-4000-8000-000000000003")!
    private let libraryRootId = UUID(uuidString: "10000000-0000-4000-8000-000000000004")!
    private let libraryChildId = UUID(uuidString: "10000000-0000-4000-8000-000000000005")!
    private let shirtId = UUID(uuidString: "20000000-0000-4000-8000-000000000001")!
    private let linkId = UUID(uuidString: "20000000-0000-4000-8000-000000000002")!
    private let link2Id = UUID(uuidString: "20000000-0000-4000-8000-000000000003")!
    private let folderLinkId = UUID(uuidString: "20000000-0000-4000-8000-000000000004")!
    private let missingId = UUID(uuidString: "20000000-0000-4000-8000-000000000099")!

    private func folder(_ id: UUID, _ parent: UUID?) -> InventoryFolderInfo {
        InventoryFolderInfo(id: id, parentId: parent, name: "F",
                            typeDefault: -1, version: 1)
    }

    private func item(_ id: UUID, parent: UUID, type: Int,
                      asset: UUID? = nil,
                      owner: UUID? = nil) -> InventoryItemInfo {
        if let owner {
            return InventoryItemInfo(id: id, parentId: parent, name: "I",
                                     assetType: type, description: "",
                                     assetId: asset, ownerId: owner)
        }
        return InventoryItemInfo(id: id, parentId: parent, name: "I",
                                 assetType: type, description: "",
                                 assetId: asset)
    }

    private func state(items: [InventoryItemInfo],
                       loaded: Set<UUID>? = nil) -> InventorySnapshot {
        let folders = [rootId: folder(rootId, nil),
                       userId: folder(userId, rootId),
                       childId: folder(childId, userId),
                       libraryRootId: folder(libraryRootId, nil),
                       libraryChildId: folder(libraryChildId, libraryRootId)]
        var byParent: [UUID: [InventoryItemInfo]] = [:]
        for entry in items { byParent[entry.parentId, default: []].append(entry) }
        return InventorySnapshot(rootId: rootId, folders: folders,
                                 items: byParent,
                                 loaded: loaded ?? Set(folders.keys))
    }

    func testCanFindOriginalOnlyForLinks() {
        let link = item(linkId, parent: userId, type: 24, asset: shirtId)
        let folderLink = item(folderLinkId, parent: userId, type: 25,
                              asset: childId)
        let shirt = item(shirtId, parent: childId, type: 5)
        XCTAssertTrue(InventoryFindOriginalPolicy.canFindOriginal(link))
        XCTAssertTrue(InventoryFindOriginalPolicy.canFindOriginal(folderLink))
        XCTAssertFalse(InventoryFindOriginalPolicy.canFindOriginal(shirt))
    }

    func testDirectLinkResolvesWithNavigationPath() {
        let shirt = item(shirtId, parent: childId, type: 5)
        let link = item(linkId, parent: userId, type: 24, asset: shirtId)
        let result = InventoryFindOriginalPolicy.resolve(
            state: state(items: [shirt, link]), item: link)
        XCTAssertEqual(result, .resolved(targetId: shirtId, isFolder: false,
                                         isLibrary: false,
                                         navigationPath: [userId, childId]))
    }

    func testChainedLinkAndLinkToFolderLinkResolve() {
        let shirt = item(shirtId, parent: userId, type: 5)
        let inner = item(link2Id, parent: userId, type: 24, asset: shirtId)
        let outer = item(linkId, parent: userId, type: 24, asset: link2Id)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [shirt, inner, outer]), item: outer),
            .resolved(targetId: shirtId, isFolder: false, isLibrary: false,
                      navigationPath: [userId]))
        let folderLink = item(folderLinkId, parent: userId, type: 25,
                              asset: childId)
        let viaLink = item(linkId, parent: userId, type: 24,
                           asset: folderLinkId)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [folderLink, viaLink]), item: viaLink),
            .resolved(targetId: childId, isFolder: true, isLibrary: false,
                      navigationPath: [userId]))
    }

    func testFolderLinkToRootChildHasEmptyPath() {
        let folderLink = item(folderLinkId, parent: userId, type: 25,
                              asset: userId)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [folderLink]), item: folderLink),
            .resolved(targetId: userId, isFolder: true, isLibrary: false,
                      navigationPath: []))
    }

    func testMissingTargetNotYetLoadedThenBroken() {
        let link = item(linkId, parent: userId, type: 24, asset: missingId)
        let snap = state(items: [link], loaded: [rootId])
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(state: snap, item: link),
            .notYetLoaded(targetId: missingId, isFolder: false))
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: snap, item: link, isCrawlComplete: true),
            .broken(targetId: missingId, isFolder: false))
        let folderLink = item(folderLinkId, parent: userId, type: 25,
                              asset: missingId)
        // Non-empty skeleton + incomplete crawl: notYetLoaded
        // (Android empty-skeleton defect not copied).
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [folderLink], loaded: [rootId]),
                item: folderLink),
            .notYetLoaded(targetId: missingId, isFolder: true))
    }

    func testCycleSelfAndInvalidLinksAreBroken() {
        let a = item(linkId, parent: userId, type: 24, asset: link2Id)
        let b = item(link2Id, parent: userId, type: 24, asset: linkId)
        let cyclic = InventoryFindOriginalPolicy.resolve(
            state: state(items: [a, b], loaded: [rootId]), item: a)
        if case .broken = cyclic {} else { XCTFail("cycle: \(cyclic)") }
        let selfLink = item(linkId, parent: userId, type: 24, asset: linkId)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [selfLink], loaded: [rootId]),
                item: selfLink),
            .broken(targetId: linkId, isFolder: false))
        let nilLink = item(linkId, parent: userId, type: 24)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [nilLink], loaded: [rootId]),
                item: nilLink),
            .broken(targetId: nil, isFolder: false))
        let zeroLink = item(linkId, parent: userId, type: 25,
                            asset: InventoryFindOriginalPolicy.zeroUuid)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [zeroLink], loaded: [rootId]),
                item: zeroLink),
            .broken(targetId: InventoryFindOriginalPolicy.zeroUuid,
                    isFolder: true))
    }

    func testRevealByIdPlainLinkMissingAndZero() {
        let shirt = item(shirtId, parent: childId, type: 5)
        let link = item(linkId, parent: userId, type: 24, asset: shirtId)
        let snap = state(items: [shirt, link], loaded: [rootId])
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolveRevealTargetById(
                state: snap, itemId: shirtId),
            .resolved(targetId: shirtId, isFolder: false, isLibrary: false,
                      navigationPath: [userId, childId]))
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolveRevealTargetById(
                state: snap, itemId: linkId),
            .resolved(targetId: shirtId, isFolder: false, isLibrary: false,
                      navigationPath: [userId, childId]))
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolveRevealTargetById(
                state: snap, itemId: missingId),
            .notYetLoaded(targetId: missingId, isFolder: false))
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolveRevealTargetById(
                state: snap, itemId: missingId, isCrawlComplete: true),
            .broken(targetId: missingId, isFolder: false))
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolveRevealTargetById(
                state: snap,
                itemId: InventoryFindOriginalPolicy.zeroUuid),
            .broken(targetId: InventoryFindOriginalPolicy.zeroUuid,
                    isFolder: false))
    }

    func testLibraryFolderAndOwnerVerdicts() {
        let libItem = item(shirtId, parent: libraryChildId, type: 5)
        let link = item(linkId, parent: userId, type: 24, asset: shirtId)
        XCTAssertEqual(
            InventoryFindOriginalPolicy.resolve(
                state: state(items: [libItem, link]), item: link,
                libraryRootId: libraryRootId),
            .resolved(targetId: shirtId, isFolder: false, isLibrary: true,
                      navigationPath: [libraryChildId]))
        let orphan = item(shirtId, parent: missingId, type: 5,
                          owner: libraryRootId)
        XCTAssertTrue(InventoryFindOriginalPolicy.isLibraryItem(
            state: state(items: [orphan]), item: orphan,
            libraryRootId: nil, libraryOwnerId: libraryRootId))
        XCTAssertFalse(InventoryFindOriginalPolicy.isLibraryItem(
            state: state(items: [orphan]), item: orphan,
            libraryRootId: nil, libraryOwnerId: nil))
    }

    func testPresentationNavigateLibraryLoadingBroken() {
        XCTAssertEqual(InventoryFindOriginalPolicy.presentation(for: .resolved(targetId: shirtId, isFolder: false, isLibrary: false, navigationPath: [userId, childId]), linkName: "Shirt link"), .navigate(targetId: shirtId, isFolder: false, navigationPath: [userId, childId]))
        XCTAssertEqual(InventoryFindOriginalPolicy.presentation(for: .resolved(targetId: shirtId, isFolder: false, isLibrary: true, navigationPath: []), linkName: "Shirt link"), .libraryUnsupported(message: "The original of Shirt link is in the Library, which cannot be opened here yet."))
        XCTAssertEqual(InventoryFindOriginalPolicy.presentation(for: .notYetLoaded(targetId: shirtId, isFolder: false), linkName: "Shirt link"), .stillLoading(message: "The original of Shirt link has not loaded yet. Try again once inventory finishes loading."))
        XCTAssertEqual(InventoryFindOriginalPolicy.presentation(for: .broken(targetId: nil, isFolder: true), linkName: "Folder link"), .brokenLink(message: "The original of Folder link could not be found. The link may be broken."))
    }
}
