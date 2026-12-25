// XCTest mirror of RendererCrashSafetyVectors.py (cycle 427,
// STAGED). Apple proof pending — no Xcode on this VM.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class RendererCrashSafetyPolicyTests: XCTestCase {
    private struct FakeInstance: Equatable {
        var name: String
        var nativeHandle: Int64
    }

    // Android FilamentRendererSafetyTest #71, 1:1.
    func testRefusedDestroyKeepsInstanceRetired() {
        let stillInUse = FakeInstance(name: "prim_lit#in-use", nativeHandle: 0xABCD_0001)
        let free = FakeInstance(name: "prim_lit#free", nativeHandle: 0xABCD_0002)
        var retired = [stillInUse, free]
        var removed: [FakeInstance] = []
        let reclaimed = MaterialRetirementLogic.reclaimUnused(
            retired: &retired,
            activeNativeObjects: [],
            nativeObjectOf: { $0.nativeHandle },
            onRemoveRetired: { removed.append($0) },
            onDestroy: { $0 != stillInUse }
        )
        XCTAssertEqual(reclaimed, 1)
        XCTAssertEqual(retired, [stillInUse])
        XCTAssertEqual(removed, [free], "tracking purge only for destroyed")
        let secondPass = MaterialRetirementLogic.reclaimUnused(
            retired: &retired,
            activeNativeObjects: [],
            nativeObjectOf: { $0.nativeHandle },
            onDestroy: { _ in true }
        )
        XCTAssertEqual(secondPass, 1)
        XCTAssertTrue(retired.isEmpty)
    }

    func testActiveAndZeroHandleHandling() {
        let bound = FakeInstance(name: "bound", nativeHandle: 0x1234)
        let stale = FakeInstance(name: "stale", nativeHandle: 0)
        var retired = [bound, stale]
        var removed: [FakeInstance] = []
        var destroyed: [FakeInstance] = []
        let reclaimed = MaterialRetirementLogic.reclaimUnused(
            retired: &retired,
            activeNativeObjects: [0x1234],
            nativeObjectOf: { $0.nativeHandle },
            onRemoveRetired: { removed.append($0) },
            onDestroy: { destroyed.append($0); return true }
        )
        XCTAssertEqual(reclaimed, 0)
        XCTAssertEqual(retired, [bound])
        XCTAssertEqual(removed, [stale])
        XCTAssertTrue(destroyed.isEmpty)
        var empty: [FakeInstance] = []
        XCTAssertEqual(MaterialRetirementLogic.reclaimUnused(
            retired: &empty, activeNativeObjects: [],
            nativeObjectOf: { $0.nativeHandle },
            onDestroy: { _ in true }
        ), 0)
    }

    func testDestroyRefusalLogsOnce() {
        var gate = DestroyRefusalLogGate()
        XCTAssertTrue(gate.shouldLogRefusal())
        XCTAssertFalse(gate.shouldLogRefusal())
        XCTAssertFalse(gate.shouldLogRefusal())
    }

    // Android FilamentRendererSafetyTest #51, 1:1.
    func testCameraInsideAllBlendHides() {
        let eye = CameraVec3(x: 128, y: 128, z: 30)
        let center = CameraVec3(x: 128, y: 128, z: 30)
        let half = CameraVec3(x: 0.05, y: 11, z: 17.5)
        XCTAssertTrue(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend", "prim_blend"],
            isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_lit"], isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend", "prim_lit"],
            isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend"], isAvatarOrAttachment: true,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend"], isAvatarOrAttachment: false,
            eye: CameraVec3(x: 100, y: 128, z: 30),
            center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: [], isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["hidden", "hidden"], isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertTrue(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend", "hidden"], isAvatarOrAttachment: false,
            eye: eye, center: center, halfExtents: half, worldRot: .identity
        ))
    }

    func testCameraInsideMarginAndTransition() {
        let center = CameraVec3(x: 0, y: 0, z: 0)
        let half = CameraVec3(x: 1, y: 1, z: 1)
        // 0.05 near margin: 1.05 hides, 1.06 does not.
        XCTAssertTrue(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend"], isAvatarOrAttachment: false,
            eye: CameraVec3(x: 1.05, y: 0, z: 0),
            center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertFalse(CameraInsideAlphaPolicy.shouldHide(
            shaderPaths: ["prim_blend"], isAvatarOrAttachment: false,
            eye: CameraVec3(x: 1.06, y: 0, z: 0),
            center: center, halfExtents: half, worldRot: .identity
        ))
        XCTAssertEqual(CameraInsideAlphaPolicy.transition(
            currentlyHidden: false, shouldHide: true
        ), .hideRemoveEntity)
        XCTAssertEqual(CameraInsideAlphaPolicy.transition(
            currentlyHidden: true, shouldHide: false
        ), .restoreAddEntity)
        XCTAssertEqual(CameraInsideAlphaPolicy.transition(
            currentlyHidden: true, shouldHide: true
        ), .none)
        XCTAssertEqual(CameraInsideAlphaPolicy.transition(
            currentlyHidden: false, shouldHide: false
        ), .none)
    }

    // Android SharedRenderResourcePoolTest, 1:1 (budget bytes in
    // place of Java heap; iOS unified memory, see policy header).
    func testEffectiveBudgetCappedByMemoryBudget() {
        let mb: Int64 = 1024 * 1024
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 256, memoryBudgetBytes: 256 * mb), 102)
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 256, memoryBudgetBytes: 1024 * mb), 256)
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 64, memoryBudgetBytes: 128 * mb), 64)
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 4096, memoryBudgetBytes: 8192 * mb), 1024)
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 0, memoryBudgetBytes: 8192 * mb), 64)
        XCTAssertEqual(effectiveVramBudgetMb(requestedMb: 512, memoryBudgetBytes: 0), 64)
        XCTAssertEqual(RenderPoolBudgetSplit.textureCapMb(effectiveMb: 102), 51)
        XCTAssertEqual(RenderPoolBudgetSplit.geometryCapMb(effectiveMb: 102), 34)
        XCTAssertEqual(RenderPoolBudgetSplit.textureCapMb(effectiveMb: 1024), 256)
        XCTAssertEqual(RenderPoolBudgetSplit.geometryCapMb(effectiveMb: 1024), 192)
    }

    func testBreadcrumbConsecutiveDedupe() {
        XCTAssertTrue(BreadcrumbDedupe.shouldSuppress(
            lastCategory: "region", lastSanitizedMessage: "Entered region X",
            category: "region", sanitizedMessage: "Entered region X"
        ))
        XCTAssertFalse(BreadcrumbDedupe.shouldSuppress(
            lastCategory: "region", lastSanitizedMessage: "Entered region X",
            category: "region", sanitizedMessage: "Entered region Y"
        ))
        XCTAssertFalse(BreadcrumbDedupe.shouldSuppress(
            lastCategory: "session", lastSanitizedMessage: "Entered region X",
            category: "region", sanitizedMessage: "Entered region X"
        ))
        XCTAssertFalse(BreadcrumbDedupe.shouldSuppress(
            lastCategory: nil, lastSanitizedMessage: nil,
            category: "region", sanitizedMessage: "Entered region X"
        ))
    }

    func testRegionBreadcrumbDistinctOnHandleAndName() {
        var gate = RegionBreadcrumbGate()
        XCTAssertEqual(gate.regionToBreadcrumb(handle: 7, name: "Alpha"), "Alpha")
        // ~1 s position-sync re-emissions: same pair, no breadcrumb.
        XCTAssertNil(gate.regionToBreadcrumb(handle: 7, name: "Alpha"))
        XCTAssertNil(gate.regionToBreadcrumb(handle: 7, name: "Alpha"))
        XCTAssertEqual(gate.regionToBreadcrumb(handle: 8, name: "Alpha"), "Alpha")
        XCTAssertEqual(gate.regionToBreadcrumb(handle: 8, name: "Beta"), "Beta")
        XCTAssertNil(gate.regionToBreadcrumb(handle: nil, name: nil))
        XCTAssertNil(gate.regionToBreadcrumb(handle: nil, name: nil))
        // Returning after a nil emission breadcrumbs again.
        XCTAssertEqual(gate.regionToBreadcrumb(handle: 8, name: "Beta"), "Beta")
        XCTAssertNil(gate.regionToBreadcrumb(handle: 9, name: "  "))
        XCTAssertNil(gate.regionToBreadcrumb(handle: 9, name: ""))
    }
}

