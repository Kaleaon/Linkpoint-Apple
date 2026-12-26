// Unit tests for BuildStudioTextureLogic, InventoryAssetPickerLogic,
// transactional batch PBR commits, and Build Studio WorldToolsMenu gating.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuildStudioTextureLogicTests: XCTestCase {
    private enum MockCommitError: Error {
        case networkFailure
    }

    // MARK: - Face Count & Target Face Resolution

    func testResolvedFaceCountForPrimSculptAndMesh() {
        XCTAssertEqual(BuildStudioTextureLogic.defaultMaxFaces, 8)
        XCTAssertEqual(BuildStudioTextureLogic.resolvedFaceCount(primFaceCount: 6), 6)
        XCTAssertEqual(BuildStudioTextureLogic.resolvedFaceCount(primFaceCount: 3), 3)
        XCTAssertEqual(BuildStudioTextureLogic.resolvedFaceCount(primFaceCount: 0), 1)
        XCTAssertEqual(BuildStudioTextureLogic.resolvedFaceCount(sculptKind: .sculpt), 1)
        XCTAssertEqual(BuildStudioTextureLogic.resolvedFaceCount(sculptKind: .mesh), 8)
        XCTAssertEqual(
            BuildStudioTextureLogic.resolvedFaceCount(meshFaceCount: 5, sculptKind: .mesh),
            5
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.resolvedFaceCount(
                sculptKind: .mesh,
                materialIdCount: 2,
                explicitFaces: [4]
            ),
            5
        )
    }

    func testTargetFacesAndLabels() {
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveTargetFaces(faceIndex: -1, faceCount: 6),
            [0, 1, 2, 3, 4, 5]
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveTargetFaces(faceIndex: -1, faceCount: 1),
            [0]
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveTargetFaces(faceIndex: 2, faceCount: 6),
            [2]
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveTargetFaces(faceIndex: 9, faceCount: 4),
            [3]
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.formatTargetFaceLabel(faceIndex: -1, faceCount: 6),
            "All Faces (6 faces)"
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.formatTargetFaceLabel(faceIndex: -1, faceCount: 1),
            "All Faces (1 face)"
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.formatTargetFaceLabel(faceIndex: 2, faceCount: 6),
            "Face F2"
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.formatTargetFaceLabel(faceIndex: -1),
            "All Faces"
        )
    }

    func testInspectionFaceIndexAndBaseMaterialResolution() {
        let assigned = UUID()
        let materialIds = [BuildStudioTextureLogic.nilUuid, assigned, BuildStudioTextureLogic.nilUuid]

        XCTAssertEqual(
            BuildStudioTextureLogic.resolveInspectionFaceIndex(
                faceIndex: -1,
                materialIds: materialIds,
                faceCount: 6
            ),
            1
        )
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveFaceMaterialId(materialIds: materialIds, faceIndex: 1),
            assigned
        )
        XCTAssertNil(
            BuildStudioTextureLogic.resolveFaceMaterialId(materialIds: materialIds, faceIndex: 0)
        )
        XCTAssertNil(
            BuildStudioTextureLogic.resolveFaceMaterialId(materialIds: materialIds, faceIndex: 9)
        )
    }

    // Mirror cycle 1014: Android 3735bf31 sentinel material ids
    // (BoM/invisible vectors verbatim) name no base material.
    func testMirror1014SentinelMaterialIdsResolveToNil() {
        let bom = UUID(uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
        let invisible = UUID(uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
        let real = UUID(uuidString: "5748decc-f629-461c-9a36-a35a221fe21f")!
        // real above is the blank id; use a distinct assigned id.
        let assigned = UUID(uuidString: "40000000-0000-0000-0000-000000000002")!
        let ids = [bom, invisible, real, assigned]
        for face in 0 ..< 3 {
            XCTAssertNil(
                BuildStudioTextureLogic.resolveFaceMaterialId(
                    materialIds: ids, faceIndex: face),
                "sentinel face \(face) must not resolve")
        }
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveFaceMaterialId(
                materialIds: ids, faceIndex: 3),
            assigned)
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveInspectionFaceIndex(
                faceIndex: -1, materialIds: ids, faceCount: 8),
            3)
        XCTAssertEqual(
            BuildStudioTextureLogic.resolveInspectionFaceIndex(
                faceIndex: -1,
                materialIds: [bom, invisible],
                faceCount: 8),
            0)
    }

    // MARK: - Strict UUID Validation

    func testStrictUuidValidationBlocksMalformedInputs() {
        let valid = UUID()
        XCTAssertEqual(BuildStudioTextureLogic.parseRequiredUuid("  \(valid.uuidString) \n"), valid)
        XCTAssertNil(BuildStudioTextureLogic.parseRequiredUuid(""))
        XCTAssertNil(BuildStudioTextureLogic.parseRequiredUuid("   "))
        XCTAssertNil(BuildStudioTextureLogic.parseRequiredUuid("not-a-valid-uuid"))
        XCTAssertNil(BuildStudioTextureLogic.parseRequiredUuid("1234-5678"))

        switch BuildStudioTextureLogic.validateLegacyTextureUuid(valid.uuidString) {
        case .success(let parsed):
            XCTAssertEqual(parsed, valid)
        case .failure:
            XCTFail("Expected valid UUID to succeed")
        }

        switch BuildStudioTextureLogic.validateLegacyTextureUuid("malformed-uuid") {
        case .success:
            XCTFail("Expected malformed UUID to fail validation")
        case .failure(let status):
            XCTAssertTrue(status.isError)
            XCTAssertTrue(status.message.contains("Invalid Texture UUID"))
        }
    }

    // MARK: - Transactional Batch PBR Commits & Rollback

    func testTransactionalBatchPbrCommitSucceedsInSingleBatch() async {
        let baseId = UUID()
        let initial = BuildStudioPbrEditorState(baseMaterialId: baseId, metallicFactor: 0.2, roughnessFactor: 0.6)
        var observedUpdates: [BuildStudioPbrEditorState] = []
        var commitCallCount = 0
        var committedSides: [Int] = []

        let result = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: initial,
            edit: .setMetallic(0.85),
            faceIndex: -1,
            faceCount: 4,
            hasModifyCapability: true,
            commitInFlight: false,
            onOptimisticUpdate: { observedUpdates.append($0) },
            commitBatch: { sides, _ in
                commitCallCount += 1
                committedSides = sides
                return true
            }
        )

        XCTAssertTrue(result.committed)
        XCTAssertFalse(result.status.isError)
        XCTAssertEqual(commitCallCount, 1)
        XCTAssertEqual(committedSides, [0, 1, 2, 3])
        XCTAssertEqual(result.targetFaces, [0, 1, 2, 3])
        XCTAssertEqual(result.state.metallicFactor, 0.85, accuracy: 0.0001)
        XCTAssertTrue(result.state.hasOverrides)
        XCTAssertEqual(result.state.faceState, .override)
        XCTAssertEqual(observedUpdates.count, 1)
        XCTAssertEqual(observedUpdates.first?.metallicFactor ?? -1, 0.85, accuracy: 0.0001)
    }

    func testTransactionalBatchPbrCommitRollsBackOnFailureReturn() async {
        let baseId = UUID()
        let initial = BuildStudioPbrEditorState(baseMaterialId: baseId, metallicFactor: 0.25, roughnessFactor: 0.5)
        var observedUpdates: [BuildStudioPbrEditorState] = []

        let result = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: initial,
            edit: .setRoughness(0.95),
            faceIndex: 2,
            faceCount: 6,
            hasModifyCapability: true,
            commitInFlight: false,
            onOptimisticUpdate: { observedUpdates.append($0) },
            commitBatch: { _, _ in false }
        )

        XCTAssertFalse(result.committed)
        XCTAssertTrue(result.status.isError)
        XCTAssertTrue(result.status.message.contains("Reverted"))
        XCTAssertEqual(result.state, initial)
        // First update is optimistic, second restores the snapshot.
        XCTAssertEqual(observedUpdates.count, 2)
        XCTAssertEqual(observedUpdates[0].roughnessFactor, 0.95, accuracy: 0.0001)
        XCTAssertEqual(observedUpdates[1], initial)
    }

    func testTransactionalBatchPbrCommitRollsBackOnThrownError() async {
        let baseId = UUID()
        let slotTexture = UUID()
        let initial = BuildStudioPbrEditorState(baseMaterialId: baseId)
        var observedUpdates: [BuildStudioPbrEditorState] = []

        let result = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: initial,
            edit: .setTexture(slot: .normal, assetId: slotTexture),
            faceIndex: -1,
            faceCount: 3,
            hasModifyCapability: true,
            commitInFlight: false,
            onOptimisticUpdate: { observedUpdates.append($0) },
            commitBatch: { _, _ in throw MockCommitError.networkFailure }
        )

        XCTAssertFalse(result.committed)
        XCTAssertTrue(result.status.isError)
        XCTAssertEqual(result.state, initial)
        XCTAssertNil(result.state.normalTextureId)
        XCTAssertEqual(observedUpdates.count, 2)
        XCTAssertEqual(observedUpdates[0].normalTextureId, slotTexture)
        XCTAssertEqual(observedUpdates[1], initial)
    }

    func testBaseMaterialUnlockAndCapabilityGuards() async {
        let emptyState = BuildStudioPbrEditorState()
        XCTAssertFalse(emptyState.hasBaseMaterial)
        XCTAssertEqual(emptyState.faceState, .noMaterial)
        XCTAssertFalse(
            BuildStudioTextureLogic.canCommitPbrEdit(
                state: emptyState,
                hasModifyCapability: true,
                commitInFlight: false
            )
        )

        // Override blocked without base material.
        let blockedNoBase = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: emptyState,
            edit: .setMetallic(0.5),
            faceIndex: 0,
            faceCount: 6,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in
                XCTFail("Should not invoke commitBatch without base material")
                return true
            }
        )
        XCTAssertFalse(blockedNoBase.committed)
        XCTAssertTrue(blockedNoBase.status.isError)

        // Applying a base material unlocks PBR overrides.
        let baseMaterialId = UUID()
        let appliedBase = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: emptyState,
            edit: .setBaseMaterial(baseMaterialId),
            faceIndex: 0,
            faceCount: 6,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        XCTAssertTrue(appliedBase.committed)
        XCTAssertTrue(appliedBase.state.hasBaseMaterial)
        XCTAssertEqual(appliedBase.state.faceState, .baseOnly)
        XCTAssertTrue(
            BuildStudioTextureLogic.canCommitPbrEdit(
                state: appliedBase.state,
                hasModifyCapability: true,
                commitInFlight: false
            )
        )

        // Capability check helper.
        XCTAssertFalse(BuildStudioTextureLogic.hasModifyMaterialCapability([:]))
        XCTAssertFalse(BuildStudioTextureLogic.hasModifyMaterialCapability(["ModifyMaterialParams": "   "]))
        XCTAssertTrue(
            BuildStudioTextureLogic.hasModifyMaterialCapability(
                ["ModifyMaterialParams": "https://sim.example.com/cap/modify-mat"]
            )
        )
    }

    // MARK: - InventoryAssetPickerLogic

    func testInventoryAssetPickerFilteringLinksBreadcrumbsAndDisplayNames() {
        let rootId = UUID()
        let texturesFolderId = UUID()
        let materialsFolderId = UUID()
        let subFolderId = UUID()

        let textureAssetId = UUID()
        let materialAssetId = UUID()
        let materialItemId = UUID()

        let folders: [UUID: InventoryFolderInfo] = [
            rootId: InventoryFolderInfo(
                id: rootId,
                parentId: nil,
                name: "My Inventory",
                typeDefault: -1,
                version: 1
            ),
            texturesFolderId: InventoryFolderInfo(
                id: texturesFolderId,
                parentId: rootId,
                name: "Textures",
                typeDefault: InventoryAssetPickerLogic.assetTexture,
                version: 1
            ),
            materialsFolderId: InventoryFolderInfo(
                id: materialsFolderId,
                parentId: rootId,
                name: "Materials",
                typeDefault: InventoryAssetPickerLogic.assetMaterial,
                version: 1
            ),
            subFolderId: InventoryFolderInfo(
                id: subFolderId,
                parentId: materialsFolderId,
                name: "Metals",
                typeDefault: -1,
                version: 1
            ),
        ]

        let textureItem = InventoryItemInfo(
            id: UUID(),
            parentId: texturesFolderId,
            name: "Oak Bark Albedo",
            assetType: InventoryAssetPickerLogic.assetTexture,
            description: "wood grain",
            assetId: textureAssetId
        )
        let materialItem = InventoryItemInfo(
            id: materialItemId,
            parentId: materialsFolderId,
            name: "Brushed Steel PBR",
            assetType: InventoryAssetPickerLogic.assetMaterial,
            description: "industrial steel",
            assetId: materialAssetId
        )
        let linkedMaterialItem = InventoryItemInfo(
            id: UUID(),
            parentId: subFolderId,
            name: "Steel Shortcut",
            assetType: InventoryAssetPickerLogic.assetLink,
            description: "favorite metal",
            assetId: materialItemId
        )
        let brokenLinkItem = InventoryItemInfo(
            id: UUID(),
            parentId: subFolderId,
            name: "Broken Link",
            assetType: InventoryAssetPickerLogic.assetLink,
            description: "",
            assetId: UUID()
        )

        let snapshot = InventorySnapshot(
            rootId: rootId,
            folders: folders,
            items: [
                texturesFolderId: [textureItem],
                materialsFolderId: [materialItem],
                subFolderId: [linkedMaterialItem, brokenLinkItem],
            ],
            loaded: [rootId, texturesFolderId, materialsFolderId, subFolderId]
        )

        // Default folder lookup
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(
                in: snapshot,
                assetType: InventoryAssetPickerLogic.assetTexture
            ),
            texturesFolderId
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(
                in: snapshot,
                assetType: InventoryAssetPickerLogic.assetMaterial
            ),
            materialsFolderId
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(in: snapshot, assetType: 10),
            rootId
        )

        // Link resolution
        XCTAssertEqual(
            InventoryAssetPickerLogic.resolveAssetId(in: snapshot, item: linkedMaterialItem),
            materialAssetId
        )
        XCTAssertNil(
            InventoryAssetPickerLogic.resolveAssetId(in: snapshot, item: brokenLinkItem)
        )

        // Folder filtering excludes broken links and wrong asset types
        let subEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: subFolderId,
            assetType: InventoryAssetPickerLogic.assetMaterial,
            query: ""
        )
        XCTAssertFalse(subEntries.isGlobalSearch)
        XCTAssertEqual(subEntries.items, [linkedMaterialItem])

        // Global search across loaded inventory by name/description
        let searchResults = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: rootId,
            assetType: InventoryAssetPickerLogic.assetMaterial,
            query: "steel"
        )
        XCTAssertTrue(searchResults.isGlobalSearch)
        XCTAssertEqual(searchResults.items.count, 2)

        // Breadcrumbs & parent folder lookup
        XCTAssertEqual(
            InventoryAssetPickerLogic.breadcrumbPath(in: snapshot, folderId: subFolderId).map(\.name),
            ["My Inventory", "Materials", "Metals"]
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.formattedBreadcrumbText(in: snapshot, folderId: subFolderId),
            "My Inventory / Materials / Metals"
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.parentFolderId(in: snapshot, folderId: subFolderId),
            materialsFolderId
        )
        XCTAssertNil(
            InventoryAssetPickerLogic.parentFolderId(in: snapshot, folderId: rootId)
        )

        // Display name resolution
        XCTAssertEqual(
            InventoryAssetPickerLogic.resolveDisplayName(in: snapshot, assetId: textureAssetId),
            "Oak Bark Albedo"
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.resolveDisplayName(in: snapshot, assetId: materialAssetId),
            "Brushed Steel PBR"
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.resolveDisplayName(in: snapshot, assetId: TextureEntry.blankId),
            "Blank Texture"
        )
        XCTAssertNil(
            InventoryAssetPickerLogic.resolveDisplayName(in: snapshot, assetId: BuildStudioTextureLogic.nilUuid)
        )
    }

    // MARK: - WorldToolsMenu Build Studio Gating

    func testWorldToolsMenuBuildStudioGatingPreservesRestState() {
        var cockpit = WorldCockpitState()
        XCTAssertFalse(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.buildStudio))

        cockpit.buildStudioAvailable = true
        XCTAssertTrue(WorldToolsMenu(cockpit: cockpit).visibleItems.contains(.buildStudio))
        XCTAssertEqual(WorldToolsMenuItem.buildStudio.testTag, "world_build_studio_chip")
    }

    // MARK: - TextureEntry Binary Encoding & PBR glTF Override JSON

    func testTextureEntryEncodeRoundTripsWithParse() {
        let defaultTex = UUID()
        let face2Tex = UUID()
        // Production FaceAppearance: colour is RGBA floats; material byte
        // 0x05 = bump 5, media byte 0x01 = hasMedia; face 2 material 0x20
        // is the fullbright bit.
        let entry = TextureEntry(
            defaultFace: FaceAppearance(
                textureId: defaultTex,
                color: [1, Float(128) / 255, Float(64) / 255, Float(32) / 255],
                repeatU: 2.0,
                repeatV: 1.5,
                glow: 0.2,
                offsetU: 0.25,
                offsetV: -0.25,
                rotation: 0.5,
                fullbright: false,
                bump: 5,
                shiny: 0,
                hasMedia: true,
                texGen: 0
            ),
            faces: [
                2: FaceAppearance(
                    textureId: face2Tex,
                    color: [1.0, 1.0, 1.0, 1.0],
                    repeatU: 3.0,
                    repeatV: 3.0,
                    glow: 0.4,
                    offsetU: 0.0,
                    offsetV: 0.0,
                    rotation: 0.0,
                    fullbright: true,
                    bump: 0,
                    shiny: 0,
                    hasMedia: false,
                    texGen: 0
                ),
            ]
        )

        let bytes = entry.encode()
        XCTAssertFalse(bytes.isEmpty)

        let parsed = TextureEntry.parse(bytes)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.defaultFace.textureId, defaultTex)
        XCTAssertEqual(parsed?.defaultFace.color.count, 4)
        XCTAssertEqual(parsed?.defaultFace.color[0] ?? 0, 1.0, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsed?.defaultFace.color[1] ?? 0, 128.0 / 255.0, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsed?.defaultFace.color[2] ?? 0, 64.0 / 255.0, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsed?.defaultFace.color[3] ?? 0, 32.0 / 255.0, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsed?.defaultFace.repeatU ?? 0, 2.0, accuracy: 1e-4)
        XCTAssertEqual(parsed?.defaultFace.repeatV ?? 0, 1.5, accuracy: 1e-4)
        XCTAssertEqual(parsed?.defaultFace.offsetU ?? 0, 0.25, accuracy: 1e-3)
        XCTAssertEqual(parsed?.defaultFace.offsetV ?? 0, -0.25, accuracy: 1e-3)
        XCTAssertEqual(parsed?.defaultFace.rotation ?? 0, 0.5, accuracy: 1e-2)
        XCTAssertEqual(parsed?.defaultFace.glow ?? 0, 0.2, accuracy: 1e-2)
        XCTAssertEqual(parsed?.defaultFace.bump, 5)
        XCTAssertEqual(parsed?.defaultFace.hasMedia, true)
        XCTAssertEqual(parsed?.face(2).textureId, face2Tex)
        XCTAssertEqual(parsed?.face(2).repeatU ?? 0, 3.0, accuracy: 1e-4)
        XCTAssertEqual(parsed?.face(2).fullbright, true)
        XCTAssertEqual(parsed?.face(2).glow ?? 0, 0.4, accuracy: 1e-2)
        XCTAssertEqual(parsed?.explicitFaces, [2])
    }

    func testBuildPbrOverrideGltfJsonEmitsValidMaterialJson() throws {
        let baseMaterialId = UUID()
        let albedoId = UUID()
        let normalId = UUID()
        // Production state carries factors + texture ids only; alpha < 1
        // emits BLEND, and JSON is empty unless hasOverrides is set.
        let state = BuildStudioPbrEditorState(
            baseMaterialId: baseMaterialId,
            metallicFactor: 0.75,
            roughnessFactor: 0.3,
            alpha: 0.9,
            baseColorTextureId: albedoId,
            normalTextureId: normalId,
            hasOverrides: true
        )

        let jsonString = BuildStudioTextureLogic.buildPbrOverrideGltfJson(from: state)
        let data = try XCTUnwrap(jsonString.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let materials = try XCTUnwrap(root["materials"] as? [[String: Any]])
        XCTAssertEqual(materials.count, 1)
        let material = materials[0]
        XCTAssertEqual(material["alphaMode"] as? String, "BLEND")
        let pbr = try XCTUnwrap(material["pbrMetallicRoughness"] as? [String: Any])
        XCTAssertEqual((pbr["metallicFactor"] as? NSNumber)?.doubleValue ?? 0, 0.75, accuracy: 1e-6)
        XCTAssertEqual((pbr["roughnessFactor"] as? NSNumber)?.doubleValue ?? 0, 0.3, accuracy: 1e-6)
        let baseColorFactor = try XCTUnwrap(pbr["baseColorFactor"] as? [NSNumber])
        XCTAssertEqual(baseColorFactor.count, 4)
        XCTAssertEqual(baseColorFactor[3].doubleValue, 0.9, accuracy: 1e-6)

        let images = try XCTUnwrap(root["images"] as? [[String: Any]])
        let uris = Set(images.compactMap { $0["uri"] as? String })
        XCTAssertTrue(uris.contains(albedoId.uuidString.lowercased()))
        XCTAssertTrue(uris.contains(normalId.uuidString.lowercased()))
    }

    // MARK: - BuildStudioWorkingState Multi-Face Transitions

    private func makeFaceAppearance(
        textureId: UUID,
        repeatU: Float = 1.0,
        repeatV: Float = 1.0,
        offsetU: Float = 0.0,
        offsetV: Float = 0.0,
        rotation: Float = 0.0,
        glow: Float = 0.0,
        fullbright: Bool = false
    ) -> FaceAppearance {
        FaceAppearance(
            textureId: textureId,
            color: [1, 1, 1, 1],
            repeatU: repeatU,
            repeatV: repeatV,
            glow: glow,
            offsetU: offsetU,
            offsetV: offsetV,
            rotation: rotation,
            fullbright: fullbright,
            bump: 0,
            shiny: 0,
            hasMedia: false,
            texGen: 0
        )
    }

    func testWorkingStateSequentialMultiFaceLegacyCommitsPreserveEarlierFaces() {
        let woodId = UUID()
        let metalId = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 6
        )

        let woodFace = makeFaceAppearance(
            textureId: woodId,
            repeatU: 2.0,
            repeatV: 1.5,
            offsetU: 0.25,
            glow: 0.1,
            fullbright: true
        )
        let entryAfterFace0 = working.updatedTextureEntry(for: 0, face: woodFace)
        working.recordLegacyCommit(entryAfterFace0, dispatched: true)

        XCTAssertEqual(working.textureEntry.explicitFaces, [0])
        XCTAssertEqual(working.legacyFace(for: 0), woodFace)
        XCTAssertEqual(working.legacyFace(for: 1).textureId, TextureEntry.blankId)

        let metalFace = makeFaceAppearance(
            textureId: metalId,
            repeatU: 3.0,
            repeatV: 3.0,
            offsetV: -0.5,
            rotation: 1.0,
            glow: 0.4
        )
        let entryAfterFace1 = working.updatedTextureEntry(for: 1, face: metalFace)
        working.recordLegacyCommit(entryAfterFace1, dispatched: true)

        XCTAssertEqual(entryAfterFace1.explicitFaces, [0, 1])
        XCTAssertEqual(entryAfterFace1.face(0), woodFace)
        XCTAssertEqual(entryAfterFace1.face(1), metalFace)
        XCTAssertEqual(working.legacyFace(for: 0), woodFace)
        XCTAssertEqual(working.legacyFace(for: 1), metalFace)
        XCTAssertEqual(working.legacyFace(for: 2).textureId, TextureEntry.blankId)
    }

    func testWorkingStatePromotionEntryDispatchesEveryBoundFaceOnTargetPrim() {
        // Session 1840: one ObjectImage entry carries
        // every bound face on the target prim, each face
        // keeping its own appearance parameters; other
        // prims are never fabricated into the entry.
        let serverId = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 6
        )
        let face1 = makeFaceAppearance(
            textureId: UUID(),
            repeatU: 2.0,
            glow: 0.3
        )
        working.recordLegacyCommit(
            working.updatedTextureEntry(for: 1, face: face1),
            dispatched: true
        )
        let selected = makeFaceAppearance(
            textureId: serverId,
            repeatU: 4.0
        )
        let entry = working.updatedTextureEntry(
            forPromotions: [
                LocalTextureFacePromotion(
                    localId: 7,
                    faceIndex: 0,
                    serverAssetId: serverId
                ),
                LocalTextureFacePromotion(
                    localId: 7,
                    faceIndex: 1,
                    serverAssetId: serverId
                ),
                LocalTextureFacePromotion(
                    localId: 99,
                    faceIndex: 2,
                    serverAssetId: serverId
                ),
            ],
            targetLocalId: 7,
            selectedFaceIndex: 0,
            selectedFace: selected
        )
        XCTAssertEqual(entry.face(0), selected)
        XCTAssertEqual(entry.face(1).textureId, serverId)
        XCTAssertEqual(entry.face(1).repeatU, 2.0)
        XCTAssertEqual(entry.face(1).glow, 0.3)
        XCTAssertFalse(entry.explicitFaces.contains(2))
        // All-faces promotion swaps default + explicit.
        let allFaces = working.updatedTextureEntry(
            forPromotions: [
                LocalTextureFacePromotion(
                    localId: 7,
                    faceIndex: -1,
                    serverAssetId: serverId
                ),
            ],
            targetLocalId: 7,
            selectedFaceIndex: 0,
            selectedFace: selected
        )
        XCTAssertEqual(allFaces.defaultFace.textureId, serverId)
        XCTAssertEqual(allFaces.face(1).textureId, serverId)
        XCTAssertEqual(allFaces.face(1).repeatU, 2.0)
    }

    func testWorkingStateAllFacesLegacyCommitUpdatesDefaultAndClearsOverrides() {
        let woodId = UUID()
        let sharedId = UUID()
        let customFace2Id = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 6
        )

        let face0 = makeFaceAppearance(textureId: woodId, repeatU: 2.0)
        working.recordLegacyCommit(working.updatedTextureEntry(for: 0, face: face0), dispatched: true)
        XCTAssertEqual(working.textureEntry.explicitFaces, [0])

        let sharedFace = makeFaceAppearance(textureId: sharedId, repeatU: 4.0, repeatV: 4.0, glow: 0.2)
        let allFacesEntry = working.updatedTextureEntry(for: -1, face: sharedFace)
        working.recordLegacyCommit(allFacesEntry, dispatched: true)

        XCTAssertEqual(working.textureEntry.defaultFace, sharedFace)
        XCTAssertTrue(working.textureEntry.explicitFaces.isEmpty)
        XCTAssertEqual(working.legacyFace(for: 0), sharedFace)
        XCTAssertEqual(working.legacyFace(for: 2), sharedFace)

        let customFace2 = makeFaceAppearance(textureId: customFace2Id, repeatU: 1.25)
        let afterFace2 = working.updatedTextureEntry(for: 2, face: customFace2)
        working.recordLegacyCommit(afterFace2, dispatched: true)

        XCTAssertEqual(working.textureEntry.defaultFace, sharedFace)
        XCTAssertEqual(working.textureEntry.explicitFaces, [2])
        XCTAssertEqual(working.legacyFace(for: 2), customFace2)
        XCTAssertEqual(working.legacyFace(for: 0), sharedFace)
    }

    func testWorkingStatePerFacePbrCommitsPersistAcrossFaceSwitches() async {
        let baseMaterialId = UUID()
        let normalTexId = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 4
        )

        XCTAssertFalse(working.pbrState(for: 0).hasBaseMaterial)
        XCTAssertFalse(
            BuildStudioTextureLogic.canCommitPbrEdit(
                state: working.pbrState(for: 0),
                hasModifyCapability: true,
                commitInFlight: false
            )
        )

        let baseResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: 0),
            edit: .setBaseMaterial(baseMaterialId),
            faceIndex: 0,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        working.recordPbrCommit(baseResult)

        let roughnessResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: 0),
            edit: .setRoughness(0.2),
            faceIndex: 0,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        working.recordPbrCommit(roughnessResult)

        let normalResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: 0),
            edit: .setTexture(slot: .normal, assetId: normalTexId),
            faceIndex: 0,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        working.recordPbrCommit(normalResult)

        // Inspect Face 1: stays independent with no base material.
        let face1State = working.pbrState(for: 1)
        XCTAssertFalse(face1State.hasBaseMaterial)
        XCTAssertNil(face1State.normalTextureId)

        // Return to Face 0: retains base material, overrides, and unlocked controls.
        let face0State = working.pbrState(for: 0)
        XCTAssertTrue(face0State.hasBaseMaterial)
        XCTAssertEqual(face0State.baseMaterialId, baseMaterialId)
        XCTAssertEqual(face0State.roughnessFactor, 0.2, accuracy: 0.0001)
        XCTAssertEqual(face0State.normalTextureId, normalTexId)
        XCTAssertTrue(face0State.hasOverrides)
        XCTAssertEqual(working.materialIds.first, baseMaterialId)
        XCTAssertTrue(
            BuildStudioTextureLogic.canCommitPbrEdit(
                state: face0State,
                hasModifyCapability: true,
                commitInFlight: false
            )
        )
    }

    func testWorkingStateAllFacesPbrFanOutPropagatesToEveryFace() async {
        let baseMaterialId = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 4
        )

        let baseResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: -1),
            edit: .setBaseMaterial(baseMaterialId),
            faceIndex: -1,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        working.recordPbrCommit(baseResult)

        let metallicResult = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: -1),
            edit: .setMetallic(0.9),
            faceIndex: -1,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in true }
        )
        working.recordPbrCommit(metallicResult)

        XCTAssertEqual(working.materialIds, Array(repeating: baseMaterialId, count: 4))
        for face in 0 ..< working.faceCount {
            let state = working.pbrState(for: face)
            XCTAssertEqual(state.baseMaterialId, baseMaterialId)
            XCTAssertEqual(state.metallicFactor, 0.9, accuracy: 0.0001)
            XCTAssertTrue(state.hasOverrides)
        }
    }

    func testWorkingStatePreservesSnapshotOnFailedLegacyAndPbrCommits() async {
        let initialTexId = UUID()
        let failedTexId = UUID()
        let initialMatId = UUID()
        let failedMatId = UUID()

        var working = BuildStudioWorkingState(
            initialTextureEntry: TextureEntry(
                defaultFace: makeFaceAppearance(textureId: initialTexId, repeatU: 1.5)
            ),
            initialMaterialIds: [initialMatId],
            faceCount: 4
        )
        let snapshotBeforeFailures = working

        // Failed Legacy dispatch leaves working state untouched.
        let failedLegacyEntry = working.updatedTextureEntry(
            for: 0,
            face: makeFaceAppearance(textureId: failedTexId, repeatU: 4.0)
        )
        working.recordLegacyCommit(failedLegacyEntry, dispatched: false)
        XCTAssertEqual(working, snapshotBeforeFailures)

        // Failed PBR commit returning false leaves working state untouched.
        let failedReturn = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: 1),
            edit: .setBaseMaterial(failedMatId),
            faceIndex: 1,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in false }
        )
        working.recordPbrCommit(failedReturn)
        XCTAssertEqual(working, snapshotBeforeFailures)

        // Failed PBR commit throwing an error leaves working state untouched.
        let failedThrow = await BuildStudioTextureLogic.executeTransactionalBatchPbrCommit(
            currentState: working.pbrState(for: 0),
            edit: .setRoughness(0.1),
            faceIndex: 0,
            faceCount: working.faceCount,
            hasModifyCapability: true,
            commitInFlight: false,
            commitBatch: { _, _ in throw MockCommitError.networkFailure }
        )
        working.recordPbrCommit(failedThrow)
        XCTAssertEqual(working, snapshotBeforeFailures)
    }

    func testWorkingStateGuardsActiveEditorAgainstMidFlightFaceSwitch() {
        let working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 4
        )

        // Single-face commit on Face 0 should apply only when inspecting Face 0 (or All Faces inspecting 0).
        XCTAssertTrue(
            working.shouldApplyPbrResultToActiveEditor(selectedFaceIndex: 0, targetFaces: [0])
        )
        XCTAssertFalse(
            working.shouldApplyPbrResultToActiveEditor(selectedFaceIndex: 1, targetFaces: [0])
        )

        // All-faces commit applies regardless of which valid face the user switched to.
        XCTAssertTrue(
            working.shouldApplyPbrResultToActiveEditor(selectedFaceIndex: 2, targetFaces: [0, 1, 2, 3])
        )
        XCTAssertTrue(
            working.shouldApplyPbrResultToActiveEditor(selectedFaceIndex: -1, targetFaces: [0, 1, 2, 3])
        )

        // Blocked commits with no target faces never overwrite the active editor.
        XCTAssertFalse(
            working.shouldApplyPbrResultToActiveEditor(selectedFaceIndex: 0, targetFaces: [])
        )
    }

    // MARK: - Legacy Surface Controls & Texture Clipboard

    func testLegacySurfaceTypesClampWireValuesAndResolvePresets() {
        // TexGen: 2-bit wire range 0...3, standard presets Default (0) and Planar (1).
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(-1), 0)
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(0), 0)
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(1), 1)
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(2), 2)
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(3), 3)
        XCTAssertEqual(BuildStudioTexGenMode.clampWire(99), 3)
        XCTAssertEqual(BuildStudioTexGenMode.fromWire(0), .default)
        XCTAssertEqual(BuildStudioTexGenMode.fromWire(1), .planar)
        XCTAssertEqual(BuildStudioTexGenMode.fromWire(2), .default)
        XCTAssertEqual(BuildStudioTexGenMode.fromWire(-5), .default)

        // Shiny: 2-bit wire range 0...3, all 4 values map to standard presets.
        XCTAssertEqual(BuildStudioLegacyShiny.clampWire(-2), 0)
        XCTAssertEqual(BuildStudioLegacyShiny.clampWire(0), 0)
        XCTAssertEqual(BuildStudioLegacyShiny.clampWire(3), 3)
        XCTAssertEqual(BuildStudioLegacyShiny.clampWire(17), 3)
        XCTAssertEqual(BuildStudioLegacyShiny.fromWire(0), .none)
        XCTAssertEqual(BuildStudioLegacyShiny.fromWire(1), .low)
        XCTAssertEqual(BuildStudioLegacyShiny.fromWire(2), .medium)
        XCTAssertEqual(BuildStudioLegacyShiny.fromWire(3), .high)
        XCTAssertEqual(BuildStudioLegacyShiny.fromWire(9), .high)

        // Bump: 5-bit wire range 0...31, standard presets 0...17, unknown valid values preserved by clampWire.
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(-3), 0)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(0), 0)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(5), 5)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(17), 17)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(25), 25)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(31), 31)
        XCTAssertEqual(BuildStudioLegacyBump.clampWire(64), 31)
        XCTAssertEqual(BuildStudioLegacyBump.fromWire(0), .none)
        XCTAssertEqual(BuildStudioLegacyBump.fromWire(5), .bricks)
        XCTAssertEqual(BuildStudioLegacyBump.fromWire(17), .weave)
        XCTAssertEqual(BuildStudioLegacyBump.fromWire(25), .none)
    }

    func testLegacyTextureClipboardRoundTripClampsAndPreservesHasMedia() {
        let sourceTex = UUID()
        let targetTex = UUID()

        let sourceFace = FaceAppearance(
            textureId: sourceTex,
            color: [0.25, 0.5, 0.75, 0.8],
            repeatU: 2.5,
            repeatV: 1.25,
            glow: 0.35,
            offsetU: -0.4,
            offsetV: 0.6,
            rotation: BuildStudioTextureLogic.degreesToRadians(135.0),
            fullbright: true,
            bump: BuildStudioLegacyBump.bricks.rawValue,
            shiny: BuildStudioLegacyShiny.high.rawValue,
            hasMedia: false,
            texGen: BuildStudioTexGenMode.planar.rawValue
        )

        let clipboard = BuildStudioLegacyTextureClipboard(face: sourceFace)
        XCTAssertEqual(clipboard.textureId, sourceTex)
        XCTAssertEqual(clipboard.color, BuildStudioLegacyFaceColor(red: 0.25, green: 0.5, blue: 0.75, alpha: 0.8))
        XCTAssertEqual(clipboard.repeatU, 2.5, accuracy: 1e-5)
        XCTAssertEqual(clipboard.repeatV, 1.25, accuracy: 1e-5)
        XCTAssertEqual(clipboard.offsetU, -0.4, accuracy: 1e-5)
        XCTAssertEqual(clipboard.offsetV, 0.6, accuracy: 1e-5)
        XCTAssertEqual(clipboard.rotationDegrees, 135.0, accuracy: 1e-3)
        XCTAssertEqual(clipboard.glow, 0.35, accuracy: 1e-5)
        XCTAssertTrue(clipboard.fullbright)
        XCTAssertEqual(clipboard.bump, BuildStudioLegacyBump.bricks.rawValue)
        XCTAssertEqual(clipboard.shiny, BuildStudioLegacyShiny.high.rawValue)
        XCTAssertEqual(clipboard.texGen, BuildStudioTexGenMode.planar.rawValue)

        // Pasting onto a face with hasMedia == true preserves hasMedia while applying all texture/surface fields.
        let targetFaceWithMedia = FaceAppearance(
            textureId: targetTex,
            color: [1, 1, 1, 1],
            repeatU: 1.0,
            repeatV: 1.0,
            glow: 0.0,
            offsetU: 0.0,
            offsetV: 0.0,
            rotation: 0.0,
            fullbright: false,
            bump: 0,
            shiny: 0,
            hasMedia: true,
            texGen: 0
        )

        let pasted = clipboard.applying(to: targetFaceWithMedia)
        XCTAssertEqual(pasted.textureId, sourceTex)
        XCTAssertEqual(pasted.color, sourceFace.color)
        XCTAssertEqual(pasted.repeatU, 2.5, accuracy: 1e-5)
        XCTAssertEqual(pasted.repeatV, 1.25, accuracy: 1e-5)
        XCTAssertEqual(pasted.offsetU, -0.4, accuracy: 1e-5)
        XCTAssertEqual(pasted.offsetV, 0.6, accuracy: 1e-5)
        XCTAssertEqual(pasted.rotation, BuildStudioTextureLogic.degreesToRadians(135.0), accuracy: 1e-4)
        XCTAssertEqual(pasted.glow, 0.35, accuracy: 1e-5)
        XCTAssertTrue(pasted.fullbright)
        XCTAssertEqual(pasted.bump, BuildStudioLegacyBump.bricks.rawValue)
        XCTAssertEqual(pasted.shiny, BuildStudioLegacyShiny.high.rawValue)
        XCTAssertEqual(pasted.texGen, BuildStudioTexGenMode.planar.rawValue)
        XCTAssertTrue(pasted.hasMedia)

        // Unknown valid wire bits (bump 25, texGen 2) are preserved; out-of-range values are clamped.
        let clampedClipboard = BuildStudioLegacyTextureClipboard(
            textureId: sourceTex,
            offsetU: 4.0,
            offsetV: -4.0,
            rotationDegrees: -90.0,
            glow: 2.0,
            bump: 25,
            shiny: 9,
            texGen: 2
        )
        XCTAssertEqual(clampedClipboard.offsetU, 1.0, accuracy: 1e-5)
        XCTAssertEqual(clampedClipboard.offsetV, -1.0, accuracy: 1e-5)
        XCTAssertEqual(clampedClipboard.rotationDegrees, 270.0, accuracy: 1e-5)
        XCTAssertEqual(clampedClipboard.glow, 1.0, accuracy: 1e-5)
        XCTAssertEqual(clampedClipboard.bump, 25)
        XCTAssertEqual(clampedClipboard.shiny, 3)
        XCTAssertEqual(clampedClipboard.texGen, 2)
    }

    func testWorkingStatePersistsLegacySurfacePropertiesAcrossFaceSwitches() {
        let texA = UUID()
        let texB = UUID()
        var working = BuildStudioWorkingState(
            initialTextureEntry: nil,
            initialMaterialIds: [],
            faceCount: 4
        )

        let planarFace0 = FaceAppearance(
            textureId: texA,
            color: [1, 0.9, 0.8, 1],
            repeatU: 2.0,
            repeatV: 2.0,
            glow: 0.1,
            offsetU: 0.0,
            offsetV: 0.0,
            rotation: 0.0,
            fullbright: true,
            bump: BuildStudioLegacyBump.stucco.rawValue,
            shiny: BuildStudioLegacyShiny.medium.rawValue,
            hasMedia: true,
            texGen: BuildStudioTexGenMode.planar.rawValue
        )
        let entryAfterFace0 = working.updatedTextureEntry(for: 0, face: planarFace0)
        working.recordLegacyCommit(entryAfterFace0, dispatched: true)

        let rawFace2 = FaceAppearance(
            textureId: texB,
            color: [0.5, 0.5, 0.5, 1],
            repeatU: 1.0,
            repeatV: 1.0,
            glow: 0.0,
            offsetU: 0.0,
            offsetV: 0.0,
            rotation: 0.0,
            fullbright: false,
            bump: 27,
            shiny: BuildStudioLegacyShiny.low.rawValue,
            hasMedia: false,
            texGen: 3
        )
        let entryAfterFace2 = working.updatedTextureEntry(for: 2, face: rawFace2)
        working.recordLegacyCommit(entryAfterFace2, dispatched: true)

        // Switching across faces retains each face's surface bits independently.
        let reloaded0 = working.legacyFace(for: 0)
        XCTAssertEqual(reloaded0.bump, BuildStudioLegacyBump.stucco.rawValue)
        XCTAssertEqual(reloaded0.shiny, BuildStudioLegacyShiny.medium.rawValue)
        XCTAssertEqual(reloaded0.texGen, BuildStudioTexGenMode.planar.rawValue)
        XCTAssertTrue(reloaded0.hasMedia)

        let reloaded1 = working.legacyFace(for: 1)
        XCTAssertEqual(reloaded1.bump, 0)
        XCTAssertEqual(reloaded1.shiny, 0)
        XCTAssertEqual(reloaded1.texGen, 0)
        XCTAssertFalse(reloaded1.hasMedia)

        let reloaded2 = working.legacyFace(for: 2)
        XCTAssertEqual(reloaded2.bump, 27)
        XCTAssertEqual(reloaded2.shiny, BuildStudioLegacyShiny.low.rawValue)
        XCTAssertEqual(reloaded2.texGen, 3)
        XCTAssertFalse(reloaded2.hasMedia)
    }

    func testTextureEntryEncodeAndParseRoundTripsMaterialAndMediaBytes() throws {
        let defaultTex = UUID()
        let face1Tex = UUID()
        let face3Tex = UUID()

        let entry = TextureEntry(
            defaultFace: FaceAppearance(
                textureId: defaultTex,
                color: [1, 1, 1, 1],
                repeatU: 1.0,
                repeatV: 1.0,
                glow: 0.0,
                offsetU: 0.0,
                offsetV: 0.0,
                rotation: 0.0,
                fullbright: false,
                bump: BuildStudioLegacyBump.woodgrain.rawValue,
                shiny: BuildStudioLegacyShiny.low.rawValue,
                hasMedia: false,
                texGen: BuildStudioTexGenMode.default.rawValue
            ),
            faces: [
                1: FaceAppearance(
                    textureId: face1Tex,
                    color: [1, 1, 1, 1],
                    repeatU: 1.0,
                    repeatV: 1.0,
                    glow: 0.0,
                    offsetU: 0.0,
                    offsetV: 0.0,
                    rotation: 0.0,
                    fullbright: true,
                    bump: BuildStudioLegacyBump.weave.rawValue,
                    shiny: BuildStudioLegacyShiny.high.rawValue,
                    hasMedia: true,
                    texGen: BuildStudioTexGenMode.planar.rawValue
                ),
                3: FaceAppearance(
                    textureId: face3Tex,
                    color: [1, 1, 1, 1],
                    repeatU: 1.0,
                    repeatV: 1.0,
                    glow: 0.0,
                    offsetU: 0.0,
                    offsetV: 0.0,
                    rotation: 0.0,
                    fullbright: false,
                    bump: 31,
                    shiny: BuildStudioLegacyShiny.medium.rawValue,
                    hasMedia: true,
                    texGen: 3
                ),
            ]
        )

        let encoded = entry.encode()
        let parsed = try XCTUnwrap(TextureEntry.parse(encoded))

        XCTAssertEqual(parsed.defaultFace.bump, BuildStudioLegacyBump.woodgrain.rawValue)
        XCTAssertEqual(parsed.defaultFace.shiny, BuildStudioLegacyShiny.low.rawValue)
        XCTAssertFalse(parsed.defaultFace.fullbright)
        XCTAssertFalse(parsed.defaultFace.hasMedia)
        XCTAssertEqual(parsed.defaultFace.texGen, BuildStudioTexGenMode.default.rawValue)

        let parsedFace1 = parsed.face(1)
        XCTAssertEqual(parsedFace1.bump, BuildStudioLegacyBump.weave.rawValue)
        XCTAssertEqual(parsedFace1.shiny, BuildStudioLegacyShiny.high.rawValue)
        XCTAssertTrue(parsedFace1.fullbright)
        XCTAssertTrue(parsedFace1.hasMedia)
        XCTAssertEqual(parsedFace1.texGen, BuildStudioTexGenMode.planar.rawValue)

        let parsedFace3 = parsed.face(3)
        XCTAssertEqual(parsedFace3.bump, 31)
        XCTAssertEqual(parsedFace3.shiny, BuildStudioLegacyShiny.medium.rawValue)
        XCTAssertFalse(parsedFace3.fullbright)
        XCTAssertTrue(parsedFace3.hasMedia)
        XCTAssertEqual(parsedFace3.texGen, 3)
    }
}

