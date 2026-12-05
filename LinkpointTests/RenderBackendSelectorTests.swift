import Foundation
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

/// Mirror cycle 177 — 3D rendering backend selector (Android
/// `24c0ee3d`). The GLES half of the trunk commit has no iOS
/// target; these tests cover the iOS translation: the backend
/// enum, the Metal probe's pure pre-flight/fallback rules, the
/// shared culler / light budgeter / pose coordinator / diagnostics
/// concepts. The live `detectMetalCapability` Metal call is NOT
/// asserted here — it reads real hardware and has no stable
/// value in CI; the pure functions take the capability as an
/// argument so every rule is testable without a device.
final class RenderBackendSelectorTests: XCTestCase {

    // MARK: - Backend enum (trunk `RenderEngineBackend`)

    func testBackendByKey() {
        XCTAssertEqual(RenderBackend.byKey("metal"), .metal)
        XCTAssertEqual(RenderBackend.byKey("metal_reduced"), .metalReduced)
        XCTAssertEqual(RenderBackend.byKey("METAL_REDUCED"), .metalReduced)
        XCTAssertEqual(RenderBackend.byKey("opengl_es"), .metal)
        XCTAssertEqual(RenderBackend.byKey("filament"), .metal)
        XCTAssertEqual(RenderBackend.byKey(nil), .metal)
        XCTAssertEqual(RenderBackend.byKey(""), .metal)
        XCTAssertEqual(RenderBackend.default, .metal)
        XCTAssertEqual(RenderBackend.metal.label, "Metal (Filament)")
        XCTAssertEqual(RenderBackend.metalReduced.shortLabel, "Reduced")
    }

    // MARK: - Pre-flight (trunk `evaluatePreFlight`)

    private var capable: MetalCapability {
        MetalCapability(deviceAvailable: true, deviceName: "Apple Test GPU", supportsMetal3Features: true)
    }
    private var incapable: MetalCapability {
        MetalCapability(deviceAvailable: true, deviceName: "Old GPU", supportsMetal3Features: false)
    }

