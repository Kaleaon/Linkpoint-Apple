import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 593 (iOS): LLEmbeddedItems preservation
// vectors for Android PR #806. UNVERIFIED-ON-APPLE.

final class NotecardEmbeddedItemsPolicyTests: XCTestCase {
    private typealias P = NotecardEmbeddedItemsPolicy

    private let block = Array((
        "LLEmbeddedItems version 1\n{\ncount 1\n{\n"
            + "ext char index 0\ninv_item\t0\n\t{\n"
            + "\tname\tEmbedded Landmark|\n\t}\n}\n}"
    ).utf8)

    private func wire(body: String, block: [UInt8]) -> [UInt8] {
        Array("Linden text version 2\n{\n".utf8) + block
            + Array("\nText length \(Array(body.utf8).count)\n".utf8)
            + Array(body.utf8) + Array("\n}\n".utf8)
    }

    func testParseCapturesBlockAndCountVerbatim() {
        let parsed = NotecardParser.parse(wire(body: "Hello", block: block))
        XCTAssertEqual(parsed.bodyText, "Hello")
        XCTAssertEqual(parsed.embeddedItemCount, 1)
        XCTAssertEqual(parsed.embeddedItemsBlock, block)
        XCTAssertTrue(parsed.embeddedSectionPresent)
    }

    func testInnerCountAndTextLengthDecoysIgnored() {
        let decoy = Array((
            "LLEmbeddedItems version 1\n{\ncount 2\n{\n"
                + "ext char index 0\ninv_item\t0\n\t{\n"
                + "\tname\tcount 99 Text length 3|\n\t}\n}\n"
                + "{\next char index 5\ninv_item\t0\n\t{\n"
                + "\tname\tSecond|\n\t}\n}\n}"
        ).utf8)
        let parsed = NotecardParser.parse(wire(body: "real body", block: decoy))
        XCTAssertEqual(parsed.bodyText, "real body")
        XCTAssertEqual(parsed.embeddedItemCount, 2)
        XCTAssertEqual(parsed.embeddedItemsBlock, decoy)
    }

    func testEncodeWritesBlockVerbatimAndRoundTrips() {
        let encoded = NotecardParser.encodeLindenNotecard(
            "Edited", embeddedItemsBlock: block
        )
        let reparsed = NotecardParser.parse(encoded)
        XCTAssertEqual(reparsed.bodyText, "Edited")
        XCTAssertEqual(reparsed.embeddedItemCount, 1)
        XCTAssertEqual(reparsed.embeddedItemsBlock, block)
    }

    func testEncodeWithoutBlockKeepsCountZeroGolden() {
        XCTAssertEqual(
            NotecardParser.encodeLindenNotecard("hi"),
            Array(("Linden text version 2\n{\n"
                    + "LLEmbeddedItems version 1\n{\ncount 0\n}\n"
                    + "Text length 2\nhi\n}\n").utf8)
        )
        XCTAssertEqual(
            NotecardParser.encodeLindenNotecard(
                "hi", embeddedItemsBlock: []
            ),
            NotecardParser.encodeLindenNotecard("hi")
        )
    }

    func testCrlfBlockPreservedByteExact() {
        let crlfBlock = Array((
            "LLEmbeddedItems version 1\r\n{\r\ncount 1\r\n{\r\n"
                + "ext char index 0\r\ninv_item\t0\r\n\t{\r\n"
                + "\tname\tCRLF Landmark|\r\n\t}\r\n}\r\n}"
        ).utf8)
        let body = "Line A\r\nLine B"
        let bytes = Array("Linden text version 2\r\n{\r\n".utf8)
            + crlfBlock
            + Array("\r\nText length \(Array(body.utf8).count)\r\n".utf8)
            + Array(body.utf8) + Array("\r\n}\r\n".utf8)
        let parsed = NotecardParser.parse(bytes)
        XCTAssertEqual(parsed.bodyText, "Line A\nLine B")
        XCTAssertEqual(parsed.embeddedItemCount, 1)
        XCTAssertEqual(parsed.embeddedItemsBlock, crlfBlock)
        let reparsed = NotecardParser.parse(
            NotecardParser.encodeLindenNotecard(
                "Line C", embeddedItemsBlock: parsed.embeddedItemsBlock
            )
        )
        XCTAssertEqual(reparsed.embeddedItemsBlock, crlfBlock)
    }

