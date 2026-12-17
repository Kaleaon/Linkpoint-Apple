import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Unit tests for visionOS immersive RealityKit metadata, bounded collision
/// hulls, EEP sky/sun/IBL environment resolution, spatial interaction routing,
/// shared live scene snapshot publication, and windowed renderer capability
/// reporting. Runs under both `swift test` and `xcodebuild test -sdk xrsimulator`.
final class VisionOsSpatialSceneTests: XCTestCase {
    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // LinkpointTests
            .deletingLastPathComponent() // repo root
    }

    func testEntityMetadataRoundTripAndValidation() {
        let name = VisionOsEntityMetadata.entityName(forLocalId: 42_007)
        XCTAssertEqual(name, "lp_prim_42007")
        XCTAssertEqual(VisionOsEntityMetadata.localId(fromEntityName: name), 42_007)

        XCTAssertNil(VisionOsEntityMetadata.localId(fromEntityName: "linkpoint_region_terrain"))
        XCTAssertNil(VisionOsEntityMetadata.localId(fromEntityName: "lp_prim_"))
        XCTAssertNil(VisionOsEntityMetadata.localId(fromEntityName: "lp_prim_notanumber"))
    }

    func testCollisionBoundsClampingAndAvatarFallback() {
        let tinyPrim = WorldRenderPrim(
            localId: 10,
            name: "Micro Gem",
            position: SIMD3<Float>(10, 10, 22),
            scale: SIMD3<Float>(0.01, 0.01, 0.01)
        )
        let tinyBounds = VisionOsCollisionBounds.computeLocalBounds(
            for: tinyPrim,
            realityKitVertexPositions: [
                SIMD3<Float>(-0.005, -0.005, -0.005),
                SIMD3<Float>(0.005, 0.005, 0.005),
            ]
        )
        XCTAssertEqual(tinyBounds.size.x, VisionOsCollisionBounds.minimumExtent, accuracy: 1e-5)
        XCTAssertEqual(tinyBounds.size.y, VisionOsCollisionBounds.minimumExtent, accuracy: 1e-5)
        XCTAssertEqual(tinyBounds.size.z, VisionOsCollisionBounds.minimumExtent, accuracy: 1e-5)

        let megasculpt = WorldRenderPrim(
            localId: 11,
            name: "Region Megaprim",
            position: SIMD3<Float>(128, 128, 22),
            scale: SIMD3<Float>(256, 256, 256)
        )
        let clampedBounds = VisionOsCollisionBounds.computeLocalBounds(
            for: megasculpt,
            realityKitVertexPositions: [
                SIMD3<Float>(-120, -10, -120),
                SIMD3<Float>(120, 150, 120),
            ]
        )
        XCTAssertEqual(clampedBounds.size.x, VisionOsCollisionBounds.maximumExtent, accuracy: 1e-5)
        XCTAssertEqual(clampedBounds.size.y, VisionOsCollisionBounds.maximumExtent, accuracy: 1e-5)
        XCTAssertEqual(clampedBounds.size.z, VisionOsCollisionBounds.maximumExtent, accuracy: 1e-5)

        let avatar = WorldRenderPrim(
            localId: 12,
            name: "Resident Avatar",
            position: SIMD3<Float>(130, 128, 22),
            scale: SIMD3<Float>(0.45, 0.6, 1.85),
            isAvatar: true
        )
        let avatarBounds = VisionOsCollisionBounds.computeLocalBounds(
            for: avatar,
            realityKitVertexPositions: []
        )
        XCTAssertEqual(avatarBounds.size.y, 1.85, accuracy: 1e-5)
        XCTAssertEqual(avatarBounds.center.y, 0.925, accuracy: 1e-5)
    }

    func testEepEnvironmentStateReflectsSkyPresetsAndPreview() {
        let midday = VisionOsEepEnvironmentState.resolve(
            skyPreset: .midday,
            eepPreview: nil,
            waterSettings: .default
        )
        let sunset = VisionOsEepEnvironmentState.resolve(
            skyPreset: .sunset,
            eepPreview: nil,
            waterSettings: .default
        )
        let midnight = VisionOsEepEnvironmentState.resolve(
            skyPreset: .midnight,
            eepPreview: nil,
            waterSettings: .default
        )

        XCTAssertEqual(midday.presetLabel, "Midday")
        XCTAssertEqual(sunset.presetLabel, "Sunset")
        XCTAssertEqual(midnight.presetLabel, "Midnight")
        XCTAssertGreaterThan(midday.sunIntensityLux, sunset.sunIntensityLux)
        XCTAssertGreaterThan(sunset.sunIntensityLux, midnight.sunIntensityLux)
        XCTAssertNotEqual(midday.signature, sunset.signature)
        XCTAssertNotEqual(sunset.signature, midnight.signature)
        XCTAssertEqual(simd_length(midday.sunDirectionRealityKit), 1.0, accuracy: 1e-4)

        var customSky = EepSkyParameters.default
        customSky.sunAzimuth = 270.0
        customSky.sunElevation = 12.0
        customSky.sunlightR = 1.0
        customSky.sunlightG = 0.52
        customSky.sunlightB = 0.25
        let preview = EepLocalPreviewPayload(
            sky: customSky,
            water: .default,
            useFourPhaseCycle: false,
            dayLengthSeconds: 14_400,
            timeOfDayFraction: 0.75,
            assetName: "Golden Harbor"
        )
        let fromPreview = VisionOsEepEnvironmentState.resolve(
            skyPreset: .midday,
            eepPreview: preview,
            waterSettings: .default
        )
        XCTAssertEqual(fromPreview.presetLabel, "Golden Harbor")
        XCTAssertNotEqual(fromPreview.signature, midday.signature)

        let equirect = fromPreview.synthesizeEquirectangularRgba8(width: 32, height: 16)
        XCTAssertEqual(equirect.count, 32 * 16 * 4)
        XCTAssertEqual(equirect[3], 255)
    }

    func testSpatialInteractionRouterTapDragAndManualTouch() {
        let scriptedPrim = WorldRenderPrim(
            localId: 501,
            name: "Teleporter Pad",
            position: SIMD3<Float>(131, 128, 22),
            scale: SIMD3<Float>(2, 2, 0.2),
            isScripted: true
        )
        let avatarOrigin = SIMD3<Float>(128, 128, 22)
        var state = VisionOsSpatialInteractionState()
        var touchedIds: [Int64] = []

        // Quick-touch enabled (default): tap selects and touches immediately.
        let didTouch = VisionOsSpatialInteractionRouter.handleTap(
            entityName: VisionOsEntityMetadata.entityName(forLocalId: 501),
            prims: [scriptedPrim],
            avatarOrigin: avatarOrigin,
            state: &state,
            onTouchObject: { touchedIds.append($0) }
        )
        XCTAssertTrue(didTouch)
        XCTAssertEqual(touchedIds, [501])
        XCTAssertEqual(state.selectedLocalId, 501)
        XCTAssertEqual(state.selectedName, "Teleporter Pad")
        XCTAssertEqual(state.selectedDistanceMeters ?? 0, 3.0, accuracy: 1e-4)

        // Quick-touch disabled: tap selects without touching until HUD Touch is pressed.
        state.quickTouchEnabled = false
        let didTouchWhenDisabled = VisionOsSpatialInteractionRouter.handleTap(
            entityName: VisionOsEntityMetadata.entityName(forLocalId: 501),
            prims: [scriptedPrim],
            avatarOrigin: avatarOrigin,
            state: &state,
            onTouchObject: { touchedIds.append($0) }
        )
        XCTAssertFalse(didTouchWhenDisabled)
        XCTAssertEqual(touchedIds, [501])

        let didManualTouch = VisionOsSpatialInteractionRouter.touchSelected(
            state: &state,
            onTouchObject: { touchedIds.append($0) }
        )
        XCTAssertTrue(didManualTouch)
        XCTAssertEqual(touchedIds, [501, 501])

        // Drag targeting and clear selection.
        VisionOsSpatialInteractionRouter.clearSelection(state: &state)
        XCTAssertFalse(state.hasSelection)
        VisionOsSpatialInteractionRouter.handleDragChanged(
            entityName: VisionOsEntityMetadata.entityName(forLocalId: 501),
            prims: [scriptedPrim],
            avatarOrigin: avatarOrigin,
            state: &state
        )
        XCTAssertEqual(state.selectedLocalId, 501)
    }

    @MainActor
    func testRenderingSettingsStorePublishesLiveSceneSnapshotsReactively() {
        let store = RenderingSettingsStore()
        XCTAssertEqual(store.liveSceneRevision, 0)
        XCTAssertNil(store.latestLiveSceneSnapshot)

        let prim = WorldRenderPrim(
            localId: 77,
            name: "Floating Lantern",
            position: SIMD3<Float>(128, 130, 24)
        )
        let snapshot = WorldLiveSceneSnapshot(
            sceneVersion: 1,
            isConnected: true,
            prims: [prim],
            wornHuds: [],
            terrainHeights: [],
            waterState: .default,
            selfAvatarPosition: SIMD3<Float>(128, 128, 22)
        )
        store.publishLiveSceneSnapshot(snapshot)
        XCTAssertEqual(store.liveSceneRevision, 1)
        XCTAssertEqual(store.latestLiveSceneSnapshot?.prims.count, 1)

        // Identical snapshot does not spuriously bump liveSceneRevision.
        store.publishLiveSceneSnapshot(snapshot)
        XCTAssertEqual(store.liveSceneRevision, 1)

        let initialWaterRev = store.waterFogRevision
        store.updateWaterSettings(WaterFogSettings(waterHeight: 24.5))
        XCTAssertEqual(store.waterFogRevision, initialWaterRev + 1)
    }

    func testWindowedBackendResolverReportsHonestVisionOsFallback() {
        let metal3 = MetalCapability(
            deviceAvailable: true,
            deviceName: "Apple M2 (visionOS)",
            supportsMetal3Features: true
        )
        let reason = "Filament.xcframework does not bundle visionOS slices; windowed mode is running on native Reduced Metal."
        let resolved = WorldRenderBackendResolver.resolve(
            requested: .metal,
            capability: metal3,
            filamentAvailable: false,
            unavailableReason: reason
        )
        XCTAssertEqual(resolved.backend, .metalReduced)
        XCTAssertEqual(resolved.status.activeBackend, .metalReduced)
        XCTAssertTrue(resolved.status.fallbackOccurred)
        XCTAssertEqual(resolved.status.fallbackReason, reason)
    }

    func testVisionOsImmersiveViewSourceInvariants() throws {
        let appURL = repoRootURL().appendingPathComponent("Linkpoint/LinkpointApp.swift")
        let source = try String(contentsOf: appURL, encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "private struct VisionOsImmersiveWorldView: View"))
        let tail = source[start.lowerBound...]
        let end = try XCTUnwrap(tail.range(of: "struct ContentView: View"))
        let block = String(tail[..<end.lowerBound])

        XCTAssertFalse(block.contains("MetalWorldRenderEngine"))
        XCTAssertFalse(block.contains(".milliseconds(250)"))
        XCTAssertTrue(block.contains("attachments:"))
        XCTAssertTrue(block.contains("dismissImmersiveSpace()"))
        XCTAssertTrue(block.contains("CollisionComponent"))
        XCTAssertTrue(block.contains("InputTargetComponent"))
        XCTAssertTrue(block.contains("SpatialTapGesture"))
        XCTAssertTrue(block.contains("DragGesture"))
        XCTAssertTrue(block.contains("DirectionalLightComponent"))
        XCTAssertTrue(block.contains("ImageBasedLightComponent"))
        XCTAssertTrue(block.contains("ImageBasedLightReceiverComponent"))
    }
}
