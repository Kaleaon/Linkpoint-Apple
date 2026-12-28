// InventoryLinkManagerTests.swift — Unit tests for WearableLayerOrderCodec,
// InventoryLinkScanner, and InventoryLinkManagerCoordinator.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

private actor MockInventoryLinkTransport: InventoryLinkOperationTransport {
    enum Mode: Sendable {
        case succeed
        case partialCreateFirstOnly
        case throwCreateError
        case partialDeleteFirstOnly
        case failAllDeletes
    }

    var mode: Mode = .succeed
    var log: [String] = []
    var createdRequests: [(UUID, AisLinkRequest)] = []
    var deletedIds: [UUID] = []
    var onFolderCreate: (@Sendable (UUID) async -> Void)?

    init(
        mode: Mode = .succeed,
        onFolderCreate: (@Sendable (UUID) async -> Void)? = nil
    ) {
        self.mode = mode
        self.onFolderCreate = onFolderCreate
    }

    func createLinks(folderId: UUID, requests: [AisLinkRequest]) async throws -> [UUID?] {
        log.append("create:\(folderId.uuidString.lowercased()):\(requests.count)")
        for req in requests {
            createdRequests.append((folderId, req))
        }
        if let onFolderCreate {
            await onFolderCreate(folderId)
        }
        switch mode {
        case .throwCreateError:
            throw NSError(domain: "LinkManagerTest", code: 500, userInfo: [NSLocalizedDescriptionKey: "AIS error"])
        case .partialCreateFirstOnly:
            return requests.indices.map { index in
                index == 0 ? UUID() : nil
            }
        case .succeed, .partialDeleteFirstOnly, .failAllDeletes:
            return requests.map { _ in UUID() }
        }
    }

    func deleteItem(itemId: UUID, parentFolderId: UUID) async throws -> Bool {
        log.append("delete:\(itemId.uuidString.lowercased())")
        deletedIds.append(itemId)
        switch mode {
        case .failAllDeletes:
            return false
        case .partialDeleteFirstOnly:
            return deletedIds.count == 1
        case .succeed, .partialCreateFirstOnly, .throwCreateError:
            return true
        }
    }

    func snapshotLog() -> [String] { log }
    func snapshotCreatedRequests() -> [(UUID, AisLinkRequest)] { createdRequests }
    func snapshotDeletedIds() -> [UUID] { deletedIds }
}

final class InventoryLinkManagerTests: XCTestCase {
    private let rootId = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private let clothingId = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
    private let cofId = UUID(uuidString: "00000000-0000-4000-8000-000000000046")!
    private let myOutfitsId = UUID(uuidString: "00000000-0000-4000-8000-000000000048")!
    private let outfitSummerId = UUID(uuidString: "00000000-0000-4000-8000-000000000049")!
    private let outfitClubId = UUID(uuidString: "00000000-0000-4000-8000-000000000050")!
    private let libRootId = UUID(uuidString: "00000000-0000-4000-8000-000000000100")!
    private let libOutfitsId = UUID(uuidString: "00000000-0000-4000-8000-000000000105")!

