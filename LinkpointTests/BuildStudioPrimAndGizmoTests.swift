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

    func testPrimTypeAndHollowShapeBitpackingAndRoundTrip() {
        var draft = BuildStudioPrimShapeDraft()
        XCTAssertEqual(draft.primType, .box)
        XCTAssertEqual(draft.hollowShape, .defaultShape)
        XCTAssertEqual(draft.pathCurve, 0x10)
        XCTAssertEqual(draft.profileCurve, 0x01)

        draft.applyHollowShape(.square)
        XCTAssertEqual(draft.primType, .box)
        XCTAssertEqual(draft.hollowShape, .square)
        XCTAssertEqual(draft.profileCurve, 0x21)

        // Switching prim type preserves hollow shape high nibble
        draft.applyPrimType(.torus)
        XCTAssertEqual(draft.primType, .torus)
        XCTAssertEqual(draft.hollowShape, .square)
        XCTAssertEqual(draft.pathCurve, 0x20)
        XCTAssertEqual(draft.profileCurve, 0x20)
        // Switching from linear prim to circular-path prim applies default hole size
        XCTAssertEqual(draft.holeSizeX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(draft.holeSizeY, 0.25, accuracy: 0.0001)

        // Switching between circular prims preserves custom hole size
        draft.holeSizeX = 0.75
        draft.holeSizeY = 0.40
        draft.applyPrimType(.tube)
        XCTAssertEqual(draft.primType, .tube)
        XCTAssertEqual(draft.pathCurve, 0x20)
        XCTAssertEqual(draft.profileCurve, 0x21)
        XCTAssertEqual(draft.holeSizeX, 0.75, accuracy: 0.0001)
        XCTAssertEqual(draft.holeSizeY, 0.40, accuracy: 0.0001)

        draft.applyHollowShape(.triangle)
        XCTAssertEqual(draft.profileCurve, 0x31)
        XCTAssertEqual(draft.hollowShape, .triangle)
        XCTAssertEqual(draft.primType, .tube)

        // Verify all 7 standard prim types round-trip cleanly
        let expectedCurves: [(BuildStudioPrimType, Int, Int)] = [
            (.box, 0x10, 1),
            (.cylinder, 0x10, 0),
            (.prism, 0x10, 3),
            (.sphere, 0x20, 5),
            (.torus, 0x20, 0),
            (.tube, 0x20, 1),
            (.ring, 0x20, 3),
        ]
        for (type, expectedPath, expectedProfile) in expectedCurves {
            var candidate = BuildStudioPrimShapeDraft()
            candidate.applyPrimType(type)
            XCTAssertEqual(candidate.pathCurve, expectedPath)
            XCTAssertEqual(candidate.profileCurve & 0x0F, expectedProfile)
            XCTAssertEqual(candidate.primType, type)
        }
    }

    func testPrimShapePreservesUnknownPathAndProfileCurves() {
        // Circle2 (0x30) and non-standard profile low nibble (e.g. 2 = iso triangle)
        var circle2Draft = BuildStudioPrimShapeDraft(pathCurve: 0x30, profileCurve: 0x12)
        XCTAssertNil(circle2Draft.primType)
        XCTAssertEqual(circle2Draft.hollowShape, .circle)
        XCTAssertEqual(circle2Draft.wireFields.pathCurve, 0x30)
        XCTAssertEqual(circle2Draft.wireFields.profileCurve, 0x12)

        // Clamping must not overwrite unknown curves
        let clamped = circle2Draft.clamped()
        XCTAssertEqual(clamped.pathCurve, 0x30)
        XCTAssertEqual(clamped.profileCurve, 0x12)

        // Picking a standard type explicitly replaces them while keeping hollow shape
        circle2Draft.applyPrimType(.ring)
        XCTAssertEqual(circle2Draft.primType, .ring)
        XCTAssertEqual(circle2Draft.pathCurve, 0x20)
        XCTAssertEqual(circle2Draft.profileCurve, 0x13)
    }

    func testPrimShapeProfileCutRadiusOffsetAndHoleSizeClamping() {
        let draft = BuildStudioPrimShapeDraft(
            pathCurve: 0x20,
            profileCurve: 0x00,
            radiusOffset: 3.5,
            profileBegin: 0.95,
            profileEnd: 0.40,
            holeSizeX: 0.01,
            holeSizeY: 0.99
        )
        XCTAssertEqual(draft.radiusOffset, 1.0, accuracy: 0.0001)
        XCTAssertEqual(draft.profileBegin, 0.95, accuracy: 0.0001)
        XCTAssertEqual(draft.profileEnd, 0.97, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(draft.profileEnd - draft.profileBegin, 0.0199)
        XCTAssertEqual(draft.holeSizeX, 0.05, accuracy: 0.0001)
        XCTAssertEqual(draft.holeSizeY, 0.50, accuracy: 0.0001)

        let negativeRadius = BuildStudioPrimShapeDraft(radiusOffset: -5.0)
        XCTAssertEqual(negativeRadius.radiusOffset, -1.0, accuracy: 0.0001)
    }

    func testPrimShapeWireEncodingLinearVsCircularPathScale() {
        // Linear prim (Box): pathScaleX/Y derive from taperX/Y
        let box = BuildStudioPrimShapeDraft(
            pathCurve: 0x10,
            profileCurve: 0x01,
            taperX: 0.25,
            taperY: -0.50,
            holeSizeX: 0.40,
            holeSizeY: 0.20
        )
        let boxWire = box.wireFields
        XCTAssertEqual(boxWire.pathScaleX, 75)
        XCTAssertEqual(boxWire.pathScaleY, 150)

        // Circular-path prim (Torus): pathScaleX/Y derive from holeSizeX/Y
        let torus = BuildStudioPrimShapeDraft(
            pathCurve: 0x20,
            profileCurve: 0x00,
            taperX: 0.25,
            taperY: -0.50,
            radiusOffset: 0.50,
            profileBegin: 0.10,
            profileEnd: 0.80,
            holeSizeX: 0.80,
            holeSizeY: 0.25
        )
        let torusWire = torus.wireFields
        XCTAssertEqual(torusWire.pathScaleX, 80)
        XCTAssertEqual(torusWire.pathScaleY, 25)
        XCTAssertEqual(torusWire.pathTaperX, 25)
        XCTAssertEqual(torusWire.pathTaperY, -50 & 0xFF)
        XCTAssertEqual(torusWire.pathRadiusOffset, 50)
        XCTAssertEqual(torusWire.profileBegin, 5000)
        XCTAssertEqual(torusWire.profileEnd, 10000)

        // Initializer from PrimParams populates holeSizeX and holeSizeY from pathScaleX/Y
        var params = PrimParams()
        params.pathCurve = 0x20
        params.profileCurve = 0x10
        params.pathScaleX = 0.65
        params.pathScaleY = 0.35
        let fromParams = BuildStudioPrimShapeDraft(from: params)
        XCTAssertEqual(fromParams.primType, .torus)
        XCTAssertEqual(fromParams.hollowShape, .circle)
        XCTAssertEqual(fromParams.holeSizeX, 0.65, accuracy: 0.0001)
        XCTAssertEqual(fromParams.holeSizeY, 0.35, accuracy: 0.0001)
        XCTAssertEqual(fromParams.wireFields.pathScaleX, 65)
        XCTAssertEqual(fromParams.wireFields.pathScaleY, 35)
    }

    func testPrimShapeContextualControlsByPrimType() {
        let box = BuildStudioPrimShapeDraft(pathCurve: 0x10, profileCurve: 0x01)
        XCTAssertTrue(box.usesLinearSliceSemantics)
        XCTAssertEqual(box.secondaryCutBeginTitle, "Slice Begin")
        XCTAssertEqual(box.secondaryCutEndTitle, "Slice End")
        XCTAssertTrue(box.supportsTaper)
        XCTAssertTrue(box.supportsTopShear)
        XCTAssertFalse(box.supportsHoleSize)
        XCTAssertFalse(box.supportsRevolutions)
        XCTAssertFalse(box.supportsRadiusOffset)
        XCTAssertFalse(box.supportsSkew)

        let sphere = BuildStudioPrimShapeDraft(pathCurve: 0x20, profileCurve: 0x05)
        XCTAssertFalse(sphere.usesLinearSliceSemantics)
        XCTAssertEqual(sphere.secondaryCutBeginTitle, "Dimple Begin")
        XCTAssertEqual(sphere.secondaryCutEndTitle, "Dimple End")
        XCTAssertFalse(sphere.supportsTaper)
        XCTAssertFalse(sphere.supportsTopShear)
        XCTAssertFalse(sphere.supportsHoleSize)
        XCTAssertFalse(sphere.supportsRevolutions)
        XCTAssertFalse(sphere.supportsRadiusOffset)
        XCTAssertFalse(sphere.supportsSkew)

        let torus = BuildStudioPrimShapeDraft(pathCurve: 0x20, profileCurve: 0x00)
        XCTAssertFalse(torus.usesLinearSliceSemantics)
        XCTAssertEqual(torus.secondaryCutBeginTitle, "Profile Cut Begin")
        XCTAssertEqual(torus.secondaryCutEndTitle, "Profile Cut End")
        XCTAssertTrue(torus.supportsTaper)
        XCTAssertTrue(torus.supportsTopShear)
        XCTAssertTrue(torus.supportsHoleSize)
        XCTAssertTrue(torus.supportsRevolutions)
        XCTAssertTrue(torus.supportsRadiusOffset)
        XCTAssertTrue(torus.supportsSkew)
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

    func testResolveLinksetPartsRootFirstOrderingAndChildSorting() {
        // Root has a larger localId (500) than children (102, 205, 150) to verify root is always link #1
        // and children are deterministically sorted ascending by localId.
        let nodes: [Int64: WorldLinksetPrimNode] = [
            500: WorldLinksetPrimNode(localId: 500, parentId: 0, name: "Chair Root", isAvatar: false),
            205: WorldLinksetPrimNode(localId: 205, parentId: 500, name: "Backrest", isAvatar: false),
            102: WorldLinksetPrimNode(localId: 102, parentId: 500, name: " ", isAvatar: false),
            150: WorldLinksetPrimNode(localId: 150, parentId: 500, name: "Seat Cushion", isAvatar: false),
            999: WorldLinksetPrimNode(localId: 999, parentId: 0, name: "Unrelated Table", isAvatar: false),
        ]

        let fromRoot = WorldBuildSelectionState.resolveLinksetParts(for: 500, in: nodes)
        let fromChild = WorldBuildSelectionState.resolveLinksetParts(for: 150, in: nodes)
        XCTAssertEqual(fromRoot, fromChild)
        XCTAssertEqual(fromRoot.map(\.localId), [500, 102, 150, 205])
        XCTAssertEqual(fromRoot.map(\.linkNumber), [1, 2, 3, 4])
        XCTAssertEqual(fromRoot.map(\.isRoot), [true, false, false, false])
        XCTAssertEqual(fromRoot.map(\.name), ["Chair Root", "Prim 102", "Seat Cushion", "Backrest"])
    }

    func testStepLinkedPartWrapAroundForwardAndBackward() {
        let parts = [
            WorldLinksetPart(localId: 500, name: "Root", linkNumber: 1, isRoot: true),
            WorldLinksetPart(localId: 102, name: "Child A", linkNumber: 2, isRoot: false),
            WorldLinksetPart(localId: 150, name: "Child B", linkNumber: 3, isRoot: false),
        ]

        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 500, delta: 1)?.localId, 102)
        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 102, delta: 1)?.localId, 150)
        // Forward wrap-around: last child -> root
        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 150, delta: 1)?.localId, 500)

        // Backward wrap-around: root -> last child
        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 500, delta: -1)?.localId, 150)
        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 150, delta: -1)?.localId, 102)
        XCTAssertEqual(WorldBuildSelectionState.stepLinkedPart(in: parts, currentLocalId: 102, delta: -1)?.localId, 500)
    }

    func testSinglePrimAndEmptyLinksetSteppingAreNoOps() {
        let nodes: [Int64: WorldLinksetPrimNode] = [
            42: WorldLinksetPrimNode(localId: 42, parentId: 0, name: "Solo Cube", isAvatar: false),
        ]

        let singleParts = WorldBuildSelectionState.resolveLinksetParts(for: 42, in: nodes)
        XCTAssertEqual(singleParts.count, 1)
        XCTAssertEqual(singleParts.first?.localId, 42)
        XCTAssertEqual(singleParts.first?.isRoot, true)
        XCTAssertNil(WorldBuildSelectionState.stepLinkedPart(in: singleParts, currentLocalId: 42, delta: 1))
        XCTAssertNil(WorldBuildSelectionState.stepLinkedPart(in: singleParts, currentLocalId: 42, delta: -1))
        XCTAssertNil(WorldBuildSelectionState.stepLinkedPart(in: [], currentLocalId: 42, delta: 1))
    }

    func testResolveLinksetPartsRespectsAttachmentAvatarBoundaryAndMissingParents() {
        let nodes: [Int64: WorldLinksetPrimNode] = [
            10: WorldLinksetPrimNode(localId: 10, parentId: 0, name: "Resident Avatar", isAvatar: true),
            20: WorldLinksetPrimNode(localId: 20, parentId: 10, name: "Sword Hilt", isAvatar: false),
            21: WorldLinksetPrimNode(localId: 21, parentId: 20, name: "Sword Blade", isAvatar: false),
            30: WorldLinksetPrimNode(localId: 30, parentId: 10, name: "Other Hat", isAvatar: false),
            40: WorldLinksetPrimNode(localId: 40, parentId: 9999, name: "Orphan Prim", isAvatar: false),
        ]

        // Worn attachment stops at avatar root: never includes avatar (10) or sibling attachment (30).
        let swordParts = WorldBuildSelectionState.resolveLinksetParts(for: 21, in: nodes)
        XCTAssertEqual(swordParts.map(\.localId), [20, 21])
        XCTAssertEqual(swordParts.map(\.isRoot), [true, false])

        // Selecting the avatar itself yields no linkset parts.
        XCTAssertEqual(WorldBuildSelectionState.resolveLinksetParts(for: 10, in: nodes), [])

        // Missing parent falls back to treating the current prim as root.
        let orphanParts = WorldBuildSelectionState.resolveLinksetParts(for: 40, in: nodes)
        XCTAssertEqual(orphanParts.map(\.localId), [40])
        XCTAssertEqual(orphanParts.map(\.linkNumber), [1])
        XCTAssertEqual(orphanParts.map(\.isRoot), [true])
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

    // MARK: - Features Tab, FlexibleParams, ReflectionProbeParams & Dispatch Guards

    func testBuildStudioTabIncludesFeaturesTab() {
        XCTAssertTrue(BuildStudioTab.allCases.contains(.features))
        XCTAssertEqual(BuildStudioTab.features.label, "Features")
        XCTAssertEqual(BuildStudioTab.features.systemImage, "sparkles")
        XCTAssertEqual(BuildStudioTab.features.accessibilityIdentifier, "build_tab_features")
    }

    func testFlexibleParamsEncodeParseRoundTripAndClamping() {
        for softness in 0 ... 3 {
            let input = FlexibleParams(
                softness: softness,
                gravity: -2.4,
                drag: 3.7,
                wind: 1.5,
                tension: 4.2,
                force: CameraVec3(x: 0.25, y: -0.5, z: 0.75)
            )
            let bytes = input.encode()
            XCTAssertEqual(bytes.count, 16)

            let decoded = FlexibleParams.parse(bytes: bytes)
            XCTAssertNotNil(decoded)
            XCTAssertEqual(decoded?.softness, softness)
            XCTAssertEqual(decoded?.gravity ?? 0, -2.4, accuracy: 0.05)
            XCTAssertEqual(decoded?.drag ?? 0, 3.7, accuracy: 0.05)
            XCTAssertEqual(decoded?.wind ?? 0, 1.5, accuracy: 0.05)
            XCTAssertEqual(decoded?.tension ?? 0, 4.2, accuracy: 0.05)
            XCTAssertEqual(decoded?.force.x ?? 0, 0.25, accuracy: 0.0001)
            XCTAssertEqual(decoded?.force.y ?? 0, -0.5, accuracy: 0.0001)
            XCTAssertEqual(decoded?.force.z ?? 0, 0.75, accuracy: 0.0001)
        }

        let outOfBounds = FlexibleParams(
            softness: 99,
            gravity: .nan,
            drag: -5.0,
            wind: 42.0,
            tension: .infinity,
            force: CameraVec3(x: 5.0, y: -5.0, z: .nan)
        )
        let clamped = outOfBounds.clamped()
        XCTAssertEqual(clamped.softness, FlexibleParams.maxSoftness)
        XCTAssertEqual(clamped.gravity, 0.3, accuracy: 0.0001)
        XCTAssertEqual(clamped.drag, FlexibleParams.minDrag, accuracy: 0.0001)
        XCTAssertEqual(clamped.wind, FlexibleParams.maxWind, accuracy: 0.0001)
        XCTAssertEqual(clamped.tension, 1.0, accuracy: 0.0001)
        XCTAssertEqual(clamped.force.x, FlexibleParams.maxForce, accuracy: 0.0001)
        XCTAssertEqual(clamped.force.y, FlexibleParams.minForce, accuracy: 0.0001)
        XCTAssertEqual(clamped.force.z, 0.0, accuracy: 0.0001)
    }

    func testReflectionProbeParamsEncodeParseRoundTripAndClamping() {
        let probe = ReflectionProbeParams(
            ambiance: 12.5,
            clipDistance: 48.0,
            volumeType: .box,
            isDynamic: true,
            isMirror: true
        )
        let bytes = probe.encode()
        XCTAssertEqual(bytes.count, 9)
        let decoded = ReflectionProbeParams.parse(bytes: bytes)
        XCTAssertEqual(decoded, probe)

        let invalid = ReflectionProbeParams(
            ambiance: -50.0,
            clipDistance: 5000.0,
            volumeType: .sphere,
            isDynamic: false,
            isMirror: false
        ).clamped()
        XCTAssertEqual(invalid.ambiance, ReflectionProbeParams.minAmbiance, accuracy: 0.0001)
        XCTAssertEqual(invalid.clipDistance, ReflectionProbeParams.maxClipDistance, accuracy: 0.0001)
    }

    func testBuildStudioFeaturesDraftDefaultsClampingAndWirePayloads() {
        let defaults = BuildStudioFeaturesDraft()
        XCTAssertFalse(defaults.animatedMesh)
        XCTAssertFalse(defaults.flexibleEnabled)
        XCTAssertFalse(defaults.lightEnabled)
        XCTAssertEqual(defaults.light, LightParams.buildFloaterDefaults)
        XCTAssertEqual(defaults.physicalMaterial, .wood)
        XCTAssertEqual(defaults.physics.shapeType, .prim)

        let projectionId = UUID()
        let draft = BuildStudioFeaturesDraft(
            animatedMesh: true,
            flexibleEnabled: true,
            flexible: FlexibleParams(softness: -1, gravity: 99, drag: 99, wind: -1, tension: -1, force: CameraVec3(x: 9, y: -9, z: 0.5)),
            lightEnabled: true,
            light: LightParams(colorR: 2, colorG: -1, colorB: .nan, intensity: 5, radius: 50, falloff: -2, cutoff: 500),
            lightImage: LightImageParams(texture: projectionId, fov: 9, focus: -99, ambiance: 4),
            reflectionProbeEnabled: true,
            reflectionProbe: ReflectionProbeParams(ambiance: 200, clipDistance: -5, volumeType: .box, isDynamic: true, isMirror: false),
            physics: BuildStudioPhysicsProperties(shapeType: .convexHull, gravityMultiplier: 100, friction: -10, density: 0, restitution: 5),
            physicalMaterial: .metal
        )

        XCTAssertEqual(draft.light.colorR, 1.0, accuracy: 0.0001)
        XCTAssertEqual(draft.light.colorG, 0.0, accuracy: 0.0001)
        XCTAssertEqual(draft.light.colorB, 1.0, accuracy: 0.0001)
        XCTAssertEqual(draft.light.intensity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(draft.light.radius, lightMaxRadius, accuracy: 0.0001)
        XCTAssertEqual(draft.light.falloff, lightMinFalloff, accuracy: 0.0001)
        XCTAssertEqual(draft.light.cutoff, lightMaxCutoff, accuracy: 0.0001)

        XCTAssertEqual(draft.lightImage.texture, projectionId)
        XCTAssertEqual(draft.lightImage.fov, BuildStudioFeaturesDraft.maxLightImageFov, accuracy: 0.0001)
        XCTAssertEqual(draft.lightImage.focus, BuildStudioFeaturesDraft.minLightImageFocus, accuracy: 0.0001)
        XCTAssertEqual(draft.lightImage.ambiance, BuildStudioFeaturesDraft.maxLightImageAmbiance, accuracy: 0.0001)

        XCTAssertEqual(draft.physics.shapeType, .convexHull)
        XCTAssertEqual(draft.physics.gravityMultiplier, BuildStudioPhysicsProperties.maxGravityMultiplier, accuracy: 0.0001)
        XCTAssertEqual(draft.physics.friction, BuildStudioPhysicsProperties.minFriction, accuracy: 0.0001)
        XCTAssertEqual(draft.physics.density, BuildStudioPhysicsProperties.minDensity, accuracy: 0.0001)
        XCTAssertEqual(draft.physics.restitution, BuildStudioPhysicsProperties.maxRestitution, accuracy: 0.0001)

        XCTAssertEqual(draft.encodedAnimatedMeshBytes(), [1, 0, 0, 0])
        XCTAssertEqual(draft.encodedFlexibleBytes().count, 16)
        XCTAssertEqual(draft.encodedLightBytes().count, 16)
        XCTAssertEqual(draft.encodedLightImageBytes().count, 28)
        XCTAssertEqual(draft.encodedReflectionProbeBytes().count, 9)
    }

    @MainActor
    func testCommerceInventoryStoreFeaturesDispatchGuardsAndApplyAll() {
        let store = CommerceInventoryStore()
        let draft = BuildStudioFeaturesDraft(
            animatedMesh: true,
            flexibleEnabled: true,
            lightEnabled: true,
            light: LightParams(colorR: 1, colorG: 0.8, colorB: 0.5, intensity: 0.9, radius: 8, falloff: 0.75, cutoff: 0),
            lightImage: LightImageParams(texture: UUID(), fov: 1.5, focus: 2.0, ambiance: 0.2),
            reflectionProbeEnabled: true,
            physics: BuildStudioPhysicsProperties(shapeType: .convexHull, gravityMultiplier: 1.2, friction: 0.8, density: 500, restitution: 0.3),
            physicalMaterial: .glass
        )

        // Rejected without active session
        XCTAssertFalse(store.updateObjectExtraParams(localId: 100, paramType: BuildStudioExtraParamType.light, inUse: true, data: draft.encodedLightBytes()))
        XCTAssertFalse(store.setObjectMaterial(localId: 100, material: .glass))
        XCTAssertFalse(store.updateObjectPhysics(localId: 100, flags: BuildStudioObjectFlags(), physics: draft.physics))
        XCTAssertFalse(store.applyObjectFeatures(localId: 100, flags: BuildStudioObjectFlags(), draft: draft))

        store.bindSession(gridKey: "secondlife", name: "Builder", agentId: UUID())

        var dispatchedExtraParamTypes: [Int] = []
        var dispatchedMaterial: Int?
        var dispatchedPhysics: BuildStudioPhysicsProperties?

        store.onUpdateObjectExtraParams = { _, paramType, _, _ in
            dispatchedExtraParamTypes.append(paramType)
            return true
        }
        store.onSetObjectMaterial = { _, material in
            dispatchedMaterial = material
            return true
        }
        store.onUpdateObjectPhysics = { _, _, physics in
            dispatchedPhysics = physics
            return true
        }

        // Rejected for invalid localId <= 0
        XCTAssertFalse(store.updateObjectExtraParams(localId: 0, paramType: BuildStudioExtraParamType.light, inUse: true, data: []))
        XCTAssertFalse(store.setObjectMaterial(localId: -1, material: .stone))
        XCTAssertFalse(store.updateObjectPhysics(localId: 0, flags: BuildStudioObjectFlags(), physics: draft.physics))
        XCTAssertFalse(store.applyObjectFeatures(localId: 0, flags: BuildStudioObjectFlags(), draft: draft))

        // Full apply dispatches all 5 extra-param types, material, and physics
        XCTAssertTrue(store.applyObjectFeatures(localId: 4242, flags: BuildStudioObjectFlags(physical: true), draft: draft))
        XCTAssertEqual(
            dispatchedExtraParamTypes,
            [
                BuildStudioExtraParamType.extendedMesh,
                BuildStudioExtraParamType.flexible,
                BuildStudioExtraParamType.light,
                BuildStudioExtraParamType.lightImage,
                BuildStudioExtraParamType.reflectionProbe,
            ]
        )
        XCTAssertEqual(dispatchedMaterial, BuildStudioPhysicalMaterial.glass.rawValue)
        XCTAssertEqual(dispatchedPhysics, draft.physics.clamped())
    }

    // s1816: wizard entry shows only with supplied
    // closures on the Create tab; presentation also
    // requires a connected session (c933 root policy).
    func testBuildStudioWizardPlacementPolicy() {
        typealias P = BuildStudioWizardPlacementPolicy
        XCTAssertTrue(P.showsEntry(
            hasClosures: true, selectedTab: .create
        ))
        XCTAssertFalse(P.showsEntry(
            hasClosures: false, selectedTab: .create
        ))
        XCTAssertFalse(P.showsEntry(
            hasClosures: true, selectedTab: .general
        ))
        XCTAssertTrue(P.canPresent(
            isConnected: true, selectedTab: .create
        ))
        XCTAssertFalse(P.canPresent(
            isConnected: false, selectedTab: .create
        ))
        XCTAssertFalse(P.canPresent(
            isConnected: true, selectedTab: .texture
        ))
    }

    // s1819: preflight supplier maps the live parcel
    // snapshot into the policy; unreported flags read as
    // parcel unavailable, capacity/owner rules stay the
    // policy's.
    func testStudioPlanPreflightSupplier() {
        let selfId = UUID()
        let plan = StudioPlan(
            name: "Plan", prims: [], rootIndex: 0,
            localTextures: []
        )
        let noFlags = StudioPlanPreflightSupplier(
            isConnected: true,
            parcel: ParcelSnapshot(
                localId: 7, name: "Lot", ownerId: selfId
            ),
            selfId: selfId, activeGroupId: nil,
            rlvaAllowsRez: true
        )
        XCTAssertNil(noFlags.preflightParcel)
        XCTAssertTrue(noFlags.preflight(for: plan).blockers
            .contains(.parcelUnavailable))
        let owned = StudioPlanPreflightSupplier(
            isConnected: true,
            parcel: ParcelSnapshot(
                localId: 7, name: "Lot", ownerId: selfId,
                flags: 0, maxPrims: 100, totalPrims: 90
            ),
            selfId: selfId, activeGroupId: nil,
            rlvaAllowsRez: true
        )
        let result = owned.preflight(for: plan)
        XCTAssertTrue(result.canCreateObjects)
        XCTAssertEqual(result.remainingPrims, 10)
        XCTAssertEqual(result.parcelName, "Lot")
        XCTAssertNotNil(owned.preflightClosure(plan))
    }

    // s1820: rez-session supplier dispatches prims in
    // plan order, awaits each new root localId, links
    // root-first; cancel before start rezzes nothing.
    @MainActor
    func testStudioPlanRezSessionSupplier() async {
        func prim(
            _ name: String,
            _ preset: StudioPlanPrimPreset
        ) -> StudioPlanPrimBody {
            StudioPlanPrimBody(
                name: name, description: "",
                preset: preset,
                params: StudioPlanPrimParams(),
                positionOffset: StudioPlanVec3(
                    x: 1, y: 0, z: 0
                ),
                rotation: .identity,
                scale: StudioPlanVec3(x: 1, y: 1, z: 1),
                flags: StudioPlanPrimFlags(),
                light: nil, lightImage: nil,
                flexible: nil, textures: nil
            )
        }
        let plan = StudioPlan(
            name: "Plan",
            prims: [prim("A", .box), prim("B", .cylinder)],
            rootIndex: 1, localTextures: []
        )
        var created: [PrimCreationPreset] = []
        var roots: [Int64] = [10]
        var linkedIds: [Int64] = []
        var phases: [StudioPlanRezPhase] = []
        let supplier = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { preset, _, _ in
                created.append(preset)
                roots.append(Int64(20 + created.count))
                return true
            },
            rootLocalIds: { roots },
            linkObjects: { ids in
                linkedIds = ids
                return true
            },
            sleepMs: { _ in }
        )
        let outcome = await supplier.rez(
            plan: plan, uploadLocalTextures: true,
            prequoted: nil
        ) { phases.append($0.phase) }
        XCTAssertEqual(
            outcome,
            .completed(
                rezzedCount: 2, linked: true,
                uploadedTexturesCount: 0,
                localIds: [21, 22]
            )
        )
        XCTAssertEqual(created, [.box, .cylinder])
        XCTAssertEqual(linkedIds, [22, 21])
        XCTAssertEqual(
            phases, [.rezzingPrims, .rezzingPrims, .linking]
        )
        supplier.cancel()
        let cancelled = await supplier.rez(
            plan: plan, uploadLocalTextures: false,
            prequoted: nil
        )
        XCTAssertEqual(
            cancelled,
            .cancelled(rezzedCount: 0, localIds: [])
        )
    }

    // s1821: applyPrim dispatches shape, transform,
    // name, description, flags in Android order, all
    // of them even when one reports false, with the
    // PrimParams shape mapping (twist turns to degrees,
    // pathScale to hole size).
    @MainActor
    func testStudioPlanPrimApplier() {
        var params = StudioPlanPrimParams()
        params.twist = 0.5
        params.twistBegin = -0.25
        params.pathScaleX = 0.8
        params.pathScaleY = 0.4
        var flags = StudioPlanPrimFlags()
        flags.usePhysics = true
        flags.isTemporary = true
        flags.isPhantom = true
        flags.castShadows = true
        let prim = StudioPlanPrimBody(
            name: "Prim", description: "Desc",
            preset: .box, params: params,
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 2, y: 3, z: 4),
            flags: flags, light: nil, lightImage: nil,
            flexible: nil, textures: nil
        )
        var order: [String] = []
        var seenShape: BuildStudioPrimShapeDraft?
        var seenTransform: BuildStudioObjectTransform?
        var seenFlags: BuildStudioObjectFlags?
        let applier = StudioPlanPrimApplier(
            updateShape: { _, shape in
                order.append("shape")
                seenShape = shape
                return false
            },
            updateTransform: { _, transform in
                order.append("transform")
                seenTransform = transform
                return true
            },
            setName: { _, _ in
                order.append("name")
                return true
            },
            setDescription: { _, _ in
                order.append("description")
                return true
            },
            updateFlags: { _, objectFlags in
                order.append("flags")
                seenFlags = objectFlags
                return true
            }
        )
        let applied = applier.apply(
            localId: 42, prim: prim,
            target: SIMD3<Float>(10, 20, 30)
        )
        XCTAssertFalse(applied)
        XCTAssertEqual(
            order,
            ["shape", "transform", "name",
             "description", "flags"]
        )
        XCTAssertEqual(
            seenShape?.twistEndDegrees ?? 0, 90,
            accuracy: 0.001
        )
        XCTAssertEqual(
            seenShape?.twistBeginDegrees ?? 0, -45,
            accuracy: 0.001
        )
        XCTAssertEqual(
            seenShape?.holeSizeX ?? 0, 0.8,
            accuracy: 0.001
        )
        XCTAssertEqual(
            seenTransform?.position,
            SIMD3<Float>(10, 20, 30)
        )
        XCTAssertEqual(
            seenTransform?.scale,
            SIMD3<Float>(2, 3, 4)
        )
        XCTAssertEqual(seenFlags?.physical, true)
        XCTAssertEqual(seenFlags?.temporary, true)
        XCTAssertEqual(seenFlags?.phantom, true)
        XCTAssertEqual(seenFlags?.castsShadows, true)
        XCTAssertEqual(seenFlags?.locked, false)
    }

    // s1822: light / spotlight lightImage / flexible
    // sections dispatch per-section extra-params after
    // flags in Android order; absent sections and a
    // non-spotlight lightImage dispatch nothing.
    @MainActor
    func testStudioPlanPrimApplierExtraParams() {
        var order: [String] = []
        var seen: [(Int, Bool, Int)] = []
        let applier = StudioPlanPrimApplier(
            updateShape: { _, _ in
                order.append("shape")
                return true
            },
            updateTransform: { _, _ in
                order.append("transform")
                return true
            },
            setName: { _, _ in
                order.append("name")
                return true
            },
            setDescription: { _, _ in
                order.append("description")
                return true
            },
            updateFlags: { _, _ in
                order.append("flags")
                return true
            },
            updateExtraParams: {
                _, paramType, inUse, data in
                order.append("extra")
                seen.append(
                    (paramType, inUse, data.count)
                )
                return true
            }
        )
        let prim = StudioPlanPrimBody(
            name: "Lamp", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(),
            light: StudioPlanLight(),
            lightImage: StudioPlanLightImage(
                texture: UUID()
            ),
            flexible: StudioPlanFlexible(),
            textures: nil
        )
        XCTAssertTrue(
            applier.apply(
                localId: 7, prim: prim,
                target: SIMD3<Float>(1, 2, 3)
            )
        )
        XCTAssertEqual(
            order,
            ["shape", "transform", "name",
             "description", "flags", "extra", "extra",
             "extra"]
        )
        XCTAssertEqual(
            seen.map { $0.0 },
            [BuildStudioExtraParamType.light,
             BuildStudioExtraParamType.lightImage,
             BuildStudioExtraParamType.flexible]
        )
        XCTAssertEqual(seen.map { $0.1 }, [true, true, true])
        XCTAssertEqual(seen.map { $0.2 }, [16, 28, 16])
        // Non-spotlight lightImage alone: no dispatch,
        // still applied (Android sends nothing either).
        order = []
        seen = []
        let plain = StudioPlanPrimBody(
            name: "Plain", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(),
            light: nil,
            lightImage: StudioPlanLightImage(
                texture: nil
            ),
            flexible: nil, textures: nil
        )
        XCTAssertTrue(
            applier.apply(
                localId: 8, prim: plain,
                target: SIMD3<Float>(1, 2, 3)
            )
        )
        XCTAssertEqual(
            order,
            ["shape", "transform", "name",
             "description", "flags"]
        )
        XCTAssertTrue(seen.isEmpty)
    }

    // c961: closures assembly wires preflight + rez +
    // applier into the wizard closures; caller-set rez
    // hooks are never overwritten, quote stays the
    // caller's.
    @MainActor
    func testStudioPlanWizardClosuresAssembly() async {
        let selfId = UUID()
        let prim = StudioPlanPrimBody(
            name: "Prim", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(),
            light: nil, lightImage: nil,
            flexible: nil, textures: nil
        )
        let plan = StudioPlan(
            name: "Plan", prims: [prim], rootIndex: 0,
            localTextures: []
        )
        let preflight = StudioPlanPreflightSupplier(
            isConnected: true,
            parcel: ParcelSnapshot(
                localId: 7, name: "Lot", ownerId: selfId,
                flags: 0, maxPrims: 100, totalPrims: 90
            ),
            selfId: selfId, activeGroupId: nil,
            rlvaAllowsRez: true
        )
        var roots: [Int64] = [10]
        let rez = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                roots.append(21)
                return true
            },
            rootLocalIds: { roots },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        var order: [String] = []
        let applier = StudioPlanPrimApplier(
            updateShape: { _, _ in
                order.append("shape")
                return true
            },
            updateTransform: { _, _ in
                order.append("transform")
                return true
            },
            setName: { _, _ in
                order.append("name")
                return true
            },
            setDescription: { _, _ in
                order.append("description")
                return true
            },
            updateFlags: { _, _ in
                order.append("flags")
                return true
            }
        )
        let closures = RezStudioPlanWizardClosures(
            preflight: preflight, rez: rez,
            applier: applier,
            onQuote: { _ in throw CancellationError() }
        )
        XCTAssertEqual(
            closures.preflightForPlan(plan)?.canCreateObjects,
            true
        )
        XCTAssertNotNil(rez.preflight)
        XCTAssertNotNil(rez.applyPrim)
        do {
            _ = try await closures.onQuote(plan)
            XCTFail("caller quote must be the one called")
        } catch is CancellationError {
        } catch {
            XCTFail("unexpected quote error \(error)")
        }
        let outcome = await closures.onRez(
            plan, false, nil
        ) { _ in }
        XCTAssertEqual(
            outcome,
            .completed(
                rezzedCount: 1, linked: false,
                uploadedTexturesCount: 0, localIds: [21]
            )
        )
        XCTAssertEqual(
            order,
            ["shape", "transform", "name",
             "description", "flags"]
        )
        closures.onCancelRez()
        let cancelled = await closures.onRez(
            plan, false, nil
        ) { _ in }
        XCTAssertEqual(
            cancelled,
            .cancelled(rezzedCount: 0, localIds: [])
        )
    }

    // s1823: applier texture entry dispatches after
    // flexible only when present, faces mapped onto
    // the wire TextureEntry; unwired verb fails closed.
    @MainActor
    func testStudioPlanPrimApplierTextures() {
        var order: [String] = []
        var seen: TextureEntry?
        let applier = StudioPlanPrimApplier(
            updateShape: { _, _ in
                order.append("shape")
                return true
            },
            updateTransform: { _, _ in
                order.append("transform")
                return true
            },
            setName: { _, _ in
                order.append("name")
                return true
            },
            setDescription: { _, _ in
                order.append("description")
                return true
            },
            updateFlags: { _, _ in
                order.append("flags")
                return true
            },
            updateExtraParams: { _, _, _, _ in
                order.append("extra")
                return true
            },
            updateTextureEntry: { _, entry in
                order.append("textures")
                seen = entry
                return true
            }
        )
        let defaultId = UUID()
        let faceId = UUID()
        var face = StudioPlanFaceAppearance()
        face.textureId = faceId
        face.bumpiness = 3
        face.shininess = 2
        face.fullbright = true
        var entry = StudioPlanTextureEntry()
        entry.defaultFace.textureId = defaultId
        entry.faces = [2: face]
        let prim = StudioPlanPrimBody(
            name: "Textured", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(),
            light: nil, lightImage: nil,
            flexible: StudioPlanFlexible(),
            textures: entry
        )
        XCTAssertTrue(
            applier.apply(
                localId: 9, prim: prim,
                target: SIMD3<Float>(1, 2, 3)
            )
        )
        XCTAssertEqual(
            order,
            ["shape", "transform", "name",
             "description", "flags", "extra",
             "textures"]
        )
        XCTAssertEqual(seen?.defaultFace.textureId, defaultId)
        XCTAssertEqual(seen?.face(2).textureId, faceId)
        XCTAssertEqual(seen?.face(2).bump, 3)
        XCTAssertEqual(seen?.face(2).shiny, 2)
        XCTAssertEqual(seen?.face(2).fullbright, true)
        XCTAssertEqual(seen?.face(0).textureId, defaultId)
        // Unwired texture verb: present section fails
        // closed instead of reporting applied.
        let unwired = StudioPlanPrimApplier(
            updateShape: { _, _ in true },
            updateTransform: { _, _ in true },
            setName: { _, _ in true },
            setDescription: { _, _ in true },
            updateFlags: { _, _ in true }
        )
        XCTAssertFalse(
            unwired.apply(
                localId: 9, prim: prim,
                target: SIMD3<Float>(1, 2, 3)
            )
        )
    }

    // s1824: deselect dispatches after applyPrim only
    // for a matched prim whose needsDeselect signal is
    // true (Android kt:1741-1743); defaults deselect
    // nothing.
    @MainActor
    func testStudioPlanRezSessionDeselect() async {
        func prim(_ name: String) -> StudioPlanPrimBody {
            StudioPlanPrimBody(
                name: name, description: "",
                preset: .box,
                params: StudioPlanPrimParams(),
                positionOffset: .zero,
                rotation: .identity,
                scale: StudioPlanVec3(x: 1, y: 1, z: 1),
                flags: StudioPlanPrimFlags(),
                light: nil, lightImage: nil,
                flexible: nil, textures: nil
            )
        }
        let plan = StudioPlan(
            name: "Plan",
            prims: [prim("A"), prim("B")],
            rootIndex: 0, localTextures: []
        )
        var roots: [Int64] = [10]
        var order: [String] = []
        let supplier = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                roots.append(Int64(20 + roots.count))
                return true
            },
            rootLocalIds: { roots },
            applyPrim: { localId, _, _ in
                order.append("apply\(localId)")
            },
            needsDeselect: { $0 == 21 },
            deselectObject: { localId in
                order.append("deselect\(localId)")
            },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        let outcome = await supplier.rez(
            plan: plan, uploadLocalTextures: false,
            prequoted: nil
        )
        XCTAssertEqual(
            outcome,
            .completed(
                rezzedCount: 2, linked: true,
                uploadedTexturesCount: 0,
                localIds: [21, 22]
            )
        )
        XCTAssertEqual(
            order,
            ["apply21", "deselect21", "apply22"]
        )
    }

    // c962: scene adapter root filter keeps only
    // parentless non-avatar unattached prims, and the
    // factory over a disconnected store blocks rez at
    // preflight instead of dispatching verbs.
    @MainActor
    func testRezWizardSceneAdapter() async {
        func prim(
            _ localId: Int64, parentId: Int64 = 0,
            isAvatar: Bool = false,
            attachmentPoint: Int = 0
        ) -> WorldRenderPrim {
            WorldRenderPrim(
                localId: localId, name: "P",
                position: .zero, isAvatar: isAvatar,
                parentId: parentId,
                attachmentPoint: attachmentPoint
            )
        }
        XCTAssertEqual(
            RezStudioPlanWizardSceneAdapter.rootLocalIds(
                from: [
                    prim(10), prim(11, parentId: 10),
                    prim(12, isAvatar: true),
                    prim(13, attachmentPoint: 1),
                    prim(0), prim(10), prim(14),
                ]
            ),
            [10, 14]
        )
        let store = CommerceInventoryStore()
        let closures =
            RezStudioPlanWizardSceneAdapter.closures(
                store: store,
                anchor: SIMD3<Float>(128, 128, 30),
                parcel: nil, selfId: nil,
                activeGroupId: nil,
                rlvaAllowsRez: true,
                scenePrims: { [prim(10)] }
            )
        let plan = StudioPlan(
            name: "Plan",
            prims: [StudioPlanPrimBody(
                name: "A", description: "",
                preset: .box,
                params: StudioPlanPrimParams(),
                positionOffset: .zero,
                rotation: .identity,
                scale: StudioPlanVec3(x: 1, y: 1, z: 1),
                flags: StudioPlanPrimFlags(),
                light: nil, lightImage: nil,
                flexible: nil, textures: nil
            )],
            rootIndex: 0, localTextures: []
        )
        XCTAssertEqual(
            closures.preflightForPlan(plan)?.canRez,
            false
        )
        let outcome = await closures.onRez(
            plan, false, nil
        ) { _ in }
        if case .blocked = outcome {
        } else {
            XCTFail("expected blocked, got outcome")
        }
        closures.onCancelRez()
    }

    // s1825: anchored host entry -- nil anchor hides
    // the wizard (nil closures), present anchor builds
    // closures whose disconnected preflight blocks rez.
    @MainActor
    func testRezWizardClosuresIfAnchored() {
        let store = CommerceInventoryStore()
        XCTAssertNil(
            RezStudioPlanWizardSceneAdapter
                .closuresIfAnchored(
                    store: store,
                    anchor: nil,
                    parcel: nil, selfId: nil,
                    activeGroupId: nil,
                    rlvaAllowsRez: true,
                    scenePrims: { [] }
                )
        )
        let closures =
            RezStudioPlanWizardSceneAdapter
                .closuresIfAnchored(
                    store: store,
                    anchor: SIMD3<Float>(128, 128, 30),
                    parcel: nil, selfId: nil,
                    activeGroupId: nil,
                    rlvaAllowsRez: true,
                    scenePrims: { [] }
                )
        XCTAssertNotNil(closures)
        closures?.onCancelRez()
    }
}

