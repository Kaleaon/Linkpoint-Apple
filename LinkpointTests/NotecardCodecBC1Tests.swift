// Mirror cycle 425 (iOS leg, STAGED behind s896 flag).
// BC-1 canonical notecard codec: linkpoint-base ecf69357
// src/commonMain/kotlin/app/linkpoint/core/inventory/NotecardParser.kt
// + commonTest NotecardParserTest.kt (5 tests), ported 1:1, plus
// CR/clamp/BOM pins from NotecardCodecVectors.py.
//
// These tests bind the shell-local `NotecardParser` in
// Linkpoint/Inventory.swift, whose algorithm is byte-identical to
// the canonical base codec (see NOTECARD-CODEC-BC1-IOS.md audit).
// At landing, when the local encode/extract copy is retired for
// the base XCFramework binding, only the receiver name changes;
// every assertion below must pass unchanged against the base type.
// `extractSlurls` is NOT part of BC-1 and stays shell-side.
// Apple proof pending: no Xcode in this sandbox — UNVERIFIED-ON-APPLE.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class NotecardCodecBC1Tests: XCTestCase {
    // Base: extractsMultiByteUtf8BodyFromLindenTextVersion2WithoutTrailingBrace
    func testMultiByteUtf8RoundTrip() {
        let expected = "Café naïve — 東京タワー — 🚀✨\nSecond line with } braces { inside body!"
        let encoded = NotecardParser.encodeLindenNotecard(expected)
        XCTAssertEqual(NotecardParser.extractBodyText(encoded), expected)
    }

    // Base: handlesEmbeddedItemsBlockWithNestedBracesBeforeOuterTextLength
    func testEmbeddedItemsBlockBeforeOuterTextLength() {
        let body = "Rules of the region:\n1. Be kind.\n2. Have fun!"
        let header = """
        Linden text version 2
        {
        LLEmbeddedItems version 1
        {
        count 1
        {
        ext char index 0
        inv_item\t0
        \t{
        \titem_id\t11111111-2222-3333-4444-555555555555
        \tname\tEmbedded Landmark|
        \t}
        }
        }
        Text length \(Array(body.utf8).count)
        """ + "\n"
        let wire = Array(header.utf8) + Array(body.utf8) + Array("\n}\n".utf8)
        XCTAssertEqual(NotecardParser.extractBodyText(wire), body)
    }

    // Base: handlesCrlfLineEndingsAndEmptyNotecard
    func testCrlfLineEndingsAndEmptyNotecard() {
        let emptyWire = Array("Linden text version 1\r\n{\r\nText length 0\r\n}\r\n".utf8)
        XCTAssertEqual(NotecardParser.extractBodyText(emptyWire), "")

        let crlfBody = "Line A\r\nLine B"
        let crlfWire = Array(
            "Linden text version 2\r\n{\r\nLLEmbeddedItems version 1\r\n{\r\ncount 0\r\n}\r\nText length \(Array(crlfBody.utf8).count)\r\n".utf8
        )
            + Array(crlfBody.utf8) + Array("\r\n}\r\n".utf8)
        XCTAssertEqual(NotecardParser.extractBodyText(crlfWire), "Line A\nLine B")
    }

    // Base: fallsBackToPlainUtf8WhenNoLindenHeaderPresent
    func testPlainUtf8FallbackWithBom() {
        let plain: [UInt8] = [0xEF, 0xBB, 0xBF]
            + Array("Plain OpenSim text asset — привет!".utf8)
        XCTAssertEqual(
            NotecardParser.extractBodyText(plain),
            "Plain OpenSim text asset — привет!"
        )
    }

    // Base: encodeDoesNotNormalizeCrAndPinsByteLength — THE BC-1 pin.
    // Encode does NOT normalize CR/CRLF; Text length counts body
    // bytes as given. Decode normalizes CRLF to LF; lone CR survives.
    func testEncodeDoesNotNormalizeCrAndPinsByteLength() {
        let body = "Line A\r\nLine B\rLine C"
        let encoded = NotecardParser.encodeLindenNotecard(body)
        let header = String(decoding: encoded, as: UTF8.self)
        XCTAssertTrue(header.contains("Text length \(Array(body.utf8).count)\n"))
        XCTAssertEqual(
            NotecardParser.extractBodyText(encoded),
            "Line A\nLine B\rLine C"
        )
    }

    // Extra pins (vectors file): byte-exact encode, clamp, decoy.
    func testEncodeByteExactGoldens() {
        XCTAssertEqual(
            NotecardParser.encodeLindenNotecard(""),
            Array("Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount 0\n}\nText length 0\n\n}\n".utf8)
        )
        XCTAssertEqual(
            NotecardParser.encodeLindenNotecard("hi"),
            Array("Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount 0\n}\nText length 2\nhi\n}\n".utf8)
        )
        // Byte length, not character count: 東 is 3 UTF-8 bytes.
        let encoded = NotecardParser.encodeLindenNotecard("東")
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("Text length 3\n"))
    }

    func testDecodeClampAndFallbackPins() {
        XCTAssertEqual(NotecardParser.extractBodyText([]), "")
        XCTAssertEqual(
            NotecardParser.extractBodyText(
                Array("Linden text version 2\n{\nText length 9999\nshort".utf8)
            ),
            "short"
        )
        XCTAssertEqual(
            NotecardParser.extractBodyText(
                Array("Linden text version 2\n{\nText length -3\nbody\n}\n".utf8)
            ),
            ""
        )
        // Embedded decoy at braceDepth >= 2 must not win.
        let decoy = Array((
            "Linden text version 2\n{\nLLEmbeddedItems version 1\n{\ncount 1\n{\n"
                + "Text length 3\nXXX\n}\n}\nText length 4\nreal\n}\n"
        ).utf8)
        XCTAssertEqual(NotecardParser.extractBodyText(decoy), "real")
    }
}
