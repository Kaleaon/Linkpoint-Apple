// Mirror cycle 514 — SSAO quality/settings vectors (Android
// PR #386, merge dbda1e28; AA/SSR are the recorded remainder).
// UNVERIFIED-ON-APPLE: no Xcode here, Appetize owed.
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SsaoGraphicsSettingsTests: XCTestCase {
    func testKeysLabelsAndByKeyFallback() {
        XCTAssertEqual(SsaoQuality.allCases.map(\.key), ["off", "low", "medium", "high"])
        XCTAssertEqual(SsaoQuality.medium.shortLabel, "Med")
        XCTAssertEqual(SsaoQuality.default, .medium)
        XCTAssertEqual(SsaoQuality.byKey("HIGH"), .high)
        XCTAssertEqual(SsaoQuality.byKey("bogus"), .medium)
        XCTAssertEqual(SsaoQuality.byKey(nil), .medium)
        XCTAssertEqual(SsaoQuality.high.ordinal, 3)
    }

    func testPresetLadderMatchesAndroid() {
        XCTAssertEqual(GraphicsPreset.low.ssaoQuality, .off)
        XCTAssertEqual(GraphicsPreset.lowMid.ssaoQuality, .low)
        XCTAssertEqual(GraphicsPreset.mid.ssaoQuality, .medium)
        XCTAssertEqual(GraphicsPreset.midHigh.ssaoQuality, .medium)
        XCTAssertEqual(GraphicsPreset.high.ssaoQuality, .high)
        XCTAssertEqual(GraphicsPreset.highUltra.ssaoQuality, .high)
        XCTAssertEqual(GraphicsPreset.ultra.ssaoQuality, .high)
        XCTAssertEqual(GraphicsPreset.mid.toSnapshot().ssaoQuality, .medium)
    }

    func testCustomSsaoBreaksPresetMatchAndShiftsNearest() {
        var snap = GraphicsPreset.mid.toSnapshot()
        XCTAssertEqual(WorldRenderOptimization.matchingPreset(snap), .mid)
        snap.ssaoQuality = .high
        XCTAssertNil(WorldRenderOptimization.matchingPreset(snap))
        XCTAssertFalse(snap.approxEquals(GraphicsPreset.mid.toSnapshot()))
        XCTAssertEqual(WorldRenderOptimization.nearestPresetLevel(snap), GraphicsPreset.mid.rawValue)
    }

    func testCodecRoundTripAndLegacyFallback() {
        var snap = GraphicsPreset.mid.toSnapshot()
        snap.ssaoQuality = .high
        let encoded = SavedGraphicsPresetCodec.encode([SavedGraphicsPreset(name: "Photo", snapshot: snap)])
        XCTAssertTrue(encoded.contains("\"ssao\""))
        let decoded = SavedGraphicsPresetCodec.decode(encoded)
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded.first?.snapshot.ssaoQuality, .high)
        let legacy = "[{\"name\":\"Legacy\",\"draw\":128,\"objs\":1000,\"lod\":1.25,\"dynRes\":true,\"shadows\":1,\"shadowScale\":1.0,\"glow\":true,\"skyIbl\":true,\"gpuSkin\":true,\"vram\":256,\"arc\":120000}]"
        XCTAssertEqual(SavedGraphicsPresetCodec.decode(legacy).first?.snapshot.ssaoQuality, .medium)
    }

    func testResolveNumericProfileMatchesAndroid() {
        let low = WorldRenderOptimization.resolveSsao(quality: .low)
        XCTAssertTrue(low.enabled)
        XCTAssertEqual(low.resolution, 0.5, accuracy: 0.001)
        XCTAssertEqual(low.radius, 0.30, accuracy: 0.001)
        XCTAssertEqual(low.intensity, 0.85, accuracy: 0.001)
        XCTAssertEqual(low.bilateralThreshold, 0.08, accuracy: 0.001)
        let high = WorldRenderOptimization.resolveSsao(quality: .high, drawableLongEdgePixels: 1600)
        XCTAssertEqual(high.resolution, 1.0, accuracy: 0.001)
        XCTAssertEqual(high.radius, 0.40, accuracy: 0.001)
        XCTAssertEqual(high.intensity, 1.15, accuracy: 0.001)
        XCTAssertEqual(high.bilateralThreshold, 0.04, accuracy: 0.001)
        XCTAssertEqual(high.reason, .none)
        XCTAssertTrue(high.coversFullDrawable)
        let off = WorldRenderOptimization.resolveSsao(quality: .off)
        XCTAssertFalse(off.enabled)
        XCTAssertEqual(off.intensity, 0, accuracy: 0.001)
        XCTAssertEqual(off.reason, .userOff)
    }

    func testBatteryThermalAndLowPowerForceOff() {
        let battery = WorldRenderOptimization.resolveSsao(quality: .high, batterySaverEnabled: true)
        XCTAssertEqual(battery.effectiveQuality, .off)
        XCTAssertEqual(battery.reason, .batterySaver)
        let lpm = WorldRenderOptimization.resolveSsao(quality: .medium, lowPowerModeEnabled: true)
        XCTAssertEqual(lpm.effectiveQuality, .off)
        XCTAssertEqual(lpm.reason, .lowPowerMode)
        let throttled = WorldRenderOptimization.resolveSsao(quality: .high, thermalTier: .throttled)
        XCTAssertEqual(throttled.effectiveQuality, .off)
        XCTAssertEqual(throttled.reason, .thermalThrottled)
        let userOff = WorldRenderOptimization.resolveSsao(
            quality: .off, batterySaverEnabled: true, lowPowerModeEnabled: true,
            thermalTier: .throttled, isSceneActive: false
        )
        XCTAssertEqual(userOff.reason, .userOff)
    }

    func testPreThrottleCapsHighToMediumOnly() {
        let capped = WorldRenderOptimization.resolveSsao(quality: .high, thermalTier: .preThrottle)
        XCTAssertEqual(capped.effectiveQuality, .medium)
        XCTAssertEqual(capped.resolution, 0.5, accuracy: 0.001)
        XCTAssertEqual(capped.reason, .thermalPreThrottleCap)
        let untouched = WorldRenderOptimization.resolveSsao(quality: .low, thermalTier: .preThrottle)
        XCTAssertEqual(untouched.effectiveQuality, .low)
        XCTAssertEqual(untouched.reason, .none)
    }

    func testInactiveSceneAndDrawableCap() {
        let background = WorldRenderOptimization.resolveSsao(quality: .high, isSceneActive: false)
        XCTAssertEqual(background.effectiveQuality, .off)
        XCTAssertEqual(background.reason, .sceneInactive)
        let capped = WorldRenderOptimization.resolveSsao(quality: .high, drawableLongEdgePixels: 2796)
        XCTAssertEqual(capped.effectiveQuality, .high)
        XCTAssertEqual(capped.resolution, 0.5, accuracy: 0.001)
        XCTAssertEqual(capped.intensity, 1.15, accuracy: 0.001)
        XCTAssertEqual(capped.reason, .drawableCap)
        let atCap = WorldRenderOptimization.resolveSsao(
            quality: .high,
            drawableLongEdgePixels: WorldRenderOptimization.ssaoFullResolutionMaxLongEdgePixels
        )
        XCTAssertEqual(atCap.resolution, 1.0, accuracy: 0.001)
    }

    func testPrefsDefaultApplyAndLegacyBlob() throws {
        XCTAssertEqual(GraphicsRenderPreferences.default.ssaoQuality, .medium)
        let applied = GraphicsRenderPreferences.default.applyingPreset(.ultra)
        XCTAssertEqual(applied.ssaoQuality, .high)
        XCTAssertEqual(applied.snapshot().ssaoQuality, .high)
        XCTAssertEqual(applied.clamped().ssaoQualityKey, "high")
        var legacy = GraphicsRenderPreferences.default
        legacy.ssaoQualityKey = nil
        let data = try JSONEncoder().encode(legacy)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "ssaoQualityKey")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(GraphicsRenderPreferences.self, from: legacyData)
        XCTAssertEqual(decoded.ssaoQuality, .medium)
        XCTAssertEqual(decoded.drawDistanceMeters, legacy.drawDistanceMeters)
    }
}
