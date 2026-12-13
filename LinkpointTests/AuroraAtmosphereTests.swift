import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 181 — Android c6c98df0 ("feat(graphics): add
/// atmospheric aurora and god rays"): the aurora atmosphere solver
/// at the iOS shell edge.
///
/// The trunk tests mirrored here (`core/src/test/kotlin/
/// app/linkpoint/core/AuroraAtmosphereTest.kt`, 3 tests):
/// - `sunGodRaysPeakWhenFacingLowSunAndZeroOutBehindOrUnderwater`
/// - `moonGodRaysUseCoolTintAndSkyAuroraAppearsAtNightOrForcePreview`
/// - `bloomAndFogRespectSettingsAndGlowToggle`
///
/// The Kotlin tests build their `EnvSample` through
/// `Env.normalizeSky` + `Env.skyState` (DEFAULT_SKY + the given
/// sunlight colour and sun/moon directions). This file builds the
/// equivalent `AuroraEnvironmentInput` directly, with the
/// intermediate values the Kotlin chain produces — derived with the
/// independent Python model of that chain (`/tmp/c181-model.py`,
/// cycle-181 working notes) and pinned here so the Swift solver
/// must agree with the Kotlin solver, not just with itself:
/// - Test 1 sunlight (1.0, 0.85, 0.65), sun (0.97, 0.04, 0.22):
///   attenuated `sunDiffuse` lightColor (0.6336, 0.4494, 0.2608),
///   lightDirection the normalised sun (0.97444, 0.04018, 0.22101).
/// - Test 2 sunlight (0.20, 0.25, 0.40), sun below horizon,
///   moon (0.92, 0.0, 0.39): `moonDiffuse` lightColor
///   (0.07231, 0.08044, 0.10772), lightDirection the normalised
///   moon (0.92069, 0.0, 0.39029).
/// - Ambient: raw sky ambient (0.25, 0.25, 0.25) by day, the fixed
///   moon ambient (0.00825, 0.00825, 0.015) by night
///   (`RegionEnvironment.kt:42`).
/// - Sky: DEFAULT_SKY cloudPosDensity1[2] = 1.0, hazeDensity 0.7,
///   hazeHorizon 0.19, blueHorizon (0.4954, 0.4954, 0.6399).
/// - Water: DEFAULT_WATER fogColor (0.0156, 0.149, 0.2509),
///   fogDensity 2.0, fogMod 0.25 — underwater fog
///   `2.0 ^ 0.25 = 1.18921` (`WaterFog.modifiedWaterFogDensity`).
///
/// No live sockets here: the iOS shell has no MockGrid and the
/// renderer leg is the next chunk (O181-1). These are pure-logic
/// vectors, run under `swift test` (LinkpointCore) and on Appetize.
final class AuroraAtmosphereTests: XCTestCase {
    // MARK: - Sample builders (the Kotlin Env chain, pre-solved)

    private func dayInput(
        lightDirection: SIMD3<Float>,
        lightColor: SIMD3<Float>,
        sunUp: Bool = true
    ) -> AuroraEnvironmentInput {
        AuroraEnvironmentInput(
            lightDirection: lightDirection,
            sunUp: sunUp,
            lightColor: lightColor,
            ambientColor: SIMD3<Float>(0.25, 0.25, 0.25),
            cloudDensity: 1.0,
            hazeDensity: 0.7,
            hazeHorizon: 0.19,
            blueHorizon: SIMD3<Float>(0.4954, 0.4954, 0.6399),
            waterFogDensity: 2.0,
            waterFogMod: 0.25,
            waterFogColor: SIMD3<Float>(0.0156, 0.149, 0.2509)
        )
    }

    private func nightInput(
        lightDirection: SIMD3<Float>,
        lightColor: SIMD3<Float>
    ) -> AuroraEnvironmentInput {
        AuroraEnvironmentInput(
            lightDirection: lightDirection,
            sunUp: false,
            lightColor: lightColor,
            // Fixed moon ambient (0.66, 0.66, 1.2) * 0.0125.
            ambientColor: SIMD3<Float>(0.00825, 0.00825, 0.015),
            cloudDensity: 1.0,
            hazeDensity: 0.7,
            hazeHorizon: 0.19,
            blueHorizon: SIMD3<Float>(0.4954, 0.4954, 0.6399),
            waterFogDensity: 2.0,
            waterFogMod: 0.25,
            waterFogColor: SIMD3<Float>(0.0156, 0.149, 0.2509)
        )
    }

    private var dayCamera: CameraPose {
        CameraPose(
            eye: SIMD3<Float>(128, 128, 25),
            center: SIMD3<Float>(138, 128, 26),
            up: SIMD3<Float>(0, 0, 1),
            fovYDegrees: 60
        )
    }

    private var nightCamera: CameraPose {
        CameraPose(
            eye: SIMD3<Float>(128, 128, 30),
            center: SIMD3<Float>(138, 128, 32),
            up: SIMD3<Float>(0, 0, 1),
            fovYDegrees: 60
        )
    }

    // MARK: - Kotlin test 1: facing low sun

    func testSunGodRaysPeakWhenFacingLowSunAndZeroOutBehindOrUnderwater() {
        // Low sun almost straight ahead along +X (+Z slight elevation).
        let facingSun = dayInput(
            lightDirection: SIMD3<Float>(0.97444, 0.04018, 0.22101),
            lightColor: SIMD3<Float>(0.6336, 0.4494, 0.2608)
        )
        let facingFrame = AuroraAtmosphere.evaluate(
            input: facingSun,
            cameraPose: dayCamera,
            aspectRatio: 16 / 9,
            waterHeight: 20,
            timeSeconds: 4,
            settings: AuroraRenderSettings(godRaysEnabled: true, godRaysIntensity: 0.8)
        )
        XCTAssertGreaterThan(facingFrame.godRaysStrength, 0.25,
                             "Facing low sun must produce visible god rays")
        // Pins the solver's exact envelope, not just the threshold:
        // 0.8 * alignment 1.0 * horizon 1.0 * golden-hour 1.296 *
        // cloud accent 0.924 = 0.958 (Python model of the Kotlin).
        XCTAssertEqual(facingFrame.godRaysStrength, 0.958, accuracy: 0.02)
        XCTAssertTrue((0.45 ... 0.55).contains(facingFrame.sunScreenU))
        XCTAssertEqual(facingFrame.sunScreenU, 0.480, accuracy: 0.01)
        XCTAssertFalse(facingFrame.underwater)
        // Day fog: hazeBase (0.7*0.0042 + 0.19*0.0018) = 0.00328.
        XCTAssertEqual(facingFrame.fogDensity, 0.00328, accuracy: 0.0002)
        // Curtain phase: (4 * 0.18) % 2pi = 0.72.
        XCTAssertEqual(facingFrame.auroraPhase, 0.72, accuracy: 0.001)

        // Looking away from sun yields 0 god rays.
        let awaySun = dayInput(
            lightDirection: SIMD3<Float>(-0.97444, 0, 0.22101),
            lightColor: SIMD3<Float>(0.6336, 0.4494, 0.2608)
        )
        let awayFrame = AuroraAtmosphere.evaluate(
            input: awaySun,
            cameraPose: dayCamera,
            aspectRatio: 16 / 9,
            waterHeight: 20,
            timeSeconds: 4
        )
        XCTAssertEqual(awayFrame.godRaysStrength, 0, accuracy: 0.0001)

        // Underwater suppresses god rays and boosts water fog density.
        let underwaterPose = CameraPose(
            eye: SIMD3<Float>(128, 128, 12),
            center: SIMD3<Float>(138, 128, 13),
            up: SIMD3<Float>(0, 0, 1),
            fovYDegrees: 60
        )
        let underFrame = AuroraAtmosphere.evaluate(
            input: facingSun,
            cameraPose: underwaterPose,
            aspectRatio: 16 / 9,
            waterHeight: 20,
            timeSeconds: 4
        )
        XCTAssertTrue(underFrame.underwater)
        XCTAssertEqual(underFrame.godRaysStrength, 0, accuracy: 0.0001)
        XCTAssertEqual(underFrame.auroraStrength, 0, accuracy: 0.0001)
        XCTAssertGreaterThan(underFrame.fogDensity, facingFrame.fogDensity,
                             "Underwater fog must exceed dry atmospheric fog")
        // 2.0 ^ 0.25 = 1.18921 (WaterFog.modifiedWaterFogDensity).
        XCTAssertEqual(underFrame.fogDensity, 1.18921, accuracy: 0.001)
    }

    // MARK: - Kotlin test 2: moon night + force preview

    func testMoonGodRaysUseCoolTintAndSkyAuroraAppearsAtNightOrForcePreview() {
        let nightMoon = nightInput(
            lightDirection: SIMD3<Float>(0.92069, 0, 0.39029),
            lightColor: SIMD3<Float>(0.07231, 0.08044, 0.10772)
        )
        let nightFrame = AuroraAtmosphere.evaluate(
            input: nightMoon,
            cameraPose: nightCamera,
            aspectRatio: 1.5,
            waterHeight: 20,
            timeSeconds: 10,
            settings: AuroraRenderSettings(godRaysIntensity: 0.9, skyAuroraIntensity: 0.7)
        )
        XCTAssertFalse(nightFrame.lightIsSun)
        XCTAssertGreaterThan(nightFrame.godRaysStrength, 0.1,
                             "Moon god rays must be active when facing bright moon")
        XCTAssertEqual(nightFrame.godRaysStrength, 0.556, accuracy: 0.02)
        XCTAssertGreaterThan(nightFrame.godRaysColor.z, nightFrame.godRaysColor.x,
                             "Moon ray tint should skew cooler blue than red")
        XCTAssertGreaterThan(nightFrame.auroraStrength, 0.4,
                             "Night sky must reveal sky aurora curtains")
        XCTAssertEqual(nightFrame.auroraStrength, 0.7, accuracy: 0.001)
        // Night exposure 1.08; moon inscatter power 5.0.
        XCTAssertEqual(nightFrame.exposure, 1.08, accuracy: 0.001)
        XCTAssertEqual(nightFrame.fogInscatterPower, 5.0, accuracy: 0.001)
        // Curtain phase: (10 * 0.18) % 2pi = 1.8.
        XCTAssertEqual(nightFrame.auroraPhase, 1.8, accuracy: 0.001)

        // High noon suppresses aurora unless PhotoTools force-preview is enabled.
        let highNoon = dayInput(
            lightDirection: SIMD3<Float>(0.15129, 0, 0.98851),
            lightColor: SIMD3<Float>(0.6336, 0.4494, 0.2608)
        )
        let noonNormal = AuroraAtmosphere.evaluate(
            input: highNoon,
            cameraPose: nightCamera,
            aspectRatio: 1.5,
            waterHeight: 20,
            timeSeconds: 10,
            settings: AuroraRenderSettings(skyAuroraIntensity: 0.7, skyAuroraForcePreview: false)
        )
        XCTAssertEqual(noonNormal.auroraStrength, 0, accuracy: 0.0001)

        let noonPreview = AuroraAtmosphere.evaluate(
            input: highNoon,
            cameraPose: nightCamera,
            aspectRatio: 1.5,
            waterHeight: 20,
            timeSeconds: 10,
            settings: AuroraRenderSettings(skyAuroraIntensity: 0.7, skyAuroraForcePreview: true)
        )
        XCTAssertEqual(noonPreview.auroraStrength, 0.7, accuracy: 0.0001)
    }

    // MARK: - Kotlin test 3: bloom and fog respect settings and glow toggle

    func testBloomAndFogRespectSettingsAndGlowToggle() {
        let day = dayInput(
            lightDirection: SIMD3<Float>(0.8, 0, 0.6),
            lightColor: SIMD3<Float>(0.6336, 0.4494, 0.2608)
        )

        let noGlow = AuroraAtmosphere.evaluate(
            input: day,
            cameraPose: nightCamera,
            aspectRatio: 1.6,
            waterHeight: 20,
            timeSeconds: 0,
            settings: AuroraRenderSettings(fogDensityMultiplier: 2.0, bloomStrength: 1.2),
            glowEnabled: false
        )
        XCTAssertFalse(noGlow.bloomEnabled)
        XCTAssertEqual(noGlow.bloomStrength, 0, accuracy: 0.0001)

        let zeroFog = AuroraAtmosphere.evaluate(
            input: day,
            cameraPose: nightCamera,
            aspectRatio: 1.6,
            waterHeight: 20,
            timeSeconds: 0,
            settings: AuroraRenderSettings(fogDensityMultiplier: 0.0, bloomStrength: 1.2),
            glowEnabled: true
        )
        XCTAssertTrue(zeroFog.bloomEnabled)
        XCTAssertEqual(zeroFog.bloomStrength, 1.2, accuracy: 0.0001)
        XCTAssertEqual(zeroFog.fogDensity, 0, accuracy: 0.00001)
        XCTAssertGreaterThan(noGlow.fogDensity, zeroFog.fogDensity)
        // Fog multiplier 2.0 doubles the 0.00328 haze base.
        XCTAssertEqual(noGlow.fogDensity, 0.00656, accuracy: 0.0002)
    }

    // MARK: - Settings normalization (Kotlin `normalized()`)

    func testRenderSettingsNormalizedClampsRanges() {
        let clamped = AuroraRenderSettings(
            godRaysIntensity: 2.0,
            skyAuroraIntensity: -0.5,
            fogDensityMultiplier: 3.0,
            bloomStrength: 9.0
        ).normalized()
        XCTAssertEqual(clamped.godRaysIntensity, 1.0, accuracy: 0.001)
        XCTAssertEqual(clamped.skyAuroraIntensity, 0.0, accuracy: 0.001)
        XCTAssertEqual(clamped.fogDensityMultiplier, 2.0, accuracy: 0.001)
        XCTAssertEqual(clamped.bloomStrength, 1.5, accuracy: 0.001)
        XCTAssertEqual(AuroraRenderSettings.default.godRaysIntensity, 0.65, accuracy: 0.001)
        XCTAssertEqual(AuroraRenderSettings.default.skyAuroraIntensity, 0.55, accuracy: 0.001)
        XCTAssertEqual(AuroraRenderSettings.default.fogDensityMultiplier, 1.0, accuracy: 0.001)
        XCTAssertEqual(AuroraRenderSettings.default.bloomStrength, 0.55, accuracy: 0.001)
    }

    // MARK: - Persisted preferences (GraphicsRenderPreferences)

    func testGraphicsPreferencesAuroraDefaultsAndClamping() {
        let defaults = GraphicsRenderPreferences.default
        XCTAssertTrue(defaults.auroraGodRaysEnabled)
        XCTAssertEqual(defaults.auroraGodRaysIntensity, 0.65, accuracy: 0.001)
        XCTAssertTrue(defaults.auroraSkyEnabled)
        XCTAssertEqual(defaults.auroraSkyIntensity, 0.55, accuracy: 0.001)
        XCTAssertEqual(defaults.auroraFogDensityMultiplier, 1.0, accuracy: 0.001)
        XCTAssertEqual(defaults.auroraBloomStrength, 0.55, accuracy: 0.001)
        XCTAssertTrue(defaults.auroraProgressiveAvatarStreaming)

        var out = GraphicsRenderPreferences.default
        out.auroraGodRaysIntensity = 5.0
        out.auroraSkyIntensity = -1.0
        out.auroraFogDensityMultiplier = 9.0
        out.auroraBloomStrength = -2.0
        let clamped = out.clamped()
        XCTAssertEqual(clamped.auroraGodRaysIntensity, 1.0, accuracy: 0.001)
        XCTAssertEqual(clamped.auroraSkyIntensity, 0.0, accuracy: 0.001)
        XCTAssertEqual(clamped.auroraFogDensityMultiplier, 2.0, accuracy: 0.001)
        XCTAssertEqual(clamped.auroraBloomStrength, 0.0, accuracy: 0.001)

        // Aurora fields are NOT preset fields: applying a preset
        // leaves them untouched (same rule as vsyncModeKey).
        var tuned = GraphicsRenderPreferences.default
        tuned.auroraGodRaysEnabled = false
        tuned.auroraBloomStrength = 1.2
        let afterPreset = tuned.applyingPreset(.recommended)
        XCTAssertFalse(afterPreset.auroraGodRaysEnabled)
        XCTAssertEqual(afterPreset.auroraBloomStrength, 1.2, accuracy: 0.001)
    }
}
