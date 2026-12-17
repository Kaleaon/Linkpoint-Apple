// Linkpoint for iOS — Unit tests for Build Studio prim verbs, parameter clamping,
// permissions, gizmo throttle/rollback, 3D gizmo geometry/math, and multi-selection.

@testable import LinkpointCore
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
        store.onDeRezObjects = { _, action in
            deRezzedAction = action
            return true
        }
        store.onResetObjectScript = { _, itemId in
            resetScriptItem = itemId
            return true
        }
        store.onMoveGrabbedObject = { localId, _ in
            grabbedMoveId = localId
            return true
        }

        XCTAssertTrue(store.createPrim(preset: .torus, position: SIMD3<Float>(128, 128, 25)))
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

        XCTAssertTrue(store.moveGrabbedObject(localId: 77, delta: SIMD3<Float>(1, 0, 0)))
        XCTAssertEqual(grabbedMoveId, 77)
    }

    func testCapabilitiesSupportsPrimBuildVerbsFlag() {
        var caps = LinkpointBaseCapabilities()
        XCTAssertFalse(caps.supportsPrimBuildVerbs)
        caps.primCreate = true
        XCTAssertTrue(caps.supportsPrimBuildVerbs)
    }
}