final class BuildStudioSaleAndStatusLabelsTests: XCTestCase {
    func testResolveUsesLocalizedValues() {
        let labels = BuildStudioSaleAndStatusLabels.resolve {
            "L:" + $0.rawValue
        }
        XCTAssertEqual(
            labels.blankTextureName,
            "L:world_build_studio_blank_texture_name"
        )
        XCTAssertEqual(
            labels.saleLabel(for: .notForSale),
            "L:inventory_properties_sale_none"
        )
        XCTAssertEqual(
            labels.saleLabel(for: .contents),
            "L:inventory_properties_sale_contents"
        )
        XCTAssertTrue(
            labels.multiSelectStatus(enabled: true)
                .hasSuffix("status_multi_select_on")
        )
        XCTAssertTrue(
            labels.multiSelectStatus(enabled: false)
                .hasSuffix("status_multi_select_off")
        )
    }

    func testResolveDegradesPerFieldToEnglish() {
        let labels = BuildStudioSaleAndStatusLabels.resolve {
            switch $0.rawValue {
            case "world_build_studio_blank_texture_name":
                return "  "
            case "inventory_properties_sale_copy":
                return $0.rawValue
            case "inventory_properties_sale_original":
                return "Original %1$@"
            default:
                return "OK " + $0.rawValue
            }
        }
        let english = BuildStudioSaleAndStatusLabels.english
        XCTAssertEqual(
            labels.blankTextureName, english.blankTextureName
        )
        XCTAssertEqual(labels.saleCopy, english.saleCopy)
        XCTAssertEqual(
            labels.saleOriginal, english.saleOriginal
        )
        XCTAssertEqual(
            labels.saleNone,
            "OK inventory_properties_sale_none"
        )
    }

