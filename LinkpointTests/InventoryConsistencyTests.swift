import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 179 — Android PR #22 ("Fix inventory
/// consistency and mutations", merge e70ddb41, v2.0.0.96):
/// the inventory consistency / mutation rules at the iOS
/// shell edge.
///
/// The trunk tests mirrored here:
/// - `refreshingFolderRemovesStaleSubtreesAndTheirCachedContents`
///   (InventoryMutationsSessionTest): a refresh drops the
///   locally-known subtree the server reply omits, with its
///   cached items and `loaded` entries.
/// - `createFolderRejectsResponsesWithoutANewFolderId`
///   (AisClientTest): a created id that is blank or equals the
///   parent is rejected.
/// - `invalidUdpInventoryIdsFailInsteadOfSilentlySkippingThePacket`:
///   ids are validated strictly, never skipped silently — the
///   shell's form is the snapshot builder dropping unparseable
///   UUIDs and `isValidCreatedFolderId` refusing the zero UUID.
///
/// The base halves (stale purge in `applyFetchReply`,
/// fail-loudly fetch parsing, createFolder `!= parentId`
/// check) are BF-179-1…BF-179-3; these tests pin the shell
/// side of the contract so the base landing and the shell
/// agree on the sets and the rule.
final class InventoryConsistencyTests: XCTestCase {
    private let rootId = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let userFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    private let childFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    private let siblingFolderId = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    private let itemId = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!

    /// root
    /// ├─ User (userFolderId)
    /// │  └─ Child (childFolderId, holds one cached notecard)
    /// └─ Sibling (siblingFolderId)
    private func makeSnapshot() -> InventorySnapshot {
        InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
                userFolderId: InventoryFolderInfo(id: userFolderId, parentId: rootId, name: "User", typeDefault: -1, version: 1),
                childFolderId: InventoryFolderInfo(id: childFolderId, parentId: userFolderId, name: "Child", typeDefault: -1, version: 1),
                siblingFolderId: InventoryFolderInfo(id: siblingFolderId, parentId: rootId, name: "Sibling", typeDefault: -1, version: 1),
            ],
            items: [childFolderId: [
                InventoryItemInfo(id: itemId, parentId: childFolderId, name: "Note", assetType: 7, description: "", assetId: nil),
            ]],
            loaded: [rootId, userFolderId, childFolderId, siblingFolderId]
        )
    }

    // MARK: - Stale-descendant purge set (trunk: refreshingFolderRemovesStaleSubtreesAndTheirCachedContents)

    func testStaleDescendantPurgeDropsHiddenSubtreeAndItsCachedContents() {
        let snapshot = makeSnapshot()
        // Refreshing root; the server reply carries only root and
        // Sibling — User and its Child subtree are gone.
        let stale = snapshot.staleDescendantIds(under: rootId, serverFolderIds: [rootId, siblingFolderId])
        XCTAssertEqual(stale, [userFolderId, childFolderId])
        // The cached contents live under the purged folders, so
        // the caller must drop them with the folders.
        XCTAssertNotNil(snapshot.items[childFolderId])
        XCTAssertTrue(snapshot.loaded.contains(userFolderId))
        XCTAssertTrue(snapshot.loaded.contains(childFolderId))
        // The surviving sibling is untouched.
        XCTAssertFalse(stale.contains(siblingFolderId))
        XCTAssertFalse(stale.contains(rootId))
    }

    func testStaleDescendantPurgeEmptyWhenNothingHidden() {
        let snapshot = makeSnapshot()
        let stale = snapshot.staleDescendantIds(
            under: rootId,
            serverFolderIds: [rootId, userFolderId, childFolderId, siblingFolderId]
        )
        XCTAssertTrue(stale.isEmpty)
    }

    func testStaleDescendantPurgeIsScopedToTheRefreshedParent() {
        let snapshot = makeSnapshot()
        // Refreshing User only; the reply carries User and Child.
        // Sibling is not a descendant of User, so it is never in
        // the set even though the reply omits it.
        let stale = snapshot.staleDescendantIds(under: userFolderId, serverFolderIds: [userFolderId, childFolderId])
        XCTAssertTrue(stale.isEmpty)
        // And a refresh of User that omits Child purges Child alone.
        let staleChild = snapshot.staleDescendantIds(under: userFolderId, serverFolderIds: [userFolderId])
        XCTAssertEqual(staleChild, [childFolderId])
    }

    // MARK: - Created-folder id validation (trunk: createFolderRejectsResponsesWithoutANewFolderId)

    func testCreatedFolderIdAcceptsARealNewId() {
        let fresh = UUID()
        XCTAssertTrue(InventorySnapshot.isValidCreatedFolderId(fresh, parentId: rootId))
    }

    func testCreatedFolderIdRejectsTheParentId() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(rootId, parentId: rootId))
    }

    func testCreatedFolderIdRejectsTheZeroUUID() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(InventorySnapshot.zeroUUID, parentId: rootId))
    }

    func testCreatedFolderIdRejectsNil() {
        XCTAssertFalse(InventorySnapshot.isValidCreatedFolderId(nil, parentId: rootId))
    }
}
