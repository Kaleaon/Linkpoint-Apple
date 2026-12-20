// Linkpoint for iOS — Unit tests for Build Studio prim verbs, parameter clamping,
// permissions, gizmo throttle/rollback, 3D gizmo geometry/math, and multi-selection.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import simd
import XCTest

final class BuildStudioPrimAndGizmoTests: XCTestCase {
    // MARK: - Prim Creation Presets

    func testAllSixteenPrimCreationPresetsAreUniqueAndValid() {
        let presets = PrimCreationPreset.allCases
        XCTAssertEqual(presets.count, 16)
        let uniqueIds = Set(presets.map(\.rawValue))
        XCTAssertEqual(uniqueIds.count, 16)
        for preset in presets {
            XCTAssertFalse(preset.label.isEmpty)
            XCTAssertFalse(preset.systemImage.isEmpty)
            XCTAssertTrue([9, 95, 111].contains(preset.pcode))
            XCTAssertGreaterThanOrEqual(preset.defaultScale.x, BuildStudioObjectTransform.minScaleMeters)
            XCTAssertGreaterThanOrEqual(preset.defaultScale.y, BuildStudioObjectTransform.minScaleMeters)
            XCTAssertGreaterThanOrEqual(preset.defaultScale.z, BuildStudioObjectTransform.minScaleMeters)
        }
    }

    // MARK: - Transform Clamping & Quaternion Packing

    func testObjectTransformClampsRegionBoundsAndScale() {
        let transform = BuildStudioObjectTransform(
            position: SIMD3<Float>(-10, 500, 9999),
            rotationDegrees: SIMD3<Float>(450, -90, 725),
            scale: SIMD3<Float>(0.0001, 100, -5)
        )
        XCTAssertEqual(transform.position.x, 0, accuracy: 0.0001)
        XCTAssertEqual(transform.position.y, 256, accuracy: 0.0001)
        XCTAssertEqual(transform.position.z, 4096, accuracy: 0.0001)
        XCTAssertEqual(transform.scale.x, 0.01, accuracy: 0.0001)
        XCTAssertEqual(transform.scale.y, 64, accuracy: 0.0001)
        XCTAssertEqual(transform.scale.z, 0.01, accuracy: 0.0001)

        let packed = transform.packedQuaternionXYZ
        let lenSq = packed.x * packed.x + packed.y * packed.y + packed.z * packed.z
        XCTAssertLessThanOrEqual(lenSq, 1.0001)
    }

    func testObjectTransformQuaternionRoundTrip() {
        let original = BuildStudioObjectTransform(
            position: SIMD3<Float>(128, 130, 25),
            rotationDegrees: SIMD3<Float>(15, 30, 45),
            scale: SIMD3<Float>(1, 2, 3)
        )
        let reconstructed = BuildStudioObjectTransform(
            position: original.position,
            rotation: original.quaternion,
            scale: original.scale
        )
        XCTAssertEqual(reconstructed.rotationDegrees.x, original.rotationDegrees.x, accuracy: 0.5)
        XCTAssertEqual(reconstructed.rotationDegrees.y, original.rotationDegrees.y, accuracy: 0.5)
        XCTAssertEqual(reconstructed.rotationDegrees.z, original.rotationDegrees.z, accuracy: 0.5)
    }

    // MARK: - Prim Shape Clamping & Wire Fields

    func testPrimShapeDraftClampsAndEncodesWireFields() {
        let draft = BuildStudioPrimShapeDraft(
            pathCurve: 16,
            profileCurve: 1,
            pathBegin: 0.9,
            pathEnd: 0.5,
            profileHollow: 1.5,
            twistBeginDegrees: -500,
            twistEndDegrees: 500,
            taperX: 2.0,
            taperY: -2.0,
            shearX: 1.0,
            shearY: -1.0,
            revolutions: 10.0,
            skew: 2.0
        )
        let clamped = draft.clamped()
        XCTAssertLessThan(clamped.pathBegin, clamped.pathEnd)
        XCTAssertEqual(clamped.profileHollow, 0.95, accuracy: 0.0001)
        XCTAssertEqual(clamped.twistBeginDegrees, -180, accuracy: 0.0001)
        XCTAssertEqual(clamped.twistEndDegrees, 180, accuracy: 0.0001)
        XCTAssertEqual(clamped.taperX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.taperY, -1.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.shearX, 0.5, accuracy: 0.0001)
        XCTAssertEqual(clamped.shearY, -0.5, accuracy: 0.0001)
        XCTAssertEqual(clamped.revolutions, 4.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.skew, 0.95, accuracy: 0.0001)

        let wire = clamped.wireFields
        XCTAssertEqual(wire.pathCurve, 16)
        XCTAssertEqual(wire.profileCurve, 1)
        XCTAssertGreaterThan(wire.pathBegin, 0)
        XCTAssertGreaterThan(wire.profileHollow, 0)
    }

    // MARK: - Object Flags & Permissions

    func testObjectFlagsDefaultsAndValues() {
        let flags = BuildStudioObjectFlags(
            locked: true,
            physical: true,
            temporary: true,
            phantom: true,
            castsShadows: true
        )
        XCTAssertTrue(flags.locked)
        XCTAssertTrue(flags.physical)
        XCTAssertTrue(flags.temporary)
        XCTAssertTrue(flags.phantom)
        XCTAssertTrue(flags.castsShadows)
        let defaults = BuildStudioObjectFlags()
        XCTAssertFalse(defaults.locked)
        XCTAssertFalse(defaults.physical)
        XCTAssertFalse(defaults.temporary)
        XCTAssertFalse(defaults.phantom)
    }

    func testBuildStudioPermissionsDenials() {
        var perms = BuildStudioPermissions(
            parcelAllowsBuild: false,
            canModify: false,
            canCopy: false,
            canTransfer: false,
            isLocked: true,
            isOwner: false
        )
        XCTAssertNotNil(perms.createDenialStatus())
        XCTAssertNotNil(perms.modifyDenialStatus())
        XCTAssertNotNil(perms.copyDenialStatus())
        XCTAssertNotNil(perms.takeDenialStatus(action: .take))
        XCTAssertNotNil(perms.takeDenialStatus(action: .takeCopy))

        perms.parcelAllowsBuild = true
        perms.isLocked = false
        perms.canModify = true
        perms.canCopy = true
        perms.isOwner = true
        XCTAssertNil(perms.createDenialStatus())
        XCTAssertNil(perms.modifyDenialStatus())
        XCTAssertNil(perms.copyDenialStatus())
        XCTAssertNil(perms.takeDenialStatus(action: .take))
        XCTAssertNil(perms.takeDenialStatus(action: .takeCopy))
    }

