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

    func testStructuredEmbeddedItemParsingExtractsAllFields() {
        let itemId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let parentId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let assetId = UUID(uuidString: "66666666-7777-8888-9999-aaaaaaaaaaaa")!
        let creatorId = UUID(uuidString: "12345678-1234-1234-1234-1234567890ab")!
        let ownerId = UUID(uuidString: "fedcba98-7654-3210-fedc-ba9876543210")!
        let richBlock = Array((
            "LLEmbeddedItems version 1\n{\ncount 2\n"
                + "{\next char index 0\n\tinv_item\t0\n\t{\n"
                + "\t\titem_id\t\(itemId.uuidString.lowercased())\n"
                + "\t\tparent_id\t\(parentId.uuidString.lowercased())\n"
                + "\tpermissions 0\n\t{\n"
                + "\t\tbase_mask\t7fffffff\n"
                + "\t\towner_mask\t0000e000\n"
                + "\t\tgroup_mask\t00008000\n"
                + "\t\teveryone_mask\t00000000\n"
                + "\t\tnext_owner_mask\t0000a000\n"
                + "\t\tcreator_id\t\(creatorId.uuidString.lowercased())\n"
                + "\t\towner_id\t\(ownerId.uuidString.lowercased())\n"
                + "\t\tlast_owner_id\t00000000-0000-0000-0000-000000000000\n"
                + "\t\tgroup_id\t00000000-0000-0000-0000-000000000000\n"
                + "\t}\n"
                + "\t\tasset_id\t\(assetId.uuidString.lowercased())\n"
                + "\t\ttype\ttexture\n"
                + "\t\tinv_type\ttexture\n"
                + "\t\tflags\t00000001\n"
                + "\tsale_info\t0\n\t{\n"
                + "\t\tsale_type\tcopy\n"
                + "\t\tsale_price\t25\n"
                + "\t}\n"
                + "\t\tname\tStore Banner — Café|\n"
                + "\t\tdesc\tPromo poster|\n"
                + "\t\tcreation_date\t1700000000\n"
                + "\t}\n}\n"
                + "{\next char index 1\n\tinv_item\t0\n\t{\n"
                + "\t\titem_id\t\(UUID().uuidString.lowercased())\n"
                + "\t\tasset_id\t\(UUID().uuidString.lowercased())\n"
                + "\t\ttype\tlandmark\n"
                + "\t\tinv_type\tlandmark\n"
                + "\t\tname\tMainstore Landing|\n"
                + "\t\tdesc\tWelcome plaza|\n"
                + "\t}\n}\n}"
        ).utf8)

        let parsed = NotecardParser.parse(wire(body: "Welcome!", block: richBlock))
        XCTAssertEqual(parsed.embeddedItems.count, 2)
        let first = parsed.embeddedItems[0]
        XCTAssertEqual(first.extCharIndex, 0)
        XCTAssertEqual(first.itemId, itemId)
        XCTAssertEqual(first.parentId, parentId)
        XCTAssertEqual(first.assetId, assetId)
        XCTAssertEqual(first.name, "Store Banner — Café")
        XCTAssertEqual(first.description, "Promo poster")
        XCTAssertEqual(first.assetType, InventoryActionLogic.assetTexture)
        XCTAssertEqual(first.invType, 0)
        XCTAssertEqual(first.flags, 1)
        XCTAssertEqual(first.baseMask, 0x7FFF_FFFF)
        XCTAssertEqual(first.ownerMask, 0x0000_E000)
        XCTAssertEqual(first.groupMask, 0x0000_8000)
        XCTAssertEqual(first.everyoneMask, 0)
        XCTAssertEqual(first.nextOwnerMask, 0x0000_A000)
        XCTAssertEqual(first.creatorId, creatorId)
        XCTAssertEqual(first.ownerId, ownerId)
        XCTAssertEqual(first.saleType, 2)
        XCTAssertEqual(first.salePrice, 25)
        XCTAssertEqual(first.creationDate, 1_700_000_000)

        let second = parsed.embeddedItems[1]
        XCTAssertEqual(second.extCharIndex, 1)
        XCTAssertEqual(second.assetType, InventoryActionLogic.assetLandmark)
        XCTAssertEqual(second.name, "Mainstore Landing")
        XCTAssertEqual(second.description, "Welcome plaza")
    }

    func testOpenActionDispatchMatchesAssetTypes() {
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetTexture), .previewTexture)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetLandmark), .teleportLandmark)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetNotecard), .openNotecard)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetObject), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetClothing), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetBodyPart), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetScript), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetAnimation), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetSound), .copyToInventory)
        XCTAssertEqual(P.openAction(forAssetType: InventoryActionLogic.assetGesture), .copyToInventory)
    }

    func testAttachEligibilityEnforcesNextOwnerPermissionsAndAssetTypes() {
        let fullPermItem = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Gift Landmark",
            assetType: InventoryActionLogic.assetLandmark,
            description: "Store",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCMT
        )
        XCTAssertEqual(P.attachEligibility(for: fullPermItem), .eligible)

        let noTransferItem = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "No-Transfer Dress",
            assetType: InventoryActionLogic.assetClothing,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permModify
        )
        if case .ineligible(let reason) = P.attachEligibility(for: noTransferItem) {
            XCTAssertTrue(reason.contains("Transfer"))
        } else {
            XCTFail("Expected no-transfer item to be ineligible")
        }

        let noCopyItem = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Gacha Box",
            assetType: InventoryActionLogic.assetObject,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permModify | InventoryPermissions.permTransfer
        )
        if case .ineligible(let reason) = P.attachEligibility(for: noCopyItem) {
            XCTAssertTrue(reason.contains("Copy"))
        } else {
            XCTFail("Expected no-copy item to be ineligible")
        }

        let noModifyItem = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Locked Script",
            assetType: InventoryActionLogic.assetScript,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        if case .ineligible(let reason) = P.attachEligibility(for: noModifyItem) {
            XCTAssertTrue(reason.contains("Modify"))
        } else {
            XCTFail("Expected no-modify item to be ineligible")
        }

        let linkItem = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "Outfit Link",
            assetType: 24,
            description: "",
            assetId: UUID(),
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permAll
        )
        if case .ineligible(let reason) = P.attachEligibility(for: linkItem) {
            XCTAssertTrue(reason.lowercased().contains("link"))
        } else {
            XCTFail("Expected inventory link to be ineligible")
        }
    }

    func testEncodeEmbeddedItemsBlockRoundTripsMoreThanFiveItemsAndPassesValidation() {
        let items: [NotecardEmbeddedItem] = (0 ..< 7).map { idx in
            let isEven = idx % 2 == 0
            let assetType = isEven ? InventoryActionLogic.assetTexture : InventoryActionLogic.assetLandmark
            let invType = isEven ? 0 : 3
            let created: Int32 = 1_700_000_100 + Int32(idx)
            return NotecardEmbeddedItem(
                extCharIndex: idx,
                itemId: UUID(),
                parentId: UUID(),
                assetId: UUID(),
                name: "Item #\(idx) | Gift\nLine",
                description: "Desc \(idx)|extra",
                assetType: assetType,
                invType: invType,
                flags: UInt32(idx),
                baseMask: InventoryPermissions.permAll,
                ownerMask: InventoryPermissions.permAll,
                nextOwnerMask: InventoryPermissions.permCMT,
                creatorId: UUID(),
                ownerId: UUID(),
                saleType: 0,
                salePrice: 0,
                creationDate: created
            )
        }

        let encodedBlock = NotecardParser.encodeEmbeddedItemsBlock(items)
        XCTAssertTrue(P.isValidEmbeddedBlock(encodedBlock))

        let fullNotecard = NotecardParser.encodeLindenNotecard(
            "Check out all 7 gifts!",
            embeddedItemsBlock: encodedBlock
        )
        let reparsed = NotecardParser.parse(fullNotecard)
        XCTAssertEqual(reparsed.bodyText, "Check out all 7 gifts!")
        XCTAssertEqual(reparsed.embeddedItemCount, 7)
        XCTAssertEqual(reparsed.embeddedItems.count, 7)
        XCTAssertEqual(reparsed.embeddedItems[0].itemId, items[0].itemId)
        XCTAssertEqual(reparsed.embeddedItems[0].assetId, items[0].assetId)
        XCTAssertEqual(reparsed.embeddedItems[0].assetType, InventoryActionLogic.assetTexture)
        XCTAssertFalse(reparsed.embeddedItems[0].name.contains("|"))
        XCTAssertFalse(reparsed.embeddedItems[0].name.contains("\n"))
        XCTAssertEqual(reparsed.embeddedItems[6].extCharIndex, 6)
        XCTAssertEqual(reparsed.embeddedItems[6].itemId, items[6].itemId)

        // Removing all items serializes a valid count 0 block.
        let emptyBlock = NotecardParser.encodeEmbeddedItemsBlock([])
        XCTAssertTrue(P.isValidEmbeddedBlock(emptyBlock))
        let reparsedEmpty = NotecardParser.parse(
            NotecardParser.encodeLindenNotecard("No attachments", embeddedItemsBlock: emptyBlock)
        )
        XCTAssertEqual(reparsedEmpty.embeddedItemCount, 0)
        XCTAssertTrue(reparsedEmpty.embeddedItems.isEmpty)
    }

    func testEditContextWithUpdatedAttachmentsReindexesAndSerializes() {
        let initial = NotecardParser.parse(wire(body: "Original", block: block))
        let context = P.EditContext(itemId: "card-1", parsed: initial)
        XCTAssertFalse(context.attachmentsModified)
        XCTAssertEqual(context.embeddedItems.count, 1)

        let added = InventoryItemInfo(
            id: UUID(),
            parentId: UUID(),
            name: "New Texture",
            assetType: InventoryActionLogic.assetTexture,
            description: "Poster",
            assetId: UUID()
        )
        let updated = context.withUpdatedAttachments(
            context.embeddedItems + [NotecardEmbeddedItem(from: added, extCharIndex: 1)]
        )
        XCTAssertTrue(updated.attachmentsModified)
        XCTAssertEqual(updated.embeddedItemCount, 2)
        XCTAssertEqual(updated.embeddedItems.count, 2)
        XCTAssertNotNil(updated.embeddedItemsBlock)
        XCTAssertTrue(P.isValidEmbeddedBlock(updated.embeddedItemsBlock ?? []))
    }

    func testEditorRulesMarkDirtyWhenAttachmentsModified() {
        XCTAssertFalse(
            NotecardEditorRules.isDirty(
                isCreate: false,
                body: "Same",
                initialBody: "Same",
                attachmentsModified: false
            )
        )
        XCTAssertTrue(
            NotecardEditorRules.isDirty(
                isCreate: false,
                body: "Same",
                initialBody: "Same",
                attachmentsModified: true
            )
        )
        XCTAssertTrue(
            NotecardEditorRules.shouldConfirmDiscard(
                isCreate: false,
                body: "Same",
                initialBody: "Same",
                attachmentsModified: true
            )
        )
        XCTAssertTrue(
            NotecardEditorRules.shouldPreventInteractiveDismiss(
                isCreate: false,
                body: "Same",
                initialBody: "Same",
                saving: false,
                attachmentsModified: true
            )
        )
    }

    func testCopyInventoryFromNotecardBodyEncodingLayout() {
        let agentId = UUID(uuidString: "01020304-0506-0708-090a-0b0c0d0e0f10")!
        let sessionId = UUID(uuidString: "11121314-1516-1718-191a-1b1c1d1e1f20")!
        let notecardId = UUID(uuidString: "21222324-2526-2728-292a-2b2c2d2e2f30")!
        let itemId = UUID(uuidString: "31323334-3536-3738-393a-3b3c3d3e3f40")!
        let folderId = UUID(uuidString: "41424344-4546-4748-494a-4b4c4d4e4f50")!

        XCTAssertEqual(InventoryStreaming.copyInventoryFromNotecardId, 0xFFFF_0109)

        let body = InventoryStreaming.copyInventoryFromNotecardBody(
            agentId: agentId,
            sessionId: sessionId,
            notecardItemId: notecardId,
            objectId: InventoryStreaming.nullUuid,
            itemId: itemId,
            folderId: folderId
        )
        XCTAssertEqual(body.count, 97)

        var reader = RadarWireReader(body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.uuid(), notecardId)
        XCTAssertEqual(reader.uuid(), InventoryStreaming.nullUuid)
        XCTAssertEqual(reader.u8(), 1)
        XCTAssertEqual(reader.uuid(), itemId)
        XCTAssertEqual(reader.uuid(), folderId)
    }

    @MainActor
    func testCopyEmbeddedItemFromNotecardTransmitsUdpAndRefreshesTargetFolder() async throws {
        let agentId = UUID()
        let sessionId = UUID()
        let notecardId = UUID()
        let embeddedItemId = UUID()
        let rootId = UUID()
        let landmarksFolderId = UUID()

        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: agentId)
        store.activeSessionId = sessionId
        store.inventorySnapshot = InventorySnapshot(
            rootId: rootId,
            folders: [
                rootId: InventoryFolderInfo(id: rootId, parentId: nil, name: "My Inventory", typeDefault: 8, version: 1),
                landmarksFolderId: InventoryFolderInfo(
                    id: landmarksFolderId,
                    parentId: rootId,
                    name: "Landmarks",
                    typeDefault: InventoryActionLogic.assetLandmark,
                    version: 1
                ),
            ],
            items: [:],
            loaded: [rootId, landmarksFolderId]
        )

        var sentWireId: UInt32?
        var sentBody: Data?
        store.onSendRawUdpMessage = { wireId, body in
            sentWireId = wireId
            sentBody = body
            return true
        }

        var refreshedFolderId: UUID?
        store.onFetchInventoryFolder = { folderId, completion in
            refreshedFolderId = folderId
            completion(nil)
        }

        let embedded = NotecardEmbeddedItem(
            extCharIndex: 0,
            itemId: embeddedItemId,
            assetId: UUID(),
            name: "Event Plaza",
            assetType: InventoryActionLogic.assetLandmark
        )

        let resolvedFolder = try await store.copyEmbeddedItemFromNotecard(
            notecardItemId: notecardId,
            embeddedItem: embedded
        )
        XCTAssertEqual(resolvedFolder, landmarksFolderId)
        XCTAssertEqual(sentWireId, InventoryStreaming.copyInventoryFromNotecardId)
        XCTAssertEqual(refreshedFolderId, landmarksFolderId)

        let body = try XCTUnwrap(sentBody)
        XCTAssertEqual(body.count, 97)
        var reader = RadarWireReader(body)
        XCTAssertEqual(reader.uuid(), agentId)
        XCTAssertEqual(reader.uuid(), sessionId)
        XCTAssertEqual(reader.uuid(), notecardId)
        XCTAssertEqual(reader.uuid(), InventoryStreaming.nullUuid)
        XCTAssertEqual(reader.u8(), 1)
        XCTAssertEqual(reader.uuid(), embeddedItemId)
        XCTAssertEqual(reader.uuid(), landmarksFolderId)
    }

    @MainActor
    func testCreateNotecardRejectsMalformedEmbeddedBlockFailClosed() async {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "agni", name: "Tester Resident", agentId: UUID())
        let badBlock = Array("corrupt embedded block".utf8)
        do {
            try await store.createNotecard(
                folderId: UUID(),
                name: "Bad Note",
                body: "Body",
                embeddedItemsBlock: badBlock
            )
            XCTFail("Expected malformed embedded block on create to fail closed")
        } catch let error as InventoryBridgeError {
            XCTAssertEqual(error, .notecardUploadFailed("invalid embedded items block"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