    func testEnglishDefaultsMatchAndroid() {
        let english = BuildStudioSaleAndStatusLabels.english
        XCTAssertEqual(english.blankTextureName, "Blank Texture")
        XCTAssertEqual(english.multiSelectOff, "Multi-select off")
        XCTAssertEqual(
            english.saleLabel(for: .original), "Original"
        )
        XCTAssertEqual(english.saleLabel(for: .copy), "Copy")
    }
}

/// Session 1842: other-prim local-texture promotion
/// dispatch entries -- grouped per prim, target
/// excluded, missing current entry skipped (never
/// fabricated), appearance params preserved.
/// UNVERIFIED-ON-APPLE.
final class OtherPrimPromotionEntriesTests: XCTestCase {
    func testGroupsOtherPrimsAndSkipsUnknown() {
        let server = UUID()
        let other = UUID()
        func face(_ id: UUID, glow: Float) -> FaceAppearance {
            FaceAppearance(
                textureId: id, color: [1, 1, 1, 1],
                repeatU: 1, repeatV: 1, glow: glow,
                offsetU: 0, offsetV: 0, rotation: 0,
                fullbright: false, bump: 0, shiny: 0,
                hasMedia: false, texGen: 0
            )
        }
        let primB = TextureEntry(
            defaultFace: face(other, glow: 0),
            faces: [1: face(other, glow: 0.5),
                    3: face(other, glow: 0.25)]
        )
        let promotions = [
            LocalTextureFacePromotion(
                localId: 10, faceIndex: 0,
                serverAssetId: server
            ),
            LocalTextureFacePromotion(
                localId: 20, faceIndex: 1,
                serverAssetId: server
            ),
            LocalTextureFacePromotion(
                localId: 30, faceIndex: -1,
                serverAssetId: server
            ),
            LocalTextureFacePromotion(
                localId: 20, faceIndex: 3,
                serverAssetId: server
            ),
        ]
        let entries = BuildStudioWorkingState
            .otherPrimPromotionEntries(
                promotions: promotions,
                excludingLocalId: 10,
                currentEntry: { $0 == 20 ? primB : nil }
            )
        // Target 10 excluded, unknown 30 skipped, 20
        // grouped into one entry with both faces swapped
        // and their glow preserved; default untouched.
        XCTAssertEqual(entries.map(\.localId), [20])
        XCTAssertEqual(
            entries.first?.entry.face(1).textureId, server
        )
        XCTAssertEqual(
            entries.first?.entry.face(1).glow, 0.5
        )
        XCTAssertEqual(
            entries.first?.entry.face(3).textureId, server
        )
        XCTAssertEqual(
            entries.first?.entry.face(3).glow, 0.25
        )
        XCTAssertEqual(
            entries.first?.entry.defaultFace.textureId, other
        )
        // No provider at all: nothing fabricated.
        XCTAssertTrue(
            BuildStudioWorkingState
                .otherPrimPromotionEntries(
                    promotions: promotions,
                    excludingLocalId: 10,
                    currentEntry: { _ in nil }
                ).isEmpty
        )
    }
}

