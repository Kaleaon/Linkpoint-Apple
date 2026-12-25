// Mirror cycle 800 (iOS): SoundRadarTracker contract tests
// (Android 8505d3a5 SoundRadar.kt). UNVERIFIED-ON-APPLE.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SoundRadarPolicyTests: XCTestCase {
    private func source(
        loudness: Float = 0.8,
        looping: Bool = false,
        nonSpatial: Bool = false,
        objectId: UUID? = nil,
        ownerId: UUID? = nil,
        isAvatar: Bool = false
    ) -> SoundRadarSource {
        SoundRadarSource(
            soundId: UUID(),
            objectId: objectId,
            ownerId: ownerId,
            isAvatar: isAvatar,
            nonSpatial: nonSpatial,
            looping: looping,
            loudness: loudness,
            azimuthRad: 0.5,
            elevationRad: 0,
            distanceMeters: 4,
            label: "bell"
        )
    }

    func testDisabledClearsAndReturnsEmpty() {
        var tracker = SoundRadarTracker()
        let on = tracker.update(
            nowMs: 0, sources: [source()], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        XCTAssertEqual(on.count, 1)
        let off = tracker.update(
            nowMs: 10, sources: [source()], voices: [],
            selfId: nil, mutedIds: [], enabled: false
        )
        XCTAssertTrue(off.isEmpty)
        let after = tracker.update(
            nowMs: 20, sources: [], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        XCTAssertTrue(after.isEmpty)
    }

    func testFiltersNonSpatialMutedAndInaudible() {
        var tracker = SoundRadarTracker()
        let muted = UUID()
        let blips = tracker.update(
            nowMs: 0,
            sources: [
                source(nonSpatial: true),
                source(objectId: muted),
                source(ownerId: muted),
                source(loudness: 0.002),
                source(loudness: 2, isAvatar: true),
            ],
            voices: [],
            selfId: nil,
            mutedIds: [muted],
            enabled: true
        )
        XCTAssertEqual(blips.count, 1)
        XCTAssertEqual(blips.first?.kind, .avatarSound)
        XCTAssertEqual(blips.first?.intensity, 1)
    }

    func testOneShotDecaysLinearlyThenExpires() {
        var tracker = SoundRadarTracker()
        let src = source(loudness: 0.8)
        _ = tracker.update(
            nowMs: 1000, sources: [src], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        let half = tracker.update(
            nowMs: 1600, sources: [], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        XCTAssertEqual(half.count, 1)
        XCTAssertEqual(half.first?.intensity ?? 0, 0.4, accuracy: 0.001)
        let gone = tracker.update(
            nowMs: 2200, sources: [], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        XCTAssertTrue(gone.isEmpty)
    }

    func testLoopDecaysFasterThanOneShot() {
        var tracker = SoundRadarTracker()
        _ = tracker.update(
            nowMs: 0, sources: [source(looping: true)], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        let gone = tracker.update(
            nowMs: 350, sources: [], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        XCTAssertTrue(gone.isEmpty)
    }

    func testVoiceFiltersSelfMutedAndSilent() {
        var tracker = SoundRadarTracker()
        let selfId = UUID()
        let muted = UUID()
        let speaker = UUID()
        func voice(_ id: UUID, speaking: Bool) -> SoundRadarVoice {
            SoundRadarVoice(
                agentId: id, speaking: speaking, level: 0.1,
                poseGain: 0.5, azimuthRad: -1, elevationRad: 0,
                distanceMeters: 2, label: "Ada"
            )
        }
        let blips = tracker.update(
            nowMs: 0,
            sources: [],
            voices: [
                voice(selfId, speaking: true),
                voice(muted, speaking: true),
                voice(UUID(), speaking: false),
                voice(speaker, speaking: true),
            ],
            selfId: selfId,
            mutedIds: [muted],
            enabled: true
        )
        XCTAssertEqual(blips.count, 1)
        XCTAssertEqual(blips.first?.kind, .voice)
        XCTAssertEqual(blips.first?.sourceId, speaker)
        XCTAssertEqual(SoundRadarTracker.voiceGain(level: 0.1), 0.25)
        XCTAssertEqual(SoundRadarTracker.voiceGain(level: 2), 1)
    }

    func testMutingRemovesTrackedBlipImmediately() {
        var tracker = SoundRadarTracker()
        let owner = UUID()
        _ = tracker.update(
            nowMs: 0, sources: [source(ownerId: owner)], voices: [],
            selfId: nil, mutedIds: [], enabled: true
        )
        let blips = tracker.update(
            nowMs: 10, sources: [], voices: [],
            selfId: nil, mutedIds: [owner], enabled: true
        )
        XCTAssertTrue(blips.isEmpty)
    }

    func testSortsByIntensityVoiceFirstOnTieAndCaps() {
        var tracker = SoundRadarTracker(maxBlips: 2)
        let voice = SoundRadarVoice(
            agentId: UUID(), speaking: true, level: 0.5,
            poseGain: 0.5, azimuthRad: 0, elevationRad: 0,
            distanceMeters: 1, label: "Ada"
        )
        let blips = tracker.update(
            nowMs: 0,
            sources: [source(loudness: 0.5), source(loudness: 0.9)],
            voices: [voice],
            selfId: nil,
            mutedIds: [],
            enabled: true
        )
        XCTAssertEqual(blips.count, 2)
        XCTAssertEqual(blips.first?.intensity, 0.9)
        XCTAssertEqual(blips.last?.kind, .voice)
    }

    func testCompassDirectionOctants() {
        func blip(_ azimuth: Float) -> SoundRadarBlip {
            SoundRadarBlip(
                id: "x",
                kind: .objectSound,
                azimuthRad: azimuth,
                elevationRad: 0,
                distanceMeters: 5,
                intensity: 0.5,
                label: "",
                sourceId: nil
            )
        }
        XCTAssertEqual(blip(0).compassDirection, "ahead")
        XCTAssertEqual(blip(.pi / 4).compassDirection, "ahead right")
        XCTAssertEqual(blip(.pi / 2).compassDirection, "right")
        XCTAssertEqual(blip(.pi).compassDirection, "behind")
        XCTAssertEqual(blip(-.pi).compassDirection, "behind")
        XCTAssertEqual(blip(-.pi / 2).compassDirection, "left")
        XCTAssertEqual(blip(-.pi / 4).compassDirection, "ahead left")
    }
}

// Session 1933: radar chrome contrast floor
// (Android eee58e45).
final class RadarChromeContrast1933Tests:
    XCTestCase {
    func testChromeFloorRisesInHighContrast() {
        XCTAssertEqual(
            RadarChromeContrastPolicy.chromeFloor(
                highContrast: false),
            ColorContrast.wcagAAChrome)
        XCTAssertEqual(
            RadarChromeContrastPolicy.chromeFloor(
                highContrast: true),
            ColorContrast.wcagAAText)
        XCTAssertEqual(
            RadarChromeContrastPolicy.chromeFloor(
                highContrast: true),
            ColorContrast.wcagHighContrastChrome)
    }

    func testStrokeMeetsFloorInBothModes() {
        // Mid-grey on white sits between the two
        // floors: untouched standard, darkened
        // in high contrast.
        let tint = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        let standard = RadarChromeContrastPolicy
            .resolveStroke(
                tint: tint, surface: .white,
                highContrast: false)
        XCTAssertEqual(standard, tint)
        let high = RadarChromeContrastPolicy
            .resolveStroke(
                tint: tint, surface: .white,
                highContrast: true)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                high, .white),
            ColorContrast.wcagAAText)
        XCTAssertLessThan(high.red, tint.red)
    }

    func testBothAndHaloMeetHighContrastFloor() {
        let tint = LinkpointRGB(
            red: 0.5, green: 0.5, blue: 0.5)
        let both = RadarChromeContrastPolicy
            .resolveStrokeAgainstBoth(
                tint: tint, bg1: .white,
                bg2: LinkpointRGB(
                    red: 0.9, green: 0.9,
                    blue: 0.9),
                highContrast: true)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                both, .white),
            ColorContrast.wcagAAText)
        let halo = RadarChromeContrastPolicy
            .resolveHalo(
                foreground: .white,
                preferred: tint,
                alternate: nil,
                highContrast: true)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(
                halo, .white),
            ColorContrast.wcagAAText)
    }

    func testSoundRadarOuterInset1059() {
        typealias P = SoundRadarOuterInsetPolicy
        // Fixed base only: pack-invariant 8 pt.
        XCTAssertEqual(
            P.decision(
                extraHudPadPt: nil,
                trailingDrawerClearancePt: nil),
            P.Decision(
                leadingInsetPt: 8, trailingInsetPt: 8))
        // Extra HUD pad adds to both sides.
        XCTAssertEqual(
            P.decision(
                extraHudPadPt: 4,
                trailingDrawerClearancePt: nil),
            P.Decision(
                leadingInsetPt: 12, trailingInsetPt: 12))
        // Drawer clearance widens trailing only.
        XCTAssertEqual(
            P.decision(
                extraHudPadPt: 4,
                trailingDrawerClearancePt: 20),
            P.Decision(
                leadingInsetPt: 12, trailingInsetPt: 20))
        // Smaller clearance never shrinks trailing.
        XCTAssertEqual(
            P.decision(
                extraHudPadPt: 4,
                trailingDrawerClearancePt: 10)
                .trailingInsetPt,
            12)
        XCTAssertEqual(
            P.decision(
                extraHudPadPt: nil,
                trailingDrawerClearancePt: 30)
                .trailingInsetPt,
            30)
        // Garbage inputs count as zero.
        for bad in [Double.nan, .infinity, -5] {
            XCTAssertEqual(
                P.decision(
                    extraHudPadPt: bad,
                    trailingDrawerClearancePt: bad),
                P.Decision(
                    leadingInsetPt: 8,
                    trailingInsetPt: 8))
        }
    }
}
