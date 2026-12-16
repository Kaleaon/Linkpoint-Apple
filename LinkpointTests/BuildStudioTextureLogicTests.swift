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
        let entry = TextureEntry(
            defaultTexture: TextureEntryFace(
                textureId: defaultTex,
                rgba: 0xFF80_4020,
                repeatU: 2.0,
                repeatV: 1.5,
                offsetU: 0.25,
                offsetV: -0.25,
                rotation: 0.5,
                material: 0x05,
                media: 0x01,
                glow: 0.2
            ),
            faceTextures: [
                2: TextureEntryFace(
                    textureId: face2Tex,
                    rgba: 0xFFFF_FFFF,
                    repeatU: 3.0,
                    repeatV: 3.0,
                    offsetU: 0.0,
                    offsetV: 0.0,
                    rotation: 0.0,
                    material: 0x20,
                    media: 0x00,
                    glow: 0.4
                ),
            ]
        )

        let bytes = entry.encode()
        XCTAssertFalse(bytes.isEmpty)

        let parsed = TextureEntry.parse(bytes)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.defaultTexture.textureId, defaultTex)
        XCTAssertEqual(parsed?.defaultTexture.rgba, 0xFF80_4020)
        XCTAssertEqual(parsed?.defaultTexture.repeatU ?? 0, 2.0, accuracy: 1e-4)
        XCTAssertEqual(parsed?.defaultTexture.repeatV ?? 0, 1.5, accuracy: 1e-4)
        XCTAssertEqual(parsed?.defaultTexture.offsetU ?? 0, 0.25, accuracy: 1e-3)
        XCTAssertEqual(parsed?.defaultTexture.offsetV ?? 0, -0.25, accuracy: 1e-3)
        XCTAssertEqual(parsed?.defaultTexture.rotation ?? 0, 0.5, accuracy: 1e-2)
        XCTAssertEqual(parsed?.defaultTexture.glow ?? 0, 0.2, accuracy: 1e-2)
        XCTAssertEqual(parsed?.faceTextures[2]?.textureId, face2Tex)
        XCTAssertEqual(parsed?.faceTextures[2]?.repeatU ?? 0, 3.0, accuracy: 1e-4)
        XCTAssertEqual(parsed?.faceTextures[2]?.material, 0x20)
        XCTAssertEqual(parsed?.faceTextures[2]?.glow ?? 0, 0.4, accuracy: 1e-2)
    }

    func testBuildPbrOverrideGltfJsonEmitsValidMaterialJson() throws {
        let baseMaterialId = UUID()
        let albedoId = UUID()
        let normalId = UUID()
        let state = BuildStudioPbrEditorState(
            baseMaterialId: baseMaterialId,
            baseColorTextureId: albedoId,
            normalTextureId: normalId,
            baseColorR: 0.8,
            baseColorG: 0.6,
            baseColorB: 0.4,
            alphaFactor: 0.9,
            metallicFactor: 0.75,
            roughnessFactor: 0.3,
            emissiveR: 0.1,
            emissiveG: 0.2,
            emissiveB: 0.3,
            alphaMode: .mask,
            alphaCutoff: 0.45,
            doubleSided: true
        )

        let jsonString = BuildStudioTextureLogic.buildPbrOverrideGltfJson(from: state)
        let data = try XCTUnwrap(jsonString.data(using: .utf8))
        let root = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let materials = try XCTUnwrap(root["materials"] as? [[String: Any]])
        XCTAssertEqual(materials.count, 1)
        let material = materials[0]
        XCTAssertEqual(material["alphaMode"] as? String, "MASK")
        XCTAssertEqual(material["doubleSided"] as? Bool, true)

        let images = try XCTUnwrap(root["images"] as? [[String: Any]])
        let uris = Set(images.compactMap { $0["uri"] as? String })
        XCTAssertTrue(uris.contains(albedoId.uuidString.lowercased()))
        XCTAssertTrue(uris.contains(normalId.uuidString.lowercased()))
    }
}
