import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ClientAoZhaoParserTests: XCTestCase {
    private func uuid(_ s: String) -> UUID { UUID(uuidString: s)! }

    // MARK: - Token mapping & parsing

    func testParsePipeDelimitedCommentsWhitespaceAndDeduplication() {
        let notecard = """
        # Commercial ZHAO II AO Configuration
           # Indented comment line

        [ Standing ]   Stand A | Stand B | Stand A |   | Stand C  \r
        [ Walking ] Walk 1 | Walk 2\r
        [ Standing ] Stand B | Stand D
        malformed line without brackets
        [   ] empty token
        [ Running ]
        """

        let parsed = ClientAoZhaoParser.parse(notecard)

        XCTAssertEqual(parsed.slotAnimations[.stand], ["Stand A", "Stand B", "Stand C", "Stand D"])
        XCTAssertEqual(parsed.slotAnimations[.walk], ["Walk 1", "Walk 2"])
        XCTAssertNil(parsed.slotAnimations[.run])
        XCTAssertTrue(parsed.unsupportedTokens.isEmpty)
    }

    func testParseMapsAllThirteenClientAoSlotsAndHoverAliases() {
        let notecard = """
        [ Standing ] A_Stand
        [ Walking ] A_Walk
        [ Running ] A_Run
        [ Flying ] A_Fly
        [ Hovering ] A_Hover
        [ Flying Up ] A_FlyUp
        [ Hovering Up ] A_HoverUp
        [ Flying Down ] A_FlyDown
        [ Hovering Down ] A_HoverDown
        [ Sitting ] A_Sit
        [ Sitting On Ground ] A_GroundSit
        [ Jumping ] A_Jump
        [ Crouching ] A_Crouch
        [ Turning Left ] A_TurnL
        [ Turning Right ] A_TurnR
        """

        let parsed = ClientAoZhaoParser.parse(notecard)

        XCTAssertEqual(parsed.slotAnimations.count, ClientAoSlot.allCases.count)
        XCTAssertEqual(parsed.slotAnimations[.stand], ["A_Stand"])
        XCTAssertEqual(parsed.slotAnimations[.walk], ["A_Walk"])
        XCTAssertEqual(parsed.slotAnimations[.run], ["A_Run"])
        XCTAssertEqual(parsed.slotAnimations[.fly], ["A_Fly"])
        XCTAssertEqual(parsed.slotAnimations[.hover], ["A_Hover"])
        XCTAssertEqual(parsed.slotAnimations[.flyUp], ["A_FlyUp", "A_HoverUp"])
        XCTAssertEqual(parsed.slotAnimations[.flyDown], ["A_FlyDown", "A_HoverDown"])
        XCTAssertEqual(parsed.slotAnimations[.sit], ["A_Sit"])
        XCTAssertEqual(parsed.slotAnimations[.groundSit], ["A_GroundSit"])
        XCTAssertEqual(parsed.slotAnimations[.jump], ["A_Jump"])
        XCTAssertEqual(parsed.slotAnimations[.crouch], ["A_Crouch"])
        XCTAssertEqual(parsed.slotAnimations[.turnLeft], ["A_TurnL"])
        XCTAssertEqual(parsed.slotAnimations[.turnRight], ["A_TurnR"])
        XCTAssertTrue(parsed.unsupportedTokens.isEmpty)
    }

    func testParseRecordsUnsupportedTokensWithoutBlockingSupportedSlots() {
        let notecard = """
        [ Standing ] Stand 1
        [ Falling ] Fall 1
        [ Typing ] Type 1
        [ falling ] Fall 2
        [ Landing ] Land 1
        [ Bogus ] Bogus 1
        [ Walking ] Walk 1
        """

        let parsed = ClientAoZhaoParser.parse(notecard)

        XCTAssertEqual(parsed.slotAnimations[.stand], ["Stand 1"])
        XCTAssertEqual(parsed.slotAnimations[.walk], ["Walk 1"])
        XCTAssertEqual(parsed.slotAnimations[.fall], ["Fall 1", "Fall 2"])
        XCTAssertEqual(parsed.slotAnimations[.typing], ["Type 1"])
        XCTAssertEqual(parsed.slotAnimations[.land], ["Land 1"])
        XCTAssertEqual(parsed.unsupportedTokens, ["Bogus"])
    }

    func testDefaultSetNameTrimsAndFallsBack() {
        XCTAssertEqual(
            ClientAoZhaoParser.defaultSetName(forNotecardName: "  Daily Bento AO  "),
            "Daily Bento AO"
        )
        XCTAssertEqual(
            ClientAoZhaoParser.defaultSetName(forNotecardName: "   "),
            "Imported ZHAO AO"
        )
    }

    // MARK: - Folder resolution (including AT_LINK and missing animations)

    func testResolveMatchesSiblingAnimationsLinksAndReportsMissingAndUnsupported() {
        let rootId = uuid("00000000-0000-0000-0000-000000000001")
        let aoFolderId = uuid("00000000-0000-0000-0000-000000000002")
        let archiveFolderId = uuid("00000000-0000-0000-0000-000000000003")

        let standItemId = uuid("11111111-1111-1111-1111-111111111111")
        let standAssetId = uuid("11111111-1111-1111-1111-111111111112")
        let linkedTargetItemId = uuid("22222222-2222-2222-2222-222222222221")
        let linkedTargetAssetId = uuid("22222222-2222-2222-2222-222222222222")
        let linkItemId = uuid("22222222-2222-2222-2222-222222222223")
        let notecardItemId = uuid("33333333-3333-3333-3333-333333333331")
        let notecardAssetId = uuid("33333333-3333-3333-3333-333333333332")

        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
            aoFolderId: InventoryFolderInfo(id: aoFolderId, parentId: rootId, name: "My Bento AO", typeDefault: -1, version: 1),
            archiveFolderId: InventoryFolderInfo(id: archiveFolderId, parentId: rootId, name: "Animations", typeDefault: InventoryAssetPickerLogic.assetAnimation, version: 1),
        ]

        let standItem = InventoryItemInfo(
            id: standItemId,
            parentId: aoFolderId,
            name: "Stand 1",
            assetType: InventoryAssetPickerLogic.assetAnimation,
            description: "",
            assetId: standAssetId
        )
        let linkedTarget = InventoryItemInfo(
            id: linkedTargetItemId,
            parentId: archiveFolderId,
            name: "Walk Target",
            assetType: InventoryAssetPickerLogic.assetAnimation,
            description: "",
            assetId: linkedTargetAssetId
        )
        let walkLink = InventoryItemInfo(
            id: linkItemId,
            parentId: aoFolderId,
            name: "Walk Alias",
            assetType: InventoryAssetPickerLogic.assetLink,
            description: "",
            assetId: linkedTargetItemId
        )
        let sameNameNotecard = InventoryItemInfo(
            id: notecardItemId,
            parentId: aoFolderId,
            name: "Missing Anim",
            assetType: InventoryAssetPickerLogic.assetNotecard,
            description: "",
            assetId: notecardAssetId
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                aoFolderId: [standItem, walkLink, sameNameNotecard],
                archiveFolderId: [linkedTarget],
            ],
            loaded: [rootId, aoFolderId, archiveFolderId]
        )

        let notecard = """
        [ Standing ] Stand 1 | Missing Anim
        [ Walking ] Walk Alias | Walk Target
        [ Falling ] Fall 1
        [ Typing ] Type 1
        """

        let parsed = ClientAoZhaoParser.parse(notecard)
        let result = ClientAoZhaoParser.resolve(parsed, in: snapshot, folderId: aoFolderId)

        XCTAssertEqual(result.importedAnimationCount, 2)
        XCTAssertEqual(result.populatedSlotCount, 2)
        XCTAssertEqual(
            result.slots[.stand],
            [ClientAoAnimEntry(itemId: standItemId, assetId: standAssetId, name: "Stand 1")]
        )
        // Walk Alias and Walk Target resolve to the same linked assetId and deduplicate.
        XCTAssertEqual(
            result.slots[.walk],
            [ClientAoAnimEntry(itemId: linkedTargetItemId, assetId: linkedTargetAssetId, name: "Walk Alias")]
        )
        XCTAssertEqual(result.missingAnimations, ["Missing Anim", "Fall 1", "Type 1"])
        XCTAssertTrue(result.unsupportedTokens.isEmpty)

        let summary = result.summaryMessage(setName: "My Bento AO")
        XCTAssertTrue(summary.contains("2 animations across 2 slots"))
        XCTAssertTrue(summary.contains("1 missing animation"))
        XCTAssertTrue(summary.contains("3 missing animations"))
    }

    // MARK: - Store bulk atomic import

    @MainActor
    func testClientAoStoreImportSetPersistsAtomicallyAndActivates() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClientAoZhaoImportTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ClientAoStore(account: "Zhao Tester", rootDirectory: tempDir)
        XCTAssertNil(store.importSet(name: "   ", slots: [:]))

        let standEntry = ClientAoAnimEntry(
            itemId: uuid("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1"),
            assetId: uuid("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2"),
            name: "Bento Stand"
        )
        let duplicateAssetEntry = ClientAoAnimEntry(
            itemId: uuid("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3"),
            assetId: uuid("aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2"),
            name: "Bento Stand Copy"
        )
        let walkEntry = ClientAoAnimEntry(
            itemId: uuid("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1"),
            assetId: uuid("bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2"),
            name: "Bento Walk"
        )

        let importedId = store.importSet(
            name: "  Commercial AO  ",
            slots: [
                .stand: [standEntry, duplicateAssetEntry],
                .walk: [walkEntry],
                .run: [],
            ]
        )
        XCTAssertNotNil(importedId)
        XCTAssertEqual(store.profile.activeSetId, importedId)
        XCTAssertEqual(store.profile.activeSet().name, "Commercial AO")
        XCTAssertEqual(store.profile.activeSet().animationsFor(.stand), [standEntry])
        XCTAssertEqual(store.profile.activeSet().animationsFor(.walk), [walkEntry])
        XCTAssertTrue(store.profile.activeSet().animationsFor(.run).isEmpty)

        // Reload from disk to confirm single atomic persistence and codec compatibility.
        let reloaded = ClientAoStore(account: "Zhao Tester", rootDirectory: tempDir)
        XCTAssertEqual(reloaded.profile.activeSetId, importedId)
        XCTAssertEqual(reloaded.profile.activeSet().animationsFor(.stand), [standEntry])
        XCTAssertEqual(reloaded.profile.activeSet().animationsFor(.walk), [walkEntry])
    }
}