/// Mirror cycle 975: c974 staged tests landed with the
/// policy. Rez caller wiring still owed. UNVERIFIED.
final class StudioPlanLocalTexturePromotionTests: XCTestCase {
    private func localId(_ suffix: String) -> UUID {
        // Synthetic local namespace (4c504c54-4c54-4...).
        UUID(uuidString: "4c504c54-4c54-4\(suffix)")!
    }

    func testEmptyReferencedIsNotNeeded() async {
        var uploads = 0
        let outcome = await StudioPlanLocalTexturePromotion.run(
            referenced: [],
            upload: { _ in uploads += 1; return UUID() },
            promote: { _, _ in }
        )
        XCTAssertEqual(outcome, .notNeeded)
        XCTAssertTrue(outcome.mayRez)
        XCTAssertEqual(uploads, 0)
    }

    func testPromotesInOrderDeduped() async {
        let a = localId("001-8001-000000000001")
        let b = localId("002-8002-000000000002")
        let serverA = UUID()
        let serverB = UUID()
        var promoted: [UUID] = []
        let outcome = await StudioPlanLocalTexturePromotion.run(
            referenced: [a, b, a],
            upload: { $0 == a ? serverA : serverB },
            promote: { local, _ in promoted.append(local) }
        )
        XCTAssertEqual(promoted, [a, b])
        XCTAssertEqual(
            outcome,
            .promoted([
                .init(localId: a, serverAssetId: serverA),
                .init(localId: b, serverAssetId: serverB),
            ])
        )
        XCTAssertEqual(outcome.remaining(referenced: [a, b]), [])
    }

