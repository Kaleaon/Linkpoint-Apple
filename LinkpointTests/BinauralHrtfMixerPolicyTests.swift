// Linkpoint for iOS — binaural HRTF mixer tests (cycle 559).
// Pins Android PR #542 (merge 302396f0) in iOS parameters.
// UNVERIFIED-ON-APPLE until Appetize runs them.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BinauralHrtfMixerPolicyTests: XCTestCase {
    private typealias P = BinauralHrtfMixerPolicy
    private typealias V = P.Vec3

    private func pose(source: V, gain: Float = 1, radius: Float = 0,
                      master: Float = 1) -> P.SourcePose? {
        // Listener at origin facing +X (east), up +Z (SL Z-up).
        P.computeSourcePose(
            listenerPosition: .zero, listenerForward: V(x: 1, y: 0, z: 0),
            listenerUp: V(x: 0, y: 0, z: 1), source: source,
            gain: gain, radius: radius, masterVolume: master
        )
    }

    func testPoseFrontRightBackUp() {
        let front = pose(source: V(x: 2, y: 0, z: 0))
        XCTAssertEqual(front?.azimuthRad ?? 9, 0, accuracy: 1e-5)
        XCTAssertEqual(front?.gain ?? 0, 0.5, accuracy: 1e-5) // 1 m ref
        // Facing east, right hand is south (-Y).
        let right = pose(source: V(x: 0, y: -2, z: 0))
        XCTAssertEqual(right?.azimuthRad ?? 0, Float.pi / 2, accuracy: 1e-5)
        let left = pose(source: V(x: 0, y: 2, z: 0))
        XCTAssertEqual(left?.azimuthRad ?? 0, -Float.pi / 2, accuracy: 1e-5)
        let back = pose(source: V(x: -2, y: 0, z: 0))
        XCTAssertEqual(abs(back?.azimuthRad ?? 0), Float.pi, accuracy: 1e-5)
        let up = pose(source: V(x: 0, y: 0, z: 2))
        XCTAssertEqual(up?.elevationRad ?? 0, Float.pi / 2, accuracy: 1e-5)
    }

    func testPoseNearFieldAzimuthPullAndFades() {
        // Inside 1 m azimuth scales toward centre.
        let near = pose(source: V(x: 0, y: -0.5, z: 0))
        XCTAssertEqual(near?.azimuthRad ?? 0, Float.pi / 4, accuracy: 1e-5)
        XCTAssertEqual(near?.gain ?? 0, 1, accuracy: 1e-5)
        // Radius cube: edge 9.5 of radius 10 -> fade 0.5, att 1/9.5.
        let edge = pose(source: V(x: 9.5, y: 0, z: 0), radius: 10)
        XCTAssertEqual(edge?.gain ?? 0, 0.5 / 9.5, accuracy: 1e-5)
        XCTAssertNil(pose(source: V(x: 10, y: 0, z: 0), radius: 10))
        // Max-distance fade over the last quarter of 96 m.
        XCTAssertNil(pose(source: V(x: 96, y: 0, z: 0)))
        XCTAssertNotNil(pose(source: V(x: 80, y: 0, z: 0)))
    }

    func testPoseRejectsSilentAndNonFinite() {
        XCTAssertNil(pose(source: V(x: 2, y: 0, z: 0), gain: 0))
        XCTAssertNil(pose(source: V(x: 2, y: 0, z: 0), master: 0))
        XCTAssertNil(pose(source: V(x: .nan, y: 0, z: 0)))
        XCTAssertNil(pose(source: V(x: 2, y: 0, z: 0), gain: .nan))
        XCTAssertNil(pose(source: V(x: 2, y: 0, z: 0), gain: .infinity))
    }

    func testStereoFallbackPanNotFrontCollapse() {
        let right = P.stereoFallback(left: 0, right: 1)
        XCTAssertEqual(right.azimuthRad, Float.pi / 2, accuracy: 1e-5)
        XCTAssertEqual(right.gain, sqrt(Float(0.5)), accuracy: 1e-5)
        let centre = P.stereoFallback(left: 1, right: 1)
        XCTAssertEqual(centre.azimuthRad, 0, accuracy: 1e-5)
        XCTAssertEqual(centre.gain, 1, accuracy: 1e-5)
        XCTAssertEqual(P.stereoFallback(left: .nan, right: 0).gain, 0)
    }

    func testItdWoodworthSchlosberg() {
        let right = P.coefficients(azimuthRad: Float.pi / 2,
                                   elevationRad: 0, distanceMeters: 2)
        // (0.0875/343) * (pi/2 + 1) * 44100 ~= 28.93 samples.
        XCTAssertEqual(right.itdSamples, 28.93, accuracy: 0.05)
        XCTAssertEqual(right.delayLeft, right.itdSamples, accuracy: 1e-5)
        XCTAssertEqual(right.delayRight, 0, accuracy: 1e-5)
        let left = P.coefficients(azimuthRad: -Float.pi / 2,
                                  elevationRad: 0, distanceMeters: 2)
        XCTAssertEqual(left.delayRight, 28.93, accuracy: 0.05)
        let front = P.coefficients(azimuthRad: 0, elevationRad: 0,
                                   distanceMeters: 2)
        XCTAssertEqual(front.itdSamples, 0, accuracy: 1e-5)
        // Near field scales ITD down.
        let near = P.coefficients(azimuthRad: Float.pi / 2,
                                  elevationRad: 0, distanceMeters: 0.25)
        XCTAssertEqual(near.itdSamples, right.itdSamples / 2, accuracy: 0.05)
    }

    func testHeadShadowAlphaAndIld() {
        XCTAssertEqual(P.headShadowAlpha(cosIncidenceToEar: 1), 2,
                       accuracy: 1e-5)
        XCTAssertEqual(P.headShadowAlpha(cosIncidenceToEar: -1), 0.1,
                       accuracy: 1e-5)
        let right = P.coefficients(azimuthRad: Float.pi / 2,
                                   elevationRad: 0, distanceMeters: 2)
        XCTAssertEqual(right.headShadowAlphaRight, 2, accuracy: 1e-5)
        XCTAssertEqual(right.headShadowAlphaLeft, 0.1, accuracy: 1e-5)
        XCTAssertGreaterThan(right.ildRight, right.ildLeft)
        let front = P.coefficients(azimuthRad: 0, elevationRad: 0,
                                   distanceMeters: 2)
        XCTAssertEqual(front.ildLeft, 1, accuracy: 1e-5)
        XCTAssertEqual(front.ildRight, 1, accuracy: 1e-5)
        XCTAssertEqual(front.rearGain, 1, accuracy: 1e-5)
        let back = P.coefficients(azimuthRad: Float.pi, elevationRad: 0,
                                  distanceMeters: 2)
        XCTAssertEqual(back.rearGain, 0.84, accuracy: 1e-5)
    }

    func testPinnaNotchFrequencyClamp() {
        let up = P.coefficients(azimuthRad: 0, elevationRad: Float.pi / 2,
                                distanceMeters: 2)
        XCTAssertEqual(up.notchFrequencyHz, 9_800, accuracy: 1)
        let down = P.coefficients(azimuthRad: 0,
                                  elevationRad: -Float.pi / 2,
                                  distanceMeters: 2)
        XCTAssertEqual(down.notchFrequencyHz, 5_500, accuracy: 1)
    }

    func testSoftLimitAndPcm16() {
        XCTAssertEqual(P.softLimit(0.5), 0.5, accuracy: 1e-6)
        XCTAssertLessThan(P.softLimit(10), 1)
        XCTAssertGreaterThan(P.softLimit(10), 0.99)
        XCTAssertEqual(P.softLimit(.nan), 0)
        XCTAssertEqual(P.pcm16(0), 0)
        XCTAssertEqual(P.pcm16(0.5), 16_383)
        XCTAssertLessThanOrEqual(P.pcm16(100), 32_767)
    }

    func testAdmissionStealReportsAndRejectsSilent() {
        let full = (1 ... 16).map { (channel: $0, gain: Float($0) / 16) }
        XCTAssertEqual(P.admission(active: full, newChannel: 99,
                                   newGain: 0.5), .steal(channel: 1))
        XCTAssertEqual(P.admission(active: full, newChannel: 3,
                                   newGain: 0.5), .reuse(channel: 3))
        XCTAssertEqual(P.admission(active: full, newChannel: 99,
                                   newGain: 0), .rejectSilent)
        XCTAssertEqual(P.admission(active: [(channel: 1, gain: 1)],
                                   newChannel: 2, newGain: 0), .freeSlot)
        XCTAssertEqual(P.clampedSourceCount(0), 1)
        XCTAssertEqual(P.clampedSourceCount(99), 16)
    }

    func testDecodeAndCacheBounds() {
        let plan = P.decodePlan(durationSeconds: 60,
                                sourceSampleRateHz: 22_050)
        XCTAssertEqual(plan.monoSamples, P.maxDecodedMonoSamples)
        XCTAssertTrue(plan.needsResample)
        XCTAssertTrue(plan.truncated)
        let entries = (0 ..< 50).map { (id: "s\($0)", bytes: 1024) }
        XCTAssertEqual(P.cacheEvictions(lruOldestFirst: entries),
                       ["s0", "s1"])
        let big = [(id: "a", bytes: 20 * 1024 * 1024),
                   (id: "b", bytes: 20 * 1024 * 1024)]
        XCTAssertEqual(P.cacheEvictions(lruOldestFirst: big), ["a"])
    }

    func testRoutingModes() {
        XCTAssertEqual(P.mode(foreground: false, interrupted: false,
                              route: .headphones, decoderAvailable: true,
                              headTrackingAvailable: true), .suspended)
        XCTAssertEqual(P.mode(foreground: true, interrupted: true,
                              route: .headphones, decoderAvailable: true,
                              headTrackingAvailable: true), .suspended)
        XCTAssertEqual(P.mode(foreground: true, interrupted: false,
                              route: .builtInSpeaker,
                              decoderAvailable: true,
                              headTrackingAvailable: true),
                       .stereoFallback)
        XCTAssertEqual(P.mode(foreground: true, interrupted: false,
                              route: .headphones, decoderAvailable: false,
                              headTrackingAvailable: true),
                       .stereoFallback)
        XCTAssertEqual(P.mode(foreground: true, interrupted: false,
                              route: .headphones, decoderAvailable: true,
                              headTrackingAvailable: true),
                       .binaural(headTracking: true))
        XCTAssertEqual(P.mode(foreground: true, interrupted: false,
                              route: .other, decoderAvailable: true,
                              headTrackingAvailable: true),
                       .binaural(headTracking: false))
    }

    func testHeadQuaternionInverseRotation() {
        let identity = P.applyingInverseHeadRotation(
            .identity, to: V(x: 1, y: 0, z: 0)
        )
        XCTAssertEqual(identity.x, 1, accuracy: 1e-5)
        // Head turned +90 deg about up (z): a world-front source
        // (+y) moves to the listener's right (+x) in ear space
        // (+x right, +y forward, +z up; inverse/conjugate rotation).
        let s = sqrt(Float(0.5))
        let turned = P.applyingInverseHeadRotation(
            P.Quaternion(x: 0, y: 0, z: s, w: s), to: V(x: 0, y: 1, z: 0)
        )
        XCTAssertEqual(turned.x, 1, accuracy: 1e-5)
        XCTAssertEqual(turned.y, 0, accuracy: 1e-5)
        XCTAssertNil(P.Quaternion(x: 0, y: 0, z: 0, w: 0).normalized())
        XCTAssertTrue(P.Quaternion.identity.isEffectivelyIdentity)
    }

    func testRendererRightSourceDelaysLeftAndSanitizes() {
        var renderer = P.SourceRenderer()
        let coeffs = P.coefficients(azimuthRad: Float.pi / 2,
                                    elevationRad: 0, distanceMeters: 2)
        var mono = [Float](repeating: 0, count: 256)
        mono[0] = 1
        mono[1] = .nan
        var mix = [Float](repeating: 0, count: 512)
        renderer.render(mono: mono, targetGain: 1,
                        coefficients: coeffs, into: &mix)
        XCTAssertTrue(mix.allSatisfy { $0.isFinite })
        let leftEnergy = stride(from: 0, to: 512, by: 2)
            .reduce(Float(0)) { $0 + abs(mix[$1]) }
        let rightEnergy = stride(from: 1, to: 512, by: 2)
            .reduce(Float(0)) { $0 + abs(mix[$1]) }
        XCTAssertGreaterThan(rightEnergy, 0)
        XCTAssertGreaterThan(leftEnergy, 0)
        XCTAssertGreaterThan(rightEnergy, leftEnergy)
        XCTAssertGreaterThan(P.tailFlushFrames(coefficients: coeffs), 28)
    }

    func testDispatchOrderAndDelayCap() {
        XCTAssertEqual(P.dispatchOrder.first, .listenerPose)
        XCTAssertEqual(P.dispatchOrder.last, .sourcePose)
        XCTAssertEqual(P.delayCapSamples(sampleRateHz: 44_100), 48,
                       accuracy: 1e-5)
        XCTAssertLessThanOrEqual(P.delayCapSamples(sampleRateHz: 96_000),
                                 Float(P.delayRingSize - 2))
    }
}
