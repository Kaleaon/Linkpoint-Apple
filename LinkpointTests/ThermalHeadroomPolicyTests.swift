// Mirror cycle 509 — XCTest mirror of Android PR #389 thermal
// headroom / performance-hint semantics (PR #316 tooling-only).
// Not executed: no Xcode on this VM — Apple proof pending.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ThermalHeadroomPolicyTests: XCTestCase {
    func testTierBoundariesMatchAndroidThresholds() {
        XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: 0.5, thermalThrottling: false), .normal)
        XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: 0.749, thermalThrottling: false), .normal)
        for warm: Float in [0.75, 0.8, 0.89] {
            XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: warm, thermalThrottling: false), .preThrottle)
        }
        for hot: Float in [0.90, 0.95, 1.15] {
            XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: hot, thermalThrottling: false), .throttled)
        }
        for invalid: Float? in [Float.nan, -0.5, Float.infinity, -Float.infinity, nil] {
            XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: invalid, thermalThrottling: false), .normal)
            XCTAssertNil(ThermalHeadroomPolicy.sanitize(invalid))
        }
        // OS throttling wins even with a cool or invalid forecast.
        XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: 0.5, thermalThrottling: true), .throttled)
        XCTAssertEqual(ThermalHeadroomPolicy.tier(headroom: .nan, thermalThrottling: true), .throttled)
        XCTAssertEqual(ThermalHeadroomPolicy.sanitize(0), 0)
    }

    func testThermalStateTranslationAndCombination() {
        XCTAssertEqual(ThermalHeadroomPolicy.tier(thermalState: .nominal), .normal)
        XCTAssertEqual(ThermalHeadroomPolicy.tier(thermalState: .fair), .preThrottle)
        XCTAssertEqual(ThermalHeadroomPolicy.tier(thermalState: .serious), .throttled)
        XCTAssertEqual(ThermalHeadroomPolicy.tier(thermalState: .critical), .throttled)
        // Worse of forecast and native state wins, both ways.
        XCTAssertEqual(
            ThermalHeadroomPolicy.tier(headroom: 0.5, thermalThrottling: false, thermalState: .fair),
            .preThrottle
        )
        XCTAssertEqual(
            ThermalHeadroomPolicy.tier(headroom: 0.95, thermalThrottling: false, thermalState: .nominal),
            .throttled
        )
    }

    func testSnapshotPowerConstraintSemantics() {
        let cool = ThermalPowerSnapshot(
            power: DevicePowerState(isCharging: true, batteryPercent: 90),
            thermalHeadroom: 0.5
        )
        XCTAssertEqual(cool.thermalTier, .normal)
        XCTAssertFalse(cool.isPowerConstrained)

        // Pre-throttle keeps the target refresh rate and is not
        // power-constrained (resolution/post-FX step down instead).
        let warm = ThermalPowerSnapshot(
            power: DevicePowerState(isCharging: true, batteryPercent: 90),
            thermalHeadroom: 0.8
        )
        XCTAssertTrue(warm.isThermalPreThrottle)
        XCTAssertFalse(warm.isThermalProtectionActive)
        XCTAssertFalse(warm.isPowerConstrained)
        XCTAssertTrue(warm.thermalTier.keepsTargetRefreshRate)
        XCTAssertTrue(warm.thermalTier.capOptionalPostFx)

        let hot = ThermalPowerSnapshot(
            power: DevicePowerState(isCharging: true, batteryPercent: 90),
            thermalHeadroom: 0.95
        )
        XCTAssertTrue(hot.isThermalProtectionActive)
        XCTAssertTrue(hot.isPowerConstrained)
        XCTAssertFalse(hot.thermalTier.keepsTargetRefreshRate)

        // Low unplugged battery still constrains on its own.
        let lowBattery = ThermalPowerSnapshot(
            power: DevicePowerState(isCharging: false, batteryPercent: 20),
            thermalHeadroom: 0.5
        )
        XCTAssertTrue(lowBattery.isPowerConstrained)
    }

    func testRenderProfileTierTable() {
        let normal = ThermalHeadroomPolicy.resolveRenderProfile(
            dynamicResolutionEnabled: false, drawDistanceMeters: 320,
            maxDrawnObjects: 2000, batterySaverEnabled: false, tier: .normal
        )
        XCTAssertFalse(normal.enabled)
        XCTAssertEqual(normal.maxScale, 1.0, accuracy: 0.001)
        XCTAssertTrue(normal.highQualityUpscaling)
        XCTAssertFalse(normal.capOptionalPostFx)

        let preThrottle = ThermalHeadroomPolicy.resolveRenderProfile(
            dynamicResolutionEnabled: false, drawDistanceMeters: 320,
            maxDrawnObjects: 2000, batterySaverEnabled: false, tier: .preThrottle
        )
        XCTAssertTrue(preThrottle.enabled)
        XCTAssertEqual(preThrottle.minScale, 0.80, accuracy: 0.001)
        XCTAssertEqual(preThrottle.maxScale, ThermalHeadroomPolicy.preThrottleMaxResScale, accuracy: 0.001)
        XCTAssertTrue(preThrottle.highQualityUpscaling)
        XCTAssertTrue(preThrottle.capOptionalPostFx)

        let throttled = ThermalHeadroomPolicy.resolveRenderProfile(
            dynamicResolutionEnabled: false, drawDistanceMeters: 320,
            maxDrawnObjects: 2000, batterySaverEnabled: false, tier: .throttled
        )
        XCTAssertTrue(throttled.enabled)
        XCTAssertEqual(throttled.minScale, 0.50, accuracy: 0.001)
        XCTAssertEqual(throttled.maxScale, 0.72, accuracy: 0.001)
        XCTAssertFalse(throttled.highQualityUpscaling)
        XCTAssertTrue(throttled.capOptionalPostFx)

        // Battery saver forces the protect profile even when cool.
        let saver = ThermalHeadroomPolicy.resolveRenderProfile(
            dynamicResolutionEnabled: true, drawDistanceMeters: 128,
            maxDrawnObjects: 1000, batterySaverEnabled: true, tier: .normal
        )
        XCTAssertEqual(saver.maxScale, 0.72, accuracy: 0.001)
        XCTAssertTrue(saver.capOptionalPostFx)
    }

    func testPostFxPlanSingleSource() {
        let uncapped = ThermalPostFxPlan.resolve(
            glowOn: true, depthOfFieldOn: true, refractionOn: true,
            batterySaverEnabled: false, tier: .normal
        )
        XCTAssertFalse(uncapped.capOptionalPostFx)
        XCTAssertTrue(uncapped.glowAllowed && uncapped.depthOfFieldAllowed && uncapped.refractionAllowed)

        for tier in [ThermalHeadroomTier.preThrottle, .throttled] {
            let capped = ThermalPostFxPlan.resolve(
                glowOn: true, depthOfFieldOn: true, refractionOn: true,
                batterySaverEnabled: false, tier: tier
            )
            XCTAssertTrue(capped.capOptionalPostFx)
            XCTAssertFalse(capped.glowAllowed || capped.depthOfFieldAllowed || capped.refractionAllowed)
        }

        // Battery saver caps consistently with the render profile
        // (Android syncGlow missed this arm).
        let saver = ThermalPostFxPlan.resolve(
            glowOn: true, depthOfFieldOn: false, refractionOn: true,
            batterySaverEnabled: true, tier: .normal
        )
        XCTAssertTrue(saver.capOptionalPostFx)
        XCTAssertFalse(saver.glowAllowed)
        XCTAssertFalse(saver.refractionAllowed)
    }

    func testPollerRateLimitForecastAndClamps() {
        var nowMs: Int64 = 1_000
        var forecastArgs: [Int] = []
        var readings: [Float] = [0.5, 0.8, 0.95]
        let poller = ThermalHeadroomPoller(
            minIntervalMs: 1, forecastSeconds: 0,
            clockMs: { nowMs },
            provider: { forecast in
                forecastArgs.append(forecast)
                return readings.removeFirst()
            }
        )
        // Sub-10 s interval and non-positive forecast are clamped.
        XCTAssertEqual(poller.minIntervalMs, 10_000)
        XCTAssertEqual(poller.forecastSeconds, 1)

        XCTAssertEqual(poller.poll(), 0.5)
        nowMs += 5_000
        XCTAssertEqual(poller.poll(), 0.5)
        nowMs += 4_999
        XCTAssertEqual(poller.poll(), 0.5)
        XCTAssertEqual(forecastArgs.count, 1)
        nowMs += 1
        XCTAssertEqual(poller.poll(), 0.8)
        nowMs += 10_000
        XCTAssertEqual(poller.poll(), 0.95)
        XCTAssertEqual(forecastArgs, [1, 1, 1])
    }

    func testPollerDefaultForecastIsTenSeconds() {
        var forecastArgs: [Int] = []
        let poller = ThermalHeadroomPoller(
            clockMs: { 0 },
            provider: { forecast in forecastArgs.append(forecast); return 0.5 }
        )
        XCTAssertEqual(poller.poll(), 0.5)
        XCTAssertEqual(forecastArgs, [10])
    }

    func testPollerInvalidExpiryAndBackwardsClock() {
        var nowMs: Int64 = 0
        var next: Float? = .nan
        var shouldThrow = false
        struct ProviderError: Error {}
        let poller = ThermalHeadroomPoller(
            clockMs: { nowMs },
            provider: { _ in
                if shouldThrow { throw ProviderError() }
                return next
            }
        )
        XCTAssertNil(poller.poll())
        nowMs += 10_000
        next = -0.25
        XCTAssertNil(poller.poll())
        nowMs += 10_000
        next = 0.8
        XCTAssertEqual(poller.poll(), 0.8)
        // One transient invalid poll keeps the last valid reading;
        // the second consecutive one expires it (Android kept it
        // forever).
        nowMs += 10_000
        next = .nan
        XCTAssertEqual(poller.poll(), 0.8)
        nowMs += 10_000
        shouldThrow = true
        XCTAssertNil(poller.poll())
        // A backwards clock re-polls instead of pinning the cache.
        shouldThrow = false
        next = 0.95
        nowMs -= 5_000
        XCTAssertEqual(poller.poll(), 0.95)
        poller.reset()
        XCTAssertEqual(poller.poll(), 0.95)
    }

    private final class FakeReporter: FrameWorkDurationReporting {
        var failUpdate = false
        var reported: [Int64] = []
        var updatedTargets: [Int64] = []
        var closeCount = 0
        func reportActualWorkDuration(nanos: Int64) -> Bool {
            reported.append(nanos)
            return true
        }

        func updateTargetWorkDuration(nanos: Int64) -> Bool {
            if failUpdate { return false }
            updatedTargets.append(nanos)
            return true
        }

        func close() { closeCount += 1 }
    }

    func testHintControllerLifecycleAndDedupe() {
        let fake = FakeReporter()
        var created: [(Int64, Int64)] = []
        let controller = RenderFrameHintController(
            supported: true,
            sessionFactory: { token, target in created.append((token, target)); return fake },
            threadTokenProvider: { 4242 }
        )
        XCTAssertFalse(controller.isActive)
        controller.updateTargetFps(60)
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(created.count, 1)
        XCTAssertEqual(created.first?.0, 4242)
        XCTAssertEqual(created.first?.1, 16_666_666)

        controller.updateTargetFps(60)
        XCTAssertTrue(fake.updatedTargets.isEmpty)

        controller.reportActualWorkDuration(nanos: 0)
        controller.reportActualWorkDuration(nanos: -100)
        controller.reportActualWorkDuration(nanos: 9_500_000)
        XCTAssertEqual(fake.reported, [9_500_000])

        controller.updateTargetFps(30)
        controller.updateTargetFps(120)
        XCTAssertEqual(fake.updatedTargets, [33_333_333, 8_333_333])

        controller.close()
        controller.close()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(fake.closeCount, 1)
        controller.updateTargetFps(60)
        controller.reportActualWorkDuration(nanos: 5_000_000)
        XCTAssertEqual(fake.reported, [9_500_000])
    }

    func testHintControllerRetriesFailedCreationAndUpdate() {
        let fake = FakeReporter()
        var attempts = 0
        let controller = RenderFrameHintController(
            supported: true,
            sessionFactory: { _, _ in
                attempts += 1
                return attempts == 1 ? nil : fake
            },
            threadTokenProvider: { 777 }
        )
        // Android latches this failure forever; here it retries.
        controller.updateTargetFps(60)
        XCTAssertFalse(controller.isActive)
        controller.updateTargetFps(60)
        XCTAssertTrue(controller.isActive)
        XCTAssertEqual(attempts, 2)

        // A failed target update is not deduped away.
        fake.failUpdate = true
        controller.updateTargetFps(30)
        XCTAssertTrue(fake.updatedTargets.isEmpty)
        fake.failUpdate = false
        controller.updateTargetFps(30)
        XCTAssertEqual(fake.updatedTargets, [33_333_333])
        controller.close()
    }

    func testHintControllerUnsupportedAndTargetMath() {
        var createCalls = 0
        let controller = RenderFrameHintController(
            supported: false,
            sessionFactory: { _, _ in createCalls += 1; return FakeReporter() },
            threadTokenProvider: { 1001 }
        )
        controller.updateTargetFps(60)
        controller.reportActualWorkDuration(nanos: 12_000_000, targetFps: 60)
        controller.close()
        XCTAssertFalse(controller.isActive)
        XCTAssertEqual(createCalls, 0)

        XCTAssertEqual(RenderFrameHintController.targetWorkDurationNanos(forFps: 60), 16_666_666)
        XCTAssertEqual(RenderFrameHintController.targetWorkDurationNanos(forFps: 30), 33_333_333)
        XCTAssertEqual(RenderFrameHintController.targetWorkDurationNanos(forFps: 120), 8_333_333)
        // Sanitized through AdaptiveVSyncController (24...240, NaN -> 60).
        XCTAssertEqual(RenderFrameHintController.targetWorkDurationNanos(forFps: .nan), 16_666_666)
        XCTAssertEqual(
            RenderFrameHintController.targetWorkDurationNanos(forFps: 1_000),
            RenderFrameHintController.targetWorkDurationNanos(forFps: 240)
        )
    }
}