    private var sourceBody: InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000010")!,
            parentId: clothingId,
            name: "Mesh Body v5.3",
            assetType: InventoryLinkScanner.assetClothing,
            description: "Old body",
            assetId: UUID(uuidString: "20000000-0000-4000-8000-000000000010")!,
            invType: InventoryLinkScanner.invTypeWearable,
            flags: 4
        )
    }

    private var replacementBody: InventoryItemInfo {
        InventoryItemInfo(
            id: UUID(uuidString: "10000000-0000-4000-8000-000000000011")!,
            parentId: clothingId,
            name: "Mesh Body v5.4",
            assetType: InventoryLinkScanner.assetClothing,
            description: "Updated body",
            assetId: UUID(uuidString: "20000000-0000-4000-8000-000000000011")!,
            invType: InventoryLinkScanner.invTypeWearable,
            flags: 4
        )
    }

    private func baseFolders() -> [UUID: InventoryFolderInfo] {
        [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
            clothingId: InventoryFolderInfo(id: clothingId, parentId: rootId, name: "Clothing", typeDefault: 5, version: 1),
            cofId: InventoryFolderInfo(id: cofId, parentId: rootId, name: "Current Outfit", typeDefault: 46, version: 1),
            myOutfitsId: InventoryFolderInfo(id: myOutfitsId, parentId: rootId, name: "My Outfits", typeDefault: 48, version: 1),
            outfitSummerId: InventoryFolderInfo(id: outfitSummerId, parentId: myOutfitsId, name: "Summer Casual Outfit", typeDefault: 47, version: 1),
            outfitClubId: InventoryFolderInfo(id: outfitClubId, parentId: myOutfitsId, name: "Club Neon Outfit", typeDefault: 47, version: 1),
            libRootId: InventoryFolderInfo(id: libRootId, parentId: nil, name: "Library", typeDefault: 8, version: 1),
            libOutfitsId: InventoryFolderInfo(id: libOutfitsId, parentId: libRootId, name: "Starter Outfits", typeDefault: 47, version: 1),
        ]
    }

    private func makeLink(
        id: UUID,
        parentId: UUID,
        targetId: UUID?,
        name: String = "Link",
        assetType: Int = InventoryLinkScanner.assetLink,
        description: String = ""
    ) -> InventoryItemInfo {
        InventoryItemInfo(
            id: id,
            parentId: parentId,
            name: name,
            assetType: assetType,
            description: description,
            assetId: targetId,
            invType: InventoryLinkScanner.invTypeWearable
        )
    }

    // MARK: - WearableLayerOrderCodec

    func testWearableLayerOrderCodecFormatAndParse() {
        XCTAssertEqual(WearableLayerOrderCodec.format(wearableType: .shirt, layerIndex: 0), "@400")
        XCTAssertEqual(WearableLayerOrderCodec.format(wearableType: .tattoo, layerIndex: 12), "@1412")
        XCTAssertNil(WearableLayerOrderCodec.format(wearableType: .shape, layerIndex: 0))
        XCTAssertNil(WearableLayerOrderCodec.format(wearableType: .physics, layerIndex: 0))
        XCTAssertNil(WearableLayerOrderCodec.format(wearableType: .shirt, layerIndex: -1))
        XCTAssertNil(WearableLayerOrderCodec.format(wearableType: .shirt, layerIndex: 100))

        let parsed = WearableLayerOrderCodec.parse("  @1402 ")
        XCTAssertEqual(parsed, WearableLayerOrder(wearableType: .tattoo, layerIndex: 2))
        XCTAssertEqual(WearableLayerOrderCodec.parseForSlot("@1402", slot: .tattoo), 2)
        XCTAssertNil(WearableLayerOrderCodec.parseForSlot("@1402", slot: .shirt))
        XCTAssertNil(WearableLayerOrderCodec.parseForSlot("@000", slot: .shape))
        XCTAssertNil(WearableLayerOrderCodec.parse("plain text"))
        XCTAssertNil(WearableLayerOrderCodec.parse("@40"))
        XCTAssertNil(WearableLayerOrderCodec.parse("@9900"))
    }

    func testWearableLayerOrderCodecSortBySlotOrderPreservesUnorderedRelativeOrder() {
        let entries: [(String, WearableResolutionPolicy.Slot, String)] = [
            ("Unordered A", .tattoo, ""),
            ("Layer 2", .tattoo, "@1402"),
            ("Unordered B", .tattoo, "custom"),
            ("Layer 0", .tattoo, "@1400"),
            ("Shape", .shape, "@000"),
        ]
        let sorted = WearableLayerOrderCodec.sortBySlotOrder(
            entries,
            slotOf: { $0.1 },
            descriptionOf: { $0.2 }
        )
        XCTAssertEqual(sorted.map(\.0), ["Layer 0", "Layer 2", "Unordered A", "Unordered B", "Shape"])
    }

    // MARK: - InventoryLinkScanner.findAllLinks

    func testFindAllLinksMatchesDirectFolderChainBrokenSelfAndLibrary() {
        let summerLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: "Mesh Body v5.3",
            description: "@401"
        )
        let chainedLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000004")!,
            parentId: outfitClubId,
            targetId: summerLink.id,
            name: "Chained Body Link"
        )
        let cofLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
            parentId: cofId,
            targetId: sourceBody.id,
            name: "Mesh Body v5.3"
        )
        let libraryLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000005")!,
            parentId: libOutfitsId,
            targetId: sourceBody.id,
            name: "Library Body Link"
        )
        let folderLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000003")!,
            parentId: outfitClubId,
            targetId: clothingId,
            name: "Clothing Folder Link",
            assetType: InventoryLinkScanner.assetLinkFolder
        )
        let brokenSelfLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000006")!,
            parentId: outfitSummerId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "Broken Null Link"
        )

        let folders = baseFolders()
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                clothingId: [sourceBody],
                outfitSummerId: [summerLink, brokenSelfLink],
                outfitClubId: [chainedLink, folderLink],
                cofId: [cofLink],
                libOutfitsId: [libraryLink],
            ],
            loaded: Set(folders.keys)
        )

        let itemMatches = InventoryLinkScanner.findAllLinks(in: snapshot, targetId: sourceBody.id)
        XCTAssertEqual(itemMatches.count, 4)
        // Mutable outfit links sort before COF and Library links.
        XCTAssertEqual(itemMatches[0].linkItem.id, chainedLink.id)
        XCTAssertEqual(itemMatches[1].linkItem.id, summerLink.id)
        XCTAssertEqual(itemMatches[1].folderBreadcrumb, "My Outfits / Summer Casual Outfit")
        XCTAssertTrue(itemMatches[1].isInMyOutfits)
        XCTAssertTrue(itemMatches[1].preservesWearableLayerOrder)
        XCTAssertTrue(itemMatches[1].isMutableInBulk)

        let protectedIds = Set(itemMatches.suffix(2).map(\.linkItem.id))
        XCTAssertEqual(protectedIds, [cofLink.id, libraryLink.id])
        XCTAssertTrue(itemMatches.suffix(2).allSatisfy { !$0.isMutableInBulk })

        let folderMatches = InventoryLinkScanner.findAllLinks(in: snapshot, targetId: clothingId)
        XCTAssertEqual(folderMatches.count, 1)
        XCTAssertEqual(folderMatches[0].linkItem.id, folderLink.id)

        let brokenSelfMatches = InventoryLinkScanner.findAllLinks(in: snapshot, targetId: brokenSelfLink.id)
        XCTAssertEqual(brokenSelfMatches.count, 1)
        XCTAssertEqual(brokenSelfMatches[0].linkItem.id, brokenSelfLink.id)
    }

    // MARK: - InventoryLinkScanner.findBrokenLinks

    func testFindBrokenLinksSuppressesTargetMissingOnPartialCrawlAndRespectsScope() {
        let missingTargetId = UUID(uuidString: "99999999-0000-4000-8000-000000000099")!
        let missingFolderId = UUID(uuidString: "99999999-0000-4000-8000-000000000098")!
        let cycleAId = UUID(uuidString: "30000000-0000-4000-8000-000000000010")!
        let cycleBId = UUID(uuidString: "30000000-0000-4000-8000-000000000011")!

        let unresolvedInOutfit = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
            parentId: outfitSummerId,
            targetId: missingTargetId,
            name: "Possibly Unloaded Item"
        )
        let zeroTargetInOutfit = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
            parentId: outfitSummerId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "Zero UUID Link"
        )
        let selfCycleId = UUID(uuidString: "30000000-0000-4000-8000-000000000003")!
        let selfCycleInClothing = makeLink(
            id: selfCycleId,
            parentId: clothingId,
            targetId: selfCycleId,
            name: "Self Cycle Link"
        )
        let cycleA = makeLink(id: cycleAId, parentId: outfitClubId, targetId: cycleBId, name: "Cycle A")
        let cycleB = makeLink(id: cycleBId, parentId: outfitClubId, targetId: cycleAId, name: "Cycle B")
        let brokenFolderLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000004")!,
            parentId: clothingId,
            targetId: missingFolderId,
            name: "Missing Folder Shortcut",
            assetType: InventoryLinkScanner.assetLinkFolder
        )
        let brokenLibraryLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000005")!,
            parentId: libOutfitsId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "Broken Library Link"
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders(),
            items: [
                outfitSummerId: [unresolvedInOutfit, zeroTargetInOutfit],
                outfitClubId: [cycleA, cycleB],
                clothingId: [selfCycleInClothing, brokenFolderLink],
                libOutfitsId: [brokenLibraryLink],
            ],
            loaded: [rootId, outfitSummerId, outfitClubId]
        )

        // Partial crawl: unresolved non-zero targets MUST NOT be flagged as targetMissing.
        let partialAll = InventoryLinkScanner.findBrokenLinks(
            in: snapshot,
            scope: .allInventory,
            isCrawlComplete: false
        )
        let partialById = Dictionary(uniqueKeysWithValues: partialAll.map { ($0.linkItem.id, $0.reason) })
        XCTAssertNil(partialById[unresolvedInOutfit.id])
        XCTAssertNil(partialById[brokenFolderLink.id])
        XCTAssertNil(partialById[brokenLibraryLink.id])
        XCTAssertEqual(partialById[zeroTargetInOutfit.id], .nullOrZeroTarget)
        XCTAssertEqual(partialById[selfCycleId], .selfOrCycle)
        XCTAssertEqual(partialById[cycleAId], .selfOrCycle)
        XCTAssertEqual(partialById[cycleBId], .selfOrCycle)

        // Complete crawl + MY_OUTFITS scope: excludes clothingId entries, includes outfit unresolved.
        let completeOutfits = InventoryLinkScanner.findBrokenLinks(
            in: snapshot,
            scope: .myOutfits,
            isCrawlComplete: true
        )
        let completeOutfitIds = Set(completeOutfits.map(\.linkItem.id))
        XCTAssertEqual(completeOutfitIds, [unresolvedInOutfit.id, zeroTargetInOutfit.id, cycleAId, cycleBId])

        // Complete crawl + ALL_INVENTORY scope: includes all 6 personal broken links, excludes Library.
        let completeAll = InventoryLinkScanner.findBrokenLinks(
            in: snapshot,
            scope: .allInventory,
            isCrawlComplete: true
        )
        XCTAssertEqual(completeAll.count, 6)
        XCTAssertFalse(completeAll.contains { $0.linkItem.id == brokenLibraryLink.id })
    }

    // MARK: - Wearable layer order preservation in replacement request

    func testBuildReplacementLinkRequestPreservesStackableLayerOrderOnly() {
        let stackableLink = makeLink(
            id: UUID(),
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: sourceBody.name,
            description: " @402 "
        )
        let req1 = InventoryLinkScanner.buildReplacementLinkRequest(
            existingLink: stackableLink,
            replacementTarget: replacementBody
        )
        XCTAssertEqual(req1.description, "@402")
        XCTAssertEqual(req1.invType, InventoryLinkScanner.invTypeWearable)
        XCTAssertEqual(req1.targetId, replacementBody.id.uuidString.lowercased())

        let nonStackableLink = makeLink(
            id: UUID(),
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: sourceBody.name,
            description: "@000"
        )
        let req2 = InventoryLinkScanner.buildReplacementLinkRequest(
            existingLink: nonStackableLink,
            replacementTarget: replacementBody
        )
        XCTAssertEqual(req2.description, replacementBody.description)
    }

    func testResolveReplacementDescriptionViaPlanner() {
        // Valid stackable token (whitespace-padded) is preserved
        // trimmed, exactly as before the planner routing.
        let padded = makeLink(
            id: UUID(), parentId: outfitSummerId,
            targetId: sourceBody.id, name: sourceBody.name,
            description: "  @1401\n")
        XCTAssertEqual(
            InventoryLinkScanner.resolveReplacementDescription(
                existingLink: padded,
                replacementTarget: replacementBody),
            "@1401")
        // Invalid / non-token descriptions fall back to the
        // replacement target's own description.
        for bad in ["", "plain text", "@40", "@99900", "@402x"] {
            let link = makeLink(
                id: UUID(), parentId: outfitSummerId,
                targetId: sourceBody.id, name: sourceBody.name,
                description: bad)
            XCTAssertEqual(
                InventoryLinkScanner
                    .resolveReplacementDescription(
                        existingLink: link,
                        replacementTarget: replacementBody),
                replacementBody.description, bad)
        }
        // Non-stackable slot token never carries over.
        let physics = makeLink(
            id: UUID(), parentId: outfitSummerId,
            targetId: sourceBody.id, name: sourceBody.name,
            description: "@1500")
        XCTAssertEqual(
            InventoryLinkScanner.resolveReplacementDescription(
                existingLink: physics,
                replacementTarget: replacementBody),
            replacementBody.description)
    }

    // MARK: - InventoryLinkManagerCoordinator.replaceLinks

    func testReplaceLinksCreatesBeforeDeletingSkipsCofAndLibraryAndPreservesLayerOrder() async {
        let summerLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!,
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: sourceBody.name,
            description: "@402"
        )
        let cofLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!,
            parentId: cofId,
            targetId: sourceBody.id,
            name: sourceBody.name
        )
        let libraryLink = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000003")!,
            parentId: libOutfitsId,
            targetId: sourceBody.id,
            name: sourceBody.name
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders(),
            items: [
                clothingId: [sourceBody, replacementBody],
                outfitSummerId: [summerLink],
                cofId: [cofLink],
                libOutfitsId: [libraryLink],
            ],
            loaded: Set(baseFolders().keys)
        )

        let transport = MockInventoryLinkTransport(mode: .succeed)
        let coordinator = InventoryLinkManagerCoordinator(transport: transport)
        let result = await coordinator.replaceLinks(
            in: snapshot,
            links: [summerLink, cofLink, libraryLink],
            replacementTarget: replacementBody
        )

        XCTAssertEqual(result.succeededCount, 1)
        XCTAssertEqual(result.skippedCount, 2)
        XCTAssertEqual(result.failedCount, 0)
        XCTAssertFalse(result.cancelled)
        XCTAssertEqual(result.affectedFolderIds, [outfitSummerId])
        XCTAssertTrue(result.errors.isEmpty)

        let log = await transport.snapshotLog()
        XCTAssertEqual(log.count, 2)
        XCTAssertTrue(log[0].hasPrefix("create:\(outfitSummerId.uuidString.lowercased()):1"))
        XCTAssertEqual(log[1], "delete:\(summerLink.id.uuidString.lowercased())")

        let requests = await transport.snapshotCreatedRequests()
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests[0].1.description, "@402")
    }

    func testReplaceLinksPartialCreateNeverDeletesUnverifiedSlot() async {
        let linkA = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000010")!,
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: "Link A"
        )
        let linkB = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000011")!,
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: "Link B"
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders(),
            items: [outfitSummerId: [linkA, linkB]],
            loaded: Set(baseFolders().keys)
        )

        let transport = MockInventoryLinkTransport(mode: .partialCreateFirstOnly)
        let coordinator = InventoryLinkManagerCoordinator(transport: transport)
        let result = await coordinator.replaceLinks(
            in: snapshot,
            links: [linkA, linkB],
            replacementTarget: replacementBody
        )

        XCTAssertEqual(result.succeededCount, 1)
        XCTAssertEqual(result.failedCount, 1)
        XCTAssertEqual(result.errors.map(\.kind), [.partialCreate])

        let deletedIds = await transport.snapshotDeletedIds()
        XCTAssertEqual(deletedIds, [linkA.id])
    }

    func testReplaceLinksCancellationStopsBetweenFolderChunks() async {
        let linkSummer = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000021")!,
            parentId: outfitSummerId,
            targetId: sourceBody.id,
            name: "Summer Link"
        )
        let linkClub = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000022")!,
            parentId: outfitClubId,
            targetId: sourceBody.id,
            name: "Club Link"
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders(),
            items: [
                outfitSummerId: [linkSummer],
                outfitClubId: [linkClub],
            ],
            loaded: Set(baseFolders().keys)
        )

        let transport = MockInventoryLinkTransport(mode: .succeed)
        let coordinator = InventoryLinkManagerCoordinator(transport: transport)

        let task = Task {
            await coordinator.replaceLinks(
                in: snapshot,
                links: [linkSummer, linkClub],
                replacementTarget: replacementBody,
                onProgress: { progress in
                    if progress.completedFolders == 1 {
                        withUnsafeCurrentTask { $0?.cancel() }
                    }
                }
            )
        }
        let result = await task.value

        XCTAssertTrue(result.cancelled)
        XCTAssertEqual(result.succeededCount, 1)
        XCTAssertEqual(result.affectedFolderIds, [outfitSummerId])
        let deletedIds = await transport.snapshotDeletedIds()
        XCTAssertEqual(deletedIds, [linkSummer.id])
    }

    // MARK: - InventoryLinkManagerCoordinator.deleteLinks

    func testDeleteLinksSkipsCofAndLibraryAndReportsPartialDeleteFailure() async {
        let brokenA = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000031")!,
            parentId: outfitSummerId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "Broken A"
        )
        let brokenB = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000032")!,
            parentId: outfitSummerId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "Broken B"
        )
        let cofBroken = makeLink(
            id: UUID(uuidString: "30000000-0000-4000-8000-000000000033")!,
            parentId: cofId,
            targetId: InventoryLinkScanner.nullUUID,
            name: "COF Broken"
        )
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: baseFolders(),
            items: [
                outfitSummerId: [brokenA, brokenB],
                cofId: [cofBroken],
            ],
            loaded: Set(baseFolders().keys)
        )

        let transport = MockInventoryLinkTransport(mode: .partialDeleteFirstOnly)
        let coordinator = InventoryLinkManagerCoordinator(transport: transport)
        let result = await coordinator.deleteLinks(
            in: snapshot,
            links: [brokenA, brokenB, cofBroken]
        )

        XCTAssertEqual(result.succeededCount, 1)
        XCTAssertEqual(result.skippedCount, 1)
        XCTAssertEqual(result.failedCount, 1)
        XCTAssertFalse(result.cancelled)
        XCTAssertEqual(result.affectedFolderIds, [outfitSummerId])
        XCTAssertEqual(result.errors.map(\.kind), [.partialDelete])
    }
}

