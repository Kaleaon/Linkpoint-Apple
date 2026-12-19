// BuildStudioLiveCommitTests.swift — Pure-Swift unit tests for TextureEntry
// binary round-trip encoding, ModifyMaterialParams LLSD batch encoding, HTTP
// status/policy handling, transactional PBR rollback, and CommerceInventoryStore
// legacy/PBR live commit hooks.

import Foundation
import XCTest
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuildStudioLiveCommitTests: XCTestCase {
    // MARK: - TextureEntry Binary Wire Round-Trip

    func testTextureEntryEncodeParseRoundTripDefaultOnly() {
        let texId = UUID(uuidString: "11223344-5566-7788-99aa-bbccddeeff00")!
        let defaultFace = FaceAppearance(
            textureId: texId,
            color: [0.2, 0.4, 0.6, 0.8],
            repeatU: 2.5,
            repeatV: -1.25,
            glow: 0.4,
            offsetU: 0.25,
            offsetV: -0.5,
            rotation: Float.pi / 2.0,
            fullbright: true,
            bump: 7,
            shiny: 2,
            hasMedia: true,
            texGen: 1
        )
        let entry = TextureEntry(defaultFace: defaultFace, faces: [:])

        let bytes = entry.encode()
        XCTAssertGreaterThanOrEqual(bytes.count, 16)

        guard let parsed = TextureEntry.parse(bytes) else {
            return XCTFail("Expected TextureEntry.parse to decode encoded bytes")
        }
        XCTAssertEqual(parsed.defaultFace.textureId, texId)
        for index in 0 ..< 4 {
            XCTAssertEqual(parsed.defaultFace.color[index], defaultFace.color[index], accuracy: 1.0 / 255.0)
        }
        XCTAssertEqual(parsed.defaultFace.repeatU, 2.5, accuracy: 0.0001)
        XCTAssertEqual(parsed.defaultFace.repeatV, -1.25, accuracy: 0.0001)
        XCTAssertEqual(parsed.defaultFace.offsetU, 0.25, accuracy: 1.0 / 32767.0)
        XCTAssertEqual(parsed.defaultFace.offsetV, -0.5, accuracy: 1.0 / 32767.0)
        XCTAssertEqual(parsed.defaultFace.rotation, Float.pi / 2.0, accuracy: 0.001)
        XCTAssertEqual(parsed.defaultFace.fullbright, true)
        XCTAssertEqual(parsed.defaultFace.bump, 7)
        XCTAssertEqual(parsed.defaultFace.shiny, 2)
        XCTAssertEqual(parsed.defaultFace.hasMedia, true)
        XCTAssertEqual(parsed.defaultFace.texGen, 1)
        XCTAssertEqual(parsed.defaultFace.glow, 0.4, accuracy: 1.0 / 255.0)
        XCTAssertTrue(parsed.explicitFaces.isEmpty)
    }

    func testTextureEntryEncodeParseRoundTripMultiFaceAndHighFaceIndex() {
        let defaultTex = FaceAppearance.blankId
        let face0Tex = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let face7Tex = UUID(uuidString: "12345678-1234-5678-9abc-def012345678")!

        let defaultFace = FaceAppearance(
            textureId: defaultTex,
            color: [1.0, 1.0, 1.0, 1.0],
            repeatU: 1.0,
            repeatV: 1.0,
            glow: 0.0,
            offsetU: 0.0,
            offsetV: 0.0,
            rotation: 0.0,
            fullbright: false,
            bump: 0,
            shiny: 0,
            hasMedia: false,
            texGen: 0
        )
        let sharedFace = FaceAppearance(
            textureId: face0Tex,
            color: [1.0, 0.5, 0.0, 1.0],
            repeatU: 3.0,
            repeatV: 3.0,
            glow: 0.2,
            offsetU: 0.1,
            offsetV: -0.1,
            rotation: Float.pi,
            fullbright: true,
            bump: 3,
            shiny: 1,
            hasMedia: false,
            texGen: 0
        )
        let highFace = FaceAppearance(
            textureId: face7Tex,
            color: [0.0, 1.0, 0.5, 0.5],
            repeatU: 0.5,
            repeatV: 4.0,
            glow: 0.75,
            offsetU: -0.25,
            offsetV: 0.75,
            rotation: 1.5 * Float.pi,
            fullbright: false,
            bump: 12,
            shiny: 3,
            hasMedia: true,
            texGen: 2
        )

        // Faces 0 and 2 share identical values (testing bitfield grouping);
        // face 7 and face 14 require multi-byte MSB-first 7-bit face bitfields.
        let entry = TextureEntry(
            defaultFace: defaultFace,
            faces: [
                0: sharedFace,
                2: sharedFace,
                7: highFace,
                14: highFace,
            ]
        )

        let bytes = entry.encode()
        XCTAssertEqual(entry.encodeData(), Data(bytes))

        guard let parsed = TextureEntry.parse(bytes) else {
            return XCTFail("Expected multi-face TextureEntry to round-trip")
        }
        XCTAssertEqual(parsed.explicitFaces, Set([0, 2, 7, 14]))
        XCTAssertEqual(parsed.face(1).textureId, defaultTex)

        for sharedIndex in [0, 2] {
            let face = parsed.face(sharedIndex)
            XCTAssertEqual(face.textureId, face0Tex)
            XCTAssertEqual(face.repeatU, 3.0, accuracy: 0.0001)
            XCTAssertEqual(face.rotation, Float.pi, accuracy: 0.001)
            XCTAssertTrue(face.fullbright)
            XCTAssertEqual(face.bump, 3)
            XCTAssertEqual(face.shiny, 1)
            XCTAssertEqual(face.glow, 0.2, accuracy: 1.0 / 255.0)
        }

        for highIndex in [7, 14] {
            let face = parsed.face(highIndex)
            XCTAssertEqual(face.textureId, face7Tex)
            XCTAssertEqual(face.repeatU, 0.5, accuracy: 0.0001)
            XCTAssertEqual(face.repeatV, 4.0, accuracy: 0.0001)
            XCTAssertEqual(face.offsetU, -0.25, accuracy: 1.0 / 32767.0)
            XCTAssertEqual(face.offsetV, 0.75, accuracy: 1.0 / 32767.0)
            XCTAssertEqual(face.rotation, 1.5 * Float.pi, accuracy: 0.001)
            XCTAssertFalse(face.fullbright)
            XCTAssertEqual(face.bump, 12)
            XCTAssertEqual(face.shiny, 3)
            XCTAssertTrue(face.hasMedia)
            XCTAssertEqual(face.texGen, 2)
            XCTAssertEqual(face.glow, 0.75, accuracy: 1.0 / 255.0)
        }
    }

    // MARK: - ModifyMaterialParams LLSD Batch Encoding

    func testModifyMaterialParamsCodecEncodesBaseMaterialBatchForDeduplicatedValidSides() {
        let objectId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let materialId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let state = BuildStudioPbrEditorState(baseMaterialId: materialId, hasOverrides: false)

        let updates = ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
            objectId: objectId,
            sides: [-1, 0, 2, 0, 5, -3],
            state: state
        )
        XCTAssertEqual(updates, [
            .applyAsset(objectId: objectId, side: 0, assetId: materialId),
            .applyAsset(objectId: objectId, side: 2, assetId: materialId),
            .applyAsset(objectId: objectId, side: 5, assetId: materialId),
        ])

        let xml = String(decoding: ModifyMaterialParamsLlsdCodec.encodeBatchXml(updates), as: UTF8.self)
        XCTAssertTrue(xml.contains("<llsd><array>"))
        XCTAssertTrue(xml.contains("<key>object_id</key><uuid>\(objectId.uuidString.lowercased())</uuid>"))
        XCTAssertTrue(xml.contains("<key>side</key><integer>0</integer>"))
        XCTAssertTrue(xml.contains("<key>side</key><integer>2</integer>"))
        XCTAssertTrue(xml.contains("<key>side</key><integer>5</integer>"))
        XCTAssertTrue(xml.contains("<key>asset_id</key><uuid>\(materialId.uuidString.lowercased())</uuid>"))
        XCTAssertFalse(xml.contains("<key>gltf_json</key>"))
    }

    func testModifyMaterialParamsCodecEncodesPbrOverrideGltfJson() throws {
        let objectId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let materialId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let baseColorTex = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let normalTex = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let state = BuildStudioPbrEditorState(
            baseMaterialId: materialId,
            metallicFactor: 0.75,
            roughnessFactor: 0.25,
            alpha: 0.5,
            baseColorTextureId: baseColorTex,
            normalTextureId: normalTex,
            hasOverrides: true
        )

        let updates = ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
            objectId: objectId,
            sides: [0, 1],
            state: state
        )
        XCTAssertEqual(updates.count, 2)
        guard case .modifyOverride(let updObj, let side0, let gltfJson) = updates[0] else {
            return XCTFail("Expected .modifyOverride update")
        }
        XCTAssertEqual(updObj, objectId)
        XCTAssertEqual(side0, 0)

        let jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(gltfJson.utf8)) as? [String: Any]
        )
        let asset = try XCTUnwrap(jsonObject["asset"] as? [String: Any])
        XCTAssertEqual(asset["version"] as? String, "2.0")

        let materials = try XCTUnwrap(jsonObject["materials"] as? [[String: Any]])
        XCTAssertEqual(materials.count, 1)
        XCTAssertEqual(materials[0]["alphaMode"] as? String, "BLEND")

        let pbr = try XCTUnwrap(materials[0]["pbrMetallicRoughness"] as? [String: Any])
        XCTAssertEqual(try XCTUnwrap(pbr["metallicFactor"] as? Double), 0.75, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(pbr["roughnessFactor"] as? Double), 0.25, accuracy: 0.001)
        let baseColorFactor = try XCTUnwrap(pbr["baseColorFactor"] as? [Double])
        XCTAssertEqual(baseColorFactor.count, 4)
        XCTAssertEqual(baseColorFactor[3], 0.5, accuracy: 0.001)

        let images = try XCTUnwrap(jsonObject["images"] as? [[String: Any]])
        XCTAssertEqual(images.map { $0["uri"] as? String }, [
            baseColorTex.uuidString.lowercased(),
            normalTex.uuidString.lowercased(),
        ])

        let xml = String(decoding: ModifyMaterialParamsLlsdCodec.encodeBatchXml(updates), as: UTF8.self)
        XCTAssertTrue(xml.contains("<key>gltf_json</key><string>"))
        XCTAssertFalse(xml.contains("<key>asset_id</key>"))
    }

    func testModifyMaterialParamsCodecRejectsNilObjectIdAndInvalidSides() {
        let materialId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let state = BuildStudioPbrEditorState(baseMaterialId: materialId, hasOverrides: false)

        XCTAssertTrue(
            ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
                objectId: BuildStudioAssetPickerPolicy.nilUuid,
                sides: [0, 1],
                state: state
            ).isEmpty
        )
        XCTAssertTrue(
            ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
                objectId: UUID(),
                sides: [-1, -2],
                state: state
            ).isEmpty
        )
        XCTAssertTrue(
            ModifyMaterialParamsLlsdCodec.buildBatchUpdates(
                objectId: UUID(),
                sides: Array(0 ..< 256),
                state: state
            ).isEmpty
        )
    }

    func testModifyMaterialParamsResponseParsingHandlesSecondLifeAndOpenSim() {
        let slTrue = Data("<llsd><map><key>success</key><boolean>true</boolean></map></llsd>".utf8)
        let slFalse = Data("<llsd><map><key>success</key><boolean>false</boolean></map></llsd>".utf8)
        let openSimOne = Data("<llsd><map><key>success</key><integer>1</integer></map></llsd>".utf8)
        let openSimZero = Data("<llsd><map><key>success</key><integer>0</integer></map></llsd>".utf8)
        let empty = Data()
        let invalid = Data("not xml".utf8)

        XCTAssertTrue(ModifyMaterialParamsLlsdCodec.parseResponse(slTrue))
        XCTAssertFalse(ModifyMaterialParamsLlsdCodec.parseResponse(slFalse))
        XCTAssertTrue(ModifyMaterialParamsLlsdCodec.parseResponse(openSimOne))
        XCTAssertFalse(ModifyMaterialParamsLlsdCodec.parseResponse(openSimZero))
        XCTAssertTrue(ModifyMaterialParamsLlsdCodec.parseResponse(empty))
        XCTAssertFalse(ModifyMaterialParamsLlsdCodec.parseResponse(invalid))
    }

    // MARK: - ModifyMaterialParamsClient HTTP Status & Transactional Rollback

    func testModifyMaterialParamsClientSendsSinglePostAndHandlesHttpStatus() async throws {
        let objectId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let materialId = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let state = BuildStudioPbrEditorState(baseMaterialId: materialId, hasOverrides: false)
        let capUrl = "https://sim.example.com/cap/modify-material-params"

        var capturedRequests: [URLRequest] = []
        let okClient = ModifyMaterialParamsClient { request in
            capturedRequests.append(request)
            let body = Data("<llsd><map><key>success</key><boolean>true</boolean></map></llsd>".utf8)
            return (body, 200)
        }

        let committed = try await okClient.commitBatch(
            capabilityUrl: capUrl,
            objectId: objectId,
            sides: [0, 1, 2],
            state: state,
            endpointPolicy: .publicOnly
        )
        XCTAssertTrue(committed)
        XCTAssertEqual(capturedRequests.count, 1)
        XCTAssertEqual(capturedRequests[0].httpMethod, "POST")
        XCTAssertEqual(
            capturedRequests[0].value(forHTTPHeaderField: "Content-Type"),
            ModifyMaterialParamsLlsdCodec.llsdXmlContentType
        )

        // Non-2xx returns false.
        let failClient = ModifyMaterialParamsClient { _ in
            (Data(), 500)
        }
        let failed = try await failClient.commitBatch(
            capabilityUrl: capUrl,
            objectId: objectId,
            sides: [0, 1],
            state: state,
            endpointPolicy: .publicOnly
        )
        XCTAssertFalse(failed)

        // Private loopback URL is blocked under .publicOnly without invoking transport.
        var blockedCalls = 0
        let blockedClient = ModifyMaterialParamsClient { _ in
            blockedCalls += 1
            return (Data(), 200)
        }
        let blocked = try await blockedClient.commitBatch(
            capabilityUrl: "http://127.0.0.1:9000/cap/modify-material-params",
            objectId: objectId,
            sides: [0],
            state: state,
            endpointPolicy: .publicOnly
        )
        XCTAssertFalse(blocked)
        XCTAssertEqual(blockedCalls, 0)
    }

    func testTransactionalBatchPbrCommitRevertsOnHttpFailureAndKeepsOnHttp2xx() async {
        let objectId = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let baseMaterial = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let capUrl = "https://sim.example.com/cap/modify-material-params"
        let initialState = BuildStudioPbrEditorState(
            baseMaterialId: baseMaterial,
            metallicFactor: 0.1,
            roughnessFactor: 0.5,
            alpha: 1.0,
            hasOverrides: false
        )

        // 1. HTTP 500 reverts state and returns error status.
        let failingClient = ModifyMaterialParamsClient { _ in (Data(), 503) }
        var optimisticHistory: [BuildStudioPbrEditorState] = []
        let failedResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: initialState,
            edit: .setMetallic(0.9),
            faceIndex: -1,
            faceCount: 4,
            hasModifyCapability: true,
            commitInFlight: false,
            onOptimisticUpdate: { optimisticHistory.append($0) },
            commitBatch: { sides, nextState in
                try await failingClient.commitBatch(
                    capabilityUrl: capUrl,
                    objectId: objectId,
                    sides: sides,
                    state: nextState
                )
            }
        )
        XCTAssertFalse(failedResult.committed)
        XCTAssertTrue(failedResult.status.isError)
        XCTAssertEqual(failedResult.state, initialState)
        XCTAssertEqual(optimisticHistory.count, 2)
        XCTAssertEqual(optimisticHistory.last, initialState)

        // 2. HTTP 200 keeps updated state in a single POST.
        var postCount = 0
        let okClient = ModifyMaterialParamsClient { _ in
            postCount += 1
            return (Data("<llsd><map><key>success</key><integer>1</integer></map></llsd>".utf8), 200)
        }
        let okResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: initialState,
            edit: .setMetallic(0.9),
            faceIndex: -1,
            faceCount: 4,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { sides, nextState in
                try await okClient.commitBatch(
                    capabilityUrl: capUrl,
                    objectId: objectId,
                    sides: sides,
                    state: nextState
                )
            }
        )
        XCTAssertTrue(okResult.committed)
        XCTAssertFalse(okResult.status.isError)
        XCTAssertEqual(postCount, 1)
        XCTAssertEqual(okResult.targetFaces, [0, 1, 2, 3])
        XCTAssertEqual(okResult.state.metallicFactor, 0.9, accuracy: 0.001)
    }

    // MARK: - CommerceInventoryStore Legacy & PBR Hooks

    @MainActor
    func testCommerceInventoryStoreForwardsLegacyTextureAndPbrBatchCallbacks() async throws {
        let store = CommerceInventoryStore()
        let entry = TextureEntry(
            defaultFace: FaceAppearance(
                textureId: FaceAppearance.blankId,
                color: [1, 1, 1, 1],
                repeatU: 1,
                repeatV: 1,
                glow: 0,
                offsetU: 0,
                offsetV: 0,
                rotation: 0,
                fullbright: false,
                bump: 0,
                shiny: 0,
                hasMedia: false,
                texGen: 0
            )
        )
        let state = BuildStudioPbrEditorState(baseMaterialId: UUID(), hasOverrides: false)

        // Disconnected or unwired returns false.
        XCTAssertFalse(store.applyLegacyObjectTexture(localId: 42, faceIndex: 0, textureEntry: entry))
        let unwiredPbr = try await store.commitPbrMaterialBatch(objectId: nil, localId: 42, sides: [0], nextState: state)
        XCTAssertFalse(unwiredPbr)

        store.bindSession(
            gridKey: "agni",
            name: "Builder Resident",
            agentId: UUID()
        )
        store.applyCapabilities(["ModifyMaterialParams": "https://sim.example.com/cap/modify"])
        XCTAssertEqual(store.modifyMaterialParamsCapUrl, "https://sim.example.com/cap/modify")

        var capturedLocalId: Int64?
        var capturedFace: Int?
        store.onApplyLegacyObjectTexture = { localId, faceIndex, _ in
            capturedLocalId = localId
            capturedFace = faceIndex
            return true
        }
        XCTAssertTrue(store.applyLegacyObjectTexture(localId: 42, faceIndex: 3, textureEntry: entry))
        XCTAssertEqual(capturedLocalId, 42)
        XCTAssertEqual(capturedFace, 3)

        var capturedPbrObjectId: UUID?
        var capturedPbrLocalId: Int64?
        var capturedPbrSides: [Int] = []
        store.onCommitPbrMaterialBatch = { objectId, localId, sides, _ in
            capturedPbrObjectId = objectId
            capturedPbrLocalId = localId
            capturedPbrSides = sides
            return true
        }
        let wiredPbr = try await store.commitPbrMaterialBatch(
            objectId: nil,
            localId: 42,
            sides: [0, 1],
            nextState: state
        )
        XCTAssertTrue(wiredPbr)
        XCTAssertNil(capturedPbrObjectId)
        XCTAssertEqual(capturedPbrLocalId, 42)
        XCTAssertEqual(capturedPbrSides, [0, 1])
    }
}