final class SceneTextureEntrySupplyTests: XCTestCase {
    func testSuppliedEntrySurvivesWireRoundTrip() {
        // The s1843 supply converts the base scene entry
        // field for field; this pins that such an entry
        // (explicit face with media/texgen/bump/shiny/
        // glow/fullbright set) survives the ObjectImage
        // encode -> parse round trip the promotion
        // dispatch relies on, untouched faces included.
        let defaultId = UUID()
        let faceId = UUID()
        func face(
            _ id: UUID, glow: Float, media: Bool
        ) -> FaceAppearance {
            FaceAppearance(
                textureId: id, color: [0.5, 0.25, 1, 1],
                repeatU: 2, repeatV: 3, glow: glow,
                offsetU: 0.1, offsetV: -0.2, rotation: 0.5,
                fullbright: media, bump: 7, shiny: 2,
                hasMedia: media, texGen: 1
            )
        }
        let entry = TextureEntry(
            defaultFace: face(defaultId, glow: 0, media: false),
            faces: [2: face(faceId, glow: 0.5, media: true)]
        )
        let parsed = TextureEntry.parse(entry.encode())
        XCTAssertEqual(parsed?.defaultFace.textureId, defaultId)
        XCTAssertEqual(parsed?.explicitFaces, [2])
        XCTAssertEqual(parsed?.face(2).textureId, faceId)
        XCTAssertEqual(parsed?.face(2).glow ?? -1, 0.5, accuracy: 0.01)
        XCTAssertEqual(parsed?.face(2).hasMedia, true)
        XCTAssertEqual(parsed?.face(2).texGen, 1)
        XCTAssertEqual(parsed?.face(2).bump, 7)
        XCTAssertEqual(parsed?.face(2).shiny, 2)
        XCTAssertEqual(parsed?.face(2).fullbright, true)
        XCTAssertEqual(parsed?.face(0).textureId, defaultId)
    }
}

