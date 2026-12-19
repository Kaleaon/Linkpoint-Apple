import Foundation
import simd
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
            requested: .metal, capability: capable, error: Boom()
        )
        XCTAssertTrue(status.fallbackOccurred)
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertTrue(status.fallbackReason?.contains("Reduced Metal") ?? false)
    }

    func testInitFailureOnReducedMetalStaysOnPlaceholder() {
        let status = RenderBackendProbe.buildInitFailureFallback(
            requested: .metalReduced, capability: capable, error: Boom()
        )
        XCTAssertEqual(status.activeBackend, .metalReduced)
        XCTAssertTrue(status.fallbackReason?.contains("placeholder") ?? false)
    }

    func testCreateEngineSelectionMatchesPreFlight() {
        let (backend, status) = RenderBackendProbe.createEngineSelection(
            requested: .metal, capability: incapable
        )
        XCTAssertEqual(backend, .metalReduced)
        XCTAssertEqual(status.activeBackend, backend)
    }

    // MARK: - Scene culler (trunk `SharedSceneCuller`)

    // The cycle-177 lightweight `SceneCulling` (input records +
    // predicate closures) was retired by the cycle-185 run-155 fix:
    // it duplicated `SharedSceneCuller`'s `SceneDrawCandidate` /
    // `SceneCullingResult` / `LocalLightBudgeter` and could not
    // compile alongside them. These tests now drive the
    // Android-faithful `SharedSceneCuller` flat overload directly —
    // same goldens, scene objects on the +X axis from a camera at
    // the origin so `distSq` is exact.

    private func cullObject(
        _ id: Int64, avatar: Bool = false, parentId: Int64? = nil,
        attachmentPoint: Int? = nil,
        position: SIMD3<Float> = SIMD3<Float>(0, 0, 0)
    ) -> SceneCullObject {
        SceneCullObject(
            localId: id, fullId: UUID(), isAvatar: avatar,
            parentId: parentId, attachmentPoint: attachmentPoint,
            isHud: false, position: position,
            rotation: simd_quatf(angle: 0, axis: SIMD3<Float>(0, 0, 1)),
            scale: SIMD3<Float>(1, 1, 1), sculptKind: .prim
        )
    }

    private func cullIndex(_ objects: [SceneCullObject]) -> SceneStore {
        let index = SceneStore()
        index.upsertBatch(objects)
        return index
    }

    func testCullerDrawDistanceCullRecordsOwnerWithoutCounting() {
        // Draw distance 128 m: avatar at 200 m is culled, its id
        // recorded (pass 2 skips its attachments), but the avatar's
        // own distance cull does NOT increment `culled` — the trunk
        // counts only frustum culls and attachment-of-culled-owner
        // skips there. The 1 below comes from the attachment skip.
        let camera = SIMD3<Float>(0, 0, 0)
        let avatar = cullObject(1, avatar: true, position: SIMD3<Float>(200, 0, 0))
        let attachment = cullObject(2, parentId: 1, attachmentPoint: 5)
        let index = cullIndex([avatar, attachment])
        let result = SharedSceneCuller.collectCandidates(
            objects: [avatar, attachment], index: index, camera: camera,
            drawDistanceMeters: 128, culler: nil, filter: .allowAll,
            selfLocalId: nil, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        XCTAssertEqual(result.avatarsCount, 1)
        XCTAssertEqual(result.candidates.count, 0)
        XCTAssertEqual(result.culledCount, 1)
        XCTAssertEqual(result.culledAvatarIds, [1])
        XCTAssertEqual(result.attachmentsCount, 0)

        // Avatar alone: distance cull records the id, counts 0.
        let aloneIndex = cullIndex([avatar])
        let alone = SharedSceneCuller.collectCandidates(
            objects: [avatar], index: aloneIndex, camera: camera,
            drawDistanceMeters: 128, culler: nil, filter: .allowAll,
            selfLocalId: nil, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        XCTAssertEqual(alone.culledCount, 0)
        XCTAssertEqual(alone.culledAvatarIds, [1])
    }

    func testCullerFrustumCullCountsAndNearGuardExempts() {
        // Avatar at 100 m² (10 m — beyond the 8 m guard) outside
        // the frustum is culled and counted; avatar at 36 m²
        // (6 m — inside the guard) is kept without a frustum test.
        // The camera looks +X; the 10 m avatar sits behind it.
        let camera = SIMD3<Float>(0, 0, 0)
        let culler = FrustumCuller.fromCamera(
            pose: CameraPose(
                eye: camera, center: SIMD3<Float>(10, 0, 0),
                up: SIMD3<Float>(0, 0, 1), fovYDegrees: 60
            ),
            aspect: 1.5, near: 0.1, far: 64
        )
        let behind = cullObject(1, avatar: true, position: SIMD3<Float>(-10, 0, 0))
        let near = cullObject(2, avatar: true, position: SIMD3<Float>(6, 0, 0))
        let index = cullIndex([behind, near])
        let result = SharedSceneCuller.collectCandidates(
            objects: [behind, near], index: index, camera: camera,
            drawDistanceMeters: 512, culler: culler, filter: .allowAll,
            selfLocalId: nil, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        XCTAssertEqual(result.candidates.map { $0.object.localId }, [2])
        XCTAssertEqual(result.culledCount, 1)
        XCTAssertEqual(result.culledAvatarIds, [1])
    }

    func testCullerSortsTierThenDistance() {
        // Self avatar (tier 0) first, then nearby avatar (tier 1),
        // then prims (tier 2) nearest-first.
        let camera = SIMD3<Float>(0, 0, 0)
        let objects = [
            cullObject(10, position: SIMD3<Float>(30, 0, 0)),
            cullObject(2, avatar: true, position: SIMD3<Float>(20, 0, 0)),
            cullObject(1, avatar: true, position: SIMD3<Float>(10, 0, 0)),
            cullObject(11, position: SIMD3<Float>(10, 0, 0)),
        ]
        let index = cullIndex(objects)
        let result = SharedSceneCuller.collectCandidates(
            objects: objects, index: index, camera: camera,
            drawDistanceMeters: 512, culler: nil, filter: .allowAll,
            selfLocalId: 1, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        XCTAssertEqual(result.candidates.map { $0.object.localId }, [1, 2, 11, 10])
        XCTAssertEqual(result.candidates.map { $0.priorityTier }, [0, 1, 2, 2])
    }

    func testCullerJellyDolledOwnerAttachmentSkipped() {
        let camera = SIMD3<Float>(0, 0, 0)
        let avatar = cullObject(1, avatar: true, position: SIMD3<Float>(10, 0, 0))
        let att2 = cullObject(2, parentId: 1, attachmentPoint: 5)
        let att3 = cullObject(3, parentId: 1, attachmentPoint: 6)
        let index = cullIndex([avatar, att2, att3])
        let result = SharedSceneCuller.collectCandidates(
            objects: [avatar, att2, att3], index: index, camera: camera,
            drawDistanceMeters: 512, culler: nil, filter: .allowAll,
            selfLocalId: nil, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { $0 == 1 }
        )
        XCTAssertEqual(result.candidates.map { $0.object.localId }, [1])
        XCTAssertEqual(result.attachmentsCount, 0)
    }

    func testCullerIsolatedObjectBypassesDistanceCut() {
        let camera = SIMD3<Float>(0, 0, 0)
        let prim = cullObject(7, position: SIMD3<Float>(200, 0, 0))
        let index = cullIndex([prim])
        let result = SharedSceneCuller.collectCandidates(
            objects: [prim], index: index, camera: camera,
            drawDistanceMeters: 128, culler: nil,
            filter: SceneCullFilter(isolatedLocalId: 7),
            selfLocalId: nil, isMouselook: false,
            waterHiddenLocalIds: [], isJellyDolled: { _ in false }
        )
        XCTAssertEqual(result.candidates.map { $0.object.localId }, [7])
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
            candidates: lights, cameraPos: SIMD3<Float>(0, 0, 0), maxLights: 2, maxRangeMeters: 64,
            idOf: { $0.id }, posOf: { $0.pos },
            radiusOf: { $0.radius }, intensityOf: { $0.intensity }
        )
        // Scores: light 2 is 0 (inside the radius bias), light 3
        // is 5 (50 effective distSq / intensity 10), light 1 is
        // 2450 — so the top 2 are [2, 3], light 1 capped out.
        XCTAssertEqual(top.map { $0.id }, [2, 3])
        XCTAssertEqual(LocalLightBudgeter.defaultMetalMaxLocalLights, 24)
        XCTAssertEqual(LocalLightBudgeter.defaultGlesMaxLocalLights, 8)
    }

    func testLightBudgeterDropsDeadAndOutOfRangeLights() {
        let lights = [
            Light(id: 1, pos: SIMD3<Float>(5, 0, 0), radius: 0, intensity: 1),
            Light(id: 2, pos: SIMD3<Float>(5, 0, 0), radius: 10, intensity: 0),
            Light(id: 3, pos: SIMD3<Float>(500, 0, 0), radius: 10, intensity: 1),
        ]
        let top = LocalLightBudgeter.selectTopLights(
            candidates: lights, cameraPos: SIMD3<Float>(0, 0, 0), maxLights: 8, maxRangeMeters: 64,
            idOf: { $0.id }, posOf: { $0.pos },
            radiusOf: { $0.radius }, intensityOf: { $0.intensity }
        )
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
            objectsInRegion: 48, culled: 3, avatars: 2, jellyDolls: 0, fps: 60, vramUsedMb: 128
        )
        XCTAssertEqual(snapshot.engineLabel, "Metal")
        XCTAssertEqual(snapshot.drawn, 1)
        XCTAssertEqual(snapshot.statsStrip, "[Metal] 1/48 objs · 60 fps · 128MB")
        let reduced = SceneDiagnostics.buildSnapshot(
            backend: .metalReduced, drawn: [], objectsInRegion: 0,
            culled: 0, avatars: 0, jellyDolls: 0, fps: 30, vramUsedMb: 64
        )
        XCTAssertEqual(reduced.statsStrip, "[Reduced] 0/0 objs · 30 fps · 64MB")
    }

    // MARK: - Interrupted start recovery (Android #856, cycle 640)

    func testInterruptedMetalAttemptRecoversToReduced() {
        let marker = RenderBackendProbe.encodeRenderAttemptMarker(backend: .metal)
        XCTAssertEqual(marker, "metal:metal")
        let detail = RenderBackendProbe.interruptedRenderAttemptDetail(
            marker: marker,
            persistedBackend: .metal
        )
        XCTAssertTrue(detail?.contains("Metal (Filament)") ?? false)
        let status = RenderBackendProbe.buildInterruptedAttemptFallback(
            requested: .metal,
            capability: capable,
            marker: marker
        )
        XCTAssertEqual(status?.activeBackend, .metalReduced)
        XCTAssertEqual(status?.requestedBackend, .metal)
        XCTAssertEqual(status?.fallbackOccurred, true)
        XCTAssertTrue(status?.showFallbackBanner ?? false)
        XCTAssertTrue(status?.fallbackReason?.contains("Reduced Metal") ?? false)
    }

    func testNoRecoveryWithoutMarkerOrAfterSwitchingToReduced() {
        XCTAssertNil(RenderBackendProbe.interruptedRenderAttemptDetail(marker: "", persistedBackend: .metal))
        XCTAssertNil(RenderBackendProbe.interruptedRenderAttemptDetail(marker: nil, persistedBackend: .metal))
        XCTAssertNil(RenderBackendProbe.interruptedRenderAttemptDetail(marker: "garbage", persistedBackend: .metal))
        XCTAssertNil(RenderBackendProbe.interruptedRenderAttemptDetail(marker: "garbage:metal", persistedBackend: .metal))
        XCTAssertNil(RenderBackendProbe.interruptedRenderAttemptDetail(marker: "metal:vulkan", persistedBackend: .metal))
        XCTAssertNil(
            RenderBackendProbe.interruptedRenderAttemptDetail(
                marker: RenderBackendProbe.encodeRenderAttemptMarker(backend: .metal),
                persistedBackend: .metalReduced
            )
        )
        XCTAssertNil(
            RenderBackendProbe.buildInterruptedAttemptFallback(
                requested: .metalReduced,
                capability: capable,
                marker: RenderBackendProbe.encodeRenderAttemptMarker(backend: .metal)
            )
        )
    }

    // MARK: - Active engine labeling (default Filament Metal promotion)

    func testActiveRenderEngineDefaultAndFallbackStatusLine() {
        let capableStatus = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: capable)
        XCTAssertEqual(capableStatus.activeBackend, .metal)
        XCTAssertEqual(capableStatus.activeEngine, .filamentMetal)
        XCTAssertEqual(capableStatus.activeEngine.label, "Metal (Filament)")
        XCTAssertEqual(capableStatus.statusLine, "Apple Test GPU · Metal 3 · active: Metal (Filament)")

        let incapableStatus = RenderBackendProbe.evaluatePreFlight(requested: .metal, capability: incapable)
        XCTAssertEqual(incapableStatus.activeBackend, .metalReduced)
        XCTAssertEqual(incapableStatus.activeEngine, .metalReduced)
        XCTAssertTrue(incapableStatus.statusLine.hasPrefix("Old GPU · Metal · active: Reduced Metal"))
        XCTAssertFalse(incapableStatus.statusLine.contains("Metal (Filament)"))

        let initFailureStatus = RenderBackendProbe.buildInitFailureFallback(
            requested: .metal,
            capability: capable,
            error: Boom()
        )
        XCTAssertEqual(initFailureStatus.activeBackend, .metalReduced)
        XCTAssertEqual(initFailureStatus.activeEngine, .metalReduced)
        XCTAssertTrue(initFailureStatus.statusLine.hasPrefix("Apple Test GPU · Metal 3 · active: Reduced Metal"))
        XCTAssertFalse(initFailureStatus.statusLine.contains("Metal (Filament)"))

        // Explicit engine override ensures MetalWorldRenderEngine is never
        // mislabeled as "Metal (Filament)" even when requested == .metal.
        let stampedReduced = capableStatus.withActiveEngine(.metalReduced)
        XCTAssertEqual(stampedReduced.activeEngine, .metalReduced)
        XCTAssertEqual(stampedReduced.statusLine, "Apple Test GPU · Metal 3 · active: Reduced Metal")
        XCTAssertFalse(stampedReduced.statusLine.contains("Metal (Filament)"))

        let marker = RenderBackendProbe.encodeRenderAttemptMarker(backend: .metal)
        let recovered = RenderBackendProbe.buildInterruptedAttemptFallback(
            requested: .metal,
            capability: capable,
            marker: marker
        )
        XCTAssertEqual(recovered?.activeEngine, .metalReduced)
        XCTAssertTrue(recovered?.statusLine.hasPrefix("Apple Test GPU · Metal 3 · active: Reduced Metal") ?? false)
    }
}