    func testPlainAndEmptyHaveNoEmbeddedSection() {
        let plain: [UInt8] = [0xEF, 0xBB, 0xBF]
            + Array("Plain OpenSim text asset".utf8)
        let parsed = NotecardParser.parse(plain)
        XCTAssertEqual(parsed.bodyText, "Plain OpenSim text asset")
        XCTAssertNil(parsed.embeddedItemsBlock)
        XCTAssertEqual(parsed.embeddedItemCount, 0)
        XCTAssertFalse(parsed.embeddedSectionPresent)
        XCTAssertEqual(NotecardParser.parse([]).bodyText, "")
        XCTAssertEqual(NotecardParser.extractBodyText(wire(body: "x", block: block)), "x")
    }

    func testInvalidCountStillPreservesBlock() {
        let bad = Array((
            "LLEmbeddedItems version 1\n{\ncount -4\n{\n"
                + "ext char index 0\n}\n}"
        ).utf8)
        let parsed = NotecardParser.parse(wire(body: "b", block: bad))
        XCTAssertEqual(parsed.embeddedItemCount, 0)
        XCTAssertEqual(parsed.embeddedItemsBlock, bad)
        XCTAssertEqual(
            P.notice(embeddedItemCount: 0, hasEmbeddedBlock: true),
            "Contains embedded items \u{2014} preserved on save."
        )
    }

    func testNoticeSingularPluralAndAbsent() {
        XCTAssertEqual(
            P.notice(embeddedItemCount: 1, hasEmbeddedBlock: true),
            "Contains 1 embedded item \u{2014} preserved on save."
        )
        XCTAssertEqual(
            P.notice(embeddedItemCount: 3, hasEmbeddedBlock: true),
            "Contains 3 embedded items \u{2014} preserved on save."
        )
        XCTAssertNil(P.notice(embeddedItemCount: 0, hasEmbeddedBlock: false))
        XCTAssertEqual(
            P.noticeAccessibilityIdentifier,
            "notecard_editor_embedded_items_notice"
        )
    }

    func testSaveResolutionMatrix() {
        XCTAssertEqual(
            P.saveResolution(
                suppliedBlock: block, preserveExisting: true,
                isCreate: false, hasReadableAssetId: true
            ),
            .useSuppliedBlock
        )
        XCTAssertEqual(
            P.saveResolution(
                suppliedBlock: nil, preserveExisting: true,
                isCreate: false, hasReadableAssetId: true
            ),
            .loadExistingFirst
        )
        XCTAssertEqual(
            P.saveResolution(
                suppliedBlock: [], preserveExisting: true,
                isCreate: false, hasReadableAssetId: true
            ),
            .loadExistingFirst
        )
        XCTAssertEqual(
            P.saveResolution(
                suppliedBlock: nil, preserveExisting: false,
                isCreate: true, hasReadableAssetId: false
            ),
            .createWithoutPreservation
        )
        if case .failClosed = P.saveResolution(
            suppliedBlock: nil, preserveExisting: true,
            isCreate: false, hasReadableAssetId: false
        ) {
        } else { XCTFail("unreadable existing asset must fail closed") }
        if case .failClosed = P.saveResolution(
            suppliedBlock: Array("junk".utf8),
            preserveExisting: true, isCreate: false,
            hasReadableAssetId: true
        ) {
        } else { XCTFail("invalid supplied block must fail closed") }
    }

    func testLoadedResolutionFailsClosed() {
        let withBlock = NotecardParser.parse(wire(body: "b", block: block))
        XCTAssertEqual(
            P.loadedResolution(parsed: withBlock, loadSucceeded: true),
            .useLoadedBlock
        )
        XCTAssertEqual(
            P.loadedResolution(parsed: nil, loadSucceeded: false),
            .failClosed(reason: P.loadFailureMessage)
        )
        let noSection = NotecardParser.ParsedNotecard(bodyText: "b")
        XCTAssertEqual(
            P.loadedResolution(parsed: noSection, loadSucceeded: true),
            .useEmptyBlock
        )
        let broken = NotecardParser.ParsedNotecard(
            bodyText: "b", embeddedSectionPresent: true
        )
        if case .failClosed = P.loadedResolution(
            parsed: broken, loadSucceeded: true
        ) {
        } else { XCTFail("unreadable embedded section must fail closed") }
    }

    func testBlockValidation() {
        XCTAssertTrue(P.isValidEmbeddedBlock(block))
        XCTAssertTrue(P.isValidEmbeddedBlock(block + [0x0A]))
        XCTAssertFalse(P.isValidEmbeddedBlock([]))
        XCTAssertFalse(P.isValidEmbeddedBlock(Array("count 0".utf8)))
        XCTAssertFalse(P.isValidEmbeddedBlock(block + Array("junk".utf8)))
        XCTAssertFalse(P.isValidEmbeddedBlock(Array(block.dropLast())))
    }