final class PromotionDispatchSummaryTests: XCTestCase {
    private func promo(
        _ localId: Int64
    ) -> LocalTextureFacePromotion {
        LocalTextureFacePromotion(
            localId: localId, faceIndex: 0,
            serverAssetId: UUID()
        )
    }

    func testFullDispatchOnlyClaimsPromotion() {
        // Target + two other prims (one duplicated):
        // bound-other denominator is distinct prims.
        let all = [promo(10), promo(20), promo(20), promo(30)]
        XCTAssertEqual(
            BuildStudioWorkingState.boundOtherPrimCount(
                promotions: all, excludingLocalId: 10
            ), 2
        )
        XCTAssertTrue(
            BuildStudioWorkingState
                .promotionFullyDispatched(
                    promotions: all, targetLocalId: 10,
                    targetDispatched: true,
                    otherDispatchedCount: 2
                )
        )
        // One other prim skipped/failed: no full claim.
        XCTAssertFalse(
            BuildStudioWorkingState
                .promotionFullyDispatched(
                    promotions: all, targetLocalId: 10,
                    targetDispatched: true,
                    otherDispatchedCount: 1
                )
        )
        // Target failed, others went out: no full claim
        // (the c976-era gate claimed this case).
        XCTAssertFalse(
            BuildStudioWorkingState
                .promotionFullyDispatched(
                    promotions: all, targetLocalId: 10,
                    targetDispatched: false,
                    otherDispatchedCount: 2
                )
        )
        // Other-prim-only promotion can claim on its own;
        // nothing bound never claims.
        XCTAssertTrue(
            BuildStudioWorkingState
                .promotionFullyDispatched(
                    promotions: [promo(20)],
                    targetLocalId: 10,
                    targetDispatched: false,
                    otherDispatchedCount: 1
                )
        )
        XCTAssertFalse(
            BuildStudioWorkingState
                .promotionFullyDispatched(
                    promotions: [], targetLocalId: 10,
                    targetDispatched: true,
                    otherDispatchedCount: 0
                )
        )
    }
}

