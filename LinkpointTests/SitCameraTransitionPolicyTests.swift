// XCTest goldens for SitCameraTransitionPolicy.swift
// (mirror cycle 549, Android PR #403 sit-camera clearing
// on mode/preset/custom-angle/bookmark transitions).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica. Appetize owed.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class SitCameraTransitionPolicyTests: XCTestCase {
    private typealias P = SitCameraTransitionPolicy

    private var seated: P.Override {
        P.Override(
            eyeOffset: CameraVec3(x: 0, y: 10, z: 4),
            atOffset: CameraVec3(x: 0, y: 2, z: 1),
            frameOrigin: CameraVec3(x: 140, y: 132, z: 26),
            frameRotation: CameraQuat.aroundZ(Float.pi / 2)
        )
    }

    func testEveryTransitionClearsOverride() {
        let angle = CameraSnapAngle(
            yawOffsetRad: 0.2, pitchRad: 0.35,
            distanceMeters: 6, decouplesAvatar: false
        )
        let transitions: [P.Transition] = [
            .focusOn, .enterMovementFollow,
            .enterCameraOnlyOrbit, .enterCameraOnlyPan,
            .toggleMouselook, .cycleMode,
            .snapToPreset(.behind), .snapToPreset(.shoulder),
            .snapToPreset(.front), .snapToCustomAngle(angle),
            .applyBookmark(.orbit), .applyBookmark(.mouselook),
            .applyBookmark(.focus), .applyBookmark(.freePan),
            .orbitDrag, .pinchZoom, .panDrag,
        ]
        for transition in transitions {
            let outcome = P.apply(
                transition, currentMode: .follow, override: seated
            )
            XCTAssertNil(outcome.override, "\(transition)")
            XCTAssertTrue(outcome.clearedOverride, "\(transition)")
            XCTAssertNotEqual(outcome.poseSource, .sitOverride)
            XCTAssertTrue(
                outcome.announcement?.hasPrefix("Sit camera cleared.")
                    ?? false, "\(transition)"
            )
        }
    }

    func testResultingModes() {
        XCTAssertEqual(
            P.apply(.enterMovementFollow, currentMode: .cameraPan,
                    override: seated).mode, .follow
        )
        XCTAssertEqual(
            P.apply(.focusOn, currentMode: .follow,
                    override: seated).mode, .freeOrbit
        )
        XCTAssertEqual(
            P.apply(.enterCameraOnlyOrbit, currentMode: .follow,
                    override: seated).mode, .freeOrbit
        )
        XCTAssertEqual(
            P.apply(.enterCameraOnlyPan, currentMode: .follow,
                    override: seated).mode, .cameraPan
        )
        XCTAssertEqual(
            P.apply(.toggleMouselook, currentMode: .follow,
                    override: seated).mode, .mouselook
        )
        // Direct exit with sit offsets present while mouselook.
        let exit = P.apply(
            .toggleMouselook, currentMode: .mouselook, override: seated
        )
        XCTAssertEqual(exit.mode, .follow)
        XCTAssertNil(exit.override)
        XCTAssertEqual(exit.poseSource, .freshOrbit)
    }

    func testCycleModeStaysClearBackToFollow() {
        var mode = CameraRigMode.follow
        var override: P.Override? = seated
        for expected in [CameraRigMode.freeOrbit, .cameraPan,
                         .mouselook, .follow] {
            let outcome = P.apply(
                .cycleMode, currentMode: mode, override: override
            )
            XCTAssertEqual(outcome.mode, expected)
            XCTAssertNil(outcome.override)
            mode = outcome.mode
            override = outcome.override
        }
        XCTAssertEqual(
            P.apply(.cycleMode, currentMode: mode,
                    override: override).clearedOverride, false
        )
    }

    func testBookmarkWireModes() {
        XCTAssertEqual(
            P.resultingMode(for: .applyBookmark(.orbit), from: .follow),
            .follow
        )
        XCTAssertEqual(
            P.resultingMode(for: .applyBookmark(.focus), from: .follow),
            .freeOrbit
        )
        XCTAssertEqual(
            P.resultingMode(for: .applyBookmark(.freePan), from: .follow),
            .cameraPan
        )
        XCTAssertEqual(
            P.resultingMode(for: .applyBookmark(.mouselook), from: .follow),
            .mouselook
        )
    }

    func testInstallRules() {
        XCTAssertEqual(
            P.install(eyeOffset: CameraVec3(x: 0, y: 10, z: 4),
                      atOffset: .zero, forceMouselook: true),
            .forcedMouselook
        )
        XCTAssertEqual(
            P.install(eyeOffset: .zero, atOffset: .zero,
                      forceMouselook: false),
            .cleared
        )
        XCTAssertEqual(
            P.install(eyeOffset: CameraVec3(x: .nan, y: 0, z: 0),
                      atOffset: CameraVec3(x: 0, y: 2, z: 1),
                      forceMouselook: false),
            .rejectedNonFinite
        )
        guard case .installed(let override) = P.install(
            eyeOffset: CameraVec3(x: 0, y: 10, z: 4),
            atOffset: CameraVec3(x: 0, y: 2, z: 1),
            forceMouselook: false
        ) else {
            return XCTFail("expected installed")
        }
        XCTAssertNil(override.frameOrigin)
        XCTAssertNil(override.frameRotation)
    }

    func testFrameUpdateAtomicAndNoResurrection() {
        let origin = CameraVec3(x: 1, y: 2, z: 3)
        let updated = P.updateFrame(
            seated, origin: origin, rotation: .identity
        )
        XCTAssertEqual(updated?.frameOrigin, origin)
        XCTAssertEqual(updated?.frameRotation, .identity)
        XCTAssertNil(P.updateFrame(nil, origin: origin, rotation: nil))
        let rejected = P.updateFrame(
            seated, origin: CameraVec3(x: .infinity, y: 0, z: 0),
            rotation: nil
        )
        XCTAssertEqual(rejected, seated)
    }

    func testSitPoseMathAndFallbacks() {
        let avatar = CameraVec3(x: 128, y: 128, z: 25)
        let head = CameraVec3(x: 128, y: 128, z: 26.62)
        let pose = P.sitPose(
            override: seated, mode: .follow,
            avatarPosition: avatar, headPosition: head
        )
        // aroundZ(pi/2): (x, y, z) -> (-y, x, z)
        XCTAssertEqual(pose?.eye.x ?? 0, 130, accuracy: 1e-4)
        XCTAssertEqual(pose?.eye.y ?? 0, 132, accuracy: 1e-4)
        XCTAssertEqual(pose?.eye.z ?? 0, 30, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.x ?? 0, 138, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.y ?? 0, 132, accuracy: 1e-4)
        XCTAssertEqual(pose?.source, .sitOverride)

        var noFrame = seated
        noFrame.frameOrigin = nil
        noFrame.frameRotation = nil
        noFrame.atOffset = .zero
        let fallback = P.sitPose(
            override: noFrame, mode: .follow,
            avatarPosition: avatar, headPosition: head
        )
        XCTAssertEqual(fallback?.eye, CameraVec3(x: 128, y: 138, z: 29))
        XCTAssertEqual(fallback?.center, head)

        XCTAssertNil(P.sitPose(
            override: seated, mode: .mouselook,
            avatarPosition: avatar, headPosition: head
        ))
        XCTAssertNil(P.sitPose(
            override: nil, mode: .follow,
            avatarPosition: avatar, headPosition: head
        ))
    }

    func testClearedOverrideResolvesFreshOrbit() {
        let outcome = P.apply(
            .snapToPreset(.behind), currentMode: .follow,
            override: seated
        )
        XCTAssertEqual(outcome.poseSource, .freshOrbit)
        XCTAssertNil(P.sitPose(
            override: outcome.override, mode: outcome.mode,
            avatarPosition: CameraVec3(x: 128, y: 128, z: 25),
            headPosition: CameraVec3(x: 128, y: 128, z: 26.62)
        ))
    }

    func testLifecycleNeverRestoresOverride() {
        XCTAssertNil(P.overrideAfterSceneReconnect())
        XCTAssertFalse(P.persistsOverride)
    }

    func testNoOverrideNoAnnouncementWhenModeUnchanged() {
        let outcome = P.apply(
            .orbitDrag, currentMode: .follow, override: nil
        )
        XCTAssertFalse(outcome.clearedOverride)
        XCTAssertNil(outcome.announcement)
        XCTAssertEqual(
            P.apply(.enterCameraOnlyPan, currentMode: .follow,
                    override: nil).announcement, "Camera Pan."
        )
    }
}
