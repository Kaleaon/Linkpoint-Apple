// Mirror cycle 499 — inventory Recent / asset-chip / Give policy tests.
// Android origin: PR #280 InventoryGiveAndFilterTest +
// InventoryActionLogicTest cases, translated to iOS, plus the defect
// fixes documented in the policy file.
// UNVERIFIED-ON-APPLE: no Xcode/swift on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryRecentGivePolicyTests: XCTestCase {
    private let root = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private let trash = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    private let userFolder = UUID(uuidString: "00000000-0000-0000-0000-000000000005")!
    private let unloaded = UUID(uuidString: "00000000-0000-0000-0000-000000000006")!
    private let now: Int64 = 1_800_000_000

    private func folder(_ id: UUID, _ name: String, type: Int = -1) -> InventoryFolderInfo {
        InventoryFolderInfo(id: id, parentId: root, name: name,
                            typeDefault: type, version: 1)
    }

    private func item(_ name: String, parent: UUID, assetType: Int = 6,
                      owner: UInt32 = InventoryPermissions.permAll,
                      created: Int32 = 0,
                      description: String = "") -> InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(), parentId: parent, name: name, assetType: assetType,
            description: description, assetId: nil, ownerMask: owner,
            creationDate: created
        )
    }

    private func snapshot(items: [UUID: [InventoryItemInfo]]) -> InventorySnapshot {
        InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, "My Inventory", type: 8),
                      trash: folder(trash, "Trash", type: 14),
                      userFolder: folder(userFolder, "Stuff"),
                      unloaded: folder(unloaded, "Later")],
            items: items,
            loaded: [root, trash, userFolder]
        )
    }

    func testTimeWindowCutoffs() {
        XCTAssertEqual(InventoryRecentTimeWindow.last24Hours.cutoffEpochSec(
            nowEpochSec: now, loginEpochSec: nil
        ), now - 86_400)
        XCTAssertEqual(InventoryRecentTimeWindow.last7Days.cutoffEpochSec(
            nowEpochSec: now, loginEpochSec: nil
        ), now - 7 * 86_400)
        XCTAssertEqual(InventoryRecentTimeWindow.last30Days.cutoffEpochSec(
            nowEpochSec: now, loginEpochSec: nil
        ), now - 30 * 86_400)
        XCTAssertEqual(InventoryRecentTimeWindow.sinceLogin.cutoffEpochSec(
            nowEpochSec: now, loginEpochSec: now - 100
        ), now - 100)
        XCTAssertNil(InventoryRecentTimeWindow.sinceLogin.cutoffEpochSec(
            nowEpochSec: now, loginEpochSec: nil
        ))
    }

    func testRecentItemsWindowTrashUnknownAndQuery() {
        let fresh = item("fresh", parent: userFolder, created: Int32(now - 60))
        let old = item("old", parent: userFolder, created: Int32(now - 90_000))
        let unknown = item("unknown", parent: userFolder, created: 0)
        let trashed = item("junk", parent: trash, created: Int32(now - 60))
        let state = snapshot(items: [userFolder: [fresh, old, unknown],
                                     trash: [trashed]])
        XCTAssertEqual(InventoryRecentGivePolicy.recentItems(
            state: state, window: .last24Hours, nowEpochSec: now,
            loginEpochSec: nil
        ).map(\.name), ["fresh"])
        XCTAssertTrue(InventoryRecentGivePolicy.recentItems(
            state: state, window: .sinceLogin, nowEpochSec: now,
            loginEpochSec: nil
        ).isEmpty)
        XCTAssertEqual(InventoryRecentGivePolicy.recentItems(
            state: state, window: .last30Days, nowEpochSec: now,
            loginEpochSec: nil, query: "OLD"
        ).map(\.name), ["old"])
    }

    func testChipsCatalogToggleAndFilter() {
        XCTAssertEqual(InventoryRecentGivePolicy.assetTypeChips.map(\.assetType),
                       [5, 6, 3, 7, 0, 20, 21, 10, 1])
        var selected: Set<Int> = []
        selected = InventoryRecentGivePolicy.togglingChip(
            InventoryRecentGivePolicy.assetTypeChips[0], in: selected
        )
        selected = InventoryRecentGivePolicy.togglingChip(
            InventoryRecentGivePolicy.assetTypeChips[8], in: selected
        )
        XCTAssertEqual(selected, [5, 1])
        selected = InventoryRecentGivePolicy.togglingChip(
            InventoryRecentGivePolicy.assetTypeChips[0], in: selected
        )
        XCTAssertEqual(selected, [1])
        let shirt = item("shirt", parent: userFolder, assetType: 5)
        let bell = item("bell", parent: userFolder, assetType: 1)
        let state = snapshot(items: [userFolder: [shirt, bell]])
        XCTAssertEqual(InventoryRecentGivePolicy.filterAndSort(
            state: state, items: [shirt, bell], selectedAssetTypes: [1],
            sortOrder: .nameAscending
        ).map(\.name), ["bell"])
    }

    func testSortOrdersAndUnloadedCount() {
        let b = item("beta", parent: userFolder, created: Int32(now - 10))
        let a = item("Alpha", parent: userFolder, created: Int32(now - 20))
        XCTAssertEqual(InventoryRecentGivePolicy.sorted(
            [b, a], sortOrder: .nameAscending
        ).map(\.name), ["Alpha", "beta"])
        XCTAssertEqual(InventoryRecentGivePolicy.sorted(
            [a, b], sortOrder: .newestFirst
        ).map(\.name), ["beta", "Alpha"])
        XCTAssertEqual(InventoryRecentGivePolicy.unloadedFolderCount(
            state: snapshot(items: [:])
        ), 1)
    }

    func testRelativeAge() {
        XCTAssertNil(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: 0, nowEpochSec: now
        ))
        XCTAssertEqual(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: Int32(now - 30), nowEpochSec: now
        ), .justNow)
        XCTAssertEqual(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: Int32(now - 120), nowEpochSec: now
        ), .minutes(2))
        XCTAssertEqual(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: Int32(now - 7_200), nowEpochSec: now
        ), .hours(2))
        XCTAssertEqual(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: Int32(now - 3 * 86_400), nowEpochSec: now
        ), .days(3))
        XCTAssertEqual(InventoryRecentGivePolicy.relativeAge(
            creationDateSec: Int32(now - 65 * 86_400), nowEpochSec: now
        ), .months(2))
    }

    func testGiveDecisionGuardsAndNoCopy() {
        let me = UUID()
        let other = UUID()
        let gift = item("gift", parent: userFolder,
                        owner: InventoryPermissions.permTransfer
                            | InventoryPermissions.permCopy)
        let noCopy = item("one-off", parent: userFolder,
                          owner: InventoryPermissions.permTransfer)
        let noTransfer = item("keep", parent: userFolder,
                              owner: InventoryPermissions.permCopy)
        let link = item("link", parent: userFolder, assetType: 24)
        let trashed = item("junk", parent: trash)
        let state = snapshot(items: [userFolder: [gift, noCopy, noTransfer, link],
                                     trash: [trashed]])
        func decide(_ it: InventoryItemInfo, to: UUID,
                    connected: Bool = true) -> InventoryGiveDecision {
            InventoryRecentGivePolicy.giveDecision(
                state: state, item: it, recipientId: to, selfId: me,
                isConnected: connected
            )
        }
        XCTAssertEqual(decide(gift, to: other),
                       .allowed(requiresNoCopyConfirm: false,
                                removesLocalCopyAfterConfirmedSend: false))
        XCTAssertEqual(decide(noCopy, to: other),
                       .allowed(requiresNoCopyConfirm: true,
                                removesLocalCopyAfterConfirmedSend: true))
        XCTAssertEqual(decide(gift, to: other, connected: false),
                       .denied(.notConnected))
        XCTAssertEqual(decide(gift, to: InventoryStreaming.nullUuid),
                       .denied(.invalidRecipient))
        XCTAssertEqual(decide(gift, to: me), .denied(.selfRecipient))
        XCTAssertEqual(decide(link, to: other), .denied(.isLink))
        XCTAssertEqual(decide(noTransfer, to: other),
                       .denied(.noTransferPermission))
        XCTAssertEqual(decide(trashed, to: other), .denied(.inTrash))
    }

    func testReceivedViewModeAndInboxFilteringComposition() {
        XCTAssertEqual(InventoryRecentViewMode.allCases, [.all, .recent, .received])

        let inboxId = UUID(uuidString: "00000000-0000-0000-0000-000000000050")!
        let dress = item("Zebra Dress", parent: inboxId, assetType: 5, created: Int32(now - 10))
        let boots = item("Alpha Boots", parent: inboxId, assetType: 5, created: Int32(now - 50))
        let crate = item("Beta Crate", parent: inboxId, assetType: 6, created: Int32(now - 5))
        let state = InventorySnapshot(
            rootId: root,
            folders: [root: folder(root, "My Inventory", type: 8),
                      trash: folder(trash, "Trash", type: 14),
                      inboxId: folder(inboxId, "Received Items", type: 50)],
            items: [inboxId: [dress, boots, crate]],
            loaded: [root, trash]
        )

        XCTAssertEqual(InventoryTabsPolicy.receivedItemsFolderId(state), inboxId)
        XCTAssertFalse(state.loaded.contains(inboxId))
        XCTAssertEqual(InventoryRecentGivePolicy.unloadedFolderCount(state: state), 1)

        let inboxEntries = InventoryTabsPolicy.resolveVisibleEntries(
            state: state, currentFolderId: inboxId, query: "",
            filter: InventoryFilterState(tab: .inbox)
        )
        let clothingAlphabetical = InventoryRecentGivePolicy.filterAndSort(
            state: state, items: inboxEntries.items, selectedAssetTypes: [5],
            sortOrder: .nameAscending
        )
        XCTAssertEqual(clothingAlphabetical.map(\.name), ["Alpha Boots", "Zebra Dress"])

        let allNewest = InventoryRecentGivePolicy.filterAndSort(
            state: state, items: inboxEntries.items, selectedAssetTypes: [],
            sortOrder: .newestFirst
        )
        XCTAssertEqual(allNewest.map(\.name), ["Beta Crate", "Zebra Dress", "Alpha Boots"])
    }
}