final class PromotionDispatchStatusTests: XCTestCase {
    private func promotion(
        _ localId: Int64
    ) -> LocalTextureFacePromotion {
        LocalTextureFacePromotion(
            localId: localId, faceIndex: 0,
            serverAssetId: UUID()
        )
    }

    func testPartialDispatchSurfacesShortfall() {
        XCTAssertEqual(
            BuildStudioWorkingState.promotionDispatchStatus(
                promotions: [], targetLocalId: 10,
                targetDispatched: true,
                otherDispatchedCount: 0
            ),
            .nothingBound
        )
        let full = BuildStudioWorkingState
            .promotionDispatchStatus(
                promotions: [promotion(10), promotion(11)],
                targetLocalId: 10,
                targetDispatched: true,
                otherDispatchedCount: 1
            )
        XCTAssertEqual(full, .fullyDispatched(bound: 2))
        XCTAssertTrue(full.shouldClaimPromoted)
        XCTAssertFalse(full.shouldSurfaceShortfall)
        XCTAssertNil(full.shortfallMessage)
        XCTAssertEqual(
            BuildStudioWorkingState.promotionDispatchStatus(
                promotions: [promotion(11), promotion(12)],
                targetLocalId: 10,
                targetDispatched: false,
                otherDispatchedCount: 2
            ),
            .fullyDispatched(bound: 2)
        )
        let partial = BuildStudioWorkingState
            .promotionDispatchStatus(
                promotions: [promotion(10), promotion(11)],
                targetLocalId: 10,
                targetDispatched: false,
                otherDispatchedCount: 1
            )
        XCTAssertEqual(
            partial,
            .partiallyDispatched(dispatched: 1, bound: 2)
        )
        XCTAssertFalse(partial.shouldClaimPromoted)
        XCTAssertTrue(partial.shouldSurfaceShortfall)
        XCTAssertEqual(
            partial.shortfallMessage,
            "Texture promoted on 1 of 2 prims; the rest "
                + "could not be updated."
        )
        let none = BuildStudioWorkingState
            .promotionDispatchStatus(
                promotions: [
                    promotion(10), promotion(11),
                    promotion(12)
                ],
                targetLocalId: 10,
                targetDispatched: false,
                otherDispatchedCount: 0
            )
        XCTAssertEqual(none, .noneDispatched(bound: 3))
        XCTAssertTrue(none.shouldSurfaceShortfall)
        XCTAssertEqual(
            BuildStudioWorkingState.promotionDispatchStatus(
                promotions: [promotion(11)],
                targetLocalId: 10,
                targetDispatched: false,
                otherDispatchedCount: 9
            ),
            .fullyDispatched(bound: 1)
        )
        XCTAssertEqual(
            BuildStudioWorkingState.promotionDispatchStatus(
                promotions: [promotion(11), promotion(12)],
                targetLocalId: 10,
                targetDispatched: false,
                otherDispatchedCount: -3
            ),
            .noneDispatched(bound: 2)
        )
    }
}