    func testFailureStopsAndBlocksRez() async {
        let a = localId("001-8001-000000000001")
        let b = localId("002-8002-000000000002")
        let c = localId("003-8003-000000000003")
        var promoted: [UUID] = []
        let outcome = await StudioPlanLocalTexturePromotion.run(
            referenced: [a, b, c],
            upload: { $0 == a ? UUID() : nil },
            promote: { local, _ in promoted.append(local) }
        )
        XCTAssertEqual(promoted, [a])
        XCTAssertFalse(outcome.mayRez)
        XCTAssertEqual(outcome.remaining(referenced: [a, b, c]), [b, c])
    }

    func testSyntheticServerIdNeverPromoted() async {
        let a = localId("001-8001-000000000001")
        var promoted = 0
        let outcome = await StudioPlanLocalTexturePromotion.run(
            referenced: [a],
            upload: { _ in self.localId("009-8009-000000000009") },
            promote: { _, _ in promoted += 1 }
        )
        XCTAssertEqual(promoted, 0)
        XCTAssertFalse(outcome.mayRez)
    }
}

/// Session 1841: rez caller wiring for local-texture
/// upload -- sequencer runs before prims, plan refs
/// rewritten, failure / missing verb fail closed with
/// zero prims created. UNVERIFIED-ON-APPLE.
final class StudioPlanRezLocalTextureUploadTests: XCTestCase {
    @MainActor
    func testUploadPromoteRewriteThenRez() async {
        let a = UUID(uuidString:
            "4c504c54-4c54-4000-8000-00000000000a")!
        let b = UUID(uuidString:
            "4c504c54-4c54-4000-8000-00000000000b")!
        let serverA = UUID()
        let serverB = UUID()
        var entry = StudioPlanTextureEntry()
        entry.defaultFace.textureId = a
        var face = StudioPlanFaceAppearance()
        face.textureId = b
        face.glow = 0.25
        entry.faces[2] = face
        let prim = StudioPlanPrimBody(
            name: "Root", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(), light: nil,
            lightImage: StudioPlanLightImage(texture: a),
            flexible: nil, textures: entry
        )
        let plan = StudioPlan(
            name: "Forge", prims: [prim], rootIndex: 0,
            localTextures: [
                StudioPlanLocalTexture(
                    localTextureId: a, name: "A",
                    imageBytes: Data([1])
                ),
                StudioPlanLocalTexture(
                    localTextureId: b, name: "B",
                    imageBytes: Data([2])
                ),
            ]
        )
        var promoted: [UUID] = []
        var applied: [StudioPlanPrimBody] = []
        var roots: [Int64] = [10]
        let supplier = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                roots.append(21)
                return true
            },
            rootLocalIds: { roots },
            applyPrim: { _, body, _ in applied.append(body) },
            uploadLocalTexture: { _, localId in
                localId == a ? serverA : serverB
            },
            promoteLocalTexture: { localId, _ in
                promoted.append(localId)
            },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        let outcome = await supplier.rez(
            plan: plan, uploadLocalTextures: true,
            prequoted: nil
        )
        XCTAssertEqual(
            outcome,
            .completed(
                rezzedCount: 1, linked: false,
                uploadedTexturesCount: 2, localIds: [21]
            )
        )
        XCTAssertEqual(promoted, [a, b])
        XCTAssertEqual(applied.count, 1)
        XCTAssertEqual(
            applied.first?.textures?.defaultFace.textureId,
            serverA
        )
        XCTAssertEqual(
            applied.first?.textures?.faces[2]?.textureId,
            serverB
        )
        XCTAssertEqual(
            applied.first?.textures?.faces[2]?.glow, 0.25
        )
        XCTAssertEqual(
            applied.first?.lightImage?.texture, serverA
        )
        // Failure on the second upload: no prim created,
        // first promotion stays (retry needs only b).
        var created = 0
        var promotedOnFailure: [UUID] = []
        let failing = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                created += 1
                return true
            },
            rootLocalIds: { [10] },
            uploadLocalTexture: { _, localId in
                localId == a ? serverA : nil
            },
            promoteLocalTexture: { localId, _ in
                promotedOnFailure.append(localId)
            },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        let failed = await failing.rez(
            plan: plan, uploadLocalTextures: true,
            prequoted: nil
        )
        XCTAssertEqual(
            failed,
            .failed(
                rezzedCount: 0, localIds: [],
                failure: .unexpectedError
            )
        )
        XCTAssertEqual(created, 0)
        XCTAssertEqual(promotedOnFailure, [a])
        // No upload verb wired: pre-s1841 fail-closed.
        let unwired = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                created += 1
                return true
            },
            rootLocalIds: { [10] },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        let closed = await unwired.rez(
            plan: plan, uploadLocalTextures: true,
            prequoted: nil
        )
        XCTAssertEqual(
            closed,
            .failed(
                rezzedCount: 0, localIds: [],
                failure: .unexpectedError
            )
        )
        XCTAssertEqual(created, 0)
    }
}