    func testContextBindingAndLifecycle() {
        let parsed = NotecardParser.parse(wire(body: "b", block: block))
        let context = P.EditContext(itemId: "card-a", parsed: parsed)
        XCTAssertTrue(context.applies(toItemId: "card-a"))
        XCTAssertFalse(context.applies(toItemId: "card-b"))
        XCTAssertEqual(P.uploadTiming(sceneActive: true), .uploadNow)
        XCTAssertEqual(
            P.uploadTiming(sceneActive: false), .deferUntilSceneActive
        )
        XCTAssertFalse(P.blockPersistedToDisk)
        XCTAssertEqual(P.minimumTouchTarget, 44)
    }

    func testEmbeddedItemNamesExtraction() {
        XCTAssertEqual(P.embeddedItemNames(from: block), ["Embedded Landmark"])
        let multi = Array((
            "LLEmbeddedItems version 1\n{\ncount 2\n{\n"
                + "ext char index 0\ninv_item\t0\n\t{\n"
                + "\tname\tFirst Landmark|\n\t}\n}\n"
                + "{\next char index 5\ninv_item\t0\n\t{\n"
                + "\tname\tSecond Note|\n\t}\n}\n}"
        ).utf8)
        XCTAssertEqual(
            P.embeddedItemNames(from: multi),
            ["First Landmark", "Second Note"]
        )
        let crlf = Array((
            "LLEmbeddedItems version 1\r\n{\r\ncount 1\r\n{\r\n"
                + "ext char index 0\r\ninv_item\t0\r\n\t{\r\n"
                + "\tname\tCRLF Landmark|\r\n\t}\r\n}\r\n}"
        ).utf8)
        XCTAssertEqual(P.embeddedItemNames(from: crlf), ["CRLF Landmark"])
        XCTAssertEqual(P.embeddedItemNames(from: nil), [])
        XCTAssertEqual(P.embeddedItemNames(from: []), [])
    }

    func testNotecardEditModeCarriesContextForNoticeVisibility() {
        let item = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Landmarks",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let parsed = NotecardParser.parse(wire(body: "Body", block: block))
        let context = P.EditContext(itemId: item.id.uuidString, parsed: parsed)
        let editMode = NotecardEditMode.edit(
            item: item,
            initialText: parsed.bodyText,
            editContext: context
        )
        XCTAssertEqual(editMode.editContext, context)
        XCTAssertEqual(
            P.notice(
                embeddedItemCount: editMode.editContext?.embeddedItemCount ?? 0,
                hasEmbeddedBlock: editMode.editContext?.embeddedItemsBlock != nil
            ),
            "Contains 1 embedded item \u{2014} preserved on save."
        )
        XCTAssertNil(NotecardEditMode.create(folderId: UUID()).editContext)
    }

    @MainActor
    func testSaveNotecardTextPreservesEmbeddedBlockVerbatimViaHandler() async throws {
        let itemId = UUID()
        let parentId = UUID()
        let updatedAssetId = UUID()
        let item = InventoryItemInfo(
            id: itemId,
            parentId: parentId,
            name: "Guide",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        var capturedBlock: [UInt8]?
        store.onSaveNotecardText = { savedId, body, resolvedBlock in
            XCTAssertEqual(savedId, itemId)
            XCTAssertEqual(body, "Edited text")
            capturedBlock = resolvedBlock
            return updatedAssetId
        }

        let parsed = NotecardParser.parse(wire(body: "Original", block: block))
        let context = P.EditContext(itemId: itemId.uuidString, parsed: parsed)
        try await store.saveNotecardText(item: item, body: "Edited text", editContext: context)
        XCTAssertEqual(capturedBlock, block)
    }

    @MainActor
    func testSaveNotecardTextLoadsExistingAssetWhenContextNilOrEmpty() async throws {
        let itemId = UUID()
        let assetId = UUID()
        let item = InventoryItemInfo(
            id: itemId,
            parentId: UUID(),
            name: "Guide",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: assetId
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset": "https://sim.secondlife.com/cap/viewer-asset",
        ])

        var fetchCount = 0
        let existingParsed = NotecardParser.parse(wire(body: "Original", block: block))
        store.onFetchNotecard = { requestedAssetId, _, _, completion in
            XCTAssertEqual(requestedAssetId, assetId)
            fetchCount += 1
            completion(existingParsed, nil)
        }

        var capturedBlocks: [[UInt8]?] = []
        store.onSaveNotecardText = { _, _, resolvedBlock in
            capturedBlocks.append(resolvedBlock)
            return UUID()
        }

        try await store.saveNotecardText(item: item, body: "Edit 1")
        var emptyBlockContext = P.EditContext(
            itemId: itemId.uuidString,
            parsed: NotecardParser.ParsedNotecard(bodyText: "Original")
        )
        emptyBlockContext.embeddedItemsBlock = []
        try await store.saveNotecardText(
            item: item,
            body: "Edit 2",
            editContext: emptyBlockContext
        )

        XCTAssertEqual(fetchCount, 2)
        XCTAssertEqual(capturedBlocks, [block, block])
    }