// Session 1990: material-swatch typed blocks + labels
// (Android 425aa110). UNVERIFIED-ON-APPLE.
final class SwatchApplyBlockReasonTests: XCTestCase {
    func testReasonKeysAndEnglishVerbatim() {
        XCTAssertEqual(
            SwatchApplyBlockReason.noChannelsSelected
                .englishFallback,
            "Select at least one material channel to apply"
        )
        XCTAssertEqual(
            SwatchApplyBlockReason.objectUuidUnavailable
                .englishFallback,
            "Object UUID unavailable"
        )
        XCTAssertNotEqual(
            SwatchApplyBlockReason.noChannelsSelected
                .localizationKey,
            SwatchApplyBlockReason.objectUuidUnavailable
                .localizationKey
        )
    }

    func testReasonMessageDegrades() {
        let reason = SwatchApplyBlockReason
            .noChannelsSelected
        XCTAssertEqual(
            reason.message { _, _ in "Kanal waehlen" },
            "Kanal waehlen"
        )
        for bad in ["", "  ", reason.localizationKey,
                    "100% Kanal"] {
            XCTAssertEqual(
                reason.message { _, _ in bad },
                reason.englishFallback
            )
        }
    }

    func testStoredAndDisplayLabels() {
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.storedLabel("  "),
            ""
        )
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.storedLabel(
                " Metal "
            ),
            "Metal"
        )
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.displayLabel(
                label: "Metal", sourceFaceIndex: 3
            ) { _, _ in "Flaeche {face}" },
            "Metal"
        )
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.displayLabel(
                label: "", sourceFaceIndex: 3
            ) { _, _ in "Flaeche {face}" },
            "Flaeche 3"
        )
        // Nil/negative source face coerces to 0; a
        // template without {face} degrades to English.
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.displayLabel(
                label: " ", sourceFaceIndex: nil
            ) { _, _ in "Flaeche" },
            "Face 0"
        )
        XCTAssertEqual(
            MaterialSwatchLabelPolicy.displayLabel(
                label: "", sourceFaceIndex: -2
            ) { _, fallback in fallback },
            "Face 0"
        )
    }

    func testBlockedPrecedence() {
        let localize: (String, String) -> String = {
            _, fallback in fallback
        }
        XCTAssertEqual(
            SwatchApplyBlockedPolicy.message(
                missingCapabilities: ["ModifyMaterial"],
                reason: .noChannelsSelected,
                errorMessage: "boom",
                localize: localize
            ),
            "Region does not support required "
                + "capabilities: ModifyMaterial"
        )
        XCTAssertEqual(
            SwatchApplyBlockedPolicy.message(
                missingCapabilities: [],
                reason: .objectUuidUnavailable,
                errorMessage: "boom",
                localize: localize
            ),
            "Object UUID unavailable"
        )
        XCTAssertEqual(
            SwatchApplyBlockedPolicy.message(
                missingCapabilities: [], reason: nil,
                errorMessage: "boom",
                localize: localize
            ),
            "boom"
        )
        XCTAssertEqual(
            SwatchApplyBlockedPolicy.message(
                missingCapabilities: [], reason: nil,
                errorMessage: "  ",
                localize: localize
            ),
            "Failed to apply material swatch"
        )
    }
}
