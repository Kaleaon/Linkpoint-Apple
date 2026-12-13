// Mirror cycle 516 — screen-space reflections (SSR)
// settings/policy vectors (Android PR #386, remainder
// G-515-1). UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SsrGraphicsSettingsTests: XCTestCase {
    func testPresetLadderOffFourTiersThenOnTop() {
        XCTAssertFalse(GraphicsPreset.low.ssrEnabled)
        XCTAssertFalse(GraphicsPreset.lowMid.ssrEnabled)
        XCTAssertFalse(GraphicsPreset.mid.ssrEnabled)
        XCTAssertFalse(GraphicsPreset.midHigh.ssrEnabled)
        XCTAssertTrue(GraphicsPreset.high.ssrEnabled)
        XCTAssertTrue(GraphicsPreset.highUltra.ssrEnabled)
        XCTAssertTrue(GraphicsPreset.ultra.ssrEnabled)
        XCTAssertFalse(GraphicsPreset.mid.toSnapshot().ssrEnabled)
        XCTAssertTrue(GraphicsPreset.ultra.toSnapshot().ssrEnabled)
    }

    func testCustomSsrBreaksPresetMatchAndShiftsNearest() {
        var snap = GraphicsPreset.mid.toSnapshot()
        XCTAssertEqual(WorldRenderOptimization.matchingPreset(snap), .mid)
        snap.ssrEnabled = true
        XCTAssertNil(WorldRenderOptimization.matchingPreset(snap))
        XCTAssertFalse(snap.approxEquals(GraphicsPreset.mid.toSnapshot()))
        XCTAssertEqual(WorldRenderOptimization.nearestPresetLevel(snap),
                       GraphicsPreset.mid.rawValue)
        var high = GraphicsPreset.high.toSnapshot()
        high.ssrEnabled = false
        XCTAssertNil(WorldRenderOptimization.matchingPreset(high))
        XCTAssertEqual(WorldRenderOptimization.nearestPresetLevel(high),
                       GraphicsPreset.high.rawValue)
    }

    func testCodecRoundTripAndLegacyFallback() {
        var snap = GraphicsPreset.mid.toSnapshot()
        snap.ssrEnabled = true
        let encoded = SavedGraphicsPresetCodec.encode(
            [SavedGraphicsPreset(name: "Photo", snapshot: snap)]
        )
        XCTAssertTrue(encoded.contains("\"ssr\""))
        let decoded = SavedGraphicsPresetCodec.decode(encoded)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.snapshot.ssrEnabled, true)
        let legacy = "[{\"name\":\"Legacy\",\"draw\":128,\"objs\":1000,\"lod\":1.25,\"dynRes\":true,\"shadows\":1,\"shadowScale\":1.0,\"glow\":true,\"skyIbl\":true,\"gpuSkin\":true,\"vram\":256,\"arc\":120000}]"
        XCTAssertEqual(SavedGraphicsPresetCodec.decode(legacy).first?.snapshot.ssrEnabled, false)
        // Mistyped values never silently enable SSR.
        let mistyped = "[{\"name\":\"Bad\",\"ssr\":\"true\"}]"
        XCTAssertEqual(SavedGraphicsPresetCodec.decode(mistyped).first?.snapshot.ssrEnabled, false)
    }

    func testResolveUngatedExactParameters() {
        let p = WorldRenderOptimization.resolveSsr(enabled: true)
        XCTAssertTrue(p.enabled)
        XCTAssertTrue(p.requestedEnabled)
        XCTAssertEqual(p.thickness, 0.10, accuracy: 0.0001)
        XCTAssertEqual(p.bias, 0.01, accuracy: 0.0001)
        XCTAssertEqual(p.maxDistance, 3.0, accuracy: 0.0001)
        XCTAssertEqual(p.stride, 2.0, accuracy: 0.0001)
        XCTAssertTrue(p.requiresPostProcessing)
        XCTAssertEqual(p.reason, .none)
        XCTAssertTrue(p.coversFullDrawable)
        let off = WorldRenderOptimization.resolveSsr(enabled: false)
        XCTAssertFalse(off.enabled)
        XCTAssertFalse(off.requiresPostProcessing)
        XCTAssertEqual(off.reason, .userOff)
        // Parameters are returned even when off (Android
        // profile parity); `enabled` governs application.
        XCTAssertEqual(off.thickness, p.thickness)
        XCTAssertEqual(off.stride, p.stride)
    }

    func testDynamicSkyIblGate() {
        let p = WorldRenderOptimization.resolveSsr(
            enabled: true, dynamicSkyIbl: false
        )
        XCTAssertFalse(p.enabled)
        XCTAssertFalse(p.requiresPostProcessing)
        XCTAssertEqual(p.reason, .dynamicSkyIblOff)
        // User-off outranks every other gate.
        let userOff = WorldRenderOptimization.resolveSsr(
            enabled: false, dynamicSkyIbl: false,
            batterySaverEnabled: true, isSceneActive: false
        )
        XCTAssertEqual(userOff.reason, .userOff)
    }

    func testBatteryLowPowerThrottleGateIdentically() {
        for profile in [
            WorldRenderOptimization.resolveSsr(
                enabled: true, batterySaverEnabled: true
            ),
            WorldRenderOptimization.resolveSsr(
                enabled: true, lowPowerModeEnabled: true
            ),
            WorldRenderOptimization.resolveSsr(
                enabled: true, thermalTier: .throttled
            ),
        ] {
            XCTAssertFalse(profile.enabled)
            XCTAssertFalse(profile.requiresPostProcessing)
        }
        XCTAssertEqual(WorldRenderOptimization.resolveSsr(
            enabled: true, batterySaverEnabled: true
        ).reason, .batterySaver)
        XCTAssertEqual(WorldRenderOptimization.resolveSsr(
            enabled: true, lowPowerModeEnabled: true
        ).reason, .lowPowerMode)
        XCTAssertEqual(WorldRenderOptimization.resolveSsr(
            enabled: true, thermalTier: .throttled
        ).reason, .thermalThrottled)
    }

    func testPreThrottleLeavesSsrOnAndroidExact() {
        // Deliberate non-divergence: unlike the SSAO/AA
        // pre-throttle caps (cycles 514/515), Android leaves
        // SSR on at pre-throttle; iOS follows Android here.
        let p = WorldRenderOptimization.resolveSsr(
            enabled: true, thermalTier: .preThrottle
        )
        XCTAssertTrue(p.enabled)
        XCTAssertTrue(p.requiresPostProcessing)
        XCTAssertEqual(p.reason, .none)
    }

    func testBackendUnsupportedAndInactiveSceneExplicit() {
        // Android's GLES renderer silently no-ops SSR; iOS
        // resolves off with an explicit reason instead.
        let backend = WorldRenderOptimization.resolveSsr(
            enabled: true, filamentBackendSupported: false
        )
        XCTAssertFalse(backend.enabled)
        XCTAssertEqual(backend.reason, .backendUnsupported)
        let background = WorldRenderOptimization.resolveSsr(
            enabled: true, isSceneActive: false
        )
        XCTAssertFalse(background.enabled)
        XCTAssertEqual(background.reason, .sceneInactive)
    }

    func testPrefsDefaultApplyAndNormalize() {
        XCTAssertEqual(GraphicsRenderPreferences.default.ssrEnabled, false)
        XCTAssertFalse(GraphicsRenderPreferences.default.resolvedSsrEnabled)
        let applied = GraphicsRenderPreferences.default
            .applyingPreset(.ultra)
        XCTAssertEqual(applied.ssrEnabled, true)
        XCTAssertTrue(applied.snapshot().ssrEnabled)
        let reset = applied.resetToRecommended()
        XCTAssertEqual(reset.ssrEnabled, false)
        var legacy = GraphicsRenderPreferences.default
        legacy.ssrEnabled = nil
        XCTAssertFalse(legacy.resolvedSsrEnabled)
        XCTAssertEqual(legacy.clamped().ssrEnabled, false)
        var snap = GraphicsPreset.mid.toSnapshot()
        snap.ssrEnabled = true
        XCTAssertEqual(GraphicsRenderPreferences.default
            .applyingSnapshot(snap).ssrEnabled, true)
    }
}
