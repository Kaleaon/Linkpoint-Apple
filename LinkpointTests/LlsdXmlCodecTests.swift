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

    // MARK: - SsaLlsdXmlCodec Delegation & Hardening

    func testSsaLlsdXmlCodecParseMapPreservesStringUuidAndBoolBehavior() {
        let assetId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>uploader</key><string>  https://sim.secondlife.com/cap/upload-shape  </string>
            <key>uploader</key><string>   </string>
            <key>new_asset</key><uuid>\(assetId.uuidString.lowercased())</uuid>
            <key>null_asset</key><uuid>00000000-0000-0000-0000-000000000000</uuid>
            <key>success_true</key><boolean>true</boolean>
            <key>success_one</key><boolean>1</boolean>
            <key>success_false</key><boolean>false</boolean>
            <key>success_zero</key><boolean>0</boolean>
            <key>int_true</key><integer>1</integer>
            <key>int_false</key><integer>0</integer>
            <key>optional_field</key><undef/>
        </map></llsd>
        """.utf8)

        let parsed = SsaLlsdXmlCodec.parseMap(from: xml)
        XCTAssertEqual(parsed.string(forKey: "uploader"), "https://sim.secondlife.com/cap/upload-shape")
        XCTAssertEqual(parsed.uuid(forKey: "new_asset"), assetId)
        XCTAssertNil(parsed.uuid(forKey: "null_asset"))
        XCTAssertEqual(parsed.bool(forKey: "success_true"), true)
        XCTAssertEqual(parsed.bool(forKey: "success_one"), true)
        XCTAssertEqual(parsed.bool(forKey: "success_false"), false)
        XCTAssertEqual(parsed.bool(forKey: "success_zero"), false)
        XCTAssertEqual(parsed.bool(forKey: "int_true"), true)
        XCTAssertEqual(parsed.bool(forKey: "int_false"), false)
        XCTAssertNil(parsed.string(forKey: "optional_field"))
        XCTAssertNil(parsed.strings["optional_field"])
    }

    func testSsaLlsdXmlCodecParseMapIgnoresNestedMapKeys() {
        let topAssetId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let nestedAssetId = UUID(uuidString: "99999999-8888-7777-6666-555555555555")!
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>uploader</key><string>https://sim.secondlife.com/cap/top-level</string>
            <key>new_asset</key><uuid>\(topAssetId.uuidString.lowercased())</uuid>
            <key>success</key><boolean>true</boolean>
            <key>nested</key><map>
                <key>uploader</key><string>https://evil.example/cap/hijack</string>
                <key>new_asset</key><uuid>\(nestedAssetId.uuidString.lowercased())</uuid>
                <key>success</key><boolean>false</boolean>
                <key>nested_only</key><string>should-be-ignored</string>
            </map>
        </map></llsd>
        """.utf8)

        let parsed = SsaLlsdXmlCodec.parseMap(from: xml)
        XCTAssertEqual(parsed.string(forKey: "uploader"), "https://sim.secondlife.com/cap/top-level")
        XCTAssertEqual(parsed.uuid(forKey: "new_asset"), topAssetId)
        XCTAssertEqual(parsed.bool(forKey: "success"), true)
        XCTAssertNil(parsed.string(forKey: "nested_only"))
    }

    func testSsaLlsdXmlCodecParseMapRejectsExternalEntityExpansion() {
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE llsd [
            <!ENTITY secret SYSTEM "file:///etc/passwd">
        ]>
        <llsd><map>
            <key>message</key><string>&secret;</string>
            <key>success</key><boolean>true</boolean>
        </map></llsd>
        """.utf8)

        let parsed = SsaLlsdXmlCodec.parseMap(from: xml)
        let message = parsed.string(forKey: "message") ?? ""
        XCTAssertFalse(message.contains("root:"), "External entity must not be expanded")
        XCTAssertEqual(SsaLlsdXmlCodec.parseMap(from: Data("not xml".utf8)), SsaLlsdMap())
    }

    func testSsaLlsdXmlCodecNewFileAgentInventoryStep1DelegatesToSharedCodec() {
        let folderId = UUID(uuidString: "12345678-1234-1234-1234-123456789abc")!
        let xml = SsaLlsdXmlCodec.newFileAgentInventoryStep1(
            folderId: folderId,
            name: "My <Shape> & 'Look'",
            description: "Desc \"quoted\""
        )
        XCTAssertTrue(xml.contains("<key>folder_id</key><uuid>12345678-1234-1234-1234-123456789abc</uuid>"))
        XCTAssertTrue(xml.contains("<key>name</key><string>My &lt;Shape&gt; &amp; &apos;Look&apos;</string>"))
        XCTAssertTrue(xml.contains("<key>description</key><string>Desc &quot;quoted&quot;</string>"))
        XCTAssertTrue(xml.contains("<key>asset_type</key><string>\(SsaShapeSaveBakePolicy.newAssetType)</string>"))
        XCTAssertTrue(xml.contains("<key>inventory_type</key><string>\(SsaShapeSaveBakePolicy.newInventoryType)</string>"))
        XCTAssertTrue(xml.contains("<key>next_owner_mask</key><integer>532480</integer>"))
        XCTAssertEqual(SsaLlsdXmlCodec.escapeXml("a & b < c"), "a &amp; b &lt; c")
    }

    func testExtEnvironmentLlsdCodecRejectsTopLevelFailureAndIgnoresNestedMap() {
        let acceptedWithNestedFailure = Data("""
        <llsd><map>
            <key>success</key><boolean>true</boolean>
            <key>details</key><map>
                <key>success</key><boolean>false</boolean>
                <key>message</key><string>Nested failure should be ignored</string>
            </map>
        </map></llsd>
        """.utf8)
        XCTAssertNil(ExtEnvironmentLlsdCodec.parseServerRejectionMessage(from: acceptedWithNestedFailure))

        let rejected = Data("""
        <llsd><map>
            <key>success</key><boolean>0</boolean>
            <key>message</key><string>  Parcel environment locked  </string>
        </map></llsd>
        """.utf8)
        XCTAssertEqual(
            ExtEnvironmentLlsdCodec.parseServerRejectionMessage(from: rejected),
            "Parcel environment locked"
        )
        XCTAssertEqual(ExtEnvironmentLlsdCodec.xmlEscape("A & <B>"), "A &amp; &lt;B&gt;")
    }

    // MARK: - Mesh asset_resources Quote & Land Impact Weight Parsing

    func testEncodeNewFileAgentInventoryQuoteWithMeshAssetResources() {
        let folderId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let resources = MeshAssetResourcesQuote(
            meshName: "Crate & <Box>",
            scaleX: 2.0,
            scaleY: 1.5,
            scaleZ: 1.0,
            highLodBytes: 1200,
            mediumLodBytes: 600,
            lowLodBytes: 300,
            lowestLodBytes: 120,
            physicsShapeBytes: 240,
            physicsConvexBytes: 80,
            skinBytes: 420,
            submeshCount: 2,
            hasSkin: true,
            meshPayloadBytes: Data([0x01, 0x02, 0x03])
        )
        let data = LlsdXmlCodec.encodeNewFileAgentInventoryQuote(
            folderId: folderId,
            name: "Crate",
            description: "Mesh test",
            assetType: "mesh",
            inventoryType: "mesh",
            expectedUploadCost: 0,
            nextOwnerMask: 581_632,
            assetResources: resources
        )
        let xml = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>asset_resources</key><map>"))
        XCTAssertTrue(xml.contains("<key>mesh_name</key><string>Crate &amp; &lt;Box&gt;</string>"))
        XCTAssertTrue(xml.contains("<key>high_lod</key><integer>1200</integer>"))
        XCTAssertTrue(xml.contains("<key>medium_lod</key><integer>600</integer>"))
        XCTAssertTrue(xml.contains("<key>low_lod</key><integer>300</integer>"))
        XCTAssertTrue(xml.contains("<key>lowest_lod</key><integer>120</integer>"))
        XCTAssertTrue(xml.contains("<key>physics_shape</key><integer>240</integer>"))
        XCTAssertTrue(xml.contains("<key>physics_convex</key><integer>80</integer>"))
        XCTAssertTrue(xml.contains("<key>skin</key><integer>420</integer>"))
        XCTAssertTrue(xml.contains("<key>has_skin</key><boolean>1</boolean>"))
        XCTAssertTrue(xml.contains("<key>mesh_list</key><array><binary encoding=\"base64\">AQID</binary></array>"))
        XCTAssertTrue(xml.contains("<key>metric</key><string>v2_streaming</string>"))
    }

    func testParseLandImpactWeightsExtractsDownloadPhysicsServerAndMax() {
        let step1Xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>state</key><string>upload</string>
            <key>uploader</key><string>https://sim.secondlife.com/cap/mesh-uploader</string>
            <key>upload_price</key><integer>15</integer>
            <key>mesh_streaming_cost</key><real>2.4</real>
            <key>mesh_physics_cost</key><real>1.1</real>
            <key>mesh_simulation_cost</key><real>0.5</real>
        </map></llsd>
        """.utf8)
        let parsedMap = LlsdXmlCodec.parseTopLevelMap(step1Xml)
        let weights = LlsdXmlCodec.parseLandImpactWeights(from: parsedMap ?? [:])
        XCTAssertNotNil(weights)
        XCTAssertEqual(weights?.downloadWeight ?? -1, 2.4, accuracy: 0.001)
        XCTAssertEqual(weights?.physicsWeight ?? -1, 1.1, accuracy: 0.001)
        XCTAssertEqual(weights?.serverWeight ?? -1, 0.5, accuracy: 0.001)
        XCTAssertEqual(weights?.landImpact ?? -1, 2.4, accuracy: 0.001)

        // No weight fields -> nil.
        XCTAssertNil(LlsdXmlCodec.parseLandImpactWeights(from: ["state": "upload", "upload_price": "10"]))
    }

    // MARK: - XmlSupportPolicy Consolidation & Typed LlsdValue Tree

    func testXmlEscapeMatchesXmlSupportPolicyEscapeQuotesTrue() {
        let samples = [
            "",
            "plain text 123",
            "A & B < C > \"D\" 'E'",
            "<script>alert(\"x\" & 'y')</script>",
        ]
        for sample in samples {
            XCTAssertEqual(
                LlsdXmlCodec.xmlEscape(sample),
                XmlSupportPolicy.escapeXml(sample, escapeQuotes: true)
            )
        }
    }

    func testAllLlsdParsersRejectDoctypeAndEntityPayloads() {
        let xxeMap = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE llsd [
            <!ENTITY secret SYSTEM "file:///etc/passwd">
        ]>
        <llsd><map>
            <key>message</key><string>&secret;</string>
            <key>groups</key><array><map><key>name</key><string>Evil</string></map></array>
        </map></llsd>
        """.utf8)
        let lowercaseDoctype = Data("""
        <!doctype llsd><llsd><map><key>ok</key><string>1</string></map></llsd>
        """.utf8)
        let entityOnly = Data("""
        <!ENTITY x "y"><llsd><map><key>ok</key><string>1</string></map></llsd>
        """.utf8)

        for payload in [xxeMap, lowercaseDoctype, entityOnly] {
            XCTAssertNil(LlsdXmlCodec.parseLlsdValue(payload))
            XCTAssertNil(LlsdXmlCodec.parseLlsdTree(payload))
            XCTAssertNil(LlsdXmlCodec.parseLlsdXmlRootMap(payload))
            XCTAssertNil(LlsdXmlCodec.parseTopLevelMap(payload))
            XCTAssertNil(LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(payload, arrayKey: "groups"))
            XCTAssertNil(LlsdXmlCodec.parseAisCategoryThumbnails(payload))
        }
    }

    func testAllLlsdXmlParsersRejectDoctypeAndEntityDeclarations() {
        let payloads = [
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE llsd [<!ENTITY marker "INERT_TEST">]>
            <llsd><map>
                <key>status</key><string>&marker;</string>
                <key>groups</key><array><map><key>name</key><string>&marker;</string></map></array>
            </map></llsd>
            """,
            """
            <?xml version="1.0" encoding="UTF-8"?>
            <!dOcTyPe llsd [<!EnTiTy marker "INERT_TEST">]>
            <llsd><map>
                <key>status</key><string>&marker;</string>
            </map></llsd>
            """,
            """
            <!DOCTYPE llsd>
            <llsd><map><key>status</key><string>ok</string></map></llsd>
            """,
            """
            <!entity marker "INERT_TEST">
            <llsd><map><key>status</key><string>ok</string></map></llsd>
            """,
        ]

        for payload in payloads {
            let data = Data(payload.utf8)
            XCTAssertNil(LlsdXmlCodec.parseLlsdTree(data))
            XCTAssertNil(LlsdXmlCodec.parseTopLevelMap(data))
            XCTAssertNil(LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(data, arrayKey: "groups"))
        }

        // Valid LLSD XML without DTD or entity declarations continues to parse normally.
        let validData = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <llsd><map>
            <key>status</key><string>ok &amp; ready</string>
            <key>groups</key><array>
                <map><key>name</key><string>Builders</string></map>
            </array>
        </map></llsd>
        """.utf8)

        let tree = LlsdXmlCodec.parseLlsdTree(validData) as? [String: Any]
        XCTAssertEqual(tree?["status"] as? String, "ok & ready")

        let topMap = LlsdXmlCodec.parseTopLevelMap(validData)
        XCTAssertEqual(topMap?["status"], "ok & ready")

        let mapWithArray = LlsdXmlCodec.parseTopLevelMapWithArrayOfMaps(validData, arrayKey: "groups")
        XCTAssertEqual(mapWithArray?.entries["status"], "ok & ready")
        XCTAssertEqual(mapWithArray?.arrayMaps.first?["name"], "Builders")
    }

    func testParseLlsdValuePreservesOrderUntrimmedTextAndDistinctTags() {
        let xml = Data("""
        <llsd><map>
            <key>  spaced_key  </key><string>  padded value  </string>
            <key>count</key><integer>42</integer>
            <key>blob</key><binary>AQID</binary>
            <key>empty</key><undef/>
            <key>items</key><array><string>first</string><undef/></array>
        </map></llsd>
        """.utf8)

        let parsed = LlsdXmlCodec.parseLlsdValue(xml)
        XCTAssertEqual(
            parsed,
            .map([
                ("  spaced_key  ", .string("  padded value  ")),
                ("count", .scalar("42")),
                ("blob", .binary("AQID")),
                ("empty", .undef),
                ("items", .array([.string("first"), .undef])),
            ])
        )
    }
}
