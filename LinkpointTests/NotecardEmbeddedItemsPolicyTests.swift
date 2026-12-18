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

    func testStructuredEmbeddedItemParsingExtractsAllFieldsAndRawBytes() {
        let itemUuid = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let parentUuid = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let assetUuid = UUID(uuidString: "66666666-7777-8888-9999-aaaaaaaaaaaa")!
        let creatorUuid = UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")!
        let entry0 = [
            "{",
            "ext char index 0",
            "\tinv_item\t0",
            "\t{",
            "\t\titem_id\t\(itemUuid.uuidString.lowercased())",
            "\t\tparent_id\t\(parentUuid.uuidString.lowercased())",
            "\tpermissions 0",
            "\t{",
            "\t\tbase_mask\t7fffffff",
            "\t\towner_mask\t0008e000",
            "\t\tgroup_mask\t00000000",
            "\t\teveryone_mask\t00000000",
            "\t\tnext_owner_mask\t00082000",
            "\t\tcreator_id\t\(creatorUuid.uuidString.lowercased())",
            "\t\towner_id\t\(creatorUuid.uuidString.lowercased())",
            "\t\tlast_owner_id\t00000000-0000-0000-0000-000000000000",
            "\t\tgroup_id\t00000000-0000-0000-0000-000000000000",
            "\t\tgroup_owned\t0",
            "\t}",
            "\t\tasset_id\t\(assetUuid.uuidString.lowercased())",
            "\t\ttype\tlandmark",
            "\t\tinv_type\tlandmark",
            "\t\tflags\t00000000",
            "\tsale_info\t0",
            "\t{",
            "\t\tsale_type\tnot",
            "\t\tsale_price\t10",
            "\t}",
            "\t\tname\tTokyo Café ランドマーク|",
            "\t\tdesc\tMain store entrance|",
            "\t\tcreation_date\t1700000000",
            "\t}",
            "}",
        ].joined(separator: "\n")
        let fullBlock = Array("LLEmbeddedItems version 1\n{\ncount 1\n\(entry0)\n}".utf8)
        let parsed = NotecardParser.parse(wire(body: "Visit \u{F700} today!", block: fullBlock))

        XCTAssertEqual(parsed.embeddedItemCount, 1)
        XCTAssertEqual(parsed.embeddedItems.count, 1)
        let item = parsed.embeddedItems[0]
        XCTAssertEqual(item.extCharIndex, 0)
        XCTAssertEqual(item.itemId, itemUuid)
        XCTAssertEqual(item.parentId, parentUuid)
        XCTAssertEqual(item.assetId, assetUuid)
        XCTAssertEqual(item.type, InventoryActionLogic.assetLandmark)
        XCTAssertEqual(item.invType, 3)
        XCTAssertEqual(item.name, "Tokyo Café ランドマーク")
        XCTAssertEqual(item.description, "Main store entrance")
        XCTAssertEqual(item.baseMask, 0x7FFFFFFF)
        XCTAssertEqual(item.ownerMask, 0x0008E000)
        XCTAssertEqual(item.nextOwnerMask, 0x00082000)
        XCTAssertTrue(item.canOwnerCopy)
        XCTAssertEqual(item.creatorId, creatorUuid)
        XCTAssertEqual(item.saleType, "not")
        XCTAssertEqual(item.salePrice, 10)
        XCTAssertEqual(item.creationDate, 1_700_000_000)
        XCTAssertEqual(item.rawEntryBytes, Array(entry0.utf8))
    }

    func testAddAndRemoveEmbeddedItemsPreservesUnmodifiedBytesAndValidates() {
        let entry0 = [
            "{",
            "ext char index 0",
            "\tinv_item\t0",
            "\t{",
            "\t\titem_id\t11111111-1111-1111-1111-111111111111",
            "\t\tasset_id\t22222222-2222-2222-2222-222222222222",
            "\t\ttype\ttexture",
            "\t\tinv_type\ttexture",
            "\t\tname\tPoster 日本語|",
            "\t}",
            "}",
        ].joined(separator: "\n")
        let entry1 = [
            "{",
            "ext char index 1",
            "\tinv_item\t0",
            "\t{",
            "\t\titem_id\t33333333-3333-3333-3333-333333333333",
            "\t\tasset_id\t44444444-4444-4444-4444-444444444444",
            "\t\ttype\tobject",
            "\t\tinv_type\tobject",
            "\t\tname\tOld Gift Box|",
            "\t}",
            "}",
        ].joined(separator: "\n")
        let originalBlock = Array("LLEmbeddedItems version 1\n{\ncount 2\n\(entry0)\n\(entry1)\n}".utf8)
        let parsed = NotecardParser.parse(wire(body: "Body", block: originalBlock))
        XCTAssertEqual(parsed.embeddedItems.count, 2)

        // Remove entry1, attach a new UTF-8 landmark.
        var updated = [parsed.embeddedItems[0]]
        let newLandmark = InventoryItemInfo(
            id: UUID(uuidString: "55555555-5555-5555-5555-555555555555")!,
            parentId: UUID(uuidString: "66666666-6666-6666-6666-666666666666")!,
            name: "Café Lumière ★",
            assetType: InventoryActionLogic.assetLandmark,
            description: "South plaza",
            assetId: UUID(uuidString: "77777777-7777-7777-7777-777777777777")!,
            invType: 3,
            ownerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        let nextIdx = P.nextExtCharIndex(for: updated)
        XCTAssertEqual(nextIdx, 1)
        updated.append(
            NotecardParser.makeEmbeddedItem(from: newLandmark, entryIndex: 1, extCharIndex: nextIdx)
        )

        let serialized = NotecardParser.serializeEmbeddedItemsBlock(updated)
        XCTAssertTrue(P.isValidEmbeddedBlock(serialized))

        let reparsed = NotecardParser.parse(
            NotecardParser.encodeLindenNotecard("Edited body", embeddedItemsBlock: serialized)
        )
        XCTAssertEqual(reparsed.embeddedItemCount, 2)
        XCTAssertEqual(reparsed.embeddedItems.count, 2)
        // Unmodified entry 0 preserved byte-for-byte.
        XCTAssertEqual(reparsed.embeddedItems[0].rawEntryBytes, Array(entry0.utf8))
        XCTAssertEqual(reparsed.embeddedItems[0].name, "Poster 日本語")
        // Newly attached entry 1 parsed accurately with multi-byte UTF-8 name.
        XCTAssertEqual(reparsed.embeddedItems[1].itemId, newLandmark.id)
        XCTAssertEqual(reparsed.embeddedItems[1].assetId, newLandmark.assetId)
        XCTAssertEqual(reparsed.embeddedItems[1].type, InventoryActionLogic.assetLandmark)
        XCTAssertEqual(reparsed.embeddedItems[1].name, "Café Lumière ★")
        XCTAssertEqual(reparsed.embeddedItems[1].description, "South plaza")
        XCTAssertTrue(reparsed.embeddedItems[1].canOwnerCopy)

        // Removing all items yields a valid count-0 block that passes fail-closed validation.
        let emptySerialized = NotecardParser.serializeEmbeddedItemsBlock([])
        XCTAssertTrue(P.isValidEmbeddedBlock(emptySerialized))
        XCTAssertEqual(
            P.saveResolution(
                suppliedBlock: emptySerialized,
                preserveExisting: true,
                isCreate: false,
                hasReadableAssetId: true
            ),
            .useSuppliedBlock
        )
    }

    func testInlineMarkerSanitizationAndRemovalPreservesUnmodifiedMarkers() {
        let entry0 = Array("{\next char index 0\ninv_item\t0\n{\n\tname\tStore Landmark|\n}\n}".utf8)
        let entry1 = Array("{\next char index 1\ninv_item\t0\n{\n\tname\tEvent Poster|\n}\n}".utf8)
        let combinedBlock = Array("LLEmbeddedItems version 1\n{\ncount 2\n".utf8)
            + entry0 + [0x0A] + entry1 + Array("\n}".utf8)
        let rawBody = "Teleport here: \u{F700} and see \u{F701} plus unknown \u{F705}."
        let parsed = NotecardParser.parse(wire(body: rawBody, block: combinedBlock))

        // Display text never contains U+F700..U+F7FF glyphs.
        let display = NotecardParser.sanitizedDisplayText(
            parsed.bodyText,
            embeddedItems: parsed.embeddedItems
        )
        XCTAssertEqual(display, "Teleport here: [Store Landmark] and see [Event Poster] plus unknown .")
        XCTAssertFalse(display.unicodeScalars.contains { $0.value >= 0xF700 && $0.value <= 0xF7FF })

        // Original body retains markers cleanly when unmodified.
        XCTAssertEqual(parsed.bodyText, rawBody)

        // Removing marker 0 strips only U+F700 and preserves U+F701.
        let afterRemoval = NotecardParser.removingInlineMarker(at: 0, from: parsed.bodyText)
        XCTAssertFalse(afterRemoval.unicodeScalars.contains { $0.value == 0xF700 })
        XCTAssertTrue(afterRemoval.unicodeScalars.contains { $0.value == 0xF701 })
    }

    func testCanEmbedInNotecardEnforcesCopyAndAssetTypeRules() {
        let rootId = UUID()
        let trashId = UUID()
        let notecardId = UUID()
        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                trashId: InventoryFolderInfo(id: trashId, parentId: rootId, name: "Trash", typeDefault: 14, version: 1),
            ],
            items: [:],
            loaded: [rootId, trashId]
        )

        let copyableTexture = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Poster",
            assetType: InventoryActionLogic.assetTexture,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        XCTAssertTrue(P.canEmbedInNotecard(copyableTexture, notecardItemId: notecardId, in: snapshot))

        let noCopyObject = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "No-Copy Gacha",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permTransfer
        )
        XCTAssertFalse(P.canEmbedInNotecard(noCopyObject, notecardItemId: notecardId, in: snapshot))

        let linkItem = InventoryItemInfo(
            id: UUID(),
            parentId: rootId,
            name: "Link",
            assetType: 24,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        XCTAssertFalse(P.canEmbedInNotecard(linkItem, notecardItemId: notecardId, in: snapshot))

        let trashedLandmark = InventoryItemInfo(
            id: UUID(),
            parentId: trashId,
            name: "Old Landmark",
            assetType: InventoryActionLogic.assetLandmark,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        XCTAssertFalse(P.canEmbedInNotecard(trashedLandmark, notecardItemId: notecardId, in: snapshot))

        let selfNotecard = InventoryItemInfo(
            id: notecardId,
            parentId: rootId,
            name: "Self",
            assetType: InventoryActionLogic.assetNotecard,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permCopy
        )
        XCTAssertFalse(P.canEmbedInNotecard(selfNotecard, notecardItemId: notecardId, in: snapshot))
    }

    func testReaderPrimaryActionDispatchesByAssetType() {
        func makeItem(type: Int) -> NotecardParser.EmbeddedItem {
            NotecardParser.EmbeddedItem(
                entryIndex: 0,
                extCharIndex: 0,
                itemId: UUID(),
                parentId: InventoryStreaming.nullUuid,
                assetId: UUID(),
                type: type,
                typeName: NotecardParser.assetTypeString(from: type),
                invType: type,
                invTypeName: "",
                name: "Item",
                description: "",
                baseMask: 0x7FFFFFFF,
                ownerMask: 0x7FFFFFFF,
                groupMask: 0,
                everyoneMask: 0,
                nextOwnerMask: 0x7FFFFFFF,
                creatorId: InventoryStreaming.nullUuid,
                ownerId: InventoryStreaming.nullUuid,
                lastOwnerId: InventoryStreaming.nullUuid,
                groupId: InventoryStreaming.nullUuid,
                groupOwned: false,
                flags: 0,
                saleType: "not",
                salePrice: 0,
                creationDate: 0,
                rawEntryBytes: []
            )
        }

        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetTexture)), .openTexture)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetLandmark)), .teleportLandmark)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetNotecard)), .openNestedNotecard)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetObject)), .copyToInventory)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetClothing)), .copyToInventory)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetScript)), .copyToInventory)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetGesture)), .copyToInventory)
        XCTAssertEqual(P.readerPrimaryAction(for: makeItem(type: InventoryActionLogic.assetSound)), .copyToInventory)
    }

    @MainActor
    func testCopyInventoryFromNotecardDispatchesAndRefreshesFolder() async throws {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        let notecardId = UUID()
        let embeddedId = UUID()
        let targetFolderId = UUID()

        var capturedArgs: (UUID, UUID, UUID, UUID)?
        var refreshedFolderId: UUID?
        store.onFetchInventoryFolder = { folderId, completion in
            refreshedFolderId = folderId
            completion(nil)
        }
        store.onCopyInventoryFromNotecard = { cardId, objId, itemId, folderId, completion in
            capturedArgs = (cardId, objId, itemId, folderId)
            completion(nil)
        }

        XCTAssertTrue(store.supportsCopyInventoryFromNotecard)
        try await store.copyInventoryFromNotecard(
            notecardItemId: notecardId,
            objectId: InventoryStreaming.nullUuid,
            embeddedItemId: embeddedId,
            targetFolderId: targetFolderId
        )
        // Allow best-effort folder refresh task to execute.
        await Task.yield()

        XCTAssertEqual(capturedArgs?.0, notecardId)
        XCTAssertEqual(capturedArgs?.1, InventoryStreaming.nullUuid)
        XCTAssertEqual(capturedArgs?.2, embeddedId)
        XCTAssertEqual(capturedArgs?.3, targetFolderId)
        XCTAssertEqual(refreshedFolderId, targetFolderId)
    }
}