    // MARK: - Gizmo Throttle & Rollback Policy

    func testGizmoThrottleCadenceAndRollback() {
        var policy = BuildStudioGizmoThrottlePolicy(intervalMs: 75)
        let initial = BuildStudioObjectTransform(position: SIMD3<Float>(10, 10, 25))
        let moved = BuildStudioObjectTransform(position: SIMD3<Float>(12, 10, 25))

        policy.beginDrag(initialTransform: initial)
        XCTAssertTrue(policy.shouldDispatch(nowMs: 1000))
        XCTAssertFalse(policy.shouldDispatch(nowMs: 1050))
        XCTAssertTrue(policy.shouldDispatch(nowMs: 1075))
        XCTAssertTrue(policy.shouldDispatch(nowMs: 1080, force: true))

        // Simulator rejection rolls back to initial baseline
        let rolledBack = policy.resolveCommit(candidate: moved, accepted: false)
        XCTAssertEqual(rolledBack, initial)

        // Simulator acceptance updates baseline
        let accepted = policy.resolveCommit(candidate: moved, accepted: true)
        XCTAssertEqual(accepted, moved)
    }

    // MARK: - 3D Gizmo Geometry & Math

    func testGizmoGeometryBuilderProducesMeshesPerMode() {
        let eye = SIMD3<Float>(128, 120, 28)
        var state = WorldGizmoState(
            mode: .none,
            targetLocalId: 42,
            anchorPosition: SIMD3<Float>(128, 128, 25)
        )
        let empty = WorldGizmoGeometryBuilder.buildMesh(for: state, cameraEye: eye)
        XCTAssertTrue(empty.vertices.isEmpty)
        XCTAssertTrue(empty.indices.isEmpty)

        for mode in [WorldGizmoMode.move, .rotate, .scale] {
            state.mode = mode
            let mesh = WorldGizmoGeometryBuilder.buildMesh(for: state, cameraEye: eye)
            XCTAssertFalse(mesh.vertices.isEmpty, "Expected vertices for mode \(mode)")
            XCTAssertFalse(mesh.indices.isEmpty, "Expected indices for mode \(mode)")
            XCTAssertEqual(mesh.indices.count % 3, 0)
        }
    }

    func testGizmoMathSnapAndDragTransforms() {
        XCTAssertEqual(WorldGizmoMath.snapValue(1.37, step: 0.5), 1.5, accuracy: 0.0001)
        XCTAssertEqual(WorldGizmoMath.snapValue(22.0, step: 15.0), 15.0, accuracy: 0.0001)

        let base = BuildStudioObjectTransform(
            position: SIMD3<Float>(128, 128, 25),
            rotationDegrees: .zero,
            scale: SIMD3<Float>(1, 1, 1)
        )
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(128, 120, 25),
            center: SIMD3<Float>(128, 128, 25),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let viewport = SIMD2<Float>(800, 600)
        let snap = WorldGizmoSnapConfig(enabled: true, gridStepMeters: 0.5, angleStepDegrees: 15, scaleStepMeters: 0.25)

        let moved = WorldGizmoMath.computeDragTransform(
            mode: .move,
            axis: .x,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(520, 300),
            viewportSize: viewport,
            pose: pose,
            initialTransform: base,
            snap: snap
        )
        XCTAssertGreaterThan(moved.position.x, base.position.x)
        XCTAssertEqual(moved.position.y, base.position.y, accuracy: 0.0001)
        XCTAssertEqual(moved.position.z, base.position.z, accuracy: 0.0001)

        let scaled = WorldGizmoMath.computeDragTransform(
            mode: .scale,
            axis: .z,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(400, 200),
            viewportSize: viewport,
            pose: pose,
            initialTransform: base,
            snap: snap
        )
        XCTAssertGreaterThan(scaled.scale.z, base.scale.z)
    }

    // MARK: - Multi-Selection & Edit Linked Policy

    func testWorldBuildSelectionState() {
        var selection = WorldBuildSelectionState()
        XCTAssertFalse(selection.canLink)
        XCTAssertFalse(selection.canUnlink)

        selection.selectSingle(100)
        XCTAssertEqual(selection.selectedLocalIds, [100])
        XCTAssertFalse(selection.canLink)
        XCTAssertTrue(selection.canUnlink)
        XCTAssertTrue(selection.canDuplicate)
        XCTAssertTrue(selection.canTake)

        selection.toggleSelection(200)
        XCTAssertEqual(selection.selectedLocalIds, [100, 200])
        XCTAssertTrue(selection.canLink)

        selection.editLinked = true
        XCTAssertFalse(selection.canLink)

        selection.toggleSelection(100)
        XCTAssertEqual(selection.selectedLocalIds, [200])
        XCTAssertEqual(selection.primaryLocalId, 200)
    }

    // MARK: - Store Prim Verb Wiring & Capabilities

    @MainActor
    func testCommerceInventoryStorePrimVerbsInvokeCallbacks() {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "test-grid", name: "Tester", agentId: UUID())
        var createdPreset: PrimCreationPreset?
        var updatedTransformId: Int64?
        var updatedShapeId: Int64?
        var updatedFlags: BuildStudioObjectFlags?
        var linkedIds: [Int64] = []
        var delinkedIds: [Int64] = []
        var duplicatedIds: [Int64] = []
        var deRezzedAction: BuildStudioDeRezAction?
        var resetScriptItem: UUID?
        var grabbedMoveId: Int64?

        store.onCreatePrim = { preset, _, _ in
            createdPreset = preset
            return true
        }
        store.onUpdateObjectTransform = { localId, _, _ in
            updatedTransformId = localId
            return true
        }
        store.onUpdateObjectShape = { localId, _ in
            updatedShapeId = localId
            return true
        }
        store.onUpdateObjectFlags = { _, flags in
            updatedFlags = flags
            return true
        }
        store.onLinkObjects = { ids in
            linkedIds = ids
            return true
        }
        store.onDelinkObjects = { ids in
            delinkedIds = ids
            return true
        }
        store.onDuplicateObjects = { ids, _ in
            duplicatedIds = ids
            return true
        }
        store.onDeRezObjects = { _, action, _ in
            deRezzedAction = action
            return true
        }
        store.onResetObjectScript = { _, itemId in
            resetScriptItem = itemId
            return true
        }
        store.onMoveGrabbedObject = { localId, _, _, _ in
            grabbedMoveId = localId
            return true
        }

        XCTAssertTrue(store.createPrim(preset: .torus, at: SIMD3<Float>(128, 128, 25)))
        XCTAssertEqual(createdPreset, .torus)

        XCTAssertTrue(store.updateObjectTransform(localId: 42, transform: BuildStudioObjectTransform()))
        XCTAssertEqual(updatedTransformId, 42)

