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
        store.updateWaterSettings(
            WaterFogSettings(
                fogColor: WaterFog.defaultFogColor,
                fogDensity: WaterFog.defaultFogDensity,
                fogMod: WaterFog.defaultFogMod,
                waterHeight: 24.5,
                blurMultiplier: 0.04
            )
        )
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

    func testEepSkyResolverAzimuthElevationAxesAndMoonlightFloor() {
        // Cardinal axes: SL (x, y, z) -> RealityKit (x, z, -y)
        let eastSL = EepSkyResolver.sunDirectionInSecondLife(azimuthDegrees: 0, elevationDegrees: 0)
        let eastRK = EepSkyResolver.sunDirectionInRealityKit(azimuthDegrees: 0, elevationDegrees: 0)
        XCTAssertEqual(eastSL.x, 1.0, accuracy: 1e-5)
        XCTAssertEqual(eastSL.y, 0.0, accuracy: 1e-5)
        XCTAssertEqual(eastSL.z, 0.0, accuracy: 1e-5)
        XCTAssertEqual(eastRK.x, 1.0, accuracy: 1e-5)
        XCTAssertEqual(eastRK.y, 0.0, accuracy: 1e-5)
        XCTAssertEqual(eastRK.z, 0.0, accuracy: 1e-5)

        let northSL = EepSkyResolver.sunDirectionInSecondLife(azimuthDegrees: 90, elevationDegrees: 0)
        let northRK = EepSkyResolver.sunDirectionInRealityKit(azimuthDegrees: 90, elevationDegrees: 0)
        XCTAssertEqual(northSL.x, 0.0, accuracy: 1e-5)
        XCTAssertEqual(northSL.y, 1.0, accuracy: 1e-5)
        XCTAssertEqual(northSL.z, 0.0, accuracy: 1e-5)
        XCTAssertEqual(northRK.x, 0.0, accuracy: 1e-5)
        XCTAssertEqual(northRK.y, 0.0, accuracy: 1e-5)
        XCTAssertEqual(northRK.z, -1.0, accuracy: 1e-5)

        let zenithSL = EepSkyResolver.sunDirectionInSecondLife(azimuthDegrees: 0, elevationDegrees: 90)
        let zenithRK = EepSkyResolver.sunDirectionInRealityKit(azimuthDegrees: 0, elevationDegrees: 90)
        XCTAssertEqual(zenithSL.x, 0.0, accuracy: 1e-5)
        XCTAssertEqual(zenithSL.y, 0.0, accuracy: 1e-5)
        XCTAssertEqual(zenithSL.z, 1.0, accuracy: 1e-5)
        XCTAssertEqual(zenithRK.x, 0.0, accuracy: 1e-5)
        XCTAssertEqual(zenithRK.y, 1.0, accuracy: 1e-5)
        XCTAssertEqual(zenithRK.z, 0.0, accuracy: 1e-5)

        let portraitSL = EepSkyResolver.sunDirectionInSecondLife(azimuthDegrees: 42, elevationDegrees: 52)
        let portraitRK = EepSkyResolver.sunDirectionInRealityKit(azimuthDegrees: 42, elevationDegrees: 52)
        XCTAssertEqual(simd_length(portraitSL), 1.0, accuracy: 1e-5)
        XCTAssertEqual(simd_length(portraitRK), 1.0, accuracy: 1e-5)
        XCTAssertEqual(portraitRK.x, portraitSL.x, accuracy: 1e-5)
        XCTAssertEqual(portraitRK.y, portraitSL.z, accuracy: 1e-5)
        XCTAssertEqual(portraitRK.z, -portraitSL.y, accuracy: 1e-5)

        // Shared resolver parity with VisionOsEepEnvironmentState for every preset.
        for preset in QuickSkyPreset.allCases {
            let shared = EepSkyResolver.resolve(skyPreset: preset, eepPreview: nil, waterSettings: .default)
            let vision = VisionOsEepEnvironmentState.resolve(
                skyPreset: preset,
                eepPreview: nil,
                waterSettings: .default
            )
            XCTAssertEqual(vision.presetLabel, shared.presetLabel)
            XCTAssertEqual(vision.sunDirectionRealityKit, shared.sunDirectionRealityKit)
            XCTAssertEqual(vision.sunColor, shared.sunColor)
            XCTAssertEqual(vision.sunIntensityLux, shared.sunIntensityLux, accuracy: 1e-4)
            XCTAssertEqual(vision.ambientColor, shared.ambientColor)
            XCTAssertEqual(vision.horizonColor, shared.horizonColor)
            XCTAssertEqual(vision.zenithColor, shared.zenithColor)
            XCTAssertEqual(shared.worldSkyConfig.sunDirection, shared.sunDirectionSL)
        }

        // Minimum moonlight floor below -4 degrees elevation.
        let midnight = EepSkyResolver.resolve(skyPreset: .midnight, eepPreview: nil, waterSettings: .default)
        XCTAssertLessThan(midnight.sunElevationDegrees, -4.0)
        XCTAssertGreaterThanOrEqual(midnight.sunIntensityLux, 650.0)
        XCTAssertGreaterThanOrEqual(midnight.iblIntensity, 4_500.0)

        var pitchBlackSky = EepSkyParameters.default
        pitchBlackSky.sunElevation = -45.0
        pitchBlackSky.sunlightR = 0.0
        pitchBlackSky.sunlightG = 0.0
        pitchBlackSky.sunlightB = 0.0
        let darkPreview = EepLocalPreviewPayload(
            sky: pitchBlackSky,
            water: .default,
            useFourPhaseCycle: false,
            dayLengthSeconds: 14_400,
            timeOfDayFraction: 0.0,
            assetName: "Deep Night"
        )
        let resolvedDark = EepSkyResolver.resolve(
            skyPreset: .region,
            eepPreview: darkPreview,
            waterSettings: .default
        )
        XCTAssertEqual(resolvedDark.sunIntensityLux, 650.0, accuracy: 1e-4)

        // Preserve default WorldSkyConfig() values for existing callers.
        let defaultSky = WorldSkyConfig()
        XCTAssertEqual(defaultSky.zenithColor, SIMD4<Float>(0.14, 0.34, 0.68, 1.0))
        XCTAssertEqual(defaultSky.horizonColor, SIMD4<Float>(0.68, 0.82, 0.94, 1.0))
        XCTAssertEqual(defaultSky.groundColor, SIMD4<Float>(0.24, 0.32, 0.26, 1.0))
        XCTAssertEqual(defaultSky.sunColor, SIMD3<Float>(1.0, 0.96, 0.86))
        XCTAssertEqual(defaultSky.sunIntensityLux, 95_000.0, accuracy: 1e-3)
        XCTAssertEqual(defaultSky.iblIntensity, 30_000.0, accuracy: 1e-3)
    }
}
