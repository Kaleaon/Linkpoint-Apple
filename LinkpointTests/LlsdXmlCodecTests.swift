// Unit tests for shared pure-Foundation `LlsdXmlCodec` helpers and options:
// XML escaping, integer parsing, NewFileAgentInventory quote encoding,
// parameterized top-level map parsing (trimming, undef handling, duplicate-key
// preservation, binary scalar tags), and nested array-of-maps extraction.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LlsdXmlCodecTests: XCTestCase {
    // MARK: - XML Escaping & Integer Parsing

    func testXmlEscapeEscapesAllFiveXmlEntities() {
        let raw = "A & B < C > \"D\" 'E'"
        XCTAssertEqual(
            LlsdXmlCodec.xmlEscape(raw),
            "A &amp; B &lt; C &gt; &quot;D&quot; &apos;E&apos;"
        )
        XCTAssertEqual(LlsdXmlCodec.xmlEscape("plain-text_123"), "plain-text_123")
        XCTAssertEqual(LlsdXmlCodec.xmlEscape(""), "")
    }

    func testParseIntValueHandlesIntegersFloatsWhitespaceAndInvalidValues() {
        XCTAssertEqual(LlsdXmlCodec.parseIntValue("10"), 10)
        XCTAssertEqual(LlsdXmlCodec.parseIntValue("  -42 \n"), -42)
        XCTAssertEqual(LlsdXmlCodec.parseIntValue("10.4"), 10)
        XCTAssertEqual(LlsdXmlCodec.parseIntValue("10.6"), 11)
        XCTAssertNil(LlsdXmlCodec.parseIntValue(nil))
        XCTAssertNil(LlsdXmlCodec.parseIntValue(""))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("   "))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("nan"))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("inf"))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("not-a-number"))
        // Session 1455: finite but out of Int range must be
        // nil, never a trap (server-supplied LLSD scalars).
        XCTAssertNil(LlsdXmlCodec.parseIntValue("1e30"))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("-1e30"))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("9223372036854775808"))
        XCTAssertNil(LlsdXmlCodec.parseIntValue("99999999999999999999999999"))
    }

    func testEncodeNewFileAgentInventoryQuoteEscapesAndFormatsFields() {
        let folderId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let data = LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: folderId,
            name: "Chair & <Table>",
            description: "Quote \"a\" & 'b'",
            assetType: "mesh",
            inventoryType: "mesh",
            expectedUploadCost: 10,
            nextOwnerMask: 581_632,
            everyoneMask: 16,
            groupMask: 32
        )
        let xml = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>asset_type</key><string>mesh</string>"))
        XCTAssertTrue(xml.contains("<key>description</key><string>Quote &quot;a&quot; &amp; &apos;b&apos;</string>"))
        XCTAssertTrue(xml.contains("<key>everyone_mask</key><integer>16</integer>"))
        XCTAssertTrue(xml.contains("<key>expected_upload_cost</key><integer>10</integer>"))
        XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>11111111-2222-3333-4444-555555555555</uuid>"))
        XCTAssertTrue(xml.contains("<key>group_mask</key><integer>32</integer>"))
        XCTAssertTrue(xml.contains("<key>inventory_type</key><string>mesh</string>"))
        XCTAssertTrue(xml.contains("<key>name</key><string>Chair &amp; &lt;Table&gt;</string>"))
        XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>581632</integer>"))
    }

    // MARK: - MapParseOptions

    func testTrimValuesOptionControlsWhitespaceTrimming() {
        let xml = Data("""
        <llsd><map>
            <key>message</key><string>  padded text  </string>
        </map></llsd>
        """.utf8)

        let trimmed = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(trimValues: true)
        )
        XCTAssertEqual(trimmed?["message"], "padded text")

        let untrimmed = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(trimValues: false)
        )
        XCTAssertEqual(untrimmed?["message"], "  padded text  ")
    }

    func testUndefOptionControlsEmptyStringStorage() {
        let xml = Data("""
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>optional_note</key><undef/>
        </map></llsd>
        """.utf8)

        let storeEmpty = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(storeEmptyStringForUndef: true)
        )
        XCTAssertEqual(storeEmpty?["optional_note"], "")

        let ignoreUndef = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(storeEmptyStringForUndef: false)
        )
        XCTAssertNil(ignoreUndef?["optional_note"])
        XCTAssertEqual(ignoreUndef?["state"], "upload")
    }

    func testDuplicateKeyOptionPreservesOrOverwritesWithEmptyValue() {
        let xml = Data("""
        <llsd><map>
            <key>uploader</key><string>https://sim.secondlife.com/cap/upload-1</string>
            <key>uploader</key><string>   </string>
            <key>state</key><string>pending</string>
            <key>state</key><string>upload</string>
        </map></llsd>
        """.utf8)

        let preserveNonEmpty = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(
                trimValues: true,
                preserveNonEmptyOnDuplicateKey: true
            )
        )
        XCTAssertEqual(preserveNonEmpty?["uploader"], "https://sim.secondlife.com/cap/upload-1")
        XCTAssertEqual(preserveNonEmpty?["state"], "upload")

        let alwaysOverwrite = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(
                trimValues: true,
                preserveNonEmptyOnDuplicateKey: false
            )
        )
        XCTAssertEqual(alwaysOverwrite?["uploader"], "")
        XCTAssertEqual(alwaysOverwrite?["state"], "upload")
    }

    func testBinaryScalarTagOptionIncludesOrIgnoresBinaryValues() {
        let xml = Data("""
        <llsd><map>
            <key>payload</key><binary>AQID</binary>
            <key>success</key><boolean>true</boolean>
        </map></llsd>
        """.utf8)

        let withoutBinary = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(includeBinaryScalarTag: false)
        )
        XCTAssertNil(withoutBinary?["payload"])
        XCTAssertEqual(withoutBinary?["success"], "true")

        let withBinary = LlsdXmlCodec.parseTopLevelMap(
            xml,
            options: LlsdXmlCodec.MapParseOptions(includeBinaryScalarTag: true)
        )
        XCTAssertEqual(withBinary?["payload"], "AQID")
        XCTAssertEqual(withBinary?["success"], "true")
    }

    // MARK: - Nested Array of Maps (AgentProfile)

    func testParseTopLevelMapWithArrayOfMapsExtractsGroupsAndIgnoresOtherArrays() {
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>id</key><uuid>12345678-1234-1234-1234-123456789abc</uuid>
            <key>tags</key><array>
                <map>
                    <key>name</key><string>Ignored Tag</string>
                </map>
            </array>
            <key>groups</key><array>
                <map>
                    <key>id</key><uuid>00000000-0000-0000-0000-000000000001</uuid>
                    <key>name</key><string>  Builders Guild  </string>
                    <key>meta</key><map><key>name</key><string>Nested Ignored</string></map>
                    <key>empty</key><undef/>
                </map>
                <map>
                    <key>id</key><uuid>00000000-0000-0000-0000-000000000002</uuid>
                    <key>name</key><string>Scripters United</string>
                </map>
            </array>
            <key>online</key><boolean>true</boolean>
        </map></llsd>
        """.utf8)

        let parsed = LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(xml, arrayKey: "groups")
        XCTAssertEqual(parsed?.entries["id"], "12345678-1234-1234-1234-123456789abc")
        XCTAssertEqual(parsed?.entries["online"], "true")
        XCTAssertEqual(parsed?.arrayMaps.count, 2)
        XCTAssertEqual(parsed?.arrayMaps[0]["name"], "Builders Guild")
        XCTAssertNil(parsed?.arrayMaps[0]["empty"])
        XCTAssertEqual(parsed?.arrayMaps[1]["name"], "Scripters United")
    }

    func testMalformedXmlOrMissingRootMapReturnsNil() {
        XCTAssertNil(LlsdXmlCodec.parseTopLevelMap(Data("not xml".utf8)))
        XCTAssertNil(LlsdXmlCodec.parseTopLevelMap(Data("<llsd><array><string>hi</string></array></llsd>".utf8)))
        XCTAssertNil(LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(Data("not xml".utf8), arrayKey: "groups"))
    }
}
