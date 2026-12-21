import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ColladaMeshParsingTests: XCTestCase {
    // MARK: - XML hardening (DOCTYPE / ENTITY rejection)

    func testDoctypeAndEntityRejectedByConverterAndEncoder() {
        let payloads = [
            "<!DOCTYPE COLLADA [<!ENTITY xxe SYSTEM \"file:///etc/passwd\">]><COLLADA/>",
            "<!doctype collada><COLLADA/>",
            "<!ENTITY foo \"bar\"><COLLADA/>",
        ]

        for xml in payloads {
            let data = Data(xml.utf8)

            XCTAssertThrowsError(try ColladaToGltfConverter.convert(data)) { error in
                guard case let AssetUploadError.conversionFailed(message) = error else {
                    return XCTFail("Expected conversionFailed, got \(error)")
                }
                XCTAssertTrue(message.contains("DOCTYPE / ENTITY"), "Unexpected message: \(message)")
            }

            XCTAssertThrowsError(try MeshUploadEncoder.parseCollada(data)) { error in
                guard case let AssetUploadError.malformedMesh(message) = error else {
                    return XCTFail("Expected malformedMesh, got \(error)")
                }
                XCTAssertTrue(message.contains("DOCTYPE / ENTITY"), "Unexpected message: \(message)")
            }
        }
    }

    // MARK: - Empty payload and zero-primitive edge cases

    func testEmptyPayloadErrorContracts() {
        XCTAssertThrowsError(try ColladaToGltfConverter.convert(Data())) { error in
            guard case AssetUploadError.emptyPayload = error else {
                return XCTFail("Expected emptyPayload, got \(error)")
            }
        }

        XCTAssertThrowsError(try MeshUploadEncoder.parseCollada(Data())) { error in
            guard case AssetUploadError.malformedMesh = error else {
                return XCTFail("Expected malformedMesh, got \(error)")
            }
        }
    }

    func testZeroPrimitiveMeshErrorContracts() throws {
        let xml = """
        <COLLADA>
          <library_geometries>
            <geometry id="empty-geom" name="Empty">
              <mesh/>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(xml.utf8)

        XCTAssertThrowsError(try ColladaToGltfConverter.convert(data)) { error in
            guard case AssetUploadError.noTriangulatedGeometry = error else {
                return XCTFail("Expected noTriangulatedGeometry, got \(error)")
            }
        }

        let parsed = try MeshUploadEncoder.parseCollada(data, fileName: "empty.dae")
        XCTAssertEqual(parsed.name, "empty")
        XCTAssertTrue(parsed.submeshes.isEmpty)
    }

    // MARK: - Polylist fan triangulation

    func testPolylistQuadFanTriangulation() throws {
        let xml = """
        <COLLADA>
          <library_geometries>
            <geometry id="quad" name="Quad">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="12">0 0 0 1 0 0 1 1 0 0 1 0</float_array>
                  <technique_common><accessor source="#pos-arr" count="4" stride="3"/></technique_common>
                </source>
                <vertices id="verts">
                  <input semantic="POSITION" source="#pos"/>
                </vertices>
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
        let data = Data(xml.utf8)

        let converted = try ColladaToGltfConverter.convert(data, fileName: "quad.dae")
        XCTAssertEqual(converted.submeshCount, 1)
        XCTAssertEqual(converted.totalVertices, 4)
        XCTAssertEqual(converted.totalTriangles, 2)
        XCTAssertEqual(converted.parsedModel.submeshes[0].indices, [0, 1, 2, 0, 2, 3])

        let encoded = try MeshUploadEncoder.parseCollada(data, fileName: "quad.dae")
        XCTAssertEqual(encoded.submeshes.count, 1)
        XCTAssertEqual(encoded.totalVertices, 4)
        XCTAssertEqual(encoded.totalTriangles, 2)
        XCTAssertEqual(encoded.submeshes[0].indices, [0, 1, 2, 0, 2, 3])
    }

    // MARK: - pi/ni/ui vertex deduplication

    func testVertexDeduplicationByPositionNormalUvKey() throws {
        let xml = """
        <COLLADA>
          <library_geometries>
            <geometry id="dedup" name="Dedup">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="9">0 0 0 1 0 0 0 1 0</float_array>
                  <technique_common><accessor source="#pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <source id="norm">
                  <float_array id="norm-arr" count="6">0 0 1 0 1 0</float_array>
                  <technique_common><accessor source="#norm-arr" count="2" stride="3"/></technique_common>
                </source>
                <source id="uv">
                  <float_array id="uv-arr" count="6">0 0 1 0 0 1</float_array>
                  <technique_common><accessor source="#uv-arr" count="3" stride="2"/></technique_common>
                </source>
                <vertices id="verts">
                  <input semantic="POSITION" source="#pos"/>
                </vertices>
                <triangles count="2">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <input semantic="NORMAL" source="#norm" offset="1"/>
                  <input semantic="TEXCOORD" source="#uv" offset="2"/>
                  <p>0 0 0 1 0 1 2 0 2 0 0 0 1 1 1 2 0 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(xml.utf8)

        let converted = try ColladaToGltfConverter.convert(data)
        let convSub = converted.parsedModel.submeshes[0]
        XCTAssertEqual(convSub.positions.count, 12)
        XCTAssertEqual(convSub.indices, [0, 1, 2, 0, 3, 2])

        let encoded = try MeshUploadEncoder.parseCollada(data)
        let encSub = encoded.submeshes[0]
        XCTAssertEqual(encSub.positions.count, 12)
        XCTAssertEqual(encSub.indices, [0, 1, 2, 0, 3, 2])
    }

    // MARK: - <vertices> NORMAL/TEXCOORD mapping divergence

    func testVerticesNormalAndUvMappingPreservedPerCaller() throws {
        let xml = """
        <COLLADA>
          <library_geometries>
            <geometry id="vmap" name="VMap">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="9">0 0 0 1 0 0 0 1 0</float_array>
                  <technique_common><accessor source="#pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <source id="norm">
                  <float_array id="norm-arr" count="9">0 3 0 0 3 0 0 3 0</float_array>
                  <technique_common><accessor source="#norm-arr" count="3" stride="3"/></technique_common>
                </source>
                <source id="uv">
                  <float_array id="uv-arr" count="6">0.25 0.75 0.25 0.75 0.25 0.75</float_array>
                  <technique_common><accessor source="#uv-arr" count="3" stride="2"/></technique_common>
                </source>
                <vertices id="verts">
                  <input semantic="POSITION" source="#pos"/>
                  <input semantic="NORMAL" source="#norm"/>
                  <input semantic="TEXCOORD" source="#uv"/>
                </vertices>
                <triangles count="1">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <p>0 1 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(xml.utf8)

        // Converter maps NORMAL & TEXCOORD from <vertices> and renormalizes normals.
        let converted = try ColladaToGltfConverter.convert(data)
        let convSub = converted.parsedModel.submeshes[0]
        XCTAssertEqual(convSub.normals[0], 0, accuracy: 1e-6)
        XCTAssertEqual(convSub.normals[1], 1, accuracy: 1e-6)
        XCTAssertEqual(convSub.normals[2], 0, accuracy: 1e-6)
        XCTAssertEqual(convSub.uvs, [0.25, 0.75, 0.25, 0.75, 0.25, 0.75])

        // Encoder maps only POSITION from <vertices>, computes XY-plane normals (+Z), and zero-fills UVs.
        let encoded = try MeshUploadEncoder.parseCollada(data)
        let encSub = encoded.submeshes[0]
        XCTAssertEqual(encSub.normals[0], 0, accuracy: 1e-6)
        XCTAssertEqual(encSub.normals[1], 0, accuracy: 1e-6)
        XCTAssertEqual(encSub.normals[2], 1, accuracy: 1e-6)
        XCTAssertEqual(encSub.uvs, [0, 0, 0, 0, 0, 0])
    }

    // MARK: - Axis / unit transforms and normal renormalization

    func testZUpScaleTransformsAndRawEncoderPositions() throws {
        let xml = """
        <COLLADA>
          <asset>
            <unit meter="0.01"/>
            <up_axis>Z_UP</up_axis>
          </asset>
          <library_geometries>
            <geometry id="crate" name="Crate">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="9">0 0 0 100 0 0 0 200 100</float_array>
                  <technique_common><accessor source="#pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <source id="norm">
                  <float_array id="norm-arr" count="3">0 0 5</float_array>
                  <technique_common><accessor source="#norm-arr" count="1" stride="3"/></technique_common>
                </source>
                <vertices id="verts">
                  <input semantic="POSITION" source="#pos"/>
                </vertices>
                <triangles count="1">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <input semantic="NORMAL" source="#norm" offset="1"/>
                  <p>0 0 1 0 2 0</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(xml.utf8)

        // Converter applies unit scale (0.01) and Z_UP -> Y_UP: (0, 200, 100) -> (0, 1, -2); normal (0,0,5) -> (0,1,0).
        let converted = try ColladaToGltfConverter.convert(data)
        XCTAssertTrue(converted.convertedToYUp)
        XCTAssertTrue(converted.appliedUnitScale)
        let cSub = converted.parsedModel.submeshes[0]
        XCTAssertEqual(cSub.positions[6], 0, accuracy: 1e-5)
        XCTAssertEqual(cSub.positions[7], 1, accuracy: 1e-5)
        XCTAssertEqual(cSub.positions[8], -2, accuracy: 1e-5)
        XCTAssertEqual(cSub.normals[0], 0, accuracy: 1e-5)
        XCTAssertEqual(cSub.normals[1], 1, accuracy: 1e-5)
        XCTAssertEqual(cSub.normals[2], 0, accuracy: 1e-5)

        // Converter with transforms disabled preserves raw coordinates while still renormalizing normals.
        let unscaled = try ColladaToGltfConverter.convert(
            data,
            options: ColladaToGltfOptions(convertToYUp: false, applyUnitScale: false)
        )
        let uSub = unscaled.parsedModel.submeshes[0]
        XCTAssertEqual(uSub.positions[6], 0, accuracy: 1e-5)
        XCTAssertEqual(uSub.positions[7], 200, accuracy: 1e-5)
        XCTAssertEqual(uSub.positions[8], 100, accuracy: 1e-5)
        XCTAssertEqual(uSub.normals[0], 0, accuracy: 1e-5)
        XCTAssertEqual(uSub.normals[1], 0, accuracy: 1e-5)
        XCTAssertEqual(uSub.normals[2], 1, accuracy: 1e-5)

        // Encoder keeps raw positions and raw unnormalized normals.
        let encoded = try MeshUploadEncoder.parseCollada(data)
        let eSub = encoded.submeshes[0]
        XCTAssertEqual(eSub.positions[6], 0, accuracy: 1e-5)
        XCTAssertEqual(eSub.positions[7], 200, accuracy: 1e-5)
        XCTAssertEqual(eSub.positions[8], 100, accuracy: 1e-5)
        XCTAssertEqual(eSub.normals[0], 0, accuracy: 1e-5)
        XCTAssertEqual(eSub.normals[1], 0, accuracy: 1e-5)
        XCTAssertEqual(eSub.normals[2], 5, accuracy: 1e-5)
    }

    func testXUpAxisConversion() throws {
        let xml = """
        <COLLADA>
          <asset><up_axis>X_UP</up_axis></asset>
          <library_geometries>
            <geometry id="xup">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="9">0 0 0 1 2 3 0 0 1</float_array>
                  <technique_common><accessor source="#pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <vertices id="verts"><input semantic="POSITION" source="#pos"/></vertices>
                <triangles count="1">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <p>0 1 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let converted = try ColladaToGltfConverter.convert(Data(xml.utf8))
        let pos = converted.parsedModel.submeshes[0].positions
        // X_UP -> Y_UP: (1, 2, 3) -> (-2, 1, 3)
        XCTAssertEqual(pos[3], -2, accuracy: 1e-5)
        XCTAssertEqual(pos[4], 1, accuracy: 1e-5)
        XCTAssertEqual(pos[5], 3, accuracy: 1e-5)
    }

    // MARK: - Zero-length normal fallbacks

    func testZeroLengthNormalFallbacks() throws {
        let xml = """
        <COLLADA>
          <library_geometries>
            <geometry id="degen">
              <mesh>
                <source id="pos">
                  <float_array id="pos-arr" count="9">0 0 0 0 0 0 0 0 0</float_array>
                  <technique_common><accessor source="#pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <vertices id="verts"><input semantic="POSITION" source="#pos"/></vertices>
                <triangles count="1">
                  <input semantic="VERTEX" source="#verts" offset="0"/>
                  <p>0 1 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let data = Data(xml.utf8)

        let convNormals = try ColladaToGltfConverter.convert(data).parsedModel.submeshes[0].normals
        XCTAssertEqual(convNormals, [0, 1, 0, 0, 1, 0, 0, 1, 0])

        let encNormals = try MeshUploadEncoder.parseCollada(data).submeshes[0].normals
        XCTAssertEqual(encNormals, [0, 0, 1, 0, 0, 1, 0, 0, 1])

        XCTAssertEqual(
            ColladaToGltfConverter.computeNormals([0, 0, 0, 0, 0, 0, 0, 0, 0], indices: [0, 1, 2]),
            [0, 1, 0, 0, 1, 0, 0, 1, 0]
        )
        XCTAssertEqual(
            MeshUploadEncoder.computeNormals([0, 0, 0, 0, 0, 0, 0, 0, 0], indices: [0, 1, 2]),
            [0, 0, 1, 0, 0, 1, 0, 0, 1]
        )
    }

    // MARK: - Shared numeric list helpers

    func testNumericListParsing() throws {
        XCTAssertEqual(
            try ColladaMeshParser.parseFloatList("  1.5\t-2.25\n3  invalid  0 "),
            [1.5, -2.25, 3, 0]
        )
        XCTAssertThrowsError(try ColladaMeshParser.parseFloatList("1.0 NaN 2.0"))
        XCTAssertEqual(
            ColladaMeshParser.parseIntList(" 0  1\n2\t-3 foo "),
            [0, 1, 2, -3]
        )
    }

    // MARK: - Multi-LOD, Physics, Rigging & Fail-Closed LLMesh Encoding

    private func makeSimpleTriangleModel(name: String, scale: Float = 1.0, rigged: Bool = false) -> ParsedModel {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        let positions: [Float] = [
            0, 0, 0,
            scale, 0, 0,
            0, scale, 0,
        ]
        let normals: [Float] = [
            0, 0, 1,
            0, 0, 1,
            0, 0, 1,
        ]
        let uvs: [Float] = [0, 0, 1, 0, 0, 1]
        let indices: [Int] = [0, 1, 2]
        let skinJoints: [Int]? = rigged ? [0, 1, 0, 0, 0, 1, 0, 0, 1, 0, 0, 0] : nil
        let skinWeights: [Float]? = rigged ? [0.75, 0.25, 0, 0, 0.5, 0.5, 0, 0, 1.0, 0, 0, 0] : nil
        let submesh = SubmeshInput(
            name: name,
            positions: positions,
            normals: normals,
            uvs: uvs,
            indices: indices,
            skinJoints: skinJoints,
            skinWeights: skinWeights
        )
        let skin: MeshSkin? = rigged ? MeshSkin(
            jointNames: ["mPelvis", "mTorso"],
            bindShape: identity,
            inverseBind: [identity, identity]
        ) : nil
        return ParsedModel(name: name, submeshes: [submesh], skin: skin)
    }

    func testEncodeToLlMeshMultiLodPhysicsConvexAndSkinHeaderOffsetsAndSizes() throws {
        let high = makeSimpleTriangleModel(name: "RiggedCrate", scale: 2.0, rigged: true)
        let medium = makeSimpleTriangleModel(name: "RiggedCrate_MED", scale: 2.0)
        let low = makeSimpleTriangleModel(name: "RiggedCrate_LOW", scale: 2.0)
        let lowest = makeSimpleTriangleModel(name: "RiggedCrate_LOWEST", scale: 2.0)
        let physicsShape = makeSimpleTriangleModel(name: "RiggedCrate_PHYS", scale: 2.0)
        let convexHull = try MeshUploadEncoder.generateBoundingBoxConvexHull(from: high)

        let encoded = try MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
            high,
            mediumLod: medium,
            lowLod: low,
            lowestLod: lowest,
            physicsShape: physicsShape,
            physicsConvex: convexHull,
            skin: high.skin
        )

        XCTAssertGreaterThan(encoded.blockSizes.highLod, 0)
        XCTAssertNotNil(encoded.blockSizes.mediumLod)
        XCTAssertNotNil(encoded.blockSizes.lowLod)
        XCTAssertNotNil(encoded.blockSizes.lowestLod)
        XCTAssertNotNil(encoded.blockSizes.physicsShape)
        XCTAssertNotNil(encoded.blockSizes.physicsConvex)
        XCTAssertNotNil(encoded.blockSizes.skin)
        XCTAssertEqual(encoded.blockSizes.totalBytes, encoded.data.count)

        let headerAscii = String(decoding: encoded.data.prefix(512), as: UTF8.self)
        for key in ["high_lod", "medium_lod", "low_lod", "lowest_lod", "physics_shape", "physics_convex", "skin"] {
            XCTAssertTrue(headerAscii.contains(key), "LLMesh header missing expected section key '\(key)'")
        }

        // Verify total deflated payload matches sum of block sizes and sits after header.
        let payloadSum = encoded.blockSizes.highLod
            + (encoded.blockSizes.mediumLod ?? 0)
            + (encoded.blockSizes.lowLod ?? 0)
            + (encoded.blockSizes.lowestLod ?? 0)
            + (encoded.blockSizes.physicsShape ?? 0)
            + (encoded.blockSizes.physicsConvex ?? 0)
            + (encoded.blockSizes.skin ?? 0)
        XCTAssertGreaterThan(encoded.data.count, payloadSum)
    }

    func testGenerateBoundingBoxConvexHullProducesValidEightCornerHull() throws {
        let model = makeSimpleTriangleModel(name: "Box", scale: 3.0)
        let hull = try MeshUploadEncoder.generateBoundingBoxConvexHull(from: model)
        XCTAssertEqual(hull.vertices.count, 8 * 3)
        XCTAssertEqual(hull.min[0], 0, accuracy: 0.001)
        XCTAssertEqual(hull.min[1], 0, accuracy: 0.001)
        XCTAssertEqual(hull.max[0], 3.0, accuracy: 0.001)
        XCTAssertEqual(hull.max[1], 3.0, accuracy: 0.001)
    }

    func testColladaRiggedMeshSkinParsingAndGlbRoundTrip() throws {
        let riggedDae = """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
          <asset><up_axis>Z_UP</up_axis><unit meter="1.0"/></asset>
          <library_geometries>
            <geometry id="tri-mesh" name="RiggedTri">
              <mesh>
                <source id="tri-pos">
                  <float_array id="tri-pos-arr" count="9">0 0 0 1 0 0 0 1 0</float_array>
                  <technique_common><accessor source="#tri-pos-arr" count="3" stride="3"/></technique_common>
                </source>
                <vertices id="tri-verts">
                  <input semantic="POSITION" source="#tri-pos"/>
                </vertices>
                <triangles count="1">
                  <input semantic="VERTEX" source="#tri-verts" offset="0"/>
                  <p>0 1 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
          <library_controllers>
            <controller id="tri-skin-ctrl" name="RiggedTriSkin">
              <skin source="#tri-mesh">
                <bind_shape_matrix>1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1</bind_shape_matrix>
                <source id="skin-joints">
                  <Name_array id="skin-joints-arr" count="2">mPelvis mTorso</Name_array>
                  <technique_common><accessor source="#skin-joints-arr" count="2" stride="1"/></technique_common>
                </source>
                <source id="skin-inv-bind">
                  <float_array id="skin-inv-bind-arr" count="32">
                    1 0 0 0  0 1 0 0  0 0 1 0  0 0 0 1
                    1 0 0 0  0 1 0 1  0 0 1 0  0 0 0 1
                  </float_array>
                  <technique_common><accessor source="#skin-inv-bind-arr" count="2" stride="16"/></technique_common>
                </source>
                <source id="skin-weights">
                  <float_array id="skin-weights-arr" count="4">1.0 0.75 0.25 0.5</float_array>
                  <technique_common><accessor source="#skin-weights-arr" count="4" stride="1"/></technique_common>
                </source>
                <joints>
                  <input semantic="JOINT" source="#skin-joints"/>
                  <input semantic="INV_BIND_MATRIX" source="#skin-inv-bind"/>
                </joints>
                <vertex_weights count="3">
                  <input semantic="JOINT" source="#skin-joints" offset="0"/>
                  <input semantic="WEIGHT" source="#skin-weights" offset="1"/>
                  <vcount>1 2 2</vcount>
                  <v>0 0 0 1 1 2 0 3 1 3</v>
                </vertex_weights>
              </skin>
            </controller>
          </library_controllers>
        </COLLADA>
        """
        let daeData = Data(riggedDae.utf8)

        // Direct Collada -> glTF (.glb) conversion preserves MeshSkin + JOINTS_0/WEIGHTS_0.
        let converted = try ColladaToGltfConverter.convert(daeData, fileName: "rigged.dae")
        XCTAssertTrue(converted.parsedModel.hasRigging)
        XCTAssertEqual(converted.parsedModel.skin?.jointNames, ["mPelvis", "mTorso"])
        XCTAssertEqual(converted.parsedModel.skin?.inverseBind.count, 2)
        // Row-major [0 1 0 1] on row 1 transposes to column 3, element 13 (y translation) = 1.
        XCTAssertEqual(converted.parsedModel.skin?.inverseBind[1][13] ?? 0, 1.0, accuracy: 0.0001)
        XCTAssertTrue(converted.gltfJson.contains("\"skins\""))
        XCTAssertTrue(converted.gltfJson.contains("\"JOINTS_0\""))
        XCTAssertTrue(converted.gltfJson.contains("\"WEIGHTS_0\""))

        // Round-trip .glb through MeshUploadEncoder.parseGlb and encode LLMesh with skin block.
        let roundTripped = try MeshUploadEncoder.parseGlb(converted.glbBytes, fileName: "rigged.glb")
        XCTAssertTrue(roundTripped.hasRigging)
        XCTAssertEqual(roundTripped.skin?.jointNames, ["mPelvis", "mTorso"])
        XCTAssertEqual(roundTripped.submeshes[0].skinJoints?.count, 12)
        XCTAssertEqual(roundTripped.submeshes[0].skinWeights?.count, 12)

        let llMesh = try MeshUploadEncoder.encodeToLlMeshWithBlockSizes(
            roundTripped,
            skin: roundTripped.skin
        )
        XCTAssertNotNil(llMesh.blockSizes.skin)
        XCTAssertGreaterThan(llMesh.blockSizes.skin ?? 0, 0)
    }

    func testEncodeToLlMeshFailsClosedOnVertexLimitAndMalformedSkinBuffers() {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        // > 65,535 vertices must fail closed.
        let hugePositions = [Float](repeating: 0, count: 65536 * 3)
        let hugeModel = ParsedModel(
            name: "TooBig",
            submeshes: [SubmeshInput(name: "huge", positions: hugePositions, normals: [], uvs: [], indices: [0, 1, 2])]
        )
        XCTAssertThrowsError(try MeshUploadEncoder.encodeToLlMesh(hugeModel))

        // Out-of-range joint index in skinJoints must fail closed.
        let badJointSubmesh = SubmeshInput(
            name: "bad",
            positions: [0, 0, 0, 1, 0, 0, 0, 1, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            uvs: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            skinJoints: [99, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            skinWeights: [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]
        )
        let skin = MeshSkin(
            jointNames: ["mPelvis"],
            bindShape: identity,
            inverseBind: [identity]
        )
        let badSkinModel = ParsedModel(name: "BadSkin", submeshes: [badJointSubmesh], skin: skin)
        XCTAssertThrowsError(try MeshUploadEncoder.encodeToLlMesh(badSkinModel, skin: skin))
    }

    func testSingleFileColladaAndGlbUploadRegressionWithoutAuxiliaryFiles() throws {
        let simpleDae = """
        <COLLADA version="1.4.1">
          <library_geometries>
            <geometry id="g1" name="Simple">
              <mesh>
                <source id="p">
                  <float_array id="pa" count="9">0 0 0 1 0 0 0 1 0</float_array>
                  <technique_common><accessor source="#pa" count="3" stride="3"/></technique_common>
                </source>
                <vertices id="v"><input semantic="POSITION" source="#p"/></vertices>
                <triangles count="1"><input semantic="VERTEX" source="#v" offset="0"/><p>0 1 2</p></triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        let daeInspection = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: Data(simpleDae.utf8),
            fileName: "simple.dae"
        )
        XCTAssertFalse(daeInspection.llMeshBytes.isEmpty)
        XCTAssertNil(daeInspection.blockSizes.mediumLod)
        XCTAssertNil(daeInspection.blockSizes.physicsConvex)
        XCTAssertNil(daeInspection.blockSizes.skin)

        let glbBytes = try XCTUnwrap(daeInspection.glbBytes)
        let glbInspection = try AssetUploadLogic.prepareDirectGltfMesh(
            bytes: glbBytes,
            fileName: "simple.glb"
        )
        XCTAssertFalse(glbInspection.llMeshBytes.isEmpty)
        XCTAssertEqual(glbInspection.parsedModel.submeshes.count, 1)
    }
}