final class ThermalProtectionLabelsTests: XCTestCase {
    func testEnglishLabels() {
        let e = ThermalProtectionLabels.english
        XCTAssertEqual(e.badgeLimit, "Thermal limit")
        XCTAssertEqual(
            e.backendBadge(backend: "Filament Metal"),
            "Filament Metal · Thermal Limit"
        )
        XCTAssertTrue(
            e.phototoolsQualityNote.contains("SSAO")
        )
    }

    func testBackendBadgeRefusals() {
        let e = ThermalProtectionLabels.english
        XCTAssertNil(e.backendBadge(backend: "  "))
        XCTAssertNil(e.backendBadge(backend: "a\nb"))
        XCTAssertEqual(
            e.backendBadge(backend: "%1$s"),
            "%1$s · Thermal Limit"
        )
    }

    func testResolveDegradesPerField() {
        let labels = ThermalProtectionLabels.resolve {
            key in
            key.rawValue.hasSuffix("thermal_badge_limit")
                ? "Limite thermique"
                : key.rawValue
        }
        XCTAssertEqual(labels.badgeLimit, "Limite thermique")
        XCTAssertEqual(
            labels.aaSummary,
            ThermalProtectionLabels.english.aaSummary
        )
        XCTAssertEqual(
            labels.backendLimit,
            ThermalProtectionLabels.english.backendLimit
        )
    }

    func testResolveRejectsBadTemplate() {
        let labels = ThermalProtectionLabels.resolve {
            key in
            key.rawValue.hasSuffix("thermal_backend_limit")
                ? "{backend} {backend}"
                : "Paused"
        }
        XCTAssertEqual(
            labels.backendLimit,
            ThermalProtectionLabels.english.backendLimit
        )
        XCTAssertEqual(labels.glowSummary, "Paused")
    }
}