    @MainActor
    func testSaveNotecardTextRejectsItemIdMismatch() async {
        let item = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Card A",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        var saveCalled = false
        store.onSaveNotecardText = { _, _, _ in
            saveCalled = true
            return UUID()
        }

        let parsed = NotecardParser.parse(wire(body: "Other", block: block))
        let mismatchedContext = P.EditContext(
            itemId: UUID().uuidString,
            parsed: parsed
        )
        do {
            try await store.saveNotecardText(
                item: item,
                body: "Updated",
                editContext: mismatchedContext
            )
            XCTFail("Expected mismatched EditContext to fail closed")
        } catch let error as InventoryBridgeError {
            if case .notecardUploadFailed = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertFalse(saveCalled)
    }

    @MainActor
    func testSaveNotecardTextFailsClosedOnUnreadableInvalidOrUnfetchableBlocks() async {
        let itemId = UUID()
        let item = InventoryItemInfo(
            id: itemId,
            parentId: UUID(),
            name: "Card",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyCapabilities([
            "ViewerAsset": "https://sim.secondlife.com/cap/viewer-asset",
        ])
        var saveCalled = false
        store.onSaveNotecardText = { _, _, _ in
            saveCalled = true
            return UUID()
        }

        // 1. Embedded section present but unreadable in EditContext.
        let unreadableContext = P.EditContext(
            itemId: itemId.uuidString,
            parsed: NotecardParser.ParsedNotecard(
                bodyText: "Body",
                embeddedItemsBlock: nil,
                embeddedItemCount: 0,
                embeddedSectionPresent: true
            )
        )
        do {
            try await store.saveNotecardText(
                item: item,
                body: "Body",
                editContext: unreadableContext
            )
            XCTFail("Expected unreadable embedded section to fail closed")
        } catch is InventoryBridgeError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 2. Invalid supplied block bytes.
        var invalidContext = P.EditContext(
            itemId: itemId.uuidString,
            parsed: NotecardParser.ParsedNotecard(bodyText: "Body")
        )
        invalidContext.embeddedItemsBlock = Array("junk".utf8)
        do {
            try await store.saveNotecardText(
                item: item,
                body: "Body",
                editContext: invalidContext
            )
            XCTFail("Expected invalid block to fail closed")
        } catch is InventoryBridgeError {
            // Expected.
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        // 3. Nil context when existing asset fails to load.
        store.onFetchNotecard = { _, _, _, completion in
            completion(nil, InventoryBridgeError.notecardFetchFailed(503))
        }
        do {
            try await store.saveNotecardText(item: item, body: "Body")
            XCTFail("Expected load failure to fail closed")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .notecardUploadFailed(P.loadFailureMessage))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }

        XCTAssertFalse(saveCalled)
    }

    @MainActor
    func testSaveNotecardTextRejectsNoModifyItemBeforeUpload() async {
        let itemId = UUID()
        let noModifyItem = InventoryItemInfo(
            id: itemId,
            parentId: UUID(),
            name: "No-Modify Guide",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        var saveCalled = false
        store.onSaveNotecardText = { _, _, _ in
            saveCalled = true
            return UUID()
        }

        do {
            try await store.saveNotecardText(item: noModifyItem, body: "Attempted edit")
            XCTFail("Expected non-modifiable notecard save to be rejected")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .notecardModifyPermissionDenied)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertFalse(saveCalled)
    }

    @MainActor
    func testSaveAndCreateRejectOverLimitSerializedPayloadsBeforeUpload() async {
        let itemId = UUID()
        let item = InventoryItemInfo(
            id: itemId,
            parentId: UUID(),
            name: "Large Guide",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID()
        )
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        var saveCalled = false
        store.onSaveNotecardText = { _, _, _ in
            saveCalled = true
            return UUID()
        }
        var createCalled = false
        store.onCreateNotecard = { _, _, _ in
            createCalled = true
            return nil
        }

        // Body fits raw 65,536 bytes, but full serialized payload with embedded block exceeds 65,536 bytes.
        let overheadWithBlock = NotecardEditorRules.serializedByteCount(
            String(repeating: "x", count: 60_000),
            embeddedItemsBlock: block
        ) - 60_000
        let overLimitBodyWithBlock = String(repeating: "x", count: 65_536 - overheadWithBlock + 1)
        let parsed = NotecardParser.parse(wire(body: "Original", block: block))
        let context = P.EditContext(itemId: itemId.uuidString, parsed: parsed)

        do {
            try await store.saveNotecardText(
                item: item,
                body: overLimitBodyWithBlock,
                editContext: context
            )
            XCTFail("Expected over-limit serialized payload to be rejected")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(
                error,
                .notecardPayloadTooLarge(limit: NotecardEditorRules.maxBodyBytes, overBy: 1)
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertFalse(saveCalled)

        // Create also rejects over-limit serialized payloads before invoking handler/upload.
        let overLimitCreateBody = String(repeating: "y", count: 65_536)
        do {
            try await store.createNotecard(
                folderId: UUID(),
                name: "Huge Note",
                body: overLimitCreateBody
            )
            XCTFail("Expected over-limit create notecard payload to be rejected")
        } catch let error as InventoryBridgeError {
            if case .notecardPayloadTooLarge(let limit, let overBy) = error {
                XCTAssertEqual(limit, NotecardEditorRules.maxBodyBytes)
                XCTAssertGreaterThan(overBy, 0)
            } else {
                XCTFail("Unexpected InventoryBridgeError: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertFalse(createCalled)
    }

    func testStructuredEmbeddedItemParsingExtractsAllMetadataAndRawEntryBytes() {
        let itemId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let assetId = UUID(uuidString: "66666666-7777-8888-9999-aaaaaaaaaaaa")!
        let creatorId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let ownerId = UUID(uuidString: "bbbbbbbb-cccc-dddd-eeee-ffffffffffff")!
        let fullBlock = Array((
            "LLEmbeddedItems version 1\n{\ncount 2\n"
                + "{\n"
                + "ext char index 0\n"
                + "\tinv_item\t0\n"
                + "\t{\n"
                + "\t\titem_id\t\(itemId.uuidString.lowercased())\n"
                + "\t\tparent_id\t00000000-0000-0000-0000-000000000000\n"
                + "\tpermissions 0\n"
                + "\t{\n"
                + "\t\tbase_mask\t7fffffff\n"
                + "\t\towner_mask\t0008e000\n"
                + "\t\tgroup_mask\t00000000\n"
                + "\t\teveryone_mask\t00000000\n"
                + "\t\tnext_owner_mask\t00082000\n"
                + "\t\tcreator_id\t\(creatorId.uuidString.lowercased())\n"
                + "\t\towner_id\t\(ownerId.uuidString.lowercased())\n"
                + "\t\tlast_owner_id\t00000000-0000-0000-0000-000000000000\n"
                + "\t\tgroup_id\t00000000-0000-0000-0000-000000000000\n"
                + "\t}\n"
                + "\t\tasset_id\t\(assetId.uuidString.lowercased())\n"
                + "\t\ttype\tlandmark\n"
                + "\t\tinv_type\tlandmark\n"
                + "\t\tflags\t00000001\n"
                + "\tsale_info\t0\n"
                + "\t{\n"
                + "\t\tsale_type\tcopy\n"
                + "\t\tsale_price\t25\n"
                + "\t}\n"
                + "\t\tname\tStore Plaza|\n"
                + "\t\tdesc\tMain event landing point|\n"
                + "\t\tcreation_date\t1700000000\n"
                + "\t}\n"
                + "}\n"
                + "{\n"
                + "ext char index 1\n"
                + "\tinv_item\t0\n"
                + "\t{\n"
                + "\t\titem_id\t22222222-3333-4444-5555-666666666666\n"
                + "\t\tasset_id\t77777777-8888-9999-aaaa-bbbbbbbbbbbb\n"
                + "\t\ttype\ttexture\n"
                + "\t\tinv_type\ttexture\n"
                + "\t\tname\tEvent Flyer|\n"
                + "\t}\n"
                + "}\n"
                + "}"
        ).utf8)

        let items = P.parseEmbeddedItems(from: fullBlock)
        XCTAssertEqual(items.count, 2)

        let landmark = items[0]
        XCTAssertEqual(landmark.itemId, itemId)
        XCTAssertEqual(landmark.assetId, assetId)
        XCTAssertEqual(landmark.creatorId, creatorId)
        XCTAssertEqual(landmark.ownerId, ownerId)
        XCTAssertEqual(landmark.name, "Store Plaza")
        XCTAssertEqual(landmark.description, "Main event landing point")
        XCTAssertEqual(landmark.assetType, 3)
        XCTAssertEqual(landmark.invType, 3)
        XCTAssertEqual(landmark.flags, 1)
        XCTAssertEqual(landmark.baseMask, 0x7FFF_FFFF)
        XCTAssertEqual(landmark.ownerMask, 0x0008_E000)
        XCTAssertEqual(landmark.nextOwnerMask, 0x0008_2000)
        XCTAssertEqual(landmark.saleType, 2)
        XCTAssertEqual(landmark.salePrice, 25)
        XCTAssertEqual(landmark.creationDate, 1_700_000_000)
        XCTAssertEqual(landmark.extCharIndex, 0)
        XCTAssertNotNil(landmark.rawEntryBytes)

        let texture = items[1]
        XCTAssertEqual(texture.name, "Event Flyer")
        XCTAssertEqual(texture.assetType, 0)
        XCTAssertEqual(texture.invType, 0)
        XCTAssertEqual(texture.extCharIndex, 1)
    }

    func testModifiedEmbeddedItemsRoundTripPreservesUntouchedEntriesByteExact() {
        let originalEntry = Array((
            "{\r\next char index 0\r\n\tinv_item\t0\r\n\t{\r\n"
                + "\t\titem_id\t11111111-2222-3333-4444-555555555555\r\n"
                + "\t\tasset_id\t66666666-7777-8888-9999-aaaaaaaaaaaa\r\n"
                + "\t\ttype\tlandmark\r\n"
                + "\t\tinv_type\tlandmark\r\n"
                + "\t\tname\tOriginal CRLF Landmark|\r\n"
                + "\t}\r\n}"
        ).utf8)
        let originalBlock = Array("LLEmbeddedItems version 1\r\n{\r\ncount 1\r\n".utf8)
            + originalEntry
            + Array("\r\n}".utf8)

        var items = P.parseEmbeddedItems(from: originalBlock)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].rawEntryBytes, originalEntry)

        let attachedInventoryItem = InventoryItemInfo(
            id: UUID(uuidString: "aaaaaaaa-1111-2222-3333-444444444444")!,
            parentId: UUID(),
            name: "Gift Box",
            assetType: 6,
            description: "Free gift",
            assetId: UUID(uuidString: "bbbbbbbb-1111-2222-3333-444444444444")!,
            invType: 6,
            baseMask: InventoryPermissions.permAll,
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCMT
        )
        items.append(P.EmbeddedItem(from: attachedInventoryItem, extCharIndex: 1))

        let encodedNotecard = NotecardParser.encodeLindenNotecard("Welcome!", embeddedItems: items)
        let reparsed = NotecardParser.parse(encodedNotecard)
        XCTAssertEqual(reparsed.bodyText, "Welcome!")
        XCTAssertEqual(reparsed.embeddedItemCount, 2)
        XCTAssertTrue(P.isValidEmbeddedBlock(reparsed.embeddedItemsBlock ?? []))

        let reparsedItems = P.parseEmbeddedItems(from: reparsed.embeddedItemsBlock)
        XCTAssertEqual(reparsedItems.count, 2)
        // Untouched entry retains exact CRLF bytes.
        XCTAssertEqual(reparsedItems[0].rawEntryBytes, originalEntry)
        // Newly attached entry round-trips cleanly.
        XCTAssertEqual(reparsedItems[1].itemId, attachedInventoryItem.id)
        XCTAssertEqual(reparsedItems[1].assetId, attachedInventoryItem.assetId)
        XCTAssertEqual(reparsedItems[1].name, "Gift Box")
        XCTAssertEqual(reparsedItems[1].description, "Free gift")
        XCTAssertEqual(reparsedItems[1].assetType, 6)

        // Removing all items produces a valid count-0 block.
        let emptyBlock = P.encodeEmbeddedItemsBlock([])
        XCTAssertTrue(P.isValidEmbeddedBlock(emptyBlock))
        XCTAssertEqual(P.parseEmbeddedItems(from: emptyBlock), [])
    }

    func testOpenBehaviorRoutingMatchesFirestormRules() {
        XCTAssertEqual(P.openBehavior(for: 0), .openTexture)
        XCTAssertEqual(P.openBehavior(for: 3), .teleportLandmark)
        XCTAssertEqual(P.openBehavior(for: 7), .openNotecard)
        for copyPromptType in [5, 6, 10, 13, 20, 21, 49] {
            XCTAssertEqual(
                P.openBehavior(for: copyPromptType),
                .promptCopyToInventory,
                "Asset type \(copyPromptType) should prompt to copy to inventory"
            )
        }
    }

    func testNotecardAttachmentEligibilityEnforces14TypesAndUnrestrictedNextOwner() {
        let rootId = UUID()
        let trashId = UUID()
        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
            trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
        ]

        XCTAssertEqual(P.embeddableAssetTypes.count, 14)

        for assetType in P.embeddableAssetTypes {
            let eligible = InventoryItemInfo(
                id: UUID(),
                parentId: rootId,
                name: "Item \(assetType)",
                assetType: assetType,
                description: "",
                assetId: UUID(),
                baseMask: InventoryPermissions.permAll,
                ownerMask: InventoryPermissions.permAll,
                nextOwnerMask: InventoryPermissions.permCMT
            )
            XCTAssertTrue(P.isEligibleForNotecardAttachment(eligible), "Type \(assetType) should be eligible")
        }

        // Restricted next-owner masks (missing copy, modify, or transfer) must be rejected.
        let noModNext = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "NoModNext",
            assetType: 6,
            description: "",
            assetId: UUID(),
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        let noCopyNext = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "NoCopyNext",
            assetType: 6,
            description: "",
            assetId: UUID(),
            nextOwnerMask: InventoryPermissions.permModify | InventoryPermissions.permTransfer
        )
        let noTransferNext = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "NoTransNext",
            assetType: 6,
            description: "",
            assetId: UUID(),
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permModify
        )
        let linkItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Link",
            assetType: 24,
            description: "",
            assetId: UUID(),
            nextOwnerMask: InventoryPermissions.permAll
        )
        let trashedItem = InventoryItemInfo(
            id: UUID(),
            parentId: trashId,
            name: "Trashed Landmark",
            assetType: 3,
            description: "",
            assetId: UUID(),
            nextOwnerMask: InventoryPermissions.permAll
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [rootId: [noModNext, noCopyNext, noTransferNext, linkItem], trashId: [trashedItem]],
            loaded: [rootId, trashId]
        )

        XCTAssertFalse(P.isEligibleForNotecardAttachment(noModNext))
        XCTAssertFalse(P.isEligibleForNotecardAttachment(noCopyNext))
        XCTAssertFalse(P.isEligibleForNotecardAttachment(noTransferNext))
        XCTAssertFalse(P.isEligibleForNotecardAttachment(linkItem))
        XCTAssertNil(P.resolveEligibleAttachment(in: snapshot, item: trashedItem))
    }

    @MainActor
    func testCopyInventoryFromNotecardSendsRequestAndRefreshesDestinationFolder() async throws {
        let rootId = UUID()
        let landmarksFolderId = UUID()
        let notecardId = UUID()
        let embeddedId = UUID()

        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        store.applyInventorySnapshot(InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
                landmarksFolderId: InventoryFolderInfo(id: landmarksFolderId, parentId: rootId, name: "Landmarks", typeDefault: 3, version: 1),
            ],
            items: [:],
            loaded: [rootId, landmarksFolderId]
        ))

        var capturedArgs: (UUID, UUID, UUID, UUID)?
        var refreshedFolders: [UUID] = []
        store.onCopyInventoryFromNotecard = { cardId, objectId, itemId, folderId, completion in
            capturedArgs = (cardId, objectId, itemId, folderId)
            completion(nil)
        }
        store.onFetchInventoryFolder = { folderId, completion in
            refreshedFolders.append(folderId)
            completion(nil)
        }

        let embedded = P.EmbeddedItem(
            itemId: embeddedId,
            assetId: UUID(),
            name: "Club Landmark",
            assetType: 3,
            invType: 3
        )
        let destFolder = try await store.copyInventoryFromNotecard(
            notecardItemId: notecardId,
            embeddedItem: embedded
        )
        XCTAssertEqual(destFolder, landmarksFolderId)
        XCTAssertEqual(capturedArgs?.0, notecardId)
        XCTAssertEqual(capturedArgs?.1, InventoryStreaming.nullUuid)
        XCTAssertEqual(capturedArgs?.2, embeddedId)
        XCTAssertEqual(capturedArgs?.3, landmarksFolderId)
        XCTAssertEqual(refreshedFolders, [landmarksFolderId])

        // Missing handler reports unsupportedVerb cleanly.
        store.onCopyInventoryFromNotecard = nil
        do {
            _ = try await store.copyInventoryFromNotecard(
                notecardItemId: notecardId,
                embeddedItem: embedded
            )
            XCTFail("Expected unsupportedVerb when handler is absent")
        } catch let err as InventoryBridgeError {
            XCTAssertEqual(err, .unsupportedVerb)
        }
    }

