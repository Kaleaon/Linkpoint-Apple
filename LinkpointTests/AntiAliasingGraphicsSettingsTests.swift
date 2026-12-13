// Mirror cycle 515 — anti-aliasing quality/settings vectors
// (Android PR #386; SSR is the recorded remainder).
// UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AntiAliasingGraphicsSettingsTests: XCTestCase {
    func testKeysLabelsAndByKeyFallback() {
        XCTAssertEqual(AntiAliasingMode.allCases.map(\.key),
                       ["none", "fxaa", "taa", "msaa_4x"])
        XCTAssertEqual(AntiAliasingMode.msaa4x.label, "MSAA 4x")
        XCTAssertEqual(AntiAliasingMode.default, .fxaa)
        XCTAssertEqual(AntiAliasingMode.byKey("TAA"), .taa)
        XCTAssertEqual(AntiAliasingMode.byKey("MSAA_4X"), .msaa4x)
        XCTAssertEqual(AntiAliasingMode.byKey("bogus"), .fxaa)
        XCTAssertEqual(AntiAliasingMode.byKey(nil), .fxaa)
        XCTAssertEqual(AntiAliasingMode.msaa4x.ordinal, 3)
        XCTAssertEqual(AntiAliasingMode.msaa4x.requestedMsaaSamples, 4)
        XCTAssertEqual(AntiAliasingMode.fxaa.requestedMsaaSamples, 1)
    }

    func testPresetLadderFxaaFourTiersThenTaaTop() {
        XCTAssertEqual(GraphicsPreset.low.antiAliasingMode, .fxaa)
        XCTAssertEqual(GraphicsPreset.lowMid.antiAliasingMode, .fxaa)
        XCTAssertEqual(GraphicsPreset.mid.antiAliasingMode, .fxaa)
        XCTAssertEqual(GraphicsPreset.midHigh.antiAliasingMode, .fxaa)
        XCTAssertEqual(GraphicsPreset.high.antiAliasingMode, .taa)
        XCTAssertEqual(GraphicsPreset.highUltra.antiAliasingMode, .taa)
        XCTAssertEqual(GraphicsPreset.ultra.antiAliasingMode, .taa)
        XCTAssertEqual(GraphicsPreset.mid.toSnapshot().antiAliasingMode, .fxaa)
        XCTAssertEqual(GraphicsPreset.ultra.toSnapshot().antiAliasingMode, .taa)
    }

    func testCustomAaBreaksPresetMatchAndShiftsNearest() {
        var snap = GraphicsPreset.mid.toSnapshot()
        XCTAssertEqual(WorldRenderOptimization.matchingPreset(snap), .mid)
        snap.antiAliasingMode = .msaa4x
        XCTAssertNil(WorldRenderOptimization.matchingPreset(snap))
        XCTAssertFalse(snap.approxEquals(GraphicsPreset.mid.toSnapshot()))
        XCTAssertEqual(WorldRenderOptimization.nearestPresetLevel(snap),
                       GraphicsPreset.mid.rawValue)
    }

    func testCodecRoundTripAndLegacyFallback() {
        var snap = GraphicsPreset.mid.toSnapshot()
        snap.antiAliasingMode = .msaa4x
        let encoded = SavedGraphicsPresetCodec.encode(
            [SavedGraphicsPreset(name: "Photo", snapshot: snap)]
        )
        XCTAssertTrue(encoded.contains("\"aa\""))
        let decoded = SavedGraphicsPresetCodec.decode(encoded)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.snapshot.antiAliasingMode, .msaa4x)
        let legacy = "[{\"name\":\"Legacy\",\"draw\":128,\"objs\":1000,\"lod\":1.25,\"dynRes\":true,\"shadows\":1,\"shadowScale\":1.0,\"glow\":true,\"skyIbl\":true,\"gpuSkin\":true,\"vram\":256,\"arc\":120000}]"
        XCTAssertEqual(SavedGraphicsPresetCodec.decode(legacy).first?.snapshot.antiAliasingMode, .fxaa)
    }

    func testResolveUngatedModes() {
        let fxaa = WorldRenderOptimization.resolveAntiAliasing(mode: .fxaa)
        XCTAssertTrue(fxaa.fxaaEnabled)
        XCTAssertFalse(fxaa.taaEnabled)
        XCTAssertEqual(fxaa.msaaSamples, 1)
        XCTAssertEqual(fxaa.reason, .none)
        XCTAssertTrue(fxaa.coversFullDrawable)
        let taa = WorldRenderOptimization.resolveAntiAliasing(mode: .taa)
        XCTAssertTrue(taa.taaEnabled)
        XCTAssertFalse(taa.fxaaEnabled)
        XCTAssertEqual(taa.msaaSamples, 1)
        let msaa = WorldRenderOptimization.resolveAntiAliasing(mode: .msaa4x)
        XCTAssertEqual(msaa.effectiveMode, .msaa4x)
        XCTAssertEqual(msaa.msaaSamples, 4)
        XCTAssertFalse(msaa.fxaaEnabled)
        let off = WorldRenderOptimization.resolveAntiAliasing(mode: .none)
        XCTAssertEqual(off.effectiveMode, .none)
        XCTAssertEqual(off.msaaSamples, 1)
        XCTAssertEqual(off.reason, .userOff)
    }

    func testThrottleForcesTaaOffMsaaOneFxaaStays() {
        let taa = WorldRenderOptimization.resolveAntiAliasing(
            mode: .taa, thermalTier: .throttled
        )
        XCTAssertEqual(taa.effectiveMode, .fxaa)
        XCTAssertFalse(taa.taaEnabled)
        XCTAssertTrue(taa.fxaaEnabled)
        XCTAssertEqual(taa.reason, .thermalThrottled)
        let msaa = WorldRenderOptimization.resolveAntiAliasing(
            mode: .msaa4x, thermalTier: .throttled
        )
        XCTAssertEqual(msaa.msaaSamples, 1)
        XCTAssertEqual(msaa.effectiveMode, .fxaa)
        let fxaa = WorldRenderOptimization.resolveAntiAliasing(
            mode: .fxaa, thermalTier: .throttled
        )
        XCTAssertEqual(fxaa.effectiveMode, .fxaa)
        XCTAssertTrue(fxaa.fxaaEnabled)
    }

    func testBatteryAndLowPowerGateIdenticallyToThrottle() {
        // Coherence divergence from Android's Phototools path:
        // battery / Low Power Mode / throttle, one gate.
        for profile in [
            WorldRenderOptimization.resolveAntiAliasing(
                mode: .taa, batterySaverEnabled: true
            ),
            WorldRenderOptimization.resolveAntiAliasing(
                mode: .taa, lowPowerModeEnabled: true
            ),
            WorldRenderOptimization.resolveAntiAliasing(
                mode: .taa, thermalTier: .throttled
            ),
        ] {
            XCTAssertEqual(profile.effectiveMode, .fxaa)
            XCTAssertFalse(profile.taaEnabled)
            XCTAssertEqual(profile.msaaSamples, 1)
        }
        XCTAssertEqual(WorldRenderOptimization.resolveAntiAliasing(
            mode: .msaa4x, batterySaverEnabled: true
        ).reason, .batterySaver)
        XCTAssertEqual(WorldRenderOptimization.resolveAntiAliasing(
            mode: .msaa4x, lowPowerModeEnabled: true
        ).reason, .lowPowerMode)
        let userOff = WorldRenderOptimization.resolveAntiAliasing(
            mode: .none, batterySaverEnabled: true,
            lowPowerModeEnabled: true, thermalTier: .throttled,
            isSceneActive: false
        )
        XCTAssertEqual(userOff.reason, .userOff)
    }

    func testPreThrottleCapsTaaOnlyAndInactiveSceneOff() {
        let capped = WorldRenderOptimization.resolveAntiAliasing(
            mode: .taa, thermalTier: .preThrottle
        )
        XCTAssertEqual(capped.effectiveMode, .fxaa)
        XCTAssertEqual(capped.reason, .thermalPreThrottleCap)
        let msaa = WorldRenderOptimization.resolveAntiAliasing(
            mode: .msaa4x, thermalTier: .preThrottle
        )
        XCTAssertEqual(msaa.effectiveMode, .msaa4x)
        XCTAssertEqual(msaa.msaaSamples, 4)
        XCTAssertEqual(msaa.reason, .none)
        let background = WorldRenderOptimization.resolveAntiAliasing(
            mode: .taa, isSceneActive: false
        )
        XCTAssertEqual(background.effectiveMode, .none)
        XCTAssertEqual(background.msaaSamples, 1)
        XCTAssertEqual(background.reason, .sceneInactive)
    }

    func testPrefsDefaultApplyAndNormalize() {
        XCTAssertEqual(GraphicsRenderPreferences.default.antiAliasingMode, .fxaa)
        let applied = GraphicsRenderPreferences.default
            .applyingPreset(.ultra)
        XCTAssertEqual(applied.antiAliasingMode, .taa)
        XCTAssertEqual(applied.snapshot().antiAliasingMode, .taa)
        var bogus = GraphicsRenderPreferences.default
        bogus.antiAliasingModeKey = "bogus"
        XCTAssertEqual(bogus.clamped().antiAliasingModeKey, "fxaa")
    }
}
