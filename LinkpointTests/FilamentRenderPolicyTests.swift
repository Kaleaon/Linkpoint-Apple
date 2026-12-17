// Linkpoint for iOS — Filament render policy tests (mirror cycle 369, STAGED).
//
// XCTest vectors mirroring the Android trunk's
// `core/src/test/kotlin/app/linkpoint/core/FilamentRenderPolicyTest.kt`
// (added in 853f4c00, 247 lines, pinned as
// `FilamentRenderPolicyTest-853f4c00.kt` in this staged dir):
// same sample frame, same goldens, same six tests, plus the
// environment-layer-visibility test the trunk covers in
// `EnvironmentRenderer.kt` and the constants pin.
//
// NOT executed here — no Xcode on this VM (Apple proof pending).
// The same goldens are asserted by the executable
// `FilamentRenderPolicyVectors.py` in this staged dir (run it for the
// counts). iOS labels differ from Android's where the platform does:
// the telemetry test uses "Filament (Metal)" where Android pins
// "Filament (OpenGL ES)".

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FilamentRenderPolicyTests: XCTestCase {
    private func sampleAuroraFrame(
        fogDensity: Float = 0.025,
        underwater: Bool = false,
        bloomStrength: Float = 0.9,
        godRaysStrength: Float = 0.85,
        auroraStrength: Float = 0.7
    ) -> AuroraAtmosphereFrame {
        AuroraAtmosphereFrame(
            godRaysStrength: godRaysStrength,
            sunScreenU: 0.5,
            sunScreenV: 0.5,
            godRaysColor: SIMD3<Float>(1, 0.95, 0.85),
            lightIsSun: true,
            sunAlignment: 0.9,
            auroraStrength: auroraStrength,
            auroraPhase: 0.25,
            auroraPrimaryColor: SIMD3<Float>(0.14, 0.92, 0.60),
            auroraSecondaryColor: SIMD3<Float>(0.56, 0.24, 0.90),
            fogDensity: fogDensity,
            fogHeightFalloff: 0.03,
            fogHorizonColor: SIMD3<Float>(0.75, 0.82, 0.95),
            fogInscatterColor: SIMD3<Float>(1, 0.95, 0.9),
            fogInscatterPower: 24,
            underwater: underwater,
            bloomEnabled: bloomStrength > 0.01,
            bloomStrength: bloomStrength,
            bloomThreshold: 0.85,
            exposure: 1.0
        )
    }

    func testPolicyConstantsPin() {
        XCTAssertEqual(FilamentRenderPolicy.reversedZFarPlaneNDC, 0.0, accuracy: 0.0001)
        XCTAssertEqual(FilamentRenderPolicy.maxBloomHighlightClamp, 4.0, accuracy: 0.001)
        XCTAssertEqual(FilamentRenderPolicy.maxFilamentBloomStrength, 0.28, accuracy: 0.0001)
        XCTAssertEqual(FilamentRenderPolicy.maxFilamentGodRaysStrength, 0.45, accuracy: 0.0001)
        XCTAssertEqual(FilamentRenderPolicy.safeFilamentBloomLevels, 3)
        XCTAssertEqual(FilamentRenderPolicy.skyDomeRadiusMeters, 1060, accuracy: 0.001)
        XCTAssertEqual(FilamentRenderPolicy.cameraFarMeters, 1100, accuracy: 0.001)
    }

    func testViewFogEnabledByDefaultZUpSafeAndAlwaysDisabledUnderwater() {
        // Mirror cycle 715 (Android 743ed983): flat distance fog
        // is on by default above water; the Z-up guards below are
        // what make the Y-up Filament option safe to enable.
        let frame = sampleAuroraFrame(fogDensity: 0.04, underwater: false)
        let defaultPlan = FilamentRenderPolicy.resolveViewFog(
            auroraFrame: frame,
            drawDistanceMeters: 128,
            cameraFar: 1100,
            filter: RenderDebugFilter()
        )
        XCTAssertTrue(defaultPlan.enabled, "Z-up-safe view fog must be enabled by default")
        XCTAssertEqual(defaultPlan.height, 0, accuracy: 0.0001)
        XCTAssertEqual(defaultPlan.heightFalloff, 0, accuracy: 0.0001)
        XCTAssertFalse(defaultPlan.fogColorFromIbl, "IBL fog color injection must be off")
        XCTAssertTrue(defaultPlan.inScatteringSize < 0, "Radial in-scattering must be disabled")

        let optedOut = FilamentRenderPolicy.resolveViewFog(
            auroraFrame: frame,
            drawDistanceMeters: 128,
            cameraFar: 1100,
            filter: RenderDebugFilter(showFilamentViewFog: false)
        )
        XCTAssertFalse(optedOut.enabled, "Diagnostics opt-out must disable view fog")

        let underwater = FilamentRenderPolicy.resolveViewFog(
            auroraFrame: sampleAuroraFrame(fogDensity: 0.08, underwater: true),
            drawDistanceMeters: 128,
            cameraFar: 1100,
            filter: RenderDebugFilter()
        )
        XCTAssertFalse(underwater.enabled, "Filament View.FogOptions must stay disabled underwater")
    }

    func testDiagnosticViewFogOptInEnforcesZUpSafeFlatDistanceFog() {
        let plan = FilamentRenderPolicy.resolveViewFog(
            auroraFrame: sampleAuroraFrame(fogDensity: 0.5, underwater: false),
            drawDistanceMeters: 128,
            cameraFar: 1100,
            filter: RenderDebugFilter(showFilamentViewFog: true)
        )
        XCTAssertTrue(plan.enabled)
        XCTAssertEqual(plan.heightFalloff, 0, accuracy: 0.0001, "heightFalloff must stay 0 in Z-up world space")
        XCTAssertEqual(plan.height, 0, accuracy: 0.0001, "height must stay 0 in Z-up world space")
        XCTAssertFalse(plan.fogColorFromIbl, "fogColorFromIbl must stay false")
        XCTAssertTrue(plan.inScatteringSize < 0, "inScatteringSize must stay negative")
        XCTAssertEqual(plan.distance, 36, accuracy: 0.0001)
        XCTAssertEqual(plan.cutOffDistance, 140.8, accuracy: 0.001)
        XCTAssertEqual(plan.maximumOpacity, 0.45, accuracy: 0.0001, "maximumOpacity must stay bounded <= 0.45")
        XCTAssertEqual(plan.density, 0.012, accuracy: 0.0001, "density must stay bounded <= 0.012")
        XCTAssertEqual(plan.colorR, 0.75, accuracy: 0.0001)
        XCTAssertEqual(plan.colorG, 0.82, accuracy: 0.0001)
        XCTAssertEqual(plan.colorB, 0.95, accuracy: 0.0001)
    }

    func testPostProcessBoundsBloomStrengthHighlightClampLevelsAndDisablesCleanly() {
        let extremeSettings = AuroraRenderSettings(bloomStrength: 1.5)
        let extremeFrame = sampleAuroraFrame(bloomStrength: 1.5)

        let active = FilamentRenderPolicy.resolvePostProcess(
            glowOn: true,
            auroraSettings: extremeSettings,
            auroraFrame: extremeFrame,
            filter: RenderDebugFilter()
        )
        XCTAssertTrue(active.postProcessingEnabled)
        XCTAssertTrue(active.bloomEnabled)
        XCTAssertEqual(
            active.bloomStrength, FilamentRenderPolicy.maxFilamentBloomStrength, accuracy: 0.0001,
            "Bloom strength must be capped at MAX_FILAMENT_BLOOM_STRENGTH"
        )
        XCTAssertEqual(active.bloomHighlightClamp, FilamentRenderPolicy.maxBloomHighlightClamp, accuracy: 0.001)
        XCTAssertEqual(active.bloomLevels, FilamentRenderPolicy.safeFilamentBloomLevels)
        XCTAssertEqual(active.bloomAnamorphism, 1.0, accuracy: 0.001)
        XCTAssertFalse(active.bloomLensFlare, "Lens flare must stay disabled")
        XCTAssertEqual(active.bloomResolution, 384, "Bloom resolution must stay bounded <= 384")
        XCTAssertEqual(active.toneMappingLabel, "LINEAR")

        let disabledByFilter = FilamentRenderPolicy.resolvePostProcess(
            glowOn: true,
            auroraSettings: extremeSettings,
            auroraFrame: extremeFrame,
            filter: RenderDebugFilter(showFilamentBloom: false)
        )
        XCTAssertFalse(disabledByFilter.postProcessingEnabled)
        XCTAssertFalse(disabledByFilter.bloomEnabled)
        XCTAssertEqual(disabledByFilter.bloomStrength, 0, accuracy: 0.0001)
        XCTAssertEqual(disabledByFilter.toneMappingLabel, "OFF")

        let disabledByUser = FilamentRenderPolicy.resolvePostProcess(
            glowOn: false,
            auroraSettings: extremeSettings,
            auroraFrame: extremeFrame,
            filter: RenderDebugFilter()
        )
        XCTAssertFalse(disabledByUser.postProcessingEnabled)
        XCTAssertFalse(disabledByUser.bloomEnabled)
    }

    func testGodRaysSkyAuroraAndDynamicResolutionRespectBoundsAndFilterOverrides() {
        let cappedRays = FilamentRenderPolicy.resolveGodRaysStrength(
            rawStrength: 1.0,
            showSky: true,
            filter: RenderDebugFilter()
        )
        XCTAssertTrue(cappedRays > 0)
        XCTAssertEqual(cappedRays, FilamentRenderPolicy.maxFilamentGodRaysStrength, accuracy: 0.0001)

        XCTAssertEqual(
            FilamentRenderPolicy.resolveGodRaysStrength(
                rawStrength: 0.8,
                showSky: true,
                filter: RenderDebugFilter(showGodRays: false)
            ),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            FilamentRenderPolicy.resolveGodRaysStrength(
                rawStrength: Float.nan,
                showSky: true,
                filter: RenderDebugFilter()
            ),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            FilamentRenderPolicy.resolveSkyAuroraStrength(
                rawStrength: 0.75,
                showSky: true,
                filter: RenderDebugFilter(showSkyAurora: false)
            ),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            FilamentRenderPolicy.resolveSkyAuroraStrength(
                rawStrength: 0.75,
                showSky: true,
                filter: RenderDebugFilter(isolatedLocalId: 42)
            ),
            0, accuracy: 0.0001
        )
        XCTAssertEqual(
            FilamentRenderPolicy.resolveSkyAuroraStrength(
                rawStrength: 0.75,
                showSky: true,
                filter: RenderDebugFilter()
            ),
            0.75, accuracy: 0.0001
        )

        XCTAssertTrue(FilamentRenderPolicy.resolveDynamicResolutionEnabled(userEnabled: true, filter: RenderDebugFilter()))
        XCTAssertFalse(
            FilamentRenderPolicy.resolveDynamicResolutionEnabled(
                userEnabled: true,
                filter: RenderDebugFilter(enableDynamicResolution: false)
            )
        )
    }

    func testRenderDebugFilterReportsActiveOverridesForEveryFilamentPassToggle() {
        XCTAssertFalse(RenderDebugFilter().hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showSky: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showCloudsAndStars: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showSkyAurora: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showGodRays: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showFilamentBloom: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(showFilamentViewFog: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(enableDynamicResolution: false).hasActiveOverrides)
        XCTAssertTrue(RenderDebugFilter(isolatedLocalId: 42).hasActiveOverrides)
    }

    func testDiagnosticsMarkdownIncludesRenderPipelineTelemetrySection() {
        let telemetry = RenderPipelineTelemetry(
            backendLabel: "Filament (Metal)",
            postProcessingEnabled: true,
            toneMapping: "LINEAR",
            bloomEnabled: true,
            bloomStrength: 0.19,
            bloomLevels: 3,
            bloomHighlightClamp: 4.0,
            viewFogEnabled: false,
            viewFogIblColor: false,
            dynamicResolutionEnabled: true,
            maxRenderScalePercent: 100,
            auroraSkyActive: false,
            godRaysActive: true,
            godRaysStrength: 0.15,
            refractionPassActive: false
        )
        let md = telemetry.markdownSection
        XCTAssertTrue(md.contains("## Render Pipeline & Post-Processing Telemetry"))
        XCTAssertTrue(md.contains("Filament (Metal)"))
        XCTAssertTrue(md.contains("highlightClamp=`4.00`"))
        XCTAssertTrue(md.contains("**Filament View Fog:** enabled=`false`, iblColor=`false`"))
        XCTAssertTrue(md.contains("strength=`0.190`"))
        XCTAssertTrue(md.contains("godRays=`true` (strength=`0.150`)"))
    }

    func testEnvironmentLayerVisibilityRemovesOnlyTheLayersTheTogglesName() {
        XCTAssertFalse(EnvironmentLayerVisibility().cloudAndStarEntitiesRemoved)
        XCTAssertFalse(EnvironmentLayerVisibility().auroraAndGodRaysRemoved)

        let noClouds = EnvironmentLayerVisibility(showSky: true, showWater: true, showCloudsAndStars: false)
        XCTAssertTrue(noClouds.cloudAndStarEntitiesRemoved)
        XCTAssertFalse(noClouds.auroraAndGodRaysRemoved)

        let noSky = EnvironmentLayerVisibility(showSky: false, showWater: true, showCloudsAndStars: true)
        XCTAssertTrue(noSky.cloudAndStarEntitiesRemoved)
        XCTAssertTrue(noSky.auroraAndGodRaysRemoved)
    }
}
