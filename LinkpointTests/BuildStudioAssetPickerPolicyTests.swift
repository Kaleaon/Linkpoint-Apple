// XCTest goldens for BuildStudioAssetPickerPolicy.swift
// (mirror cycle 475, iOS; Android PR #306 merge 4fba852f).
// Behaviour tests only — no source-string assertions.
// UNVERIFIED-ON-APPLE: no Xcode/swift on the Linux VM.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BuildStudioAssetPickerPolicyTests: XCTestCase {
    private typealias Policy = BuildStudioAssetPickerPolicy

    func testResolvedFaceCountMatchesPrimSculptAndMesh() {
        XCTAssertEqual(Policy.resolvedFaceCount(primFaceCount: 6), 6)
        XCTAssertEqual(Policy.resolvedFaceCount(primFaceCount: 3), 3)
        XCTAssertEqual(Policy.resolvedFaceCount(primFaceCount: 1), 1)
        XCTAssertEqual(Policy.resolvedFaceCount(sculptKind: .sculpt), 1)
        XCTAssertEqual(Policy.resolvedFaceCount(sculptKind: .mesh), 8)
        XCTAssertEqual(
            Policy.resolvedFaceCount(meshFaceCount: 4, sculptKind: .mesh), 4
        )
        XCTAssertEqual(
            Policy.resolvedFaceCount(
                sculptKind: .mesh, materialIdCount: 2, explicitFaces: [5]
            ), 6
        )
        XCTAssertEqual(Policy.resolvedFaceCount(primFaceCount: 0), 1)
    }

    func testTargetFacesRespectFaceCountAndClamp() {
        XCTAssertEqual(Policy.resolveTargetFaces(faceIndex: -1, faceCount: 6),
                       [0, 1, 2, 3, 4, 5])
        XCTAssertEqual(Policy.resolveTargetFaces(faceIndex: -1, faceCount: 3),
                       [0, 1, 2])
        XCTAssertEqual(Policy.resolveTargetFaces(faceIndex: -1, faceCount: 1), [0])
        XCTAssertEqual(Policy.resolveTargetFaces(faceIndex: 7, faceCount: 6), [5])
        XCTAssertEqual(Policy.formatTargetFaceLabel(faceIndex: -1, faceCount: 6),
                       "All Faces (6 faces)")
        XCTAssertEqual(Policy.formatTargetFaceLabel(faceIndex: -1, faceCount: 1),
                       "All Faces (1 face)")
        XCTAssertEqual(Policy.formatTargetFaceLabel(faceIndex: 3, faceCount: 6),
                       "Face F3")
        XCTAssertEqual(Policy.formatTargetFaceLabel(faceIndex: -1), "All Faces")
    }

    func testInspectionFacePrefersFirstAssignedMaterial() {
        let assigned = UUID()
        let ids = [Policy.nilUuid, Policy.nilUuid, assigned]
        XCTAssertEqual(
            Policy.resolveInspectionFaceIndex(
                faceIndex: -1, materialIds: ids, faceCount: 6
            ), 2
        )
        XCTAssertEqual(
            Policy.resolveInspectionFaceIndex(
                faceIndex: -1, materialIds: ids, faceCount: 2
            ), 0
        )
        XCTAssertEqual(
            Policy.resolveInspectionFaceIndex(
                faceIndex: 9, materialIds: ids, faceCount: 6
            ), 5
        )
    }

    func testParseRequiredUuidStrict() {
        let id = UUID()
        XCTAssertEqual(Policy.parseRequiredUuid(" \(id.uuidString) "), id)
        XCTAssertNil(Policy.parseRequiredUuid(""))
        XCTAssertNil(Policy.parseRequiredUuid("not-a-uuid"))
        XCTAssertNil(Policy.parseRequiredUuid("1-2-3-4-5"))
    }

    func testTransactionalRollbackRestoresPreviousState() {
        XCTAssertEqual(
            Policy.resolvePbrCommitOutcome(
                previousState: 0.25, nextState: 0.90, succeeded: true
            ), 0.90
        )
        XCTAssertEqual(
            Policy.resolvePbrCommitOutcome(
                previousState: 0.25, nextState: 0.90, succeeded: false
            ), 0.25
        )
        XCTAssertFalse(BuildStudioStatus(message: "ok").isError)
        XCTAssertTrue(BuildStudioStatus(message: "bad", isError: true).isError)
    }

    func testBatchDecisionSingleFlushAndGuards() {
        XCTAssertEqual(
            Policy.batchDecision(inFlight: false, sides: [0, 1, 2, 3, 4, 5],
                                 queuedCount: 6),
            .flushOnce(validSides: [0, 1, 2, 3, 4, 5])
        )
        XCTAssertEqual(
            Policy.batchDecision(inFlight: false, sides: [], queuedCount: 0),
            .noValidSides
        )
        XCTAssertEqual(
            Policy.batchDecision(inFlight: false, sides: [-1, -2], queuedCount: 0),
            .noValidSides
        )
        XCTAssertEqual(
            Policy.batchDecision(inFlight: true, sides: [0], queuedCount: 1),
            .blockedInFlight
        )
        XCTAssertEqual(Policy.validBatchSides([2, 0, 2, -1, 0]), [2, 0])
        // Partial queue must not flush (Android queuedAny defect).
        XCTAssertEqual(
            Policy.batchDecision(inFlight: false, sides: [0, 1, 2],
                                 queuedCount: 2),
            .queueIncomplete(validSides: [0, 1, 2], queuedCount: 2)
        )
    }

    func testPickerFiltersByTypeUnwrapsLinksSearchesAndNames() {
        let root = UUID()
        let textures = UUID()
        let materials = UUID()
        let favorites = UUID()
        let texAsset = UUID()
        let matAsset = UUID()
        let matItemId = UUID()
        let folders = [
            root: InventoryFolderInfo(
                id: root, parentId: nil, name: "My Inventory",
                typeDefault: -1, version: 1
            ),
            textures: InventoryFolderInfo(
                id: textures, parentId: root, name: "Textures",
                typeDefault: Policy.assetTexture, version: 1
            ),
            materials: InventoryFolderInfo(
                id: materials, parentId: root, name: "Materials",
                typeDefault: Policy.assetMaterial, version: 1
            ),
            favorites: InventoryFolderInfo(
                id: favorites, parentId: materials, name: "Favorites",
                typeDefault: -1, version: 1
            ),
        ]
        let texItem = InventoryItemInfo(
            id: UUID(), parentId: textures, name: "Copper Albedo",
            assetType: Policy.assetTexture, description: "warm",
            assetId: texAsset
        )
        let matItem = InventoryItemInfo(
            id: matItemId, parentId: materials, name: "Brushed Copper PBR",
            assetType: Policy.assetMaterial, description: "copper",
            assetId: matAsset
        )
        let linkItem = InventoryItemInfo(
            id: UUID(), parentId: favorites, name: "Copper Link",
            assetType: Policy.assetLink, description: "",
            assetId: matItemId
        )
        let snapshot = InventorySnapshot(
            rootId: root, folders: folders,
            items: [textures: [texItem], materials: [matItem],
                    favorites: [linkItem]],
            loaded: [root, textures, materials, favorites]
        )

        XCTAssertEqual(
            Policy.defaultFolderId(in: snapshot, assetType: Policy.assetTexture),
            textures
        )
        XCTAssertEqual(
            Policy.defaultFolderId(in: snapshot, assetType: Policy.assetMaterial),
            materials
        )
        XCTAssertEqual(
            Policy.defaultFolderId(in: snapshot, assetType: 7), root
        )

        let texEntries = Policy.filterPickerEntries(
            in: snapshot, currentFolderId: textures,
            assetType: Policy.assetTexture, query: ""
        )
        XCTAssertFalse(texEntries.isGlobalSearch)
        XCTAssertEqual(texEntries.items, [texItem])

        let matEntries = Policy.filterPickerEntries(
            in: snapshot, currentFolderId: materials,
            assetType: Policy.assetMaterial, query: ""
        )
        XCTAssertEqual(matEntries.folders.map(\.id), [favorites])
        XCTAssertEqual(matEntries.items, [matItem])

        let linkEntries = Policy.filterPickerEntries(
            in: snapshot, currentFolderId: favorites,
            assetType: Policy.assetMaterial, query: ""
        )
        XCTAssertEqual(linkEntries.items, [linkItem])
        XCTAssertEqual(
            Policy.resolvePickerAssetId(in: snapshot, item: linkItem), matAsset
        )

        let search = Policy.filterPickerEntries(
            in: snapshot, currentFolderId: root,
            assetType: Policy.assetMaterial, query: "copper"
        )
        XCTAssertTrue(search.isGlobalSearch)
        XCTAssertEqual(search.items.count, 2)

        XCTAssertEqual(
            Policy.resolveAssetDisplayName(in: snapshot, assetId: texAsset),
            "Copper Albedo"
        )
        XCTAssertEqual(
            Policy.resolveAssetDisplayName(in: snapshot, assetId: matAsset),
            "Brushed Copper PBR"
        )
        XCTAssertEqual(
            Policy.resolveAssetDisplayName(
                in: snapshot, assetId: TextureEntry.blankId
            ),
            "Blank Texture"
        )
        XCTAssertNil(
            Policy.resolveAssetDisplayName(in: snapshot, assetId: Policy.nilUuid)
        )
        XCTAssertEqual(
            Policy.breadcrumbPath(in: snapshot, folderId: favorites).map(\.name),
            ["My Inventory", "Materials", "Favorites"]
        )
    }

    func testPickerSupportsAnimationAndNotecardConstantsLabelsAndDefaultFolders() {
        let root = UUID()
        let animations = UUID()
        let notecards = UUID()
        let folders = [
            root: InventoryFolderInfo(
                id: root, parentId: nil, name: "My Inventory",
                typeDefault: -1, version: 1
            ),
            animations: InventoryFolderInfo(
                id: animations, parentId: root, name: "Animations",
                typeDefault: InventoryAssetPickerLogic.assetAnimation, version: 1
            ),
            notecards: InventoryFolderInfo(
                id: notecards, parentId: root, name: "Notecards",
                typeDefault: InventoryAssetPickerLogic.assetNotecard, version: 1
            ),
        ]
        let snapshot = InventorySnapshot(
            rootId: root,
            folders: folders,
            items: [:],
            loaded: [root, animations, notecards]
        )

        XCTAssertEqual(InventoryAssetPickerLogic.assetNotecard, 7)
        XCTAssertEqual(InventoryAssetPickerLogic.assetAnimation, 20)
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: 7), "Notecard")
        XCTAssertEqual(InventoryAssetPickerLogic.assetTypeLabel(for: 20), "Animation")
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(
                in: snapshot,
                filterMode: .assetType(InventoryAssetPickerLogic.assetAnimation)
            ),
            animations
        )
        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(
                in: snapshot,
                filterMode: .assetType(InventoryAssetPickerLogic.assetNotecard)
            ),
            notecards
        )
    }

    func testPickerNotecardAttachmentFilterModeEnforcesUnrestrictedNextOwnerPermissions() {
        let root = UUID()
        let folder = UUID()
        let fullPermLandmark = InventoryItemInfo(
            id: UUID(),
            parentId: folder,
            name: "Store Landmark",
            assetType: 3,
            description: "Main store",
            assetId: UUID(),
            baseMask: InventoryPermissions.permAll,
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCMT
        )
        let restrictedNextOwnerObject = InventoryItemInfo(
            id: UUID(),
            parentId: folder,
            name: "No-Mod Gift",
            assetType: 6,
            description: "Cannot embed",
            assetId: UUID(),
            baseMask: InventoryPermissions.permAll,
            ownerMask: InventoryPermissions.permAll,
            nextOwnerMask: InventoryPermissions.permCopy | InventoryPermissions.permTransfer
        )
        let snapshot = InventorySnapshot(
            rootId: root,
            folders: [
                root: InventoryFolderInfo(id: root, parentId: nil, name: "My Inventory", typeDefault: -1, version: 1),
                folder: InventoryFolderInfo(id: folder, parentId: root, name: "Events", typeDefault: -1, version: 1),
            ],
            items: [folder: [fullPermLandmark, restrictedNextOwnerObject]],
            loaded: [root, folder]
        )

        XCTAssertEqual(
            InventoryAssetPickerLogic.defaultFolderId(in: snapshot, filterMode: .notecardAttachment),
            root
        )
        let folderEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: folder,
            filterMode: .notecardAttachment,
            query: ""
        )
        XCTAssertEqual(folderEntries.items.map(\.id), [fullPermLandmark.id])

        let searchEntries = InventoryAssetPickerLogic.filterEntries(
            in: snapshot,
            currentFolderId: root,
            filterMode: .notecardAttachment,
            query: "store"
        )
        XCTAssertEqual(searchEntries.items.map(\.id), [fullPermLandmark.id])
    }

    // Mirror cycle 1015: async offline resolver peek /
    // collect / claim (Android 3735bf31 vectors verbatim).
    // Session 1906 (Android 890fdbc): default-avatar
    // joins the BuildStudio sentinel set.
    func testMirror1015AsyncResolverSkipsSentinels() {
        let bom = UUID(
            uuidString: "ae2de45c-d252-50b8-5c6e-19f39ce79317")!
        let invisible = UUID(
            uuidString: "38b86f85-2575-52a9-a531-23108d8da837")!
        let real = UUID()
        var consulted: [UUID] = []
        let project: (UUID) -> String? = { id in
            consulted.append(id)
            return id == bom || id == invisible
                || id == AvatarTextureSlots.imgDefaultAvatar
                ? "bundled" : nil
        }
        XCTAssertNil(Policy.peekBaseMaterial(
            bom, project: project, resolved: [bom: "cached"]))
        XCTAssertNil(Policy.peekBaseMaterial(
            invisible, project: project,
            resolved: [invisible: "cached"]))
        XCTAssertNil(Policy.peekBaseMaterial(
            TextureEntry.blankId, project: project,
            resolved: [TextureEntry.blankId: "cached"]))
        XCTAssertTrue(consulted.isEmpty)
        XCTAssertNil(Policy.peekBaseMaterial(
            AvatarTextureSlots.imgDefaultAvatar,
            project: project,
            resolved: [AvatarTextureSlots.imgDefaultAvatar: "cached"]))
        XCTAssertTrue(consulted.isEmpty)
        XCTAssertNil(Policy.peekMesh(bom, resolved: [bom: 1]))
        XCTAssertNil(Policy.peekSculpt(
            invisible, resolved: [invisible: 1]))
        XCTAssertNil(Policy.peekMesh(
            AvatarTextureSlots.imgDefaultAvatar,
            resolved: [AvatarTextureSlots.imgDefaultAvatar: 1]))
        XCTAssertNil(Policy.peekSculpt(
            AvatarTextureSlots.imgDefaultAvatar,
            resolved: [AvatarTextureSlots.imgDefaultAvatar: 1]))
        // Blank is material-only refusal: mesh/sculpt kept.
        XCTAssertEqual(
            Policy.peekMesh(
                TextureEntry.blankId,
                resolved: [TextureEntry.blankId: 7]), 7)
        XCTAssertEqual(
            Policy.peekBaseMaterial(
                real, project: { _ in "bundled" },
                resolved: [real: "cached"]), "bundled")
        XCTAssertEqual(
            Policy.peekBaseMaterial(
                real, project: { _ in nil },
                resolved: [real: "cached"]), "cached")

        let objects = [
            Policy.AsyncResolverObject(
                materialIds: [
                    bom, invisible,
                    AvatarTextureSlots.imgDefaultAvatar, real, real,
                ],
                sculptKind: .mesh, sculptAssetId: bom),
            Policy.AsyncResolverObject(
                sculptKind: .sculpt, sculptAssetId: invisible),
            Policy.AsyncResolverObject(
                sculptKind: .mesh,
                sculptAssetId: AvatarTextureSlots.imgDefaultAvatar),
            Policy.AsyncResolverObject(
                sculptKind: .sculpt,
                sculptAssetId: AvatarTextureSlots.imgDefaultAvatar),
            Policy.AsyncResolverObject(
                isAvatar: true, materialIds: [UUID()]),
            Policy.AsyncResolverObject(
                isPrim: false, materialIds: [UUID()]),
        ]
        var state = Policy.AsyncResolverState()
        let pending = Policy.claimPendingAsyncAssets(
            objects: objects, state: &state)
        XCTAssertEqual(pending?.materialIds, [real])
        XCTAssertEqual(pending?.meshIds, [])
        XCTAssertEqual(pending?.sculptIds, [])
        // Claimed ids are attempted: no double-queue.
        XCTAssertNil(Policy.claimPendingAsyncAssets(
            objects: objects, state: &state))
        // No persistent negative caching.
        state.clearMisses()
        XCTAssertEqual(
            Policy.collectPendingAsyncAssets(
                objects: objects, state: state).materialIds,
            [real])
        state.resolvedMaterialIds.insert(real)
        XCTAssertTrue(Policy.collectPendingAsyncAssets(
            objects: objects, state: state).isEmpty)
        state.clearAll()
        XCTAssertTrue(state.resolvedMaterialIds.isEmpty)
    }

    func testMirror1015AsyncResolverProjectAndKindRouting() {
        let bundled = UUID()
        let mesh = UUID()
        let sculpt = UUID()
        let objects = [
            Policy.AsyncResolverObject(
                materialIds: [bundled],
                sculptKind: .mesh, sculptAssetId: mesh),
            Policy.AsyncResolverObject(
                sculptKind: .sculpt, sculptAssetId: sculpt),
            Policy.AsyncResolverObject(
                sculptKind: .none, sculptAssetId: UUID()),
        ]
        let pending = Policy.collectPendingAsyncAssets(
            objects: objects,
            state: Policy.AsyncResolverState(),
            projectMaterialAvailable: { $0 == bundled })
        XCTAssertEqual(pending.materialIds, [])
        XCTAssertEqual(pending.meshIds, [mesh])
        XCTAssertEqual(pending.sculptIds, [sculpt])
        XCTAssertFalse(Policy.ResolvedAssetsSummary().anyResolved)
        XCTAssertTrue(Policy.ResolvedAssetsSummary(
            meshesResolved: 1).anyResolved)
    }

    // Session 1892: Android 6fcd3031 refuses BoM sentinel
    // asset ids in inventory texture pickers (picker
    // resolve, picker entries, display name); blank and
    // real ids are kept.
    func testBoMSentinelTextureRefusedInPickerAndDisplayName() {
        let root = UUID()
        let textures = UUID()
        let folders = [
            root: InventoryFolderInfo(
                id: root, parentId: nil, name: "My Inventory",
                typeDefault: -1, version: 1
            ),
            textures: InventoryFolderInfo(
                id: textures, parentId: root, name: "Textures",
                typeDefault: Policy.assetTexture, version: 1
            ),
        ]
        let realAsset = UUID()
        let bomItem = InventoryItemInfo(
            id: UUID(), parentId: textures,
            name: "BoM Sentinel Texture",
            assetType: Policy.assetTexture, description: "",
            assetId: AvatarTextureSlots.bomHead
        )
        let blankItem = InventoryItemInfo(
            id: UUID(), parentId: textures, name: "Blank One",
            assetType: Policy.assetTexture, description: "",
            assetId: TextureEntry.blankId
        )
        let realItem = InventoryItemInfo(
            id: UUID(), parentId: textures, name: "Real One",
            assetType: Policy.assetTexture, description: "",
            assetId: realAsset
        )
        let snapshot = InventorySnapshot(
            rootId: root, folders: folders,
            items: [textures: [bomItem, blankItem, realItem]],
            loaded: [root, textures]
        )
        XCTAssertNil(
            Policy.resolvePickerAssetId(in: snapshot, item: bomItem)
        )
        XCTAssertEqual(
            Policy.resolvePickerAssetId(in: snapshot, item: blankItem),
            TextureEntry.blankId
        )
        XCTAssertEqual(
            Policy.resolvePickerAssetId(in: snapshot, item: realItem),
            realAsset
        )
        let entries = Policy.filterPickerEntries(
            in: snapshot, currentFolderId: textures,
            assetType: Policy.assetTexture, query: ""
        )
        XCTAssertEqual(entries.items, [blankItem, realItem])
        XCTAssertNil(
            Policy.resolveAssetDisplayName(
                in: snapshot, assetId: AvatarTextureSlots.bomHead)
        )
        XCTAssertEqual(
            Policy.resolveAssetDisplayName(
                in: snapshot, assetId: TextureEntry.blankId),
            "Blank Texture"
        )
    }

    // Mirror cycle 1018: Android efdff931 masks BoM
    // sentinel ids in direct texture-id entry; the iOS
    // required-UUID entry (Legacy Texture / Base Material)
    // refuses nil and BoM like a malformed id, while the
    // blank texture id stays a real, applicable asset.
    func testParseRequiredUuidRefusesNilAndBoMSentinel() {
        XCTAssertNil(
            Policy.parseRequiredUuid(Policy.nilUuid.uuidString)
        )
        XCTAssertNil(
            Policy.parseRequiredUuid(
                AvatarTextureSlots.bomHead.uuidString)
        )
        XCTAssertEqual(
            Policy.parseRequiredUuid(TextureEntry.blankId.uuidString),
            TextureEntry.blankId
        )
    }
}
