// Linkpoint for iOS — head-tracked spatial audio tests (cycle 553;
// cycle 556 pins the D627 Appendix C.8 status contract).
// Pins Android PR #568 (merge 44ab1157) in iOS parameters.
// UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class HeadTrackedSpatialAudioPolicyTests: XCTestCase {
    private typealias P = HeadTrackedSpatialAudioPolicy
    private typealias V = P.Vec3

    private func allGates() -> P.Status {
        P.Status(osSupportsHeadTracking: true, headTrackerAvailable: true,
                 motionAuthorized: true, routeIsHeadphones: true,
                 userPreferenceEnabled: true, spatializerAvailable: true,
                 systemSpatialEnabled: true)
    }

    func testChannelStateListenerBasis() {
        // Listener at origin facing +Y (SL north), up +Z.
        let s = P.channelSpatialState(
            listenerPosition: .zero, listenerForward: V(x: 0, y: 1, z: 0),
            listenerUp: V(x: 0, y: 0, z: 1),
            source: V(x: 3, y: 4, z: 2), distanceMeters: 5.385, attenuation: 0.5
        )
        XCTAssertEqual(s.relativeRight, 3, accuracy: 1e-5)
        XCTAssertEqual(s.relativeForward, 4, accuracy: 1e-5)
        XCTAssertEqual(s.relativeUp, 2, accuracy: 1e-5)
        XCTAssertEqual(s.attenuation, 0.5, accuracy: 1e-6)
    }

    func testChannelStateDegenerateAndNonFinite() {
        let s = P.channelSpatialState(
            listenerPosition: V(x: .nan, y: 0, z: 0),
            listenerForward: .zero, listenerUp: .zero,
            source: V(x: .infinity, y: 1, z: 0),
            distanceMeters: -2, attenuation: .nan
        )
        XCTAssertEqual(s.worldPosition, .zero)
        XCTAssertEqual(s.relativeRight, 0)
        XCTAssertEqual(s.distanceMeters, 0)
        XCTAssertEqual(s.attenuation, 0)
        let clamped = P.channelSpatialState(
            listenerPosition: .zero, listenerForward: V(x: 0, y: 1, z: 0),
            listenerUp: V(x: 0, y: 0, z: 1), source: V(x: 0, y: 1, z: 0),
            distanceMeters: 1, attenuation: 2
        )
        XCTAssertEqual(clamped.attenuation, 1)
    }

    func testGains51FrontRightBackAndLfeSilent() {
        func state(r: Float, f: Float) -> P.ChannelSpatialState {
            P.ChannelSpatialState(
                worldPosition: .zero, relativeRight: r, relativeForward: f,
                relativeUp: 0, distanceMeters: hypot(r, f), attenuation: 1
            )
        }
        let front = P.gains51(state(r: 0, f: 10))
        XCTAssertEqual(front[P.Speaker51.fc], 1, accuracy: 1e-5)
        XCTAssertEqual(front[P.Speaker51.lfe], 0)
        let right = P.gains51(state(r: 10, f: 0))
        XCTAssertGreaterThan(right[P.Speaker51.fr], 0)
        XCTAssertGreaterThan(right[P.Speaker51.br], 0)
        XCTAssertEqual(right[P.Speaker51.fl], 0, accuracy: 1e-6)
        let back = P.gains51(state(r: 0, f: -10))
        XCTAssertEqual(back[P.Speaker51.bl], back[P.Speaker51.br], accuracy: 1e-5)
        XCTAssertGreaterThan(back[P.Speaker51.bl], 0.7)
        // Constant power on the directional pair at distance.
        let diag = P.gains51(state(r: 10, f: 10))
        let power = diag.reduce(Float(0)) { $0 + $1 * $1 }
        XCTAssertEqual(power, 1, accuracy: 1e-4)
    }

    func testGains51NearFieldOmniBlendAndSilence() {
        let atEar = P.ChannelSpatialState(
            worldPosition: .zero, relativeRight: 0, relativeForward: 0,
            relativeUp: 0, distanceMeters: 0, attenuation: 1
        )
        let g = P.gains51(atEar)
        for ch in [P.Speaker51.fl, P.Speaker51.fr, P.Speaker51.fc,
                   P.Speaker51.bl, P.Speaker51.br] {
            XCTAssertEqual(g[ch], P.Speaker51.omniGain, accuracy: 1e-6)
        }
        var silent = atEar
        silent.attenuation = 0
        XCTAssertTrue(P.gains51(silent).allSatisfy { $0 == 0 })
    }

    func testStatusActiveGateAndRoute() {
        var s = allGates()
        XCTAssertTrue(s.isActive)
        XCTAssertEqual(P.route(for: s), .headTrackedHRTF)
        s.routeIsHeadphones = false
        XCTAssertFalse(s.isActive)
        XCTAssertEqual(P.route(for: s), .stereoFallback)
        XCTAssertTrue(P.preferenceDefault)
    }

    func testSummaryPrecedence() {
        XCTAssertEqual(P.summary(for: P.Status()), .unsupported)
        var s = P.Status(osSupportsHeadTracking: true,
                         userPreferenceEnabled: false)
        XCTAssertEqual(P.summary(for: s), .disabled)
        s.headTrackerAvailable = true
        XCTAssertEqual(P.summary(for: s), .disabledHeadphonesReady)
        s.userPreferenceEnabled = true
        XCTAssertEqual(P.summary(for: s), .systemOff)
        s.motionAuthorized = true
        s.systemSpatialEnabled = true
        s.spatializerAvailable = true
        XCTAssertEqual(P.summary(for: s), .waitingForHeadphones)
        s.routeIsHeadphones = true
        XCTAssertEqual(P.summary(for: s), .active)
    }

    func testVoiceAdmissionCapTiesAndOverflowToStereo() {
        let cands = (0 ..< 10).map {
            P.VoiceCandidate(channel: $0, attenuation: Float(10 - $0) / 10)
        } + [P.VoiceCandidate(channel: 99, attenuation: 0),
             P.VoiceCandidate(channel: 98, attenuation: .nan)]
        let admitted = P.admitSpatialVoices(cands)
        XCTAssertEqual(admitted.spatial.count, P.maxSpatialVoices)
        XCTAssertEqual(admitted.stereo, [8, 9])
        let ties = P.admitSpatialVoices([
            P.VoiceCandidate(channel: 5, attenuation: 0.5),
            P.VoiceCandidate(channel: 2, attenuation: 0.5),
        ])
        XCTAssertEqual(ties.spatial, [2, 5])
    }

    func testTickOpsOrderAndLifecycleGate() {
        XCTAssertEqual(P.tickOps(channel: 3, isNew: true),
                       [.play(channel: 3), .spatial(channel: 3),
                        .sourcePose(channel: 3)])
        XCTAssertEqual(P.tickOps(channel: 3, isNew: false).first,
                       .volume(channel: 3))
        let active = allGates()
        XCTAssertTrue(P.mayRenderSpatial(
            status: active, isForeground: true, sessionInterrupted: false
        ))
        XCTAssertFalse(P.mayRenderSpatial(
            status: active, isForeground: false, sessionInterrupted: false
        ))
        XCTAssertFalse(P.mayRenderSpatial(
            status: active, isForeground: true, sessionInterrupted: true
        ))
    }

    func testSixGateDerivedActiveEachGateRequired() {
        let full = allGates()
        XCTAssertTrue(full.isActive)
        XCTAssertEqual(P.Status.Gate.allCases.count, 6)
        XCTAssertTrue(full.gates.values.allSatisfy { $0 })
        var variants: [P.Status] = []
        var v = full; v.osSupportsHeadTracking = false; variants.append(v)
        v = full; v.userPreferenceEnabled = false; variants.append(v)
        v = full; v.spatializerAvailable = false; variants.append(v)
        v = full; v.systemSpatialEnabled = false; variants.append(v)
        v = full; v.motionAuthorized = false; variants.append(v)
        v = full; v.headTrackerAvailable = false; variants.append(v)
        v = full; v.routeIsHeadphones = false; variants.append(v)
        for variant in variants {
            XCTAssertFalse(variant.isActive)
            XCTAssertEqual(P.route(for: variant), .stereoFallback)
            XCTAssertEqual(P.routeChip(for: variant), .stereoFallback)
        }
    }

    func testRouteChipAndScopeSuffixOnEverySummary() {
        XCTAssertEqual(P.routeChip(for: allGates()).label, "5.1 SPATIALIZER")
        XCTAssertEqual(P.routeChip(for: P.Status()).label, "STEREO FALLBACK")
        XCTAssertFalse(P.voiceRerouted)
        let summaries: [P.Summary] = [.unsupported, .disabledHeadphonesReady,
                                      .disabled, .active, .systemOff, .waitingForHeadphones]
        for summary in summaries {
            XCTAssertTrue(summary.englishDefault.hasSuffix(
                "Object sounds only \u{2014} voice is not rerouted"
            ),
            summary.labelKey)
        }
    }

    func testAnnouncementPoliteAtomicAndDeduped() {
        let active = allGates()
        let ann = P.announcement(for: active, previous: P.Status())
        XCTAssertEqual(ann?.priority, .polite)
        XCTAssertEqual(ann?.isAtomic, true)
        XCTAssertTrue(ann?.text.hasPrefix("5.1 SPATIALIZER. ") ?? false)
        XCTAssertTrue(ann?.text.hasSuffix(P.scopeSuffix) ?? false)
        XCTAssertNil(P.announcement(for: active, previous: active))
    }

    func testHotSwapCrossfadesWithoutRestart() {
        let active = allGates()
        var dropped = active; dropped.headTrackerAvailable = false
        let swap = P.transition(from: active, to: dropped)
        XCTAssertEqual(swap?.from, .headTrackedHRTF)
        XCTAssertEqual(swap?.to, .stereoFallback)
        XCTAssertEqual(swap?.restartsVoices, false)
        XCTAssertEqual(swap?.preservesVoices, true)
        XCTAssertGreaterThan(swap?.crossfadeMilliseconds ?? 0, 0)
        XCTAssertNil(P.transition(from: active, to: active))
        let start = P.crossfadeGains(progress: 0)
        XCTAssertEqual(start.out, 1, accuracy: 1e-6)
        XCTAssertEqual(start.into, 0, accuracy: 1e-6)
        let mid = P.crossfadeGains(progress: 0.5)
        XCTAssertEqual(mid.out * mid.out + mid.into * mid.into, 1, accuracy: 1e-5)
        let end = P.crossfadeGains(progress: 2)
        XCTAssertEqual(end.out, 0, accuracy: 1e-6)
        XCTAssertEqual(end.into, 1, accuracy: 1e-6)
        XCTAssertEqual(P.crossfadeGains(progress: .nan).out, 1, accuracy: 1e-6)
    }
}
