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
}