    func testSanitizedDisplayTextReplacesInlineMarkersAndPreservesPlainText() {
        let landmark = P.EmbeddedItem(
            itemId: UUID(),
            name: "Main Store LM",
            assetType: 3,
            invType: 3,
            extCharIndex: 0
        )
        let texture = P.EmbeddedItem(
            itemId: UUID(),
            name: "Poster Texture",
            assetType: 0,
            invType: 0,
            extCharIndex: 2
        )
        let rawBody = "Visit \u{F700} or see \u{F702} (orphan:\u{F705})."
        let sanitized = NotecardParser.sanitizedDisplayText(
            rawBody,
            embeddedItems: [landmark, texture]
        )
        XCTAssertEqual(sanitized, "Visit [Main Store LM] or see [Poster Texture] (orphan:).")
        XCTAssertEqual(
            NotecardParser.sanitizedDisplayText("Plain text without markers"),
            "Plain text without markers"
        )
    }

    func testRemovingInlineMarkerStripsOnlyDeletedItemMarker() {
        let rawBody = "First \u{F700} and second \u{F701}."
        let afterRemoveFirst = NotecardParser.removingInlineMarker(at: 0, from: rawBody)
        XCTAssertEqual(afterRemoveFirst, "First  and second \u{F701}.")
        let afterOutOfRange = NotecardParser.removingInlineMarker(at: -1, from: rawBody)
        XCTAssertEqual(afterOutOfRange, rawBody)
    }