        XCTAssertTrue(store.updateObjectShape(localId: 42, shape: BuildStudioPrimShapeDraft()))
        XCTAssertEqual(updatedShapeId, 42)

        XCTAssertTrue(store.updateObjectFlags(localId: 42, flags: BuildStudioObjectFlags(phantom: true)))
        XCTAssertEqual(updatedFlags, BuildStudioObjectFlags(phantom: true))

        XCTAssertTrue(store.linkObjects(localIds: [10, 20]))
        XCTAssertEqual(linkedIds, [10, 20])
        XCTAssertFalse(store.linkObjects(localIds: [10]))

        XCTAssertTrue(store.delinkObjects(localIds: [10]))
        XCTAssertEqual(delinkedIds, [10])

        XCTAssertTrue(store.duplicateObjects(localIds: [10, 20]))
        XCTAssertEqual(duplicatedIds, [10, 20])

        XCTAssertTrue(store.deRezObjects(localIds: [10], action: .takeCopy))
        XCTAssertEqual(deRezzedAction, .takeCopy)

        let scriptId = UUID()
        XCTAssertTrue(store.resetObjectScript(objectId: UUID(), itemId: scriptId))
        XCTAssertEqual(resetScriptItem, scriptId)

        XCTAssertTrue(store.moveGrabbedObject(localId: 77, offset: [1, 0, 0], position: [129, 128, 25]))
        XCTAssertEqual(grabbedMoveId, 77)
    }

    func testCapabilitiesSupportsPrimBuildVerbsFlag() {
        var caps = LinkpointBaseCapabilities()
        XCTAssertFalse(caps.supportsPrimBuildVerbs)
        caps.primCreate = true
        XCTAssertTrue(caps.supportsPrimBuildVerbs)
    }

    // MARK: - General Tab, Metadata Mapping, Validation & Legacy Face Tint

    func testBuildStudioTabIncludesGeneralTab() {
        XCTAssertTrue(BuildStudioTab.allCases.contains(.general))
        XCTAssertEqual(BuildStudioTab.general.label, "General")
        XCTAssertEqual(BuildStudioTab.general.systemImage, "info.circle")
        XCTAssertEqual(BuildStudioTab.general.accessibilityIdentifier, "build_tab_general")
    }

    func testObjectPropertiesMetadataCarriesGroupNextOwnerAndClickAction() {
        let objId = UUID()
        let ownerId = UUID()
        let groupId = UUID()
        let raw = RawObjectProperties(
            fullId: objId,
            name: "Merchant Display",
            descriptionText: "Display stand",
            ownerId: ownerId,
            groupId: groupId,
            saleType: 2,
            salePrice: 250,
            baseMask: BuildStudioPermissionMask.all,
            ownerMask: BuildStudioPermissionMask.modify | BuildStudioPermissionMask.copy | BuildStudioPermissionMask.transfer,
            groupMask: BuildStudioPermissionMask.groupShare,
            everyoneMask: BuildStudioPermissionMask.move,
            nextOwnerMask: BuildStudioPermissionMask.copy,
            clickAction: BuildStudioClickAction.buy.rawValue
        )

        let world = ObjectPropertiesMapper.worldMetadata(localId: 501, raw: raw)
        XCTAssertEqual(world.groupMask, BuildStudioPermissionMask.groupShare)
        XCTAssertEqual(world.nextOwnerMask, BuildStudioPermissionMask.copy)
        XCTAssertEqual(world.clickAction, BuildStudioClickAction.buy.rawValue)

        let snapshot = ObjectPropertiesMapper.snapshot(from: world)
        XCTAssertEqual(snapshot.groupMask, BuildStudioPermissionMask.groupShare)
        XCTAssertEqual(snapshot.nextOwnerMask, BuildStudioPermissionMask.copy)
        XCTAssertEqual(snapshot.clickAction, BuildStudioClickAction.buy.rawValue)

        let draft = BuildStudioGeneralDraft(from: world)
        XCTAssertEqual(draft.name, "Merchant Display")
        XCTAssertEqual(draft.descriptionText, "Display stand")
        XCTAssertTrue(draft.shareWithGroup)
        XCTAssertTrue(draft.everyoneMove)
        XCTAssertFalse(draft.everyoneCopy)
        XCTAssertFalse(draft.nextOwnerModify)
        XCTAssertTrue(draft.nextOwnerCopy)
        XCTAssertFalse(draft.nextOwnerTransfer)
        XCTAssertTrue(draft.forSale)
        XCTAssertEqual(draft.saleType, .copy)
        XCTAssertEqual(draft.salePrice, 250)
        XCTAssertEqual(draft.clickAction, .buy)

        let saleMeta = ObjectSaleMetadata(
            objectId: objId,
            name: "Merchant Display",
            description: "Display stand",
            ownerId: ownerId,
            groupId: groupId,
            saleType: 2,
            salePrice: 250,
            baseMask: raw.baseMask,
            ownerMask: raw.ownerMask,
            groupMask: raw.groupMask,
            everyoneMask: raw.everyoneMask,
            nextOwnerMask: raw.nextOwnerMask,
            clickAction: raw.clickAction
        )
        XCTAssertEqual(BuildStudioGeneralDraft(from: saleMeta), draft)
    }

    func testGeneralValidatorEnforcesSlPermissionsByteLimitsAndPrice() {
        let fullOwnerPerms = BuildStudioPermissions(
            parcelAllowsBuild: true,
            canModify: true,
            canCopy: true,
            canTransfer: true,
            isLocked: false,
            isOwner: true,
            ownerMask: BuildStudioPermissionMask.all
        )

        // 1. Valid merchant listing + UTF-8 byte clamping (63 / 127 bytes).
        let longName = String(repeating: "é", count: 40) // 80 UTF-8 bytes
        let longDesc = String(repeating: "あ", count: 50) // 150 UTF-8 bytes
        let validDraft = BuildStudioGeneralDraft(
            name: longName,
            descriptionText: longDesc,
            shareWithGroup: true,
            everyoneMove: false,
            everyoneCopy: true,
            nextOwnerModify: false,
            nextOwnerCopy: true,
            nextOwnerTransfer: false,
            forSale: true,
            saleType: .copy,
            salePrice: 150,
            clickAction: .buy
        )
        switch BuildStudioGeneralValidator.validate(
            draft: validDraft,
            permissions: fullOwnerPerms,
            rawSalePriceText: "150"
        ) {
        case .failure(let status):
            XCTFail("Expected valid draft to pass, got error: \(status.message)")
        case .success(let update):
            XCTAssertLessThanOrEqual(update.name.utf8.count, 63)
            XCTAssertEqual(update.name.utf8.count, 62) // 31 x 2-byte scalars, no split scalar
            XCTAssertLessThanOrEqual(update.descriptionText.utf8.count, 127)
            XCTAssertEqual(update.descriptionText.utf8.count, 126) // 42 x 3-byte scalars
            XCTAssertEqual(update.saleType, BuildStudioSaleType.copy.rawValue)
            XCTAssertEqual(update.salePrice, 150)
            XCTAssertEqual(update.clickAction, BuildStudioClickAction.buy.rawValue)
            XCTAssertTrue(update.permissionCommands.contains(
                BuildStudioPermissionCommand(field: .nextOwner, set: true, mask: BuildStudioPermissionMask.copy)
            ))
            XCTAssertTrue(update.permissionCommands.contains(
                BuildStudioPermissionCommand(
                    field: .nextOwner,
                    set: false,
                    mask: BuildStudioPermissionMask.modify | BuildStudioPermissionMask.transfer
                )
            ))
        }

        // 2. Blocks simultaneous no-copy and no-transfer on next owner.
        var invalidNoCopyNoTrans = validDraft
        invalidNoCopyNoTrans.nextOwnerCopy = false
        invalidNoCopyNoTrans.nextOwnerTransfer = false
        if case .failure(let status) = BuildStudioGeneralValidator.validate(
            draft: invalidNoCopyNoTrans,
            permissions: fullOwnerPerms
        ) {
            XCTAssertTrue(status.isError)
        } else {
            XCTFail("Expected simultaneous no-copy + no-transfer to fail validation")
        }

        // 3. Blocks granting next-owner permissions exceeding ownerMask.
        let noTransferOwner = BuildStudioPermissions(
            canModify: true,
            canCopy: true,
            canTransfer: false,
            isOwner: true,
            ownerMask: BuildStudioPermissionMask.modify | BuildStudioPermissionMask.copy
        )
        var exceedsOwner = validDraft
        exceedsOwner.nextOwnerTransfer = true
        if case .failure(let status) = BuildStudioGeneralValidator.validate(
            draft: exceedsOwner,
            permissions: noTransferOwner
        ) {
            XCTAssertTrue(status.isError)
        } else {
            XCTFail("Expected next-owner transfer exceeding ownerMask to fail validation")
        }

        // 4. Blocks negative sale price.
        if case .failure(let status) = BuildStudioGeneralValidator.validate(
            draft: validDraft,
            permissions: fullOwnerPerms,
            rawSalePriceText: "-10"
        ) {
            XCTAssertTrue(status.isError)
        } else {
            XCTFail("Expected negative sale price to fail validation")
        }

        // 5. Blocks non-owner and non-modify users.
        let nonOwner = BuildStudioPermissions(canModify: true, isOwner: false)
        if case .failure(let status) = BuildStudioGeneralValidator.validate(
            draft: validDraft,
            permissions: nonOwner
        ) {
            XCTAssertTrue(status.isError)
        } else {
            XCTFail("Expected non-owner edit to be blocked")
        }

        let nonModify = BuildStudioPermissions(canModify: false, isOwner: true)
        if case .failure(let status) = BuildStudioGeneralValidator.validate(
            draft: validDraft,
            permissions: nonModify
        ) {
            XCTAssertTrue(status.isError)
        } else {
            XCTFail("Expected non-modify edit to be blocked")
        }

        // 6. Clears saleType and salePrice to 0 when forSale is false.
        var notForSale = validDraft
        notForSale.forSale = false
        if case .success(let update) = BuildStudioGeneralValidator.validate(
            draft: notForSale,
            permissions: fullOwnerPerms
        ) {
            XCTAssertEqual(update.saleType, 0)
            XCTAssertEqual(update.salePrice, 0)
        } else {
            XCTFail("Expected not-for-sale draft to succeed")
        }
    }

    @MainActor
    func testCommerceInventoryStoreGeneralVerbsAndPostWriteRefresh() async {
        let store = CommerceInventoryStore()
        let objId = UUID()
        let ownerId = UUID()
        store.bindSession(gridKey: "agni", name: "Merchant", agentId: ownerId)

        // Seed stale cached metadata to verify forceRefresh updates objectPropertiesById.
        store.applyObjectSaleMetadata(ObjectSaleMetadata(
            objectId: objId,
            name: "Old Name",
            description: "Old Desc",
            ownerId: ownerId,
            groupId: nil,
            saleType: 0,
            salePrice: 0
        ))

        var sentName: (Int64, String)?
        var sentDesc: (Int64, String)?
        var sentPerms: [(Int64, Int, Bool, Int64, Bool)] = []
        var sentSale: (Int64, Int, Int)?
        var sentClick: (Int64, Int)?
        var refreshRequests = 0

        store.onSetObjectName = { localId, name in
            sentName = (localId, name)
            return true
        }
        store.onSetObjectDescription = { localId, desc in
            sentDesc = (localId, desc)
            return true
        }
        store.onSetObjectPermissions = { localId, field, set, mask, override in
            sentPerms.append((localId, field, set, mask, override))
            return true
        }
        store.onSetObjectSaleInfo = { localId, saleType, salePrice in
            sentSale = (localId, saleType, salePrice)
            return true
        }
        store.onSetObjectClickAction = { localId, clickAction in
            sentClick = (localId, clickAction)
            return true
        }
        store.onRequestObjectProperties = { requestedId in
            refreshRequests += 1
            return ObjectSaleMetadata(
                objectId: requestedId,
                name: "Vendor Box",
                description: "Server confirmed",
                ownerId: ownerId,
                groupId: nil,
                saleType: 2,
                salePrice: 300,
                baseMask: BuildStudioPermissionMask.all,
                ownerMask: BuildStudioPermissionMask.all,
                groupMask: 0,
                everyoneMask: 0,
                nextOwnerMask: BuildStudioPermissionMask.copy,
                clickAction: BuildStudioClickAction.buy.rawValue
            )
        }

        let draft = BuildStudioGeneralDraft(
            name: "Vendor Box",
            descriptionText: "Server confirmed",
            shareWithGroup: false,
            everyoneMove: false,
            everyoneCopy: false,
            nextOwnerModify: false,
            nextOwnerCopy: true,
            nextOwnerTransfer: false,
            forSale: true,
            saleType: .copy,
            salePrice: 300,
            clickAction: .buy
        )
        guard case .success(let validated) = BuildStudioGeneralValidator.validate(
            draft: draft,
            permissions: BuildStudioPermissions()
        ) else {
            return XCTFail("Expected draft to validate")
        }

        let result = await store.applyObjectGeneralProperties(
            localId: 909,
            objectId: objId,
            update: validated
        )
        XCTAssertTrue(result.dispatched)
        XCTAssertEqual(sentName?.0, 909)
        XCTAssertEqual(sentName?.1, "Vendor Box")
        XCTAssertEqual(sentDesc?.1, "Server confirmed")
        XCTAssertFalse(sentPerms.isEmpty)
        XCTAssertEqual(sentSale?.1, 2)
        XCTAssertEqual(sentSale?.2, 300)
        XCTAssertEqual(sentClick?.1, BuildStudioClickAction.buy.rawValue)
        XCTAssertEqual(refreshRequests, 1)
        XCTAssertEqual(store.objectPropertiesById[objId]?.name, "Vendor Box")
        XCTAssertEqual(store.objectPropertiesById[objId]?.salePrice, 300)
        XCTAssertEqual(store.objectPropertiesById[objId]?.nextOwnerMask, BuildStudioPermissionMask.copy)
        XCTAssertEqual(store.objectPropertiesById[objId]?.clickAction, BuildStudioClickAction.buy.rawValue)
    }

    func testLegacyFaceColorTransparencyAndMultiFaceRoundTrip() {
        var blueHalfAlpha = BuildStudioLegacyFaceColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1.0)
        blueHalfAlpha.transparencyPercent = 50.0
        XCTAssertEqual(blueHalfAlpha.alpha, 0.5, accuracy: 0.001)
        XCTAssertEqual(blueHalfAlpha.transparencyPercent, 50.0, accuracy: 0.01)

        var working = BuildStudioWorkingState(faceCount: 6)
        let face0 = FaceAppearance(
            textureId: TextureEntry.blankId,
            color: blueHalfAlpha.rgbaArray,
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
        let entry0 = working.updatedTextureEntry(for: 0, face: face0)
        working.recordLegacyCommit(entry0, dispatched: true)

        let greenOpaque = BuildStudioLegacyFaceColor(red: 0.2, green: 0.8, blue: 0.2, alpha: 1.0)
        let face2 = FaceAppearance(
            textureId: TextureEntry.blankId,
            color: greenOpaque.rgbaArray,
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
        let entry2 = working.updatedTextureEntry(for: 2, face: face2)
        working.recordLegacyCommit(entry2, dispatched: true)

        // Switching back to face 0 reloads face 0's blue tint and 50% transparency.
        let reloadedFace0 = BuildStudioLegacyFaceColor(rgba: working.legacyFace(for: 0).color)
        XCTAssertEqual(reloadedFace0.blue, 0.9, accuracy: 0.001)
        XCTAssertEqual(reloadedFace0.transparencyPercent, 50.0, accuracy: 0.01)

        // Binary wire round-trip through TextureEntry.encode() / TextureEntry.parse().
        let bytes = working.textureEntry.encode()
        guard let parsed = TextureEntry.parse(bytes) else {
            return XCTFail("Expected TextureEntry.parse to decode tinted multi-face entry")
        }
        let parsedFace0 = BuildStudioLegacyFaceColor(rgba: parsed.face(0).color)
        XCTAssertEqual(parsedFace0.red, 0.1, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsedFace0.green, 0.3, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsedFace0.blue, 0.9, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsedFace0.alpha, 0.5, accuracy: 1.0 / 255.0)

        let parsedFace2 = BuildStudioLegacyFaceColor(rgba: parsed.face(2).color)
        XCTAssertEqual(parsedFace2.green, 0.8, accuracy: 1.0 / 255.0)
        XCTAssertEqual(parsedFace2.alpha, 1.0, accuracy: 1.0 / 255.0)
    }

    // MARK: - Attachment Mode Coordinate Space & Resolver

    func testAttachmentLocalTransformPreservesNegativeOffsetsAndClampsBounds() {
        let local = BuildStudioObjectTransform(
            position: SIMD3<Float>(-0.25, -1.5, -3.25),
            rotationDegrees: SIMD3<Float>(10, -20, 45),
            scale: SIMD3<Float>(0.2, 0.3, 0.4),
            coordinateSpace: .attachmentLocal
        )
        XCTAssertEqual(local.coordinateSpace, .attachmentLocal)
        XCTAssertEqual(local.position.x, -0.25, accuracy: 0.0001)
        XCTAssertEqual(local.position.y, -1.5, accuracy: 0.0001)
        XCTAssertEqual(local.position.z, -3.25, accuracy: 0.0001)
        XCTAssertTrue(local.hasFiniteComponents)

        let clamped = BuildStudioObjectTransform(
            position: SIMD3<Float>(-10.0, 8.5, .nan),
            rotationDegrees: .zero,
            scale: SIMD3<Float>(0.5, 0.5, 0.5),
            coordinateSpace: .attachmentLocal
        )
        XCTAssertEqual(clamped.position.x, -3.5, accuracy: 0.0001)
        XCTAssertEqual(clamped.position.y, 3.5, accuracy: 0.0001)
        XCTAssertEqual(clamped.position.z, 0.0, accuracy: 0.0001)

        // Region mode still clamps to [0, 256] XY and [0, 4096] Z.
        let region = BuildStudioObjectTransform(
            position: SIMD3<Float>(-1.0, 300.0, -5.0),
            coordinateSpace: .region
        )
        XCTAssertEqual(region.position.x, 0.0, accuracy: 0.0001)
        XCTAssertEqual(region.position.y, 256.0, accuracy: 0.0001)
        XCTAssertEqual(region.position.z, 0.0, accuracy: 0.0001)
    }

    @MainActor
    func testCommerceInventoryStoreDispatchesAttachmentLocalTransformAndRejectsNonFinite() {
        let store = CommerceInventoryStore()
        store.bindSession(gridKey: "test-grid", name: "Tester", agentId: UUID())

        var capturedLocalId: Int64?
        var capturedTransform: BuildStudioObjectTransform?
        var capturedTypeMask: Int?
        store.onUpdateObjectTransform = { localId, transform, typeMask in
            capturedLocalId = localId
            capturedTransform = transform
            capturedTypeMask = typeMask
            return true
        }

        let attachmentTransform = BuildStudioObjectTransform(
            position: SIMD3<Float>(-0.18, 0.04, -0.32),
            rotationDegrees: SIMD3<Float>(0, 15, 90),
            scale: SIMD3<Float>(0.4, 0.4, 0.4),
            coordinateSpace: .attachmentLocal
        )
        XCTAssertTrue(store.updateObjectTransform(
            localId: 777,
            transform: attachmentTransform,
            isLinkedChild: false
        ))
        XCTAssertEqual(capturedLocalId, 777)
        XCTAssertEqual(capturedTransform?.position.x ?? 0, -0.18, accuracy: 0.0001)
        XCTAssertEqual(capturedTransform?.position.z ?? 0, -0.32, accuracy: 0.0001)
        XCTAssertEqual(
            capturedTypeMask,
            MultipleObjectUpdateTypeMask.allTransforms | MultipleObjectUpdateTypeMask.linkedSet
        )

        // Editing a linked child omits the linkedSet bit.
        XCTAssertTrue(store.updateObjectTransform(
            localId: 778,
            transform: attachmentTransform,
            isLinkedChild: true
        ))
        XCTAssertEqual(capturedTypeMask, MultipleObjectUpdateTypeMask.allTransforms)

        // Non-finite mutated transform must be rejected before packet dispatch.
        var badTransform = attachmentTransform
        badTransform.position.x = .nan
        capturedLocalId = nil
        XCTAssertFalse(store.updateObjectTransform(localId: 779, transform: badTransform))
        XCTAssertNil(capturedLocalId)
    }

    func testSceneStoreSelfAttachmentResolverAndOptimisticUpdate() {
        let sceneStore = SceneStore()
        let itemId = UUID()
        let fullId = UUID()
        let record = SelfWornAttachmentRecord(
            localId: 901,
            fullId: fullId,
            parentId: 10,
            attachmentPoint: 2,
            name: "Mesh Hair",
            localPosition: SIMD3<Float>(-0.12, 0.0, -0.05),
            localRotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.35, 0.35, 0.35),
            inventoryItemId: itemId,
            isHud: false
        )
        sceneStore.replaceSelfAttachments([record])

        let byLocal = sceneStore.selfAttachment(localId: 901)
        XCTAssertEqual(byLocal?.attachmentPointName, "Skull")
        XCTAssertEqual(byLocal?.attachmentTransform.coordinateSpace, .attachmentLocal)
        XCTAssertEqual(byLocal?.attachmentTransform.position.x ?? 0, -0.12, accuracy: 0.0001)

        let invItem = InventoryItemInfo(
            id: itemId,
            parentId: UUID(),
            name: "Mesh Hair",
            assetType: 6,
            description: "",
            assetId: UUID(),
            invType: 6
        )
        let resolvedById = sceneStore.resolveSelfAttachment(forItem: invItem)
        XCTAssertEqual(resolvedById?.localId, 901)

        let updated = BuildStudioObjectTransform(
            position: SIMD3<Float>(-0.20, 0.05, -0.10),
            rotationDegrees: SIMD3<Float>(0, 0, 30),
            scale: SIMD3<Float>(0.40, 0.40, 0.40),
            coordinateSpace: .attachmentLocal
        )
        sceneStore.updateSelfAttachmentTransform(localId: 901, transform: updated)
        let afterUpdate = sceneStore.selfAttachment(localId: 901)
        XCTAssertEqual(afterUpdate?.localPosition.x ?? 0, -0.20, accuracy: 0.0001)
        XCTAssertEqual(afterUpdate?.localPosition.z ?? 0, -0.10, accuracy: 0.0001)

        sceneStore.clear()
        XCTAssertNil(sceneStore.selfAttachment(localId: 901))
    }

    func testRigidAttachmentModelMatrixUsesExplicitNegativeLocalOffset() {
        let avatar = WorldRenderPrim(
            localId: 10,
            name: "Self",
            position: SIMD3<Float>(128, 128, 25),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(0.45, 0.6, 1.8),
            isAvatar: true,
            isSelfAvatar: true
        )
        let baseAttachment = WorldRenderPrim(
            localId: 500,
            name: "Hat",
            position: SIMD3<Float>(128, 128, 25),
            scale: SIMD3<Float>(0.3, 0.3, 0.3),
            parentId: 10,
            attachmentPoint: 2,
            attachmentLocalOffset: SIMD3<Float>(0, 0, 0)
        )
        let shiftedAttachment = WorldRenderPrim(
            localId: 500,
            name: "Hat",
            position: SIMD3<Float>(128, 128, 25),
            scale: SIMD3<Float>(0.3, 0.3, 0.3),
            parentId: 10,
            attachmentPoint: 2,
            attachmentLocalOffset: SIMD3<Float>(-0.15, 0.0, -0.25)
        )
        let m0 = WorldAvatarRigBuilder.rigidAttachmentModelMatrix(
            attachment: baseAttachment,
            parentAvatar: avatar,
            isFlying: false
        )
        let m1 = WorldAvatarRigBuilder.rigidAttachmentModelMatrix(
            attachment: shiftedAttachment,
            parentAvatar: avatar,
            isFlying: false
        )
        XCTAssertEqual(m1.columns.3.x - m0.columns.3.x, -0.15, accuracy: 0.0001)
        XCTAssertEqual(m1.columns.3.z - m0.columns.3.z, -0.25, accuracy: 0.0001)
    }

    // MARK: - Align Gizmo, Ruler Frames, and Grid Options

    func testAlignGizmoGeometryRequiresTwoObjectsAndValidBounds() {
        let eye = SIMD3<Float>(128, 120, 28)
        let bounds = WorldGizmoBounds(
            min: SIMD3<Float>(126, 127, 24),
            max: SIMD3<Float>(130, 129, 26)
        )

        let singleSelection = WorldGizmoState(
            mode: .align,
            targetLocalId: 10,
            selectedLocalIds: [10],
            anchorPosition: bounds.center,
            selectionBounds: bounds
        )
        XCTAssertFalse(singleSelection.isVisible)
        let emptySingle = WorldGizmoGeometryBuilder.buildMesh(for: singleSelection, cameraEye: eye)
        XCTAssertTrue(emptySingle.vertices.isEmpty)
        XCTAssertTrue(emptySingle.indices.isEmpty)

        let missingBounds = WorldGizmoState(
            mode: .align,
            targetLocalId: 10,
            selectedLocalIds: [10, 20],
            anchorPosition: bounds.center,
            selectionBounds: nil
        )
        XCTAssertFalse(missingBounds.isVisible)

        let validAlign = WorldGizmoState(
            mode: .align,
            targetLocalId: 10,
            selectedLocalIds: [10, 20],
            anchorPosition: bounds.center,
            selectionBounds: bounds
        )
        XCTAssertTrue(validAlign.isVisible)
        let mesh = WorldGizmoGeometryBuilder.buildMesh(for: validAlign, cameraEye: eye)
        XCTAssertFalse(mesh.vertices.isEmpty)
        XCTAssertFalse(mesh.indices.isEmpty)
        XCTAssertEqual(mesh.indices.count % 3, 0)
    }

    func testMultiObjectAlignmentMathMinCenterMaxAndPack() {
        let itemA = WorldGizmoAlignItem(
            localId: 1,
            position: SIMD3<Float>(10, 20, 30),
            scale: SIMD3<Float>(2, 1, 1) // X: [9, 11], Y: [19.5, 20.5], Z: [29.5, 30.5]
        )
        let itemB = WorldGizmoAlignItem(
            localId: 2,
            position: SIMD3<Float>(18, 24, 34),
            scale: SIMD3<Float>(4, 2, 2) // X: [16, 20], Y: [23, 25], Z: [33, 35]
        )
        let itemC = WorldGizmoAlignItem(
            localId: 3,
            position: SIMD3<Float>(14, 22, 32),
            scale: SIMD3<Float>(2, 1, 3) // X: [13, 15], Y: [21.5, 22.5], Z: [30.5, 33.5]
        )
        let items = [itemA, itemB, itemC]

        let bounds = WorldGizmoMath.computeSelectionBounds(items: items)
        XCTAssertNotNil(bounds)
        XCTAssertEqual(bounds?.min.x ?? 0, 9.0, accuracy: 0.001)
        XCTAssertEqual(bounds?.max.x ?? 0, 20.0, accuracy: 0.001)
        XCTAssertEqual(bounds?.center.x ?? 0, 14.5, accuracy: 0.001)

        // Min along X -> all min X edges align to 9.0
        let minX = WorldGizmoMath.computeAlignedPositions(items: items, axis: .x, operation: .min)
        XCTAssertEqual(minX[1]?.x ?? 0, 10.0, accuracy: 0.001) // width 2 -> center 10
        XCTAssertEqual(minX[2]?.x ?? 0, 11.0, accuracy: 0.001) // width 4 -> center 11
        XCTAssertEqual(minX[3]?.x ?? 0, 10.0, accuracy: 0.001) // width 2 -> center 10
        XCTAssertEqual(minX[2]?.y ?? 0, 24.0, accuracy: 0.001) // Y preserved

        // Max along X -> all max X edges align to 20.0
        let maxX = WorldGizmoMath.computeAlignedPositions(items: items, axis: .x, operation: .max)
        XCTAssertEqual(maxX[1]?.x ?? 0, 19.0, accuracy: 0.001) // width 2 -> center 19
        XCTAssertEqual(maxX[2]?.x ?? 0, 18.0, accuracy: 0.001) // width 4 -> center 18
        XCTAssertEqual(maxX[3]?.x ?? 0, 19.0, accuracy: 0.001) // width 2 -> center 19

        // Center along Y -> all centers align to (19.5 + 25.0) / 2 = 22.25
        let centerY = WorldGizmoMath.computeAlignedPositions(items: items, axis: .y, operation: .center)
        XCTAssertEqual(centerY[1]?.y ?? 0, 22.25, accuracy: 0.001)
        XCTAssertEqual(centerY[2]?.y ?? 0, 22.25, accuracy: 0.001)
        XCTAssertEqual(centerY[3]?.y ?? 0, 22.25, accuracy: 0.001)

        // Pack along X -> sorted by min X (itemA [9..11], itemC [13..15], itemB [16..20])
        // Packed flush from 9.0: itemA [9..11] (c=10), itemC [11..13] (c=12), itemB [13..17] (c=15)
        let packX = WorldGizmoMath.computeAlignedPositions(items: items, axis: .x, operation: .pack)
        XCTAssertEqual(packX[1]?.x ?? 0, 10.0, accuracy: 0.001)
        XCTAssertEqual(packX[3]?.x ?? 0, 12.0, accuracy: 0.001)
        XCTAssertEqual(packX[2]?.x ?? 0, 15.0, accuracy: 0.001)
    }

    func testRotatedPrimWorldBoundsComputesAxisAlignedExtents() {
        // A 4x2x1 box rotated 90 degrees around Z has world extents 2x4x1
        let rotZ90 = simd_quatf(angle: Float.pi / 2.0, axis: SIMD3<Float>(0, 0, 1))
        let bounds = WorldGizmoAlignItem.worldBounds(
            position: SIMD3<Float>(100, 100, 25),
            rotation: rotZ90,
            scale: SIMD3<Float>(4, 2, 1)
        )
        XCTAssertEqual(bounds.extents.x, 2.0, accuracy: 0.001)
        XCTAssertEqual(bounds.extents.y, 4.0, accuracy: 0.001)
        XCTAssertEqual(bounds.extents.z, 1.0, accuracy: 0.001)
    }

    func testRulerFrameDragTransformsWorldLocalAndReference() {
        // Camera looking straight down -Z onto (128, 128, 25) with +Y up and +X right
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(128, 128, 35),
            center: SIMD3<Float>(128, 128, 25),
            up: SIMD3<Float>(0, 1, 0),
            fovDegrees: 60
        )
        let viewport = SIMD2<Float>(800, 600)

        // Object rotated 90 degrees around Z: its local +X points along world +Y
        let rotatedObject = BuildStudioObjectTransform(
            position: SIMD3<Float>(128, 128, 25),
            rotationDegrees: SIMD3<Float>(0, 0, 90),
            scale: SIMD3<Float>(1, 1, 1)
        )

        // 1. World ruler mode: dragging +X moves along world +X (Y unchanged)
        let worldSnap = WorldGizmoSnapConfig(enabled: false, rulerMode: .world)
        let worldMoved = WorldGizmoMath.computeDragTransform(
            mode: .move,
            axis: .x,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(520, 300),
            viewportSize: viewport,
            pose: pose,
            initialTransform: rotatedObject,
            snap: worldSnap
        )
        XCTAssertGreaterThan(worldMoved.position.x, rotatedObject.position.x)
        XCTAssertEqual(worldMoved.position.y, rotatedObject.position.y, accuracy: 0.001)

        // 2. Local ruler mode: dragging local +X upward on screen moves along world +Y (X unchanged)
        let localSnap = WorldGizmoSnapConfig(enabled: false, rulerMode: .local)
        let localMoved = WorldGizmoMath.computeDragTransform(
            mode: .move,
            axis: .x,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(400, 200),
            viewportSize: viewport,
            pose: pose,
            initialTransform: rotatedObject,
            snap: localSnap
        )
        XCTAssertEqual(localMoved.position.x, rotatedObject.position.x, accuracy: 0.001)
        XCTAssertGreaterThan(localMoved.position.y, rotatedObject.position.y)

        // 3. Reference ruler mode: unrotated object using a 90-deg Z reference moves along world +Y for X axis
        let unrotatedObject = BuildStudioObjectTransform(
            position: SIMD3<Float>(128, 128, 25),
            rotationDegrees: .zero,
            scale: SIMD3<Float>(1, 1, 1)
        )
        let refRotZ90 = simd_quatf(angle: Float.pi / 2.0, axis: SIMD3<Float>(0, 0, 1))
        let refSnap = WorldGizmoSnapConfig(enabled: false, rulerMode: .reference, referenceLocalId: 777)
        let refMoved = WorldGizmoMath.computeDragTransform(
            mode: .move,
            axis: .x,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(400, 200),
            viewportSize: viewport,
            pose: pose,
            initialTransform: unrotatedObject,
            snap: refSnap,
            referenceRotation: refRotZ90
        )
        XCTAssertEqual(refMoved.position.x, unrotatedObject.position.x, accuracy: 0.001)
        XCTAssertGreaterThan(refMoved.position.y, unrotatedObject.position.y)
    }

    func testAbsoluteWorldGridAndSubUnitSnapping() {
        let pose = WorldEngineCameraPose(
            eye: SIMD3<Float>(128, 120, 25),
            center: SIMD3<Float>(128, 128, 25),
            up: SIMD3<Float>(0, 0, 1),
            fovDegrees: 60
        )
        let viewport = SIMD2<Float>(800, 600)
        // Start off-grid at x = 128.13
        let offGrid = BuildStudioObjectTransform(
            position: SIMD3<Float>(128.13, 128, 25),
            rotationDegrees: .zero,
            scale: SIMD3<Float>(1, 1, 1)
        )

        // Absolute world grid snapping with step 0.50m lands on exact 0.50m world multiple
        let absSnap = WorldGizmoSnapConfig(
            enabled: true,
            gridStepMeters: 0.50,
            rulerMode: .world,
            subUnitSnapping: false,
            absoluteWorldGrid: true
        )
        let absMoved = WorldGizmoMath.computeDragTransform(
            mode: .move,
            axis: .x,
            startPoint: SIMD2<Float>(400, 300),
            currentPoint: SIMD2<Float>(490, 300),
            viewportSize: viewport,
            pose: pose,
            initialTransform: offGrid,
            snap: absSnap
        )
        let absRemainder = abs(absMoved.position.x.truncatingRemainder(dividingBy: 0.50))
        XCTAssertTrue(absRemainder < 0.001 || abs(absRemainder - 0.50) < 0.001)

        // Sub-unit snapping halves effective linear & scale steps
        let subSnap = WorldGizmoSnapConfig(
            enabled: true,
            gridStepMeters: 0.50,
            angleStepDegrees: 15.0,
            scaleStepMeters: 0.20,
            subUnitSnapping: true
        )
        XCTAssertEqual(subSnap.effectiveGridStepMeters, 0.25, accuracy: 0.0001)
        XCTAssertEqual(subSnap.effectiveScaleStepMeters, 0.10, accuracy: 0.0001)
        XCTAssertEqual(subSnap.effectiveAngleStepDegrees, 15.0, accuracy: 0.0001)
    }

    func testSnapConfigClampingAndUserDefaultsPersistence() {
        let outOfRange = WorldGizmoSnapConfig(
            enabled: true,
            gridStepMeters: 99.0,
            angleStepDegrees: 400.0,
            scaleStepMeters: 0.0001,
            rulerMode: .local,
            referenceLocalId: 42,
            subUnitSnapping: true,
            absoluteWorldGrid: true
        )
        XCTAssertEqual(outOfRange.gridStepMeters, WorldGizmoSnapConfig.maxGridStepMeters, accuracy: 0.0001)
        XCTAssertEqual(outOfRange.angleStepDegrees, WorldGizmoSnapConfig.maxAngleStepDegrees, accuracy: 0.0001)
        XCTAssertEqual(outOfRange.scaleStepMeters, WorldGizmoSnapConfig.minScaleStepMeters, accuracy: 0.0001)

        let suiteName = "test.gizmoSnapConfig.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        outOfRange.savePersisted(to: defaults)
        let loaded = WorldGizmoSnapConfig.loadPersisted(from: defaults)
        XCTAssertEqual(loaded.enabled, true)
        XCTAssertEqual(loaded.gridStepMeters, WorldGizmoSnapConfig.maxGridStepMeters, accuracy: 0.0001)
        XCTAssertEqual(loaded.angleStepDegrees, WorldGizmoSnapConfig.maxAngleStepDegrees, accuracy: 0.0001)
        XCTAssertEqual(loaded.scaleStepMeters, WorldGizmoSnapConfig.minScaleStepMeters, accuracy: 0.0001)
        XCTAssertEqual(loaded.rulerMode, .local)
        XCTAssertNil(loaded.referenceLocalId)
        XCTAssertEqual(loaded.subUnitSnapping, true)
        XCTAssertEqual(loaded.absoluteWorldGrid, true)
    }

    func testWorldBuildSelectionCanAlignRequiresTwoObjects() {
        var selection = WorldBuildSelectionState()
        XCTAssertFalse(selection.canAlign)
        selection.selectSingle(101)
        XCTAssertFalse(selection.canAlign)
        selection.toggleSelection(202)
        XCTAssertTrue(selection.canAlign)
        selection.editLinked = true
        XCTAssertTrue(selection.canAlign)
    }

    @MainActor
    func testCommerceStoreUpdateObjectPositionsUsesPositionAndLinkedSetMasks() {
        let store = CommerceInventoryStore()
        store.hasActiveSession = true
        var recorded: [(Int64, Int)] = []
        store.onUpdateObjectTransform = { localId, _, typeMask in
            recorded.append((localId, typeMask))
            return localId != 202
        }

        let updates: [(localId: Int64, transform: BuildStudioObjectTransform)] = [
            (101, BuildStudioObjectTransform(position: SIMD3<Float>(10, 20, 30))),
            (202, BuildStudioObjectTransform(position: SIMD3<Float>(10, 25, 30))),
        ]

        let linksetResult = store.updateObjectPositions(updates, editLinked: false)
        XCTAssertFalse(linksetResult.allAccepted)
        XCTAssertEqual(linksetResult.rejectedLocalIds, [202])
        XCTAssertEqual(recorded.count, 2)
        XCTAssertEqual(recorded[0].1, MultipleObjectUpdateTypeMask.position | MultipleObjectUpdateTypeMask.linkedSet)
        XCTAssertEqual(recorded[1].1, MultipleObjectUpdateTypeMask.position | MultipleObjectUpdateTypeMask.linkedSet)

        recorded.removeAll()
        let linkedChildResult = store.updateObjectPositions(
            [(101, BuildStudioObjectTransform(position: SIMD3<Float>(12, 20, 30)))],
            editLinked: true
        )
        XCTAssertTrue(linkedChildResult.allAccepted)
        XCTAssertTrue(linkedChildResult.rejectedLocalIds.isEmpty)
        XCTAssertEqual(recorded.count, 1)
        XCTAssertEqual(recorded[0].1, MultipleObjectUpdateTypeMask.position)
    }
}
