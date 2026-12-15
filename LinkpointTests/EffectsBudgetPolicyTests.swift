// Linkpoint for iOS — unified effects budget tests (cycle 598).
// UNVERIFIED-ON-APPLE: no Xcode on the build host; these run
// under Xcode/Appetize in catch-up G-598-2.

#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif
import XCTest

final class EffectsBudgetPolicyTests: XCTestCase {
    private func governor(
        particles: Int = 1536,
        divisor: Int = 1,
        lightScale: Float = 1,
        dropScale: Float = 1,
        shelterScale: Float = 1,
        prefetch: Bool = true,
        drawScale: Float = 1
    ) -> EffectsGovernorBudget {
        EffectsGovernorBudget(
            maxParticles: particles,
            particleStepDivisor: divisor,
            localLightScale: lightScale,
            weatherDropScale: dropScale,
            weatherShelterCheckIntervalScale: shelterScale,
            allowProjectorPrefetch: prefetch,
            drawDistanceScale: drawScale
        )
    }

    func testPresetCeilingsMatchAndroidTable() {
        XCTAssertEqual(EffectsGraphicsPreset.low.maxLocalLights, 6)
        XCTAssertEqual(EffectsGraphicsPreset.low.maxParticles, 256)
        XCTAssertEqual(EffectsGraphicsPreset.low.maxWeatherDrops, 256)
        XCTAssertEqual(EffectsGraphicsPreset.mid.maxLocalLights, 16)
        XCTAssertEqual(EffectsGraphicsPreset.mid.maxParticles, 1024)
        XCTAssertEqual(EffectsGraphicsPreset.mid.maxWeatherDrops, 640)
        XCTAssertEqual(EffectsGraphicsPreset.ultra.maxLocalLights, 24)
        XCTAssertEqual(EffectsGraphicsPreset.ultra.maxParticles, 1536)
        XCTAssertEqual(EffectsGraphicsPreset.ultra.maxWeatherDrops, 1024)
    }

