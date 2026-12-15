// Mirror cycle 602 — XCTest vectors for
// ProjectorShadowMotionPolicy (Android 7f491180 static-pool
// projector-shadow motion invalidation, iOS translation; range
// bb0fb41b..361d97d5 primary PR #683 is Android-only hygiene).
// UNVERIFIED-ON-APPLE until Xcode/Appetize runs them.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ProjectorShadowMotionPolicyTests: XCTestCase {
    private typealias Policy = ProjectorShadowMotionPolicy

    private func pose(
        localId: Int64 = 7,
        origin: [Double] = [0, 0, 10],
        axis: [Double] = [0, 0, -1],
        up: [Double] = [0, 1, 0],
        tanHalfFov: Double = 0.5,
        aspect: Double = 1,
        near: Double = 0.5,
        far: Double = 64
    ) -> Policy.Pose {
        Policy.Pose(
            localId: localId, origin: origin, axis: axis, up: up,
            tanHalfFov: tanHalfFov, aspect: aspect, near: near,
            far: far
        )
    }

    /// Tracker primed as if a redraw just happened with `pose`.
    private func primedTracker() -> Policy.Tracker {
        var tracker = Policy.Tracker()
        tracker.recordFrame(
            projectorActive: true, redrew: true, currentPose: pose()
        )
        return tracker
    }

    private func redraw(
        _ tracker: Policy.Tracker,
        sceneActive: Bool = true,
        hasValidTarget: Bool = true,
        structural: Bool = false,
        current: Policy.Pose? = nil,
        moderateLoad: Bool = false
    ) -> Bool {
        tracker.shouldRedraw(
            sceneActive: sceneActive,
            hasValidTarget: hasValidTarget,
            structuralVersionChanged: structural,
            currentPose: current ?? pose(),
            moderateLoad: moderateLoad
        )
    }

    func testConstantsMatchAndroid() {
        XCTAssertEqual(Policy.posePositionEpsilon, 0.01)
        XCTAssertEqual(Policy.poseDirectionEpsilon, 0.0001)
        XCTAssertEqual(Policy.poseFrustumEpsilon, 0.0001)
        XCTAssertEqual(Policy.motionCadenceFrames, 3)
        XCTAssertEqual(Policy.moderateLoadCadenceFrames, 6)
        XCTAssertEqual(Policy.maxStaleFrames, 30)
    }

    func testStaticPoolMemberInConeMarksSceneDirty() {
        // The 7f491180 shape: changed member, in cone at new pose.
        var tracker = primedTracker()
        XCTAssertTrue(tracker.markMotion(
            kind: .scene, transformChanged: true,
            previousInFrustum: false, currentInFrustum: true
        ))
        XCTAssertTrue(tracker.sceneMotionDirty)
        XCTAssertFalse(tracker.avatarMoved)
    }

    func testMemberLeavingConeMarksDirty() {
        // Previous sphere in cone, new sphere out: the shadow it
        // cast is still in the cached map, so it must redraw.
        var tracker = primedTracker()
        XCTAssertTrue(tracker.markMotion(
            kind: .scene, transformChanged: true,
            previousInFrustum: true, currentInFrustum: false
        ))
        XCTAssertTrue(tracker.sceneMotionDirty)
    }

    func testMemberOutsideConeAtBothPosesMarksNothing() {
        // Defect not copied: Android's unconditional call-site
        // line marks this too; the frustum-gated form does not.
        var tracker = primedTracker()
        XCTAssertFalse(tracker.markMotion(
            kind: .scene, transformChanged: true,
            previousInFrustum: false, currentInFrustum: false
        ))
        XCTAssertFalse(tracker.sceneMotionDirty)
    }

    func testNoBoundProjectorMarksNothing() {
        var tracker = primedTracker()
        XCTAssertFalse(tracker.markMotion(
            kind: .scene, transformChanged: true,
            previousInFrustum: nil, currentInFrustum: nil
        ))
        XCTAssertFalse(tracker.sceneMotionDirty)
    }

    func testUnchangedTransformMarksNothing() {
        var tracker = primedTracker()
        XCTAssertFalse(tracker.markMotion(
            kind: .scene, transformChanged: false,
            previousInFrustum: true, currentInFrustum: true
        ))
        XCTAssertFalse(tracker.sceneMotionDirty)
    }

    func testAvatarMotionMarksAvatarFlagOnly() {
        var tracker = primedTracker()
        XCTAssertTrue(tracker.markMotion(
            kind: .avatar, transformChanged: true,
            previousInFrustum: true, currentInFrustum: true
        ))
        XCTAssertTrue(tracker.avatarMoved)
        XCTAssertFalse(tracker.sceneMotionDirty)
    }

    func testUnenumeratedMotionMarksSceneDirty() {
        var tracker = primedTracker()
        tracker.markUnenumeratedSceneMotion()
        XCTAssertTrue(tracker.sceneMotionDirty)
    }

    func testBoundRadiusFloors() {
        XCTAssertEqual(
            Policy.boundRadius(
                halfExtents: [0.1, 0.1, 0.1], isAvatarOrAnimesh: false
            ),
            0.5
        )
        XCTAssertEqual(
            Policy.boundRadius(
                halfExtents: [0.1, 0.1, 0.1], isAvatarOrAnimesh: true
            ),
            2.5
        )
        XCTAssertEqual(
            Policy.boundRadius(
                halfExtents: [3, 4, 0], isAvatarOrAnimesh: false
            ),
            5
        )
        XCTAssertEqual(
            Policy.boundRadius(
                halfExtents: [.nan, 1, 1], isAvatarOrAnimesh: false
            ),
            0.5
        )
        XCTAssertEqual(
            Policy.boundRadius(
                halfExtents: [1, 1], isAvatarOrAnimesh: true
            ),
            2.5
        )
    }

    func testFirstActiveFrameAndInvalidTargetRedraw() {
        let fresh = Policy.Tracker()
        XCTAssertTrue(redraw(fresh))
        XCTAssertTrue(redraw(primedTracker(), hasValidTarget: false))
    }

    func testStillSceneWaitsForStaleCeiling() {
        var tracker = primedTracker()
        for _ in 0 ..< 29 {
            XCTAssertFalse(redraw(tracker))
            tracker.recordFrame(
                projectorActive: true, redrew: false,
                currentPose: pose()
            )
        }
        XCTAssertEqual(tracker.framesSinceRedraw, 29)
        tracker.recordFrame(
            projectorActive: true, redrew: false, currentPose: pose()
        )
        XCTAssertTrue(redraw(tracker))
    }

    func testMotionRedrawsOnThreeFrameCadence() {
        var tracker = primedTracker()
        tracker.markUnenumeratedSceneMotion()
        XCTAssertFalse(redraw(tracker))
        for _ in 0 ..< 3 {
            tracker.recordFrame(
                projectorActive: true, redrew: false,
                currentPose: pose()
            )
        }
        XCTAssertTrue(redraw(tracker))
        tracker.recordFrame(
            projectorActive: true, redrew: true, currentPose: pose()
        )
        XCTAssertFalse(tracker.sceneMotionDirty)
        XCTAssertEqual(tracker.framesSinceRedraw, 0)
    }

    func testModerateLoadStretchesCadenceToSix() {
        var tracker = primedTracker()
        tracker.markMotion(
            kind: .avatar, transformChanged: true,
            previousInFrustum: true, currentInFrustum: true
        )
        for _ in 0 ..< 3 {
            tracker.recordFrame(
                projectorActive: true, redrew: false,
                currentPose: pose()
            )
        }
        XCTAssertTrue(redraw(tracker))
        XCTAssertFalse(redraw(tracker, moderateLoad: true))
        for _ in 0 ..< 3 {
            tracker.recordFrame(
                projectorActive: true, redrew: false,
                currentPose: pose()
            )
        }
        XCTAssertTrue(redraw(tracker, moderateLoad: true))
    }

    func testStructuralChangeRedrawsImmediately() {
        XCTAssertTrue(redraw(primedTracker(), structural: true))
    }

    func testPoseChangeRedrawsImmediately() {
        let tracker = primedTracker()
        XCTAssertTrue(redraw(
            tracker, current: pose(origin: [0.02, 0, 10])
        ))
        XCTAssertTrue(redraw(tracker, current: pose(localId: 8)))
        XCTAssertTrue(redraw(tracker, current: pose(far: 65)))
        // Sub-epsilon jitter does not.
        XCTAssertFalse(redraw(
            tracker, current: pose(origin: [0.005, 0, 10])
        ))
        XCTAssertFalse(Policy.poseChanged(
            previous: pose(), current: pose()
        ))
    }

    func testNonFinitePoseCountsAsChanged() {
        XCTAssertTrue(Policy.poseChanged(
            previous: pose(), current: pose(origin: [.nan, 0, 10])
        ))
        XCTAssertTrue(Policy.poseChanged(
            previous: pose(axis: [0, 0, 0]), current: pose()
        ))
    }

    func testSceneInactiveDefersAndRetainsDirty() {
        var tracker = primedTracker()
        tracker.markUnenumeratedSceneMotion()
        for _ in 0 ..< 3 {
            tracker.recordFrame(
                projectorActive: true, redrew: false,
                currentPose: pose()
            )
        }
        XCTAssertFalse(redraw(tracker, sceneActive: false))
        XCTAssertTrue(tracker.sceneMotionDirty)
        XCTAssertTrue(redraw(tracker))
    }

    func testProjectorInactiveResetsActivenessRetainsDirty() {
        var tracker = primedTracker()
        tracker.markUnenumeratedSceneMotion()
        tracker.recordFrame(
            projectorActive: false, redrew: false, currentPose: nil
        )
        XCTAssertFalse(tracker.wasActivePreviousFrame)
        XCTAssertNil(tracker.lastPose)
        XCTAssertTrue(tracker.sceneMotionDirty)
        // First active frame redraws regardless of cadence.
        XCTAssertTrue(redraw(tracker))
    }
}