/// c1194: WearableLayerOrderPlanner (appearance layer-order
/// audit; Android WearableLayerOrderPlanner parity).
final class WearableLayerOrderPlannerC1194Tests:
    XCTestCase {
    private func uuid(_ suffix: String) -> UUID {
        UUID(
            uuidString:
                "40000000-0000-4000-8000-0000000000\(suffix)")!
    }

    func testPlanFiltersAndOrders() {
        let plan = WearableLayerOrderPlanner.plan(
            targetIdsBySlot: [
                (slot: .shape, targetIds: [uuid("01")]),
                (slot: .shirt, targetIds: [
                    WearableLayerOrderPlanner.nullUuid,
                    uuid("02"), uuid("03"),
                ]),
                (slot: .tattoo, targetIds: []),
                (slot: .physics, targetIds: [uuid("04")]),
            ])
        XCTAssertEqual(
            plan.orderedTargetIdsBySlot.map(\.slot), [.shirt])
        XCTAssertEqual(
            plan.orderedTargetIdsBySlot.first?.targetIds,
            [uuid("02"), uuid("03")])
        XCTAssertEqual(
            plan.descriptionsByTargetId[uuid("02")], "@400")
        XCTAssertEqual(
            plan.descriptionsByTargetId[uuid("03")], "@401")
        XCTAssertNil(plan.descriptionsByTargetId[uuid("01")])
    }

    func testResolveLinkDescriptionPrecedence() {
        let target = uuid("05")
        XCTAssertEqual(
            WearableLayerOrderPlanner.resolveLinkDescription(
                slot: .shirt, targetId: target,
                desiredDescriptions: [target: "@401"],
                cofLinkDescription: "@400",
                fallbackDescription: "fallback"),
            "@401")
        XCTAssertEqual(
            WearableLayerOrderPlanner.resolveLinkDescription(
                slot: .shirt, targetId: target,
                desiredDescriptions: [:],
                cofLinkDescription: "@400",
                fallbackDescription: "fallback"),
            "@400")
        XCTAssertEqual(
            WearableLayerOrderPlanner.resolveLinkDescription(
                slot: .shirt, targetId: target,
                desiredDescriptions: [:],
                cofLinkDescription: "@1400",
                fallbackDescription: "fallback"),
            "fallback")
        XCTAssertEqual(
            WearableLayerOrderPlanner.resolveLinkDescription(
                slot: .shape, targetId: target,
                desiredDescriptions: [target: "@000"],
                cofLinkDescription: "@000",
                fallbackDescription: "fallback"),
            "fallback")
        XCTAssertEqual(
            WearableLayerOrderPlanner.resolveLinkDescription(
                slot: nil, targetId: target,
                desiredDescriptions: [target: "@400"],
                fallbackDescription: "fallback"),
            "fallback")
    }

    func testPlanReplacementPreservesIndexAndAppends() {
        let current = [
            WearableSlotLayers(
                slot: .shirt,
                layers: [uuid("06"), uuid("07")]),
        ]
        let replaced = WearableLayerOrderPlanner
            .planReplacement(
                currentWearables: current, slot: .shirt,
                newWorn: uuid("08"),
                replacedItemId: uuid("06"),
                itemIdOf: { $0 })
        XCTAssertEqual(
            replaced.first?.layers, [uuid("08"), uuid("07")])
        let appended = WearableLayerOrderPlanner
            .planReplacement(
                currentWearables: current, slot: .tattoo,
                newWorn: uuid("09"), replacedItemId: nil,
                itemIdOf: { $0 })
        XCTAssertEqual(
            appended.map(\.slot), [.shirt, .tattoo])
        XCTAssertEqual(appended.last?.layers, [uuid("09")])
        let deduped = WearableLayerOrderPlanner
            .planReplacement(
                currentWearables: current, slot: .shirt,
                newWorn: uuid("06"), replacedItemId: nil,
                itemIdOf: { $0 })
        XCTAssertEqual(
            deduped.first?.layers, [uuid("07"), uuid("06")])
    }

    func testReconcileWithCofSortsStackableOnly() {
        let worn = [
            WearableSlotLayers(
                slot: .tattoo,
                layers: [uuid("0A"), uuid("0B")]),
            WearableSlotLayers(
                slot: .shape, layers: [uuid("0C")]),
        ]
        let cof: [(Int, String, UUID)] = [
            (24, "@1401", uuid("0A")),
            (24, "@1400", uuid("0B")),
            (24, "custom", uuid("0B")),
            (25, "@1400", uuid("0A")),
        ]
        let reconciled = WearableLayerOrderPlanner
            .reconcileWithCof(
                wornWearables: worn, cofItems: cof,
                assetTypeOf: { $0.0 },
                descriptionOf: { $0.1 },
                resolveTargetId: { $0.2 },
                itemIdOf: { $0 })
        XCTAssertEqual(
            reconciled.first?.layers, [uuid("0B"), uuid("0A")])
        XCTAssertEqual(reconciled.last?.layers, [uuid("0C")])
    }
}
