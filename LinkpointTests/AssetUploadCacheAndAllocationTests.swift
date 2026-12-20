import Foundation
import XCTest
#if canImport(UIKit)
    import UIKit
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AssetUploadCacheAndAllocationTests: XCTestCase {
    // MARK: - Fixtures

    private func makeMinimalCrateDae() -> Data {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
          <asset>
            <contributor>
              <authoring_tool>Blender 4.2</authoring_tool>
            </contributor>
            <unit name="centimeter" meter="0.01"/>
            <up_axis>Z_UP</up_axis>
          </asset>
          <library_effects>
            <effect id="TealEffect">
              <profile_COMMON>
                <technique sid="common">
                  <phong>
                    <diffuse><color>0.2 0.6 0.8 1.0</color></diffuse>
                    <shininess><float>64.0</float></shininess>
                  </phong>
                </technique>
              </profile_COMMON>
            </effect>
          </library_effects>
          <library_materials>
            <material id="TealMat" name="TealPaint">
              <instance_effect url="#TealEffect"/>
            </material>
          </library_materials>
          <library_geometries>
            <geometry id="CrateGeom" name="Crate">
              <mesh>
                <source id="CratePos">
                  <float_array id="CratePosArr" count="9">0 0 0 100 0 0 0 200 100</float_array>
                  <technique_common>
                    <accessor source="#CratePosArr" count="3" stride="3">
                      <param name="X" type="float"/>
                      <param name="Y" type="float"/>
                      <param name="Z" type="float"/>
                    </accessor>
                  </technique_common>
                </source>
                <source id="CrateNorm">
                  <float_array id="CrateNormArr" count="3">0 0 1</float_array>
                  <technique_common>
                    <accessor source="#CrateNormArr" count="1" stride="3">
                      <param name="X" type="float"/>
                      <param name="Y" type="float"/>
                      <param name="Z" type="float"/>
                    </accessor>
                  </technique_common>
                </source>
                <source id="CrateUv">
                  <float_array id="CrateUvArr" count="6">0 0 1 0 0 1</float_array>
                  <technique_common>
                    <accessor source="#CrateUvArr" count="3" stride="2">
                      <param name="S" type="float"/>
                      <param name="T" type="float"/>
                    </accessor>
                  </technique_common>
                </source>
                <vertices id="CrateVerts">
                  <input semantic="POSITION" source="#CratePos"/>
                </vertices>
                <triangles count="1" material="TealMat">
                  <input semantic="VERTEX" source="#CrateVerts" offset="0"/>
                  <input semantic="NORMAL" source="#CrateNorm" offset="1"/>
                  <input semantic="TEXCOORD" source="#CrateUv" offset="2"/>
                  <p>0 0 0 1 0 1 2 0 2</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        return Data(xml.utf8)
    }

    private func makeGridDae(cols: Int, rows: Int) -> Data {
        let vertCols = cols + 1
        let vertRows = rows + 1
        let vertCount = vertCols * vertRows
        let triCount = cols * rows * 2

        var positions: [String] = []
        positions.reserveCapacity(vertCount * 3)
        var uvs: [String] = []
        uvs.reserveCapacity(vertCount * 2)
        for r in 0 ..< vertRows {
            let v = Float(r) / Float(rows)
            for c in 0 ..< vertCols {
                let u = Float(c) / Float(cols)
                positions.append("\(u) \(v) 0")
                uvs.append("\(u) \(v)")
            }
        }

        var indices: [String] = []
        indices.reserveCapacity(triCount * 3)
        for r in 0 ..< rows {
            for c in 0 ..< cols {
                let i0 = r * vertCols + c
                let i1 = i0 + 1
                let i2 = i0 + vertCols
                let i3 = i2 + 1
                indices.append("\(i0) 0 \(i0) \(i1) 0 \(i1) \(i2) 0 \(i2)")
                indices.append("\(i1) 0 \(i1) \(i3) 0 \(i3) \(i2) 0 \(i2)")
            }
        }

        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">
          <asset>
            <contributor><authoring_tool>LinkpointBenchmark</authoring_tool></contributor>
            <unit name="meter" meter="1.0"/>
            <up_axis>Z_UP</up_axis>
          </asset>
          <library_geometries>
            <geometry id="GridGeom" name="Grid">
              <mesh>
                <source id="GridPos">
                  <float_array id="GridPosArr" count="\(vertCount * 3)">\(positions.joined(separator: " "))</float_array>
                  <technique_common><accessor source="#GridPosArr" count="\(vertCount)" stride="3"/></technique_common>
                </source>
                <source id="GridNorm">
                  <float_array id="GridNormArr" count="3">0 0 1</float_array>
                  <technique_common><accessor source="#GridNormArr" count="1" stride="3"/></technique_common>
                </source>
                <source id="GridUv">
                  <float_array id="GridUvArr" count="\(vertCount * 2)">\(uvs.joined(separator: " "))</float_array>
                  <technique_common><accessor source="#GridUvArr" count="\(vertCount)" stride="2"/></technique_common>
                </source>
                <vertices id="GridVerts">
                  <input semantic="POSITION" source="#GridPos"/>
                </vertices>
                <triangles count="\(triCount)">
                  <input semantic="VERTEX" source="#GridVerts" offset="0"/>
                  <input semantic="NORMAL" source="#GridNorm" offset="1"/>
                  <input semantic="TEXCOORD" source="#GridUv" offset="2"/>
                  <p>\(indices.joined(separator: " "))</p>
                </triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """
        return Data(xml.utf8)
    }

    private func makeGlbWithJsonChunk(_ jsonChunk: Data) -> Data {
        let padding = (4 - (jsonChunk.count % 4)) % 4
        let paddedLen = jsonChunk.count + padding
        let totalLen = 12 + 8 + paddedLen
        var glb = Data(capacity: totalLen)
        func putU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { glb.append(contentsOf: $0) }
        }
        putU32(0x46546C67)
        putU32(2)
        putU32(UInt32(totalLen))
        putU32(UInt32(paddedLen))
        putU32(0x4E4F534A)
        glb.append(jsonChunk)
        for _ in 0 ..< padding { glb.append(0x20) }
        return glb
    }

    // MARK: - Cache Hit & Fallback Tests

    func testGltfCacheHitSkipsColladaConversion() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-gltf-cache-hit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = DiskByteCache(directory: tempDir, maxBytes: 16 * 1024 * 1024)
        let dae = makeMinimalCrateDae()
        let options = ColladaToGltfOptions()

        // Cold call converts and stores both GLB and metadata sidecar.
        let cold = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae", options: options, gltfCache: cache
        )
        let validKey = "gltf_conv_" + BackgroundAssetCacheEngine.contentHashKey(dae, salt: options.description)
        let validMetaKey = "\(validKey)_meta"
        XCTAssertTrue(cache.contains(key: validKey))
        XCTAssertTrue(cache.contains(key: validMetaKey))
        XCTAssertEqual(cache.statsSnapshot().misses, 1)
        XCTAssertEqual(cache.statsSnapshot().hits, 0)

        // Warm call hits both GLB and metadata sidecar and matches cold output.
        let warm = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae", options: options, gltfCache: cache
        )
        XCTAssertEqual(cache.statsSnapshot().hits, 2)
        XCTAssertEqual(cache.statsSnapshot().misses, 1)
        XCTAssertEqual(warm.glbBytes, cold.glbBytes)
        XCTAssertEqual(warm.llMeshBytes, cold.llMeshBytes)
        XCTAssertEqual(warm.conversionResult?.modelName, cold.conversionResult?.modelName)
        XCTAssertEqual(warm.conversionResult?.sourceUpAxis, "Z_UP")
        XCTAssertEqual(warm.conversionResult?.unitMeterScale, 0.01)
        XCTAssertEqual(warm.conversionResult?.authoringTool, "Blender 4.2")
        XCTAssertEqual(warm.conversionResult?.convertedToYUp, true)
        XCTAssertEqual(warm.conversionResult?.appliedUnitScale, true)
        XCTAssertEqual(warm.conversionResult?.materials, cold.conversionResult?.materials)
        XCTAssertEqual(warm.conversionResult?.gltfJson, cold.conversionResult?.gltfJson)
        XCTAssertEqual(warm.diagnostics.isHealthy, cold.diagnostics.isHealthy)
        XCTAssertEqual(warm.diagnostics.totalVertices, cold.diagnostics.totalVertices)
        XCTAssertEqual(warm.diagnostics.totalTriangles, cold.diagnostics.totalTriangles)

        // Prove ColladaToGltfConverter.convert is skipped on cache hit:
        // prime cache under the key of an intentionally unparseable DAE payload.
        let unparseableDae = Data("<COLLADA><broken_unclosed_xml".utf8)
        let unparseableKey = "gltf_conv_" + BackgroundAssetCacheEngine.contentHashKey(unparseableDae, salt: options.description)
        let cachedGlb = try XCTUnwrap(cache.get(key: validKey))
        let cachedMeta = try XCTUnwrap(cache.get(key: validMetaKey))
        cache.put(key: unparseableKey, data: cachedGlb)
        cache.put(key: "\(unparseableKey)_meta", data: cachedMeta)

        let skipped = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: unparseableDae, fileName: "crate.dae", options: options, gltfCache: cache
        )
        XCTAssertEqual(skipped.glbBytes, cold.glbBytes)
        XCTAssertEqual(skipped.llMeshBytes, cold.llMeshBytes)
        XCTAssertEqual(skipped.conversionResult?.authoringTool, "Blender 4.2")
        XCTAssertEqual(skipped.conversionResult?.materials, cold.conversionResult?.materials)
    }

    func testCorruptCachedGlbAndMissingSidecarFallbackCleanly() throws {
        let dae = makeMinimalCrateDae()
        let options = ColladaToGltfOptions()
        let key = "gltf_conv_" + BackgroundAssetCacheEngine.contentHashKey(dae, salt: options.description)
        let metaKey = "\(key)_meta"

        // Case 1: corrupt cached GLB with valid sidecar falls back and refreshes both entries.
        let dir1 = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-gltf-corrupt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir1) }
        let cache1 = DiskByteCache(directory: dir1, maxBytes: 16 * 1024 * 1024)
        let baseline = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae", options: options, gltfCache: cache1
        )
        cache1.put(key: key, data: Data("corrupt-glb-bytes".utf8))

        let recoveredFromCorrupt = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae", options: options, gltfCache: cache1
        )
        XCTAssertEqual(recoveredFromCorrupt.glbBytes, baseline.glbBytes)
        XCTAssertEqual(recoveredFromCorrupt.llMeshBytes, baseline.llMeshBytes)
        XCTAssertEqual(cache1.get(key: key), baseline.glbBytes)
        XCTAssertTrue(cache1.contains(key: metaKey))

        // Case 2: valid cached GLB without metadata sidecar falls back and writes sidecar.
        let dir2 = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-gltf-nosidecar-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir2) }
        let cache2 = DiskByteCache(directory: dir2, maxBytes: 16 * 1024 * 1024)
        cache2.put(key: key, data: try XCTUnwrap(baseline.glbBytes))
        XCTAssertFalse(cache2.contains(key: metaKey))

        let recoveredFromMissingMeta = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae", options: options, gltfCache: cache2
        )
        XCTAssertEqual(recoveredFromMissingMeta.glbBytes, baseline.glbBytes)
        XCTAssertEqual(recoveredFromMissingMeta.llMeshBytes, baseline.llMeshBytes)
        XCTAssertEqual(recoveredFromMissingMeta.conversionResult?.authoringTool, "Blender 4.2")
        XCTAssertTrue(cache2.contains(key: metaKey))
    }

    func testEmptyPayloadAndMalformedJsonErrors() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-gltf-empty-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cache = DiskByteCache(directory: tempDir, maxBytes: 1024 * 1024)

        do {
            _ = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                daeBytes: Data(), fileName: "empty.dae", gltfCache: cache
            )
            XCTFail("Expected emptyPayload error")
        } catch {
            if case AssetUploadError.emptyPayload = error {
                // Expected.
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        }
        XCTAssertEqual(cache.statsSnapshot().hits, 0)
        XCTAssertEqual(cache.statsSnapshot().misses, 0)

        // Invalid UTF-8 and non-object JSON must throw AssetUploadError.malformedMesh.
        let badPayloads: [Data] = [
            Data([0xFF, 0xFE, 0xFD, 0xFC]),
            Data("[1, 2, 3]".utf8),
            Data("\"not-an-object\"".utf8),
        ]
        for payload in badPayloads {
            do {
                _ = try MeshUploadEncoder.parseGltfJson(payload, fileName: "bad.gltf")
                XCTFail("Expected malformedMesh for parseGltfJson")
            } catch {
                if case AssetUploadError.malformedMesh = error {
                    // Expected.
                } else {
                    XCTFail("Unexpected error: \(error)")
                }
            }

            let badGlb = makeGlbWithJsonChunk(payload)
            do {
                _ = try MeshUploadEncoder.parseGlb(badGlb, fileName: "bad.glb")
                XCTFail("Expected malformedMesh for parseGlb")
            } catch {
                if case AssetUploadError.malformedMesh = error {
                    // Expected.
                } else {
                    XCTFail("Unexpected error: \(error)")
                }
            }
        }
    }

    // MARK: - Bit-Identical Output & Single-Pass Parsing Tests

    func testGlbAndLlMeshBitIdenticalAndEmbeddedGltfSinglePass() throws {
        let dae = makeMinimalCrateDae()
        let first = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(daeBytes: dae, fileName: "crate.dae")
        let second = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(daeBytes: dae, fileName: "crate.dae")

        let glb = try XCTUnwrap(first.glbBytes)
        XCTAssertEqual(glb, second.glbBytes)
        XCTAssertEqual(first.llMeshBytes, second.llMeshBytes)
        XCTAssertGreaterThanOrEqual(glb.count, 28)
        XCTAssertEqual(glb.count % 4, 0)
        XCTAssertEqual(readUInt32LE(glb, at: 0), 0x46546C67)
        XCTAssertEqual(readUInt32LE(glb, at: 4), 2)
        XCTAssertEqual(Int(readUInt32LE(glb, at: 8)), glb.count)

        // Vertex 2 (0, 200, 100) * 0.01 -> (0, 2, 1) -> Z_UP->Y_UP (0, 1, -2).
        let sm = try XCTUnwrap(first.parsedModel.submeshes.first)
        XCTAssertEqual(sm.positions.count, 9)
        XCTAssertEqual(sm.positions[6], 0, accuracy: 1e-5)
        XCTAssertEqual(sm.positions[7], 1, accuracy: 1e-5)
        XCTAssertEqual(sm.positions[8], -2, accuracy: 1e-5)
        XCTAssertEqual(sm.indices, [0, 1, 2])

        // MeshUploadEncoder.parseCollada deduplicates corners via VertexCornerKey.
        let rawParsed = try MeshUploadEncoder.parseCollada(dae, fileName: "crate.dae")
        XCTAssertEqual(rawParsed.totalVertices, 3)
        XCTAssertEqual(rawParsed.totalTriangles, 1)

        // Embedded .gltf with base64 buffer parses in a single JSON pass.
        var bin = Data()
        let floats: [Float] = [0, 0, 0, 1, 0, 0, 0, 1, 0]
        for f in floats {
            var le = f.bitPattern.littleEndian
            withUnsafeBytes(of: &le) { bin.append(contentsOf: $0) }
        }
        let gltfJson = """
        {
          "asset": { "version": "2.0" },
          "buffers": [{ "byteLength": \(bin.count), "uri": "data:application/octet-stream;base64,\(bin.base64EncodedString())" }],
          "bufferViews": [{ "buffer": 0, "byteOffset": 0, "byteLength": \(bin.count) }],
          "accessors": [{ "bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3" }],
          "meshes": [{ "name": "embedded", "primitives": [{ "attributes": { "POSITION": 0 } }] }]
        }
        """
        let embedded = try MeshUploadEncoder.parseGltfJson(Data(gltfJson.utf8), fileName: "embedded.gltf")
        XCTAssertEqual(embedded.name, "embedded")
        XCTAssertEqual(embedded.submeshes.count, 1)
        XCTAssertEqual(embedded.totalVertices, 3)
        XCTAssertEqual(embedded.totalTriangles, 1)
    }

    // MARK: - Benchmark

    func testMultiThousandTriangleMeshConversionBenchmark() throws {
        let largeDae = makeGridDae(cols: 48, rows: 48) // 4,608 triangles, 2,401 vertices
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-gltf-bench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let cache = DiskByteCache(directory: tempDir, maxBytes: 32 * 1024 * 1024)

        let cold = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: largeDae, fileName: "grid4k.dae", gltfCache: cache
        )
        XCTAssertEqual(cold.parsedModel.totalTriangles, 4608)
        XCTAssertEqual(cold.parsedModel.totalVertices, 2401)

        let warm = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: largeDae, fileName: "grid4k.dae", gltfCache: cache
        )
        XCTAssertEqual(warm.glbBytes, cold.glbBytes)
        XCTAssertEqual(warm.llMeshBytes, cold.llMeshBytes)

        measure {
            do {
                _ = try ColladaToGltfConverter.convert(largeDae, fileName: "grid4k.dae")
                _ = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                    daeBytes: largeDae, fileName: "grid4k.dae", gltfCache: cache
                )
            } catch {
                XCTFail("Benchmark conversion failed: \(error)")
            }
        }
    }

    // MARK: - Mesh Pipeline Gating & Folder Routing Tests

    func testMeshPipelineCardVisibilityForPendingColladaAndOtherStages() {
        XCTAssertFalse(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .noFile))
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .colladaLoadedPendingConversion))
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .convertingColladaToGltf))
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .gltfReady))
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .directGltfReady))
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: .conversionFailed))

        for nonMeshKind in UploadAssetKind.allCases where nonMeshKind != .mesh {
            XCTAssertFalse(
                AssetUploadLogic.shouldShowMeshPipelineCard(kind: nonMeshKind, meshStage: .colladaLoadedPendingConversion)
            )
            XCTAssertFalse(
                AssetUploadLogic.shouldShowMeshPipelineCard(kind: nonMeshKind, meshStage: .gltfReady)
            )
        }
    }

    func testColladaConversionButtonGatingTransitions() {
        XCTAssertFalse(AssetUploadLogic.canTriggerColladaConversion(stage: .noFile))
        XCTAssertTrue(AssetUploadLogic.canTriggerColladaConversion(stage: .colladaLoadedPendingConversion))
        XCTAssertFalse(AssetUploadLogic.canTriggerColladaConversion(stage: .convertingColladaToGltf))
        XCTAssertTrue(AssetUploadLogic.canTriggerColladaConversion(stage: .gltfReady))
        XCTAssertFalse(AssetUploadLogic.canTriggerColladaConversion(stage: .directGltfReady))
        XCTAssertTrue(AssetUploadLogic.canTriggerColladaConversion(stage: .conversionFailed))
    }

    func testInitialLoadStateResetsStaleInspectionOnFileSwitch() throws {
        let dae = makeMinimalCrateDae()
        let converted = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: dae, fileName: "crate.dae"
        )
        XCTAssertTrue(
            AssetUploadLogic.isReadyForGridUpload(
                kind: .mesh,
                meshStage: .gltfReady,
                inspection: .mesh(converted),
                rawBytes: dae,
                parseError: nil
            )
        )

        // Switching to a new Collada file clears stale inspection and enters pending conversion.
        let colladaState = AssetUploadLogic.initialLoadState(for: .mesh, fileName: "next.dae", bytes: dae)
        XCTAssertNil(colladaState.inspection)
        XCTAssertEqual(colladaState.meshStage, .colladaLoadedPendingConversion)
        XCTAssertTrue(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: colladaState.meshStage))
        XCTAssertTrue(AssetUploadLogic.canTriggerColladaConversion(stage: colladaState.meshStage))
        XCTAssertFalse(
            AssetUploadLogic.isReadyForGridUpload(
                kind: .mesh,
                meshStage: colladaState.meshStage,
                inspection: colladaState.inspection,
                rawBytes: dae,
                parseError: nil
            )
        )

        // Switching to a direct .glb clears stale inspection and resets stage to .noFile until async prep finishes.
        let glb = try XCTUnwrap(converted.glbBytes)
        let glbState = AssetUploadLogic.initialLoadState(for: .mesh, fileName: "crate.glb", bytes: glb)
        XCTAssertNil(glbState.inspection)
        XCTAssertEqual(glbState.meshStage, .noFile)
        XCTAssertFalse(AssetUploadLogic.shouldShowMeshPipelineCard(kind: .mesh, meshStage: glbState.meshStage))

        // Switching to a non-mesh file also clears stale inspection and resets stage to .noFile.
        let textBytes = Data("hello world".utf8)
        let textState = AssetUploadLogic.initialLoadState(for: .text, fileName: "note.txt", bytes: textBytes)
        XCTAssertNil(textState.inspection)
        XCTAssertEqual(textState.meshStage, .noFile)
    }

    func testDestinationFolderResolutionAndDescription() {
        let initialId = UUID()
        let currentId = UUID()
        let rootId = UUID()

        // Precedence when useCurrentFolder is enabled: initial > current > root > nil.
        XCTAssertEqual(
            AssetUploadLogic.resolveUploadFolderId(
                useCurrentFolder: true,
                initialFolderId: initialId,
                currentInventoryFolderId: currentId,
                rootFolderId: rootId
            ),
            initialId
        )
        XCTAssertEqual(
            AssetUploadLogic.resolveUploadFolderId(
                useCurrentFolder: true,
                initialFolderId: nil,
                currentInventoryFolderId: currentId,
                rootFolderId: rootId
            ),
            currentId
        )
        XCTAssertEqual(
            AssetUploadLogic.resolveUploadFolderId(
                useCurrentFolder: true,
                initialFolderId: nil,
                currentInventoryFolderId: nil,
                rootFolderId: rootId
            ),
            rootId
        )
        XCTAssertNil(
            AssetUploadLogic.resolveUploadFolderId(
                useCurrentFolder: true,
                initialFolderId: nil,
                currentInventoryFolderId: nil,
                rootFolderId: nil
            )
        )

        // When useCurrentFolder is disabled, always return nil so the store uses the default type folder.
        XCTAssertNil(
            AssetUploadLogic.resolveUploadFolderId(
                useCurrentFolder: false,
                initialFolderId: initialId,
                currentInventoryFolderId: currentId,
                rootFolderId: rootId
            )
        )

        // Description formatting covers default mode, named current folder, UUID fallback, and unloaded fallback.
        XCTAssertEqual(
            AssetUploadLogic.uploadFolderDescription(
                useCurrentFolder: false,
                resolvedFolderId: currentId,
                resolvedFolderName: "My Meshes",
                kind: .mesh
            ),
            "Default: Objects / Meshes (type 49)"
        )
        XCTAssertEqual(
            AssetUploadLogic.uploadFolderDescription(
                useCurrentFolder: true,
                resolvedFolderId: currentId,
                resolvedFolderName: "My Meshes",
                kind: .mesh
            ),
            "Current: My Meshes"
        )
        XCTAssertEqual(
            AssetUploadLogic.uploadFolderDescription(
                useCurrentFolder: true,
                resolvedFolderId: currentId,
                resolvedFolderName: nil,
                kind: .mesh
            ),
            "Current folder (\(currentId.uuidString))"
        )
        XCTAssertEqual(
            AssetUploadLogic.uploadFolderDescription(
                useCurrentFolder: true,
                resolvedFolderId: nil,
                resolvedFolderName: nil,
                kind: .image
            ),
            "No inventory folder loaded — using default: Textures (type 0)"
        )
    }

    @MainActor
    func testCommerceInventoryStoreClearsCurrentFolderIdOnLogout() {
        let store = CommerceInventoryStore()
        let folderId = UUID()
        XCTAssertNil(store.currentInventoryFolderId)

        store.currentInventoryFolderId = folderId
        XCTAssertEqual(store.currentInventoryFolderId, folderId)

        store.resetForLogout()
        XCTAssertNil(store.currentInventoryFolderId)
    }

    #if !canImport(LinkpointCore)

        // MARK: - Temporary GLB Export & Off-Main-Actor Image Downsampling

        func testTemporaryGlbExportCreationAndCleanup() async throws {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-glb-export-test-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: baseDir) }

            let converted = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                daeBytes: makeMinimalCrateDae(),
                fileName: "crate.dae"
            )
            let glb = try XCTUnwrap(converted.glbBytes)

            let firstURL = try await Task.detached(priority: .userInitiated) {
                try AssetGlbExporter.writeTemporaryExport(
                    data: glb,
                    fileName: "../crate",
                    baseDirectory: baseDir
                )
            }.value
            let secondURL = try await Task.detached(priority: .userInitiated) {
                try AssetGlbExporter.writeTemporaryExport(
                    data: glb,
                    fileName: "crate.glb",
                    baseDirectory: baseDir
                )
            }.value

            let firstDir = firstURL.deletingLastPathComponent()
            let secondDir = secondURL.deletingLastPathComponent()

            XCTAssertEqual(firstURL.lastPathComponent, "crate.glb")
            XCTAssertEqual(secondURL.lastPathComponent, "crate.glb")
            XCTAssertNotEqual(firstDir.standardizedFileURL, secondDir.standardizedFileURL)
            XCTAssertEqual(firstDir.deletingLastPathComponent().standardizedFileURL, baseDir.standardizedFileURL)
            XCTAssertTrue(FileManager.default.fileExists(atPath: firstURL.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertEqual(try Data(contentsOf: firstURL), glb)
            XCTAssertEqual(try Data(contentsOf: secondURL), glb)

            AssetGlbExporter.cleanupTemporaryExport(at: firstURL)
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstDir.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))

            AssetGlbExporter.cleanupTemporaryExport(at: secondURL)
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondDir.path))
            let remaining = try FileManager.default.contentsOfDirectory(atPath: baseDir.path)
            XCTAssertTrue(remaining.isEmpty)
        }

        func testScheduledGlbExportCleanupRunsOffMainActorWithoutCollision() async throws {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-glb-async-cleanup-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: baseDir) }

            let converted = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
                daeBytes: makeMinimalCrateDae(),
                fileName: "crate.dae"
            )
            let glb = try XCTUnwrap(converted.glbBytes)

            let firstURL = try await Task.detached(priority: .userInitiated) {
                try AssetGlbExporter.writeTemporaryExport(
                    data: glb,
                    fileName: "crate.glb",
                    baseDirectory: baseDir
                )
            }.value
            let secondURL = try await Task.detached(priority: .userInitiated) {
                try AssetGlbExporter.writeTemporaryExport(
                    data: glb,
                    fileName: "crate.glb",
                    baseDirectory: baseDir
                )
            }.value

            // Schedule detached cleanup for the first export and verify the second export stays intact.
            await AssetGlbExporter.scheduleCleanupTemporaryExport(at: firstURL).value
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.deletingLastPathComponent().path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertEqual(try Data(contentsOf: secondURL), glb)

            // Re-running cleanup on an already-deleted URL is a safe no-op.
            await AssetGlbExporter.scheduleCleanupTemporaryExport(at: firstURL).value

            await AssetGlbExporter.scheduleCleanupTemporaryExport(at: secondURL).value
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.deletingLastPathComponent().path))
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: baseDir.path).isEmpty)
        }

        func testTemporaryGlbExportFailureLeavesNoEmptyFiles() throws {
            let baseDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("linkpoint-glb-export-fail-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: baseDir) }

            // Case 1: empty GLB payload fails closed without creating any file or directory.
            do {
                _ = try AssetGlbExporter.writeTemporaryExport(
                    data: Data(),
                    fileName: "empty.glb",
                    baseDirectory: baseDir
                )
                XCTFail("Expected emptyPayload error for empty GLB export")
            } catch {
                if case AssetUploadError.emptyPayload = error {
                    // Expected.
                } else {
                    XCTFail("Unexpected error: \(error)")
                }
            }
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: baseDir.path).isEmpty)

            // Case 2: unwritable destination fails without leaving partial or empty files.
            let blockingFile = baseDir.appendingPathComponent("not-a-directory")
            try Data("blocker".utf8).write(to: blockingFile)
            XCTAssertThrowsError(
                try AssetGlbExporter.writeTemporaryExport(
                    data: Data([0x67, 0x6C, 0x54, 0x46]),
                    fileName: "crate.glb",
                    baseDirectory: blockingFile
                )
            )
            XCTAssertEqual(
                try FileManager.default.contentsOfDirectory(atPath: baseDir.path),
                ["not-a-directory"]
            )
        }

        #if canImport(UIKit)
            func testOffMainActorImageDownsampling() async throws {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1.0
                let largeSource = UIGraphicsImageRenderer(
                    size: CGSize(width: 1024, height: 512),
                    format: format
                ).image { ctx in
                    UIColor.systemTeal.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 512))
                }

                let downsampledLarge = await Task.detached(priority: .userInitiated) {
                    AssetUploadView.downsampled(largeSource, maxDimension: 256)
                }.value

                let renderedLarge = try XCTUnwrap(downsampledLarge)
                let largeDims = SnapshotImageRenderer.pixelDimensions(of: renderedLarge)
                XCTAssertEqual(largeDims.width, 256)
                XCTAssertEqual(largeDims.height, 128)

                let smallSource = UIGraphicsImageRenderer(
                    size: CGSize(width: 128, height: 64),
                    format: format
                ).image { ctx in
                    UIColor.systemBlue.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 128, height: 64))
                }

                let unchangedSmall = await Task.detached(priority: .userInitiated) {
                    AssetUploadView.downsampled(smallSource, maxDimension: 256)
                }.value

                let renderedSmall = try XCTUnwrap(unchangedSmall)
                let smallDims = SnapshotImageRenderer.pixelDimensions(of: renderedSmall)
                XCTAssertEqual(smallDims.width, 128)
                XCTAssertEqual(smallDims.height, 64)
            }
        #endif
    #endif
}