    func testPreFlightCapableDeviceNoFallback() {
        let status = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: capable)
        XCTAssertFalse(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metal)
        XCTAssertNil(status.fallbackReason)
        XCTAssertFalse(status.showFallbackBanner)
        XCTAssertEqual(status.capability.label, "Apple Test GPU · Metal 3")
    }

    func testPreFlightIncapableDeviceFallsBackToReducedMetal() {
        let status = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: incapable)
        XCTAssertTrue(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertEqual(status.requestedBackend, .metal)
        XCTAssertTrue(status.showFallbackBanner)
        XCTAssertTrue(status.fallbackReason?.contains("Reduced Metal") ?? false)
    }

    func testPreFlightNoDeviceFallsBack() {
        let status = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: .unavailable)
        XCTAssertTrue(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertEqual(status.capability.label, "Metal unavailable")
    }

    func testPreFlightReducedMetalNeverFallsBackFurther() {
        // Already on the reduced tier: nothing below it to fall to.
        let status = RenderBackendProbe.evaluatePreFlight(requested: .metalReduced, capability: .unavailable)
        XCTAssertFalse(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metalReduced)
    }

    func testDismissedNoticeHidesBanner() {
        var status = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: .unavailable)
        XCTAssertTrue(status.showFallbackBanner)
        status.noticeDismissed = true
        XCTAssertFalse(status.showFallbackBanner)
        XCTAssertTrue(status.fallbackOccurred)
    }

    // MARK: - Init-failure fallback (trunk `buildInitFailureFallback`)

    private struct Boom: Error {}

    func testInitFailureFallsBackToReducedMetal() {
        let status = RenderBackendProbe.buildInitFailureFallback(
            requested: .metal, capability: capable, error: Boom())
        XCTAssertTrue(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertTrue(status.fallbackReason?.contains("Reduced Metal") ?? false)
    }

    func testInitFailureOnReducedMetalStaysOnPlaceholder() {
        let status = RenderBackendProbe.buildInitFailureFallback(
            requested: .metalReduced, capability: capable, error: Boom())
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertTrue(status.fallbackReason?.contains("placeholder") ?? false)
    }

    func testCreateEngineSelectionMatchesPreFlight() {
        let (backend, status) = RenderBackendProbe.createEngineSelection(
            requested: .metal, capability: incapable)
        XCTAssertEqual(backend, .metalReduced)
        XCTAssertEqual(status.activeBackend, backend)
    }

    // MARK: - Scene culler (trunk `SharedSceneCuller`)

    private func input(
        _ id: Int64, avatar: Bool = false, selfAvatar: Bool = false,
        attachment: Bool = false, owner: Int64? = nil, distSq: Float = 100,
        isolated: Bool = false
    ) -> SceneDrawCandidateInput {
        SceneDrawCandidateInput(
            localId: id, isAvatar: avatar, isSelfAvatar: selfAvatar,
            isBodyAttachment: attachment, ownerAvatarLocalId: owner,
            distSq: distSq, isIsolated: isolated)
    }

    func testCullerDrawDistanceCullRecordsOwnerWithoutCounting() {
        // Draw distance 128 m: avatar at 200 m is culled, its id
        // recorded (pass 2 skips its attachments), but the avatar's
        // own distance cull does NOT increment `culled` — the trunk
        // counts only frustum culls and attachment-of-culled-owner
        // skips there. The 1 below comes from the attachment skip.
        let result = SceneCulling.collectCandidates(
            [input(1, avatar: true, distSq: 40_000),
             input(2, attachment: true, owner: 1, distSq: 100)],
            drawDistanceMeters: 128, selfLocalId: nil, isMouselook: false)
        XCTAssertEqual(result.avatarsCount, 1)
        XCTAssertEqual(result.candidates.count, 0)
        XCTAssertEqual(result.culledCount, 1)
        XCTAssertEqual(result.culledAvatarIds, [1])
        XCTAssertEqual(result.attachmentsCount, 0)

        // Avatar alone: distance cull records the id, counts 0.
        let alone = SceneCulling.collectCandidates(
            [input(1, avatar: true, distSq: 40_000)],
            drawDistanceMeters: 128, selfLocalId: nil, isMouselook: false)
        XCTAssertEqual(alone.culledCount, 0)
        XCTAssertEqual(alone.culledAvatarIds, [1])
    }

    func testCullerFrustumCullCountsAndNearGuardExempts() {
        // Avatar at 100 m² (10 m — beyond the 8 m guard) outside
        // the frustum is culled and counted; avatar at 36 m²
        // (6 m — inside the guard) is kept without a frustum test.
        let result = SceneCulling.collectCandidates(
            [input(1, avatar: true, distSq: 100),
             input(2, avatar: true, distSq: 36)],
            drawDistanceMeters: 512, selfLocalId: nil, isMouselook: false,
            intersectsFrustum: { id, _ in id != 1 })
        XCTAssertEqual(result.candidates.map { $0.localId }, [2])
        XCTAssertEqual(result.culledCount, 1)
        XCTAssertEqual(result.culledAvatarIds, [1])
    }

    func testCullerSortsTierThenDistance() {
        // Self avatar (tier 0) first, then nearby avatar (tier 1),
        // then prims (tier 2) nearest-first.
        let result = SceneCulling.collectCandidates(
            [input(10, distSq: 900),
             input(2, avatar: true, distSq: 400),
             input(1, avatar: true, selfAvatar: true, distSq: 100),
             input(11, distSq: 100)],
            drawDistanceMeters: 512, selfLocalId: 1, isMouselook: false)
        XCTAssertEqual(result.candidates.map { $0.localId }, [1, 2, 11, 10])
        XCTAssertEqual(result.candidates.map { $0.priorityTier }, [0, 1, 2, 2])
    }

    func testCullerJellyDolledOwnerAttachmentSkipped() {
        let result = SceneCulling.collectCandidates(
            [input(1, avatar: true, distSq: 100),
             input(2, attachment: true, owner: 1, distSq: 100),
             input(3, attachment: true, owner: 1, distSq: 100)],
            drawDistanceMeters: 512, selfLocalId: nil, isMouselook: false,
            jellyDolledLocalIds: [1])
        XCTAssertEqual(result.candidates.map { $0.localId }, [1])
        XCTAssertEqual(result.attachmentsCount, 0)
    }

    func testCullerIsolatedObjectBypassesDistanceCut() {
        let result = SceneCulling.collectCandidates(
            [input(7, distSq: 1_000_000, isolated: true)],
            drawDistanceMeters: 128, selfLocalId: nil, isMouselook: false)
        XCTAssertEqual(result.candidates.map { $0.localId }, [7])
    }

    // MARK: - Local light budgeter (trunk `LocalLightBudgeter`)

    private struct Light {
        let id: Int64
        let pos: SIMD3<Float>
        let radius: Float
        let intensity: Float
    }

    func testLightBudgeterCapsAndOrdersByScore() {
        let lights = [
            Light(id: 1, pos: SIMD3<Float>(50, 0, 0), radius: 10, intensity: 1),
            Light(id: 2, pos: SIMD3<Float>(5, 0, 0), radius: 10, intensity: 1),
            Light(id: 3, pos: SIMD3<Float>(10, 0, 0), radius: 10, intensity: 10),
        ]
        let top = LocalLightBudgeter.selectTopLights(
            lights, cameraPos: SIMD3<Float>(0, 0, 0), maxLights: 2, maxRangeMeters: 64,
            localIdOf: { $0.id }, positionOf: { $0.pos },
            radiusOf: { $0.radius }, intensityOf: { $0.intensity })
        // Scores: light 2 is 0 (inside the radius bias), light 3
        // is 5 (50 effective distSq / intensity 10), light 1 is
        // 2450 — so the top 2 are [2, 3], light 1 capped out.
        XCTAssertEqual(top.map { $0.id }, [2, 3])
        XCTAssertEqual(LocalLightBudgeter.maxLocalLightsFullMetal, 24)
        XCTAssertEqual(LocalLightBudgeter.maxLocalLightsReducedMetal, 8)
    }

    func testLightBudgeterDropsDeadAndOutOfRangeLights() {
        let lights = [
            Light(id: 1, pos: SIMD3<Float>(5, 0, 0), radius: 0, intensity: 1),
            Light(id: 2, pos: SIMD3<Float>(5, 0, 0), radius: 10, intensity: 0),
            Light(id: 3, pos: SIMD3<Float>(500, 0, 0), radius: 10, intensity: 1),
        ]
        let top = LocalLightBudgeter.selectTopLights(
            lights, cameraPos: SIMD3<Float>(0, 0, 0), maxLights: 8, maxRangeMeters: 64,
            localIdOf: { $0.id }, positionOf: { $0.pos },
            radiusOf: { $0.radius }, intensityOf: { $0.intensity })
        XCTAssertTrue(top.isEmpty)
    }

    // MARK: - Pose coordinator (trunk `SharedAvatarPoseCoordinator`)

    func testPoseCoordinatorJointOverridesMarkDirtyOnlyOnChange() {
        let coordinator = AvatarPoseCoordinator()
        let overrides: [String: SIMD3<Float>] = ["mHead": SIMD3<Float>(0, 1, 0)]
        coordinator.updateJointOverrides([7: overrides])
        var state = coordinator.state(for: 7)
        XCTAssertTrue(state.overridesDirty)
        XCTAssertEqual(state.jointPosOverrides, overrides)

        coordinator.notePoseStepped(localId: 7, phaseSeconds: 1.5)
        state = coordinator.state(for: 7)
        XCTAssertFalse(state.overridesDirty)
        XCTAssertEqual(state.poseRevision, 1)
        XCTAssertEqual(state.phaseSeconds, 1.5, accuracy: 0.001)

        // Same overrides again: no dirty flag.
        coordinator.updateJointOverrides([7: overrides])
        XCTAssertFalse(coordinator.state(for: 7).overridesDirty)

        // Skins vanished: overrides cleared, dirty again.
        coordinator.updateJointOverrides([:])
        state = coordinator.state(for: 7)
        XCTAssertTrue(state.overridesDirty)
        XCTAssertTrue(state.jointPosOverrides.isEmpty)

        coordinator.removeAvatar(localId: 7)
        XCTAssertEqual(coordinator.state(for: 7).poseRevision, 0)
    }

    // MARK: - Scene diagnostics (trunk `SharedSceneDiagnostics`)

    func testDiagnosticsSnapshotStatsStrip() {
        let snapshot = SceneDiagnostics.buildSnapshot(
            backend: .metal,
            drawn: [DiagnosticDrawnRecord(localId: 1, geometryKind: "prim", meshLod: nil, skinningMode: "rigid", faceCount: 2)],
            objectsInRegion: 48, culled: 3, avatars: 2, jellyDolls: 0, fps: 60, vramUsedMb: 128)
        XCTAssertEqual(snapshot.engineLabel, "Metal")
        XCTAssertEqual(snapshot.drawn, 1)
        XCTAssertEqual(snapshot.statsStrip, "[Metal] 1/48 objs · 60 fps · 128MB")
        let reduced = SceneDiagnostics.buildSnapshot(
            backend: .metalReduced, drawn: [], objectsInRegion: 0,
            culled: 0, avatars: 0, jellyDolls: 0, fps: 30, vramUsedMb: 64)
        XCTAssertEqual(reduced.statsStrip, "[Reduced] 0/0 objs · 30 fps · 64MB")
    }
}