    // s1831: ViewerAsset notecard URL builder mirrors
    // the gesture builder -- opted-in cleartext cap
    // validates, strict grid rejects, stale id replaced.
    func testNotecardViewerAssetURLBuilder() {
        let assetId = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555"
        )!
        let cleartext = "http://sim.example.com:9000/cap/va"
            + "?notecard_id=00000000-0000-0000-0000-000000000001"
        let opted = EndpointSecurityPolicy.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        XCTAssertEqual(
            NotecardViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: opted
            )?
                .absoluteString,
            "http://sim.example.com:9000/cap/va"
                + "?notecard_id=11111111-2222-3333-4444-555555555555"
        )
        XCTAssertNil(
            NotecardViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: .publicOnly
            )
        )
        XCTAssertEqual(
            NotecardViewerAssetURL.build(
                capUrl: "https://sim.example.com/cap/va",
                assetId: assetId, policy: .publicOnly
            )?.absoluteString,
            "https://sim.example.com/cap/va"
                + "?notecard_id=11111111-2222-3333-4444-555555555555"
        )
    }

    // s1833: ViewerAsset script URL builder mirrors
    // the notecard builder -- opted-in cleartext cap
    // validates, strict grid rejects, stale id replaced.
    func testScriptViewerAssetURLBuilder() {
        let assetId = UUID(
            uuidString: "11111111-2222-3333-4444-555555555555"
        )!
        let cleartext = "http://sim.example.com:9000/cap/va"
            + "?lsltext_id=00000000-0000-0000-0000-000000000001"
        let opted = EndpointSecurityPolicy.policyForGrid(
            key: "custom", localKey: "local", isCustom: true,
            loginUrl: "https://sim.example.com/",
            allowCleartextCaps: true, allowInsecureTls: false
        )
        XCTAssertEqual(
            ScriptViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: opted
            )?
                .absoluteString,
            "http://sim.example.com:9000/cap/va"
                + "?lsltext_id=11111111-2222-3333-4444-555555555555"
        )
        XCTAssertNil(
            ScriptViewerAssetURL.build(
                capUrl: cleartext, assetId: assetId, policy: .publicOnly
            )
        )
        XCTAssertEqual(
            ScriptViewerAssetURL.build(
                capUrl: "https://sim.example.com/cap/va",
                assetId: assetId, policy: .publicOnly
            )?.absoluteString,
            "https://sim.example.com/cap/va"
                + "?lsltext_id=11111111-2222-3333-4444-555555555555"
        )
    }
}
