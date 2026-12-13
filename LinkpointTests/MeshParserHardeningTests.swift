import Foundation
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

/// Unit tests covering XML DTD/entity hardening, XML resource caps,
/// COLLADA geometry bounds & finite-float validation, glTF/GLB accessor
/// bounds & UNSIGNED_INT safety, and valid conversion/LLMesh round-trips.
final class MeshParserHardeningTests: XCTestCase {

    // MARK: - Helpers

    private func assertThrowsAssetUploadError(
        _ expression: () throws -> Void,
        _ message: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            try expression()
            XCTFail("Expected AssetUploadError to be thrown. \(message)", file: file, line: line)
        } catch is AssetUploadError {
            // Expected
        } catch {
            XCTFail("Expected AssetUploadError, got \(type(of: error)): \(error). \(message)", file: file, line: line)
        }
    }

    private func makeValidCollada(
        upAxis: String = "Z_UP",
        unitMeter: String = "0.01",
        positions: String = "0 0 0 100 0 0 0 200 100",
        stride: String = "3",
        inputOffset: String = "0",
        indices: String = "0 1 2",
        diffuseColor: String = "0.2 0.6 0.8 1.0",
        shininess: String = "64"
    ) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
          <asset>
            <contributor><authoring_tool>Blender 4.2</authoring_tool></contributor>
            <unit name="centimeter" meter="\(unitMeter)"/>
            <up_axis>\(upAxis)</up_axis>
          </asset>
          <library_effects>
            <effect id="TealPaint-effect">
              <profile_COMMON>
                <technique sid="common">
                  <phong>
                    <diffuse><color>\(diffuseColor)</color></diffuse>
                    <shininess><float>\(shininess)</float></shininess>
                  </phong>
                </technique>
              </profile_COMMON>
            </effect>
          </library_effects>
          <library_materials>
            <material id="TealPaint-material" name="TealPaint">
              <instance_effect url="#TealPaint-effect"/>
            </material>
          </library_materials>
          <library_geometries>
            <geometry id="Crate-mesh" name="Crate">
              <mesh>
                <source id="Crate-positions">
                  <float_array id="Crate-positions-array" count="9">\(positions)</float_array>
                  <technique_common>
                    <accessor source="#Crate-positions-array" count="3" stride="\(stride)">
                      <param name="X" type="float"/>
                      <param name="Y" type="float"/>
                      <param name="Z" type="float"/>
                    </accessor>
                  </technique_common>
                </source>
                <vertices id="Crate-vertices">
                  <input semantic="POSITION" source="#Crate-positions"/>
                </vertices>
                <triangles material="TealPaint-material" count="1">
                  <input semantic="VERTEX" source="#Crate-vertices" offset="\(inputOffset)"/>
                  <p>\(indices)</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
    }

    private func makeFloatData(_ values: [Float]) -> Data {
        var out = Data(capacity: values.count * 4)
        for v in values {
            var bits = v.bitPattern.littleEndian
            out.append(Data(bytes: &bits, count: 4))
        }
        return out
    }

    private func makeUInt32Data(_ values: [UInt32]) -> Data {
        var out = Data(capacity: values.count * 4)
        for v in values {
            var le = v.littleEndian
            out.append(Data(bytes: &le, count: 4))
        }
        return out
    }

    private func makeGlb(json: String, bin: Data) -> Data {
        let jsonData = Data(json.utf8)
        let jsonPad = (4 - (jsonData.count % 4)) % 4
        let paddedJsonLen = jsonData.count + jsonPad
        let binPad = (4 - (bin.count % 4)) % 4
        let paddedBinLen = bin.count + binPad
        let totalLen = 12 + 8 + paddedJsonLen + 8 + paddedBinLen

        var glb = Data(capacity: totalLen)
        func putU32(_ v: UInt32) {
            var le = v.littleEndian
            glb.append(Data(bytes: &le, count: 4))
        }
        putU32(0x46546C67) // glTF
        putU32(2)
        putU32(UInt32(totalLen))
        putU32(UInt32(paddedJsonLen))
        putU32(0x4E4F534A) // JSON
        glb.append(jsonData)
        glb.append(Data(repeating: 0x20, count: jsonPad))
        putU32(UInt32(paddedBinLen))
        putU32(0x004E4942) // BIN\0
        glb.append(bin)
        glb.append(Data(repeating: 0x00, count: binPad))
        return glb
    }

    private func makeEmbeddedGltf(jsonWithBufferPlaceholder: (String, Int) -> String, bin: Data) -> Data {
        let uri = "data:application/octet-stream;base64,\(bin.base64EncodedString())"
        return Data(jsonWithBufferPlaceholder(uri, bin.count).utf8)
    }

    // MARK: - Valid conversion and LLMesh round-trip regressions

    func testValidColladaZUpCrateConversionAndLlMeshRoundTrip() throws {
        let dae = Data(makeValidCollada().utf8)
        let result = try ColladaToGltfConverter.convert(dae, fileName: "crate.dae")

        XCTAssertEqual(result.modelName, "crate")
        XCTAssertEqual(result.sourceUpAxis, "Z_UP")
        XCTAssertEqual(result.unitMeterScale, 0.01, accuracy: 1e-6)
        XCTAssertEqual(result.authoringTool, "Blender 4.2")
        XCTAssertTrue(result.convertedToYUp)
        XCTAssertTrue(result.appliedUnitScale)
        XCTAssertEqual(result.submeshCount, 1)
        XCTAssertEqual(result.totalVertices, 3)
        XCTAssertEqual(result.totalTriangles, 1)

        // Vertex 2: (0, 200, 100) * 0.01 -> (0, 2, 1) -> Z_UP->Y_UP (x, z, -y) = (0, 1, -2)
        let pos = result.parsedModel.submeshes[0].positions
        XCTAssertEqual(pos[6], 0, accuracy: 1e-4)
        XCTAssertEqual(pos[7], 1, accuracy: 1e-4)
        XCTAssertEqual(pos[8], -2, accuracy: 1e-4)

        // Material TealPaint: shininess 64 -> roughness 0.575
        XCTAssertEqual(result.materials.count, 1)
        XCTAssertEqual(result.materials[0].name, "TealPaint")
        XCTAssertEqual(result.materials[0].baseColorFactor[0], 0.2, accuracy: 1e-4)
        XCTAssertEqual(result.materials[0].baseColorFactor[1], 0.6, accuracy: 1e-4)
        XCTAssertEqual(result.materials[0].baseColorFactor[2], 0.8, accuracy: 1e-4)
        XCTAssertEqual(result.materials[0].roughnessFactor, 0.575, accuracy: 1e-3)

        // GLB framing and LLMesh round-trip
        XCTAssertGreaterThanOrEqual(result.glbBytes.count, 28)
        XCTAssertEqual(result.glbBytes.count % 4, 0)
        let reparsed = try MeshUploadEncoder.parseGlb(result.glbBytes, fileName: "crate.glb")
        XCTAssertEqual(reparsed.submeshes.count, 1)
        XCTAssertEqual(reparsed.totalVertices, 3)
        let llMesh = try MeshUploadEncoder.encodeToLlMesh(reparsed)
        XCTAssertFalse(llMesh.isEmpty)
    }

    func testValidColladaDisabledOptionsPreservesRawCoordinates() throws {
        let dae = Data(makeValidCollada().utf8)
        let options = ColladaToGltfOptions(convertToYUp: false, applyUnitScale: false)
        let result = try ColladaToGltfConverter.convert(dae, fileName: "crate.dae", options: options)

        let pos = result.parsedModel.submeshes[0].positions
        XCTAssertEqual(pos[6], 0, accuracy: 1e-4)
        XCTAssertEqual(pos[7], 200, accuracy: 1e-4)
        XCTAssertEqual(pos[8], 100, accuracy: 1e-4)
    }

    func testValidColladaPolylistFanTriangulation() throws {
        let dae = """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA version="1.4.1">
          <library_geometries>
            <geometry id="Quad" name="Quad">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="12">0 0 0  1 0 0  1 1 0  0 1 0</float_array>
                  <technique_common>
                    <accessor source="#pos-arr" count="4" stride="3"/>
                  </technique_common>
                </source>
                <vertices id="verts"><input semantic="POSITION" source="#pos"/></vertices>
                <polylist count="1">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <vcount>4</vcount>
                  <p>0 1 2 3</p>
                </polylist>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(dae.utf8)
        let converted = try ColladaToGltfConverter.convert(data, fileName: "quad.dae")
        XCTAssertEqual(converted.totalVertices, 4)
        XCTAssertEqual(converted.totalTriangles, 2)

        let encoded = try MeshUploadEncoder.parseCollada(data, fileName: "quad.dae")
        XCTAssertEqual(encoded.totalVertices, 4)
        XCTAssertEqual(encoded.totalTriangles, 2)
    }

    func testValidEmbeddedGltfAndLlMeshRoundTrip() throws {
        let posBytes = makeFloatData([0, 0, 0, 1, 0, 0, 0, 1, 0])
        let idxBytes = makeUInt32Data([0, 1, 2])
        let bin = posBytes + idxBytes
        let gltf = makeEmbeddedGltf(
            jsonWithBufferPlaceholder: { uri, byteLength in
                """
                {
                  "asset": { "version": "2.0" },
                  "buffers": [{ "uri": "\(uri)", "byteLength": \(byteLength) }],
                  "bufferViews": [
                    { "buffer": 0, "byteOffset": 0, "byteLength": 36 },
                    { "buffer": 0, "byteOffset": 36, "byteLength": 12 }
                  ],
                  "accessors": [
                    { "bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3" },
                    { "bufferView": 1, "componentType": 5125, "count": 3, "type": "SCALAR" }
                  ],
                  "meshes": [{
                    "name": "embedded",
                    "primitives": [{ "attributes": { "POSITION": 0 }, "indices": 1 }]
                  }]
                }
                """
            },
            bin: bin
        )

        let model = try MeshUploadEncoder.parseGltfJson(gltf, fileName: "embedded.gltf")
        XCTAssertEqual(model.name, "embedded")
        XCTAssertEqual(model.submeshes.count, 1)
        XCTAssertEqual(model.totalVertices, 3)
        XCTAssertEqual(model.totalTriangles, 1)
        let llMesh = try MeshUploadEncoder.encodeToLlMesh(model)
        XCTAssertFalse(llMesh.isEmpty)
    }

    // MARK: - XML DTD / Entity hardening tests

    func testUtf16ColladaWithDoctypeAndEntityRejected() {
        let xxeXml = """
        <?xml version="1.0" encoding="utf-16"?>
        <!DOCTYPE COLLADA [
          <!ENTITY xxe SYSTEM "file:///etc/passwd">
        ]>
        <COLLADA><asset><contributor><authoring_tool>&xxe;</authoring_tool></contributor></asset></COLLADA>
        """
        let bareDoctypeXml = """
        <?xml version="1.0" encoding="utf-16"?>
        <!DOCTYPE COLLADA>
        <COLLADA/>
        """

        let payloads: [Data] = [
            xxeXml.data(using: .utf16)!,
            xxeXml.data(using: .utf16LittleEndian)!,
            xxeXml.data(using: .utf16BigEndian)!,
            bareDoctypeXml.data(using: .utf16LittleEndian)!,
            bareDoctypeXml.data(using: .utf16BigEndian)!,
        ]

        for payload in payloads {
            assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(payload, fileName: "xxe.dae") })
            assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(payload, fileName: "xxe.dae") })
        }
    }

    func testColladaWithLeadingCommentsOver8192BytesBeforeDoctypeRejected() {
        let paddingComment = "<!-- " + String(repeating: "A", count: 9000) + " -->\n"
        let billionLaughs = """
        <?xml version="1.0" encoding="utf-8"?>
        \(paddingComment)<!DOCTYPE lolz [
          <!ENTITY lol "lol">
          <!ENTITY lol2 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">
        ]>
        <COLLADA><asset><contributor><authoring_tool>&lol2;</authoring_tool></contributor></asset></COLLADA>
        """
        let bareDoctype = """
        <?xml version="1.0" encoding="utf-8"?>
        \(paddingComment)<!DOCTYPE COLLADA>
        <COLLADA/>
        """

        for xml in [billionLaughs, bareDoctype] {
            let data = Data(xml.utf8)
            XCTAssertGreaterThan(data.count, 8192)
            assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(data, fileName: "padded.dae") })
            assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(data, fileName: "padded.dae") })
        }
    }

    func testXmlElementRejectsUnresolvedEntity() {
        let xml = Data("<COLLADA><asset>&undeclaredEntity;</asset></COLLADA>".utf8)
        assertThrowsAssetUploadError({ _ = try XmlElement.parse(xml) })
    }

    func testXmlElementEnforcesResourceCaps() {
        // 1. maxXmlBytes
        let smallXml = Data("<root><child>hello</child></root>".utf8)
        let tinyByteLimit = XmlElement.Limits(
            maxXmlBytes: 10,
            maxElementCount: 100,
            maxNestingDepth: 16,
            maxTotalTextLength: 100
        )
        assertThrowsAssetUploadError({ _ = try XmlElement.parse(smallXml, limits: tinyByteLimit) }, "maxXmlBytes")

        // 2. maxElementCount
        let manyElements = Data("<r><a/><b/><c/><d/></r>".utf8)
        let tinyElemLimit = XmlElement.Limits(
            maxXmlBytes: 4096,
            maxElementCount: 3,
            maxNestingDepth: 16,
            maxTotalTextLength: 100
        )
        assertThrowsAssetUploadError({ _ = try XmlElement.parse(manyElements, limits: tinyElemLimit) }, "maxElementCount")

        // 3. maxNestingDepth (also test default > 128)
        let deepDepth = XmlElement.Limits.default.maxNestingDepth + 5
        let deepXml = Data((String(repeating: "<a>", count: deepDepth) + String(repeating: "</a>", count: deepDepth)).utf8)
        assertThrowsAssetUploadError({ _ = try XmlElement.parse(deepXml) }, "default maxNestingDepth")

        // 4. maxTotalTextLength
        let textXml = Data("<root>0123456789ABCDEF</root>".utf8)
        let tinyTextLimit = XmlElement.Limits(
            maxXmlBytes: 4096,
            maxElementCount: 100,
            maxNestingDepth: 16,
            maxTotalTextLength: 8
        )
        assertThrowsAssetUploadError({ _ = try XmlElement.parse(textXml, limits: tinyTextLimit) }, "maxTotalTextLength")
    }

    // MARK: - COLLADA geometry bounds & float validation

    func testColladaRejectsNegativePIndices() {
        let negPosDae = Data(makeValidCollada(indices: "-1 1 2").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negPosDae) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(negPosDae) })

        let negNormDae = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA version="1.4.1">
          <library_geometries>
            <geometry id="G"><mesh>
              <source id="p"><float_array id="pa" count="9">0 0 0 1 0 0 0 1 0</float_array>
                <technique_common><accessor source="#pa" count="3" stride="3"/></technique_common>
              </source>
              <source id="n"><float_array id="na" count="3">0 0 1</float_array>
                <technique_common><accessor source="#na" count="1" stride="3"/></technique_common>
              </source>
              <vertices id="v"><input semantic="POSITION" source="#p"/></vertices>
              <triangles count="1">
                <input semantic="VERTEX" source="#v" offset="0"/>
                <input semantic="NORMAL" source="#n" offset="1"/>
                <p>0 -1 1 0 2 0</p>
              </triangles>
            </mesh></geometry>
          </library_geometries>
        </COLLADA>
        """.utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negNormDae) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(negNormDae) })
    }

    func testColladaRejectsNegativeOffsetStrideAndVcount() {
        let negOffset = Data(makeValidCollada(inputOffset: "-1").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negOffset) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(negOffset) })

        let zeroStride = Data(makeValidCollada(stride: "0").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(zeroStride) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(zeroStride) })

        let negStride = Data(makeValidCollada(stride: "-3").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negStride) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(negStride) })

        let negVcount = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA version="1.4.1">
          <library_geometries>
            <geometry id="G"><mesh>
              <source id="p"><float_array id="pa" count="9">0 0 0 1 0 0 0 1 0</float_array>
                <technique_common><accessor source="#pa" count="3" stride="3"/></technique_common>
              </source>
              <vertices id="v"><input semantic="POSITION" source="#p"/></vertices>
              <polylist count="2">
                <input semantic="VERTEX" source="#v" offset="0"/>
                <vcount>3 -3</vcount>
                <p>0 1 2</p>
              </polylist>
            </mesh></geometry>
          </library_geometries>
        </COLLADA>
        """.utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negVcount) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(negVcount) })
    }

    func testColladaRejectsNonFiniteFloats() {
        let nanPos = Data(makeValidCollada(positions: "0 NaN 0 1 0 0 0 1 0").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(nanPos) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(nanPos) })

        let infPos = Data(makeValidCollada(positions: "0 Infinity 0 1 0 0 0 1 0").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(infPos) })
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseCollada(infPos) })

        let negInfColor = Data(makeValidCollada(diffuseColor: "-Infinity 0.5 0.5 1.0").utf8)
        assertThrowsAssetUploadError({ _ = try ColladaToGltfConverter.convert(negInfColor) })
    }

    func testColladaHandlesOverflowIndexSafely() throws {
        let overflowIdx = Data(makeValidCollada(indices: "\(Int.max) 1 2").utf8)
        // Must not trap on Int.max * stride overflow
        let converted = try ColladaToGltfConverter.convert(overflowIdx)
        XCTAssertEqual(converted.totalTriangles, 1)
        let parsed = try MeshUploadEncoder.parseCollada(overflowIdx)
        XCTAssertEqual(parsed.totalTriangles, 1)
    }

    // MARK: - glTF / GLB bounds and UNSIGNED_INT tests

    func testGltfRejectsNegativeIndicesOffsetsAndCounts() {
        let bin = makeFloatData([0, 0, 0, 1, 0, 0, 0, 1, 0])
        let malformedJsons: [String] = [
            // Negative POSITION accessor index
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":-1}}]}]}
            """,
            // Negative bufferView index
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
             "accessors":[{"bufferView":-1,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
            // Negative buffer index
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":-1,"byteOffset":0,"byteLength":36}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
            // Negative bufferView byteOffset
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":-4,"byteLength":36}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
            // Negative accessor byteOffset
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
             "accessors":[{"bufferView":0,"byteOffset":-4,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
            // Negative byteStride
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36,"byteStride":-12}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
            // Negative count
            """
            {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
             "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
             "accessors":[{"bufferView":0,"componentType":5126,"count":-3,"type":"VEC3"}],
             "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
            """,
        ]

        for json in malformedJsons {
            let glb = makeGlb(json: json, bin: bin)
            assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(glb) })
        }
    }

    func testGltfRejectsHugeCountExceedingBudgetAndBuffer() {
        let bin = makeFloatData([0, 0, 0, 1, 0, 0, 0, 1, 0])

        // Huge vertex count exceeding budget (must not attempt OOM allocation)
        let hugeVertJson = """
        {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
         "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
         "accessors":[{"bufferView":0,"componentType":5126,"count":1000000000,"type":"VEC3"}],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
        """
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(makeGlb(json: hugeVertJson, bin: bin)) })

        // Vertex count within budget but exceeding available buffer length
        let overBufferVertJson = """
        {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
         "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
         "accessors":[{"bufferView":0,"componentType":5126,"count":100,"type":"VEC3"}],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
        """
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(makeGlb(json: overBufferVertJson, bin: bin)) })

        // Huge index count exceeding budget
        let hugeIdxJson = """
        {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
         "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
         "accessors":[
           {"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"},
           {"bufferView":0,"componentType":5125,"count":1000000000,"type":"SCALAR"}
         ],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1}]}]}
        """
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(makeGlb(json: hugeIdxJson, bin: bin)) })
    }

    func testGltfRejectsUnsignedIntIndexAboveInt32Max() {
        let posBytes = makeFloatData([0, 0, 0, 1, 0, 0, 0, 1, 0])
        // 0x8000_0000 = 2_147_483_648 (> Int32.max; previously wrapped to negative Int32)
        let idxBytes = makeUInt32Data([0x8000_0000, 1, 2])
        let bin = posBytes + idxBytes
        let json = """
        {
          "asset": { "version": "2.0" },
          "buffers": [{ "byteLength": \(bin.count) }],
          "bufferViews": [
            { "buffer": 0, "byteOffset": 0, "byteLength": 36 },
            { "buffer": 0, "byteOffset": 36, "byteLength": 12 }
          ],
          "accessors": [
            { "bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3" },
            { "bufferView": 1, "componentType": 5125, "count": 3, "type": "SCALAR" }
          ],
          "meshes": [{
            "primitives": [{ "attributes": { "POSITION": 0 }, "indices": 1 }]
          }]
        }
        """
        let glb = makeGlb(json: json, bin: bin)
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(glb) })
    }

    func testGltfRejectsNonFiniteFloatsInBuffer() {
        let bin = makeFloatData([0, Float.nan, 0, 1, 0, 0, 0, 1, 0])
        let json = """
        {"asset":{"version":"2.0"},"buffers":[{"byteLength":36}],
         "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":36}],
         "accessors":[{"bufferView":0,"componentType":5126,"count":3,"type":"VEC3"}],
         "meshes":[{"primitives":[{"attributes":{"POSITION":0}}]}]}
        """
        assertThrowsAssetUploadError({ _ = try MeshUploadEncoder.parseGlb(makeGlb(json: json, bin: bin)) })
    }

    // MARK: - computeNormals negative index safety

    func testComputeNormalsIgnoresNegativeIndicesWithoutCrashing() {
        let positions: [Float] = [0, 0, 0, 1, 0, 0, 0, 1, 0]
        let badIndices = [-1, 0, 1, 0, -2, 1, 0, 1, -3]

        let convNormals = ColladaToGltfConverter.computeNormals(positions, indices: badIndices)
        XCTAssertEqual(convNormals.count, 9)
        XCTAssertEqual(convNormals, [0, 1, 0, 0, 1, 0, 0, 1, 0])

        let encNormals = MeshUploadEncoder.computeNormals(positions, indices: badIndices)
        XCTAssertEqual(encNormals.count, 9)
        XCTAssertEqual(encNormals, [0, 0, 1, 0, 0, 1, 0, 0, 1])
    }
}