final class ConstrainedVramCeiling1913Tests: XCTestCase {
    // Android a180a783 RenderMemoryBudgetTest rows,
    // translated: the caller-supplied unified-memory
    // budget stands in for heap/RAM ceilings, so a huge
    // budget is the 6/8 GiB + unknown-RAM case.
    func testConstrainedCapsHighRequestsAt256() {
        let mb: Int64 = 1024 * 1024
        XCTAssertEqual(
            RenderMemoryBudget.constrainedTierVramCeilingMb, 256)
        for requested in [512, 768, 1024] {
            XCTAssertEqual(
                effectiveVramBudgetMb(
                    requestedMb: requested,
                    memoryBudgetBytes: 8192 * mb,
                    deviceTier: .constrained),
                256, "requested \(requested)")
        }
    }

    func testConstrainedKeepsTighterCapsAndFloor() {
        let mb: Int64 = 1024 * 1024
        // 40% of 256 MiB = 102 MiB, tighter than 256.
        XCTAssertEqual(
            effectiveVramBudgetMb(
                requestedMb: 512, memoryBudgetBytes: 256 * mb,
                deviceTier: .constrained),
            102)
        // Minimum request and zero budget keep the 64 floor.
        XCTAssertEqual(
            effectiveVramBudgetMb(
                requestedMb: 64, memoryBudgetBytes: 8192 * mb,
                deviceTier: .constrained),
            64)
        XCTAssertEqual(
            effectiveVramBudgetMb(
                requestedMb: 512, memoryBudgetBytes: 0,
                deviceTier: .constrained),
            64)
    }

    func testStandardAndHighEndUncappedByTier() {
        let mb: Int64 = 1024 * 1024
        for tier in [DeviceTier.standard, .highEnd] {
            XCTAssertEqual(
                effectiveVramBudgetMb(
                    requestedMb: 1024,
                    memoryBudgetBytes: 8192 * mb,
                    deviceTier: tier),
                1024)
            XCTAssertEqual(
                effectiveVramBudgetMb(
                    requestedMb: 512,
                    memoryBudgetBytes: 1280 * mb,
                    deviceTier: tier),
                512)
        }
        // Two-argument form is unchanged (no tier cap).
        XCTAssertEqual(
            effectiveVramBudgetMb(
                requestedMb: 1024, memoryBudgetBytes: 8192 * mb),
            1024)
    }
}