/// Session 1844: missing bundled payload fails typed
/// before any upload or prim (Android 47573f03); the
/// upload opt-out still rezzes sanitized.
/// UNVERIFIED-ON-APPLE.
final class StudioPlanRezMissingPayloadTests: XCTestCase {
    @MainActor
    func testMissingPayloadFailsBeforeUploadOrRez() async {
        let a = UUID(uuidString:
            "4c504c54-4c54-4000-8000-00000000000a")!
        let b = UUID(uuidString:
            "4c504c54-4c54-4000-8000-00000000000b")!
        var entry = StudioPlanTextureEntry()
        entry.defaultFace.textureId = a
        var face = StudioPlanFaceAppearance()
        face.textureId = b
        entry.faces[2] = face
        let prim = StudioPlanPrimBody(
            name: "Root", description: "",
            preset: .box, params: StudioPlanPrimParams(),
            positionOffset: .zero, rotation: .identity,
            scale: StudioPlanVec3(x: 1, y: 1, z: 1),
            flags: StudioPlanPrimFlags(), light: nil,
            lightImage: nil, flexible: nil, textures: entry
        )
        let plan = StudioPlan(
            name: "Forge", prims: [prim], rootIndex: 0,
            localTextures: [
                StudioPlanLocalTexture(
                    localTextureId: a, name: "A",
                    imageBytes: Data([1])
                )
            ]
        )
        // Policy: b resolves on neither side.
        XCTAssertEqual(
            StudioPlanQuotePolicy.missingPayloadIds(
                plan: plan
            ), [b]
        )
        var uploads = 0
        var created = 0
        var roots: [Int64] = [10]
        let supplier = StudioPlanRezSessionSupplier(
            anchor: SIMD3<Float>(128, 128, 30),
            isConnected: { true },
            createPrim: { _, _, _ in
                created += 1
                roots.append(21)
                return true
            },
            rootLocalIds: { roots },
            uploadLocalTexture: { _, _ in
                uploads += 1
                return UUID()
            },
            missingLocalTexturePayloads: { plan, _ in
                StudioPlanQuotePolicy.missingPayloadIds(
                    plan: plan
                )
            },
            linkObjects: { _ in true },
            sleepMs: { _ in }
        )
        let outcome = await supplier.rez(
            plan: plan, uploadLocalTextures: true,
            prequoted: nil
        )
        XCTAssertEqual(
            outcome,
            .failed(
                rezzedCount: 0, localIds: [],
                failure: .missingBundledAssetPayload(
                    missingTextureIds: [b]
                )
            )
        )
        // No upload fee spent on resolvable a, no prim.
        XCTAssertEqual(uploads, 0)
        XCTAssertEqual(created, 0)
        XCTAssertTrue(
            StudioPlanFailureLabels.english.message(
                for: .missingBundledAssetPayload(
                    missingTextureIds: [b]
                )
            ).contains("1 referenced")
        )
        // Explicit opt-out still rezzes sanitized.
        let optedOut = await supplier.rez(
            plan: plan, uploadLocalTextures: false,
            prequoted: nil
        )
        XCTAssertEqual(
            optedOut,
            .completed(
                rezzedCount: 1, linked: false,
                uploadedTexturesCount: 0, localIds: [21]
            )
        )
    }
}