    func testFullBudgetAtMidPresetStandardTier() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor()
        )
        XCTAssertEqual(budget.maxLocalLights, 16)
        XCTAssertEqual(budget.maxParticles, 1024)
        XCTAssertEqual(budget.maxWeatherDrops, 640)
        XCTAssertTrue(budget.allowWeather)
        XCTAssertTrue(budget.allowWeatherShelterQuery)
        XCTAssertTrue(budget.allowProjectorPrefetch)
        XCTAssertEqual(budget.maxLightRangeMeters, 128)
        XCTAssertEqual(budget.weatherShelterCheckIntervalNs, 350_000_000)
        XCTAssertFalse(budget.isHardThrottled)
    }

    func testTierCeilingBindsAboveConstrained() {
        // Android only capped CONSTRAINED; a high preset on
        // standard hardware must not exceed the tier ceiling.
        let budget = EffectsBudgetPolicy.resolve(
            preset: .ultra, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor()
        )
        XCTAssertEqual(budget.maxLocalLights, 16)
        XCTAssertEqual(budget.maxParticles, 1024)
        XCTAssertEqual(budget.maxWeatherDrops, 640)
    }

    func testConstrainedTierCapsHighPreset() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .high, deviceTier: .constrained,
            drawDistanceMeters: 64, governor: governor()
        )
        XCTAssertEqual(budget.maxLocalLights, 6)
        XCTAssertEqual(budget.maxParticles, 256)
        XCTAssertEqual(budget.maxWeatherDrops, 256)
    }

    func testGovernorScalesLightsAndDrops() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .highEnd,
            drawDistanceMeters: 128,
            governor: governor(lightScale: 0.5, dropScale: 0.5)
        )
        XCTAssertEqual(budget.maxLocalLights, 8)
        XCTAssertEqual(budget.maxWeatherDrops, 320)
    }

    func testZeroScaleResolvesToZeroNotOne() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128,
            governor: governor(lightScale: 0, dropScale: 0)
        )
        XCTAssertEqual(budget.maxLocalLights, 0)
        XCTAssertEqual(budget.maxWeatherDrops, 0)
        XCTAssertFalse(budget.allowWeather)
        XCTAssertFalse(budget.allowWeatherShelterQuery)
    }

    func testPositiveTinyScaleKeepsOne() {
        XCTAssertEqual(
            EffectsBudgetPolicy.scaledCount(base: 6, scale: 0.01, ceiling: 24),
            1
        )
    }

    func testLowPowerModeForcesConserve() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .ultra, deviceTier: .highEnd,
            drawDistanceMeters: 256, governor: governor(),
            lowPowerModeEnabled: true
        )
        XCTAssertEqual(budget.maxLocalLights, 6) // 24 * 0.25
        XCTAssertEqual(budget.maxParticles, 384)
        XCTAssertEqual(budget.particleStepDivisor, 3)
        XCTAssertEqual(budget.maxWeatherDrops, 0)
        XCTAssertFalse(budget.allowWeather)
        XCTAssertFalse(budget.allowProjectorPrefetch)
        XCTAssertEqual(budget.weatherShelterCheckIntervalNs, 1_400_000_000)
        XCTAssertEqual(budget.throttleReasons, [.lowPowerMode])
    }

    func testThermalThrottlingForcesConserve() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor(),
            thermalTier: .throttled
        )
        XCTAssertTrue(budget.isHardThrottled)
        XCTAssertEqual(budget.throttleReasons, [.thermalThrottling])
        XCTAssertEqual(budget.maxWeatherDrops, 0)
    }

    func testPreThrottleDoesNotHardThrottle() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor(),
            thermalTier: .preThrottle
        )
        XCTAssertFalse(budget.isHardThrottled)
        XCTAssertTrue(budget.allowWeather)
    }

    func testBackgroundedSuspendsParticlesAndWeather() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor(),
            isForeground: false
        )
        XCTAssertEqual(budget.maxParticles, 0)
        XCTAssertEqual(budget.maxWeatherDrops, 0)
        XCTAssertFalse(budget.allowProjectorPrefetch)
        XCTAssertEqual(budget.throttleReasons, [.backgrounded])
    }

    func testNonFiniteInputsFailClosed() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: .nan,
            governor: governor(
                lightScale: .nan, dropScale: .infinity,
                shelterScale: .nan, drawScale: .nan
            ),
            lightFarClipMeters: .nan
        )
        XCTAssertEqual(budget.maxLocalLights, 0)
        XCTAssertEqual(budget.maxWeatherDrops, 0)
        XCTAssertEqual(budget.maxLightRangeMeters, 0)
        XCTAssertLessThanOrEqual(
            budget.weatherShelterCheckIntervalNs,
            EffectsBudgetPolicy.maxShelterCheckIntervalNs
        )
    }

    func testLightRangeBoundedByDrawAndFarClip() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 512,
            governor: governor(drawScale: 0.5),
            lightFarClipMeters: 256
        )
        XCTAssertEqual(budget.maxLightRangeMeters, 256)
    }

    func testShelterIntervalClamped() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .mid, deviceTier: .standard,
            drawDistanceMeters: 128,
            governor: governor(shelterScale: 1000),
            baseWeatherShelterCheckIntervalNs: Int64.max
        )
        XCTAssertEqual(
            budget.weatherShelterCheckIntervalNs,
            EffectsBudgetPolicy.maxShelterCheckIntervalNs
        )
    }

    func testGovernorBudgetFromSnapshotTiers() {
        func snapshot(_ tier: AdaptiveBudgetTier) -> AdaptiveBudgetSnapshot {
            AdaptiveBudgetSnapshot(
                tier: tier, emaFrameTimeMs: 16, targetFrameTimeMs: 16,
                uploadTimeBudgetNs: 0, maxUploadsPerFrame: 0,
                maxPreloadUploadsPerFrame: 0, maxUploadBytesPerFrame: 0,
                maxCreatePerSync: 0, lodScaleMultiplier: 1,
                maxParticles: 768, particleStepDivisor: 2,
                distantDiscardBoost: 0, preferCompactOpaqueRgb565: false,
                predictivePreloadsAllowed: true
            )
        }
        let balanced = EffectsGovernorBudget(snapshot: snapshot(.balanced))
        XCTAssertEqual(balanced.localLightScale, 0.5)
        XCTAssertEqual(balanced.weatherDropScale, 0.5)
        XCTAssertEqual(balanced.weatherShelterCheckIntervalScale, 2)
        XCTAssertTrue(balanced.allowProjectorPrefetch)
        XCTAssertEqual(balanced.maxParticles, 768)

        let conserve = EffectsGovernorBudget(snapshot: snapshot(.conserve))
        XCTAssertEqual(conserve.localLightScale, 0.25)
        XCTAssertEqual(conserve.weatherDropScale, 0)
        XCTAssertFalse(conserve.allowProjectorPrefetch)
    }

    func testWeatherGeometryRanging() {
        let budget = EffectsBudgetPolicy.resolve(
            preset: .low, deviceTier: .standard,
            drawDistanceMeters: 128, governor: governor()
        )
        XCTAssertEqual(budget.activeWeatherDropCount(capacity: 1024), 256)
        XCTAssertEqual(budget.weatherIndexCount(capacity: 1024), 1536)
        XCTAssertEqual(budget.activeWeatherDropCount(capacity: 100), 100)
        XCTAssertEqual(budget.activeWeatherDropCount(capacity: -1), 0)
        XCTAssertTrue(budget.shouldDrawWeather(
            capacity: 1024, enabledByFilter: true,
            precipitationVisible: true, activeDensity: 0.5
        ))
        XCTAssertFalse(budget.shouldDrawWeather(
            capacity: 1024, enabledByFilter: true,
            precipitationVisible: true, activeDensity: 0.01
        ))
        XCTAssertFalse(budget.shouldDrawWeather(
            capacity: 1024, enabledByFilter: false,
            precipitationVisible: true, activeDensity: 0.5
        ))
        XCTAssertFalse(budget.shouldDrawWeather(
            capacity: 1024, enabledByFilter: true,
            precipitationVisible: true, activeDensity: .nan
        ))
    }
}
