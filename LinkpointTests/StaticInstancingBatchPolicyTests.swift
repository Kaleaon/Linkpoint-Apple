import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 589 (iOS): instanced batch bounds +
// kinematic exclusion. Android PR #694 merge a2f1efe7;
// macOS landed cycle 588 (640b21ce), iOS owed it.

final class StaticInstancingBatchPolicyTests: XCTestCase {
    private typealias Policy = StaticInstancingBatchPolicy
    private typealias Vec = StaticInstancingBatchPolicy.Vec

    func testStaticPrimIsEligible() {
        XCTAssertTrue(Policy.isEligible(Policy.Candidate()))
    }

    func testAnyKinematicsExclude() {
        var byVelocity = Policy.Candidate()
        byVelocity.velocity = Vec(x: 0.1, y: 0, z: 0)
        var byAcceleration = Policy.Candidate()
        byAcceleration.acceleration = Vec(x: 0, y: -9.8, z: 0)
        var byAngular = Policy.Candidate()
        byAngular.angularVelocity = Vec(x: 0, y: 0, z: 0.01)
        for c in [byVelocity, byAcceleration, byAngular] {
            XCTAssertTrue(Policy.hasNonZeroKinematics(c))
            XCTAssertFalse(Policy.isEligible(c))
        }
    }

    func testNonFiniteKinematicsCountAsMoving() {
        var c = Policy.Candidate()
        c.velocity = Vec(x: .nan, y: 0, z: 0)
        XCTAssertFalse(Policy.isEligible(c))
        c.velocity = Vec(x: 0, y: .infinity, z: 0)
        XCTAssertFalse(Policy.isEligible(c))
    }

    func testPriorExclusionsStillApply() {
        var avatar = Policy.Candidate(); avatar.isAvatar = true
        var nonPrim = Policy.Candidate(); nonPrim.isPrim = false
        var owned = Policy.Candidate(); owned.hasOwnerAvatar = true
        var attached = Policy.Candidate(); attached.hasAttachRoot = true
        var flex = Policy.Candidate(); flex.isFlexible = true
        var animesh = Policy.Candidate(); animesh.isAnimesh = true
        var water = Policy.Candidate(); water.isWaterHidden = true
        var texAnim = Policy.Candidate(); texAnim.textureAnimEnabled = true
        var media = Policy.Candidate(); media.hasMediaTexture = true
        for c in [avatar, nonPrim, owned, attached, flex,
                  animesh, water, texAnim, media] {
            XCTAssertFalse(Policy.isEligible(c))
        }
    }

    func testBoundRadiusMathAndFloor() {
        // scale (2,1,1), half extents (0.5,0.5,0.5):
        // sqrt(1 + 0.25 + 0.25) = sqrt(1.5)
        let r = Policy.boundRadius(
            scale: Vec(x: 2, y: 1, z: 1),
            localHalfExtents: Vec(x: 0.5, y: 0.5, z: 0.5)
        )
        XCTAssertEqual(r ?? -1, Float(1.5).squareRoot(), accuracy: 0.0001)
        // Negative scale mirrors; radius uses absolutes.
        XCTAssertEqual(
            Policy.boundRadius(
                scale: Vec(x: -2, y: 1, z: 1),
                localHalfExtents: Vec(x: 0.5, y: 0.5, z: 0.5)
            ),
            r
        )
        // Degenerate prim floors at 0.05, never zero.
        XCTAssertEqual(
            Policy.boundRadius(scale: .zero, localHalfExtents: .zero),
            Policy.minimumBound
        )
    }

    func testBoundRadiusRejectsNonFinite() {
        XCTAssertNil(Policy.boundRadius(
            scale: Vec(x: .nan, y: 1, z: 1),
            localHalfExtents: Vec(x: 0.5, y: 0.5, z: 0.5)
        ))
        XCTAssertNil(Policy.boundRadius(
            scale: Vec(x: 1, y: 1, z: 1),
            localHalfExtents: Vec(x: 0.5, y: .infinity, z: 0.5)
        ))
    }

    func testUnionBoundsOfMemberSpheres() {
        let box = Policy.unionBounds(
            positions: [Vec(x: 0, y: 0, z: 0), Vec(x: 4, y: 0, z: 0)],
            radii: [1, 1]
        )
        XCTAssertEqual(box?.center, Vec(x: 2, y: 0, z: 0))
        XCTAssertEqual(box?.halfExtents.x, 3)
        XCTAssertEqual(box?.halfExtents.y, 1)
        XCTAssertEqual(box?.halfExtents.z, 1)
        // Degenerate member floors every axis at 0.05.
        let point = Policy.unionBounds(
            positions: [Vec(x: 1, y: 2, z: 3)], radii: [0]
        )
        XCTAssertEqual(point?.center, Vec(x: 1, y: 2, z: 3))
        XCTAssertEqual(point?.halfExtents.x, Policy.minimumBound)
        XCTAssertEqual(point?.halfExtents.y, Policy.minimumBound)
        XCTAssertEqual(point?.halfExtents.z, Policy.minimumBound)
    }

    func testUnionBoundsRejectsBadInput() {
        XCTAssertNil(Policy.unionBounds(positions: [], radii: []))
        XCTAssertNil(Policy.unionBounds(
            positions: [Vec(x: 0, y: 0, z: 0)], radii: [1, 1]
        ))
        XCTAssertNil(Policy.unionBounds(
            positions: [Vec(x: .nan, y: 0, z: 0)], radii: [1]
        ))
        XCTAssertNil(Policy.unionBounds(
            positions: [Vec(x: 0, y: 0, z: 0)], radii: [.nan]
        ))
        XCTAssertNil(Policy.unionBounds(
            positions: [Vec(x: 0, y: 0, z: 0)], radii: [-1]
        ))
    }

    func testBoundsRefreshDecisions() {
        XCTAssertEqual(
            Policy.boundsRefresh(transformsChanged: false,
                                 boundsDirty: false,
                                 renderableReady: true),
            .none
        )
        XCTAssertEqual(
            Policy.boundsRefresh(transformsChanged: true,
                                 boundsDirty: false,
                                 renderableReady: true),
            .refreshNow
        )
        XCTAssertEqual(
            Policy.boundsRefresh(transformsChanged: false,
                                 boundsDirty: true,
                                 renderableReady: true),
            .refreshNow
        )
        XCTAssertEqual(
            Policy.boundsRefresh(transformsChanged: true,
                                 boundsDirty: false,
                                 renderableReady: false),
            .deferredUntilRenderableReady
        )
    }

    func testMemberUpdateEvictsOnKinematicsOnset() {
        XCTAssertEqual(
            Policy.memberUpdate(hasNonZeroKinematics: true,
                                transformChanged: false,
                                renderableReady: true),
            .evictToSingleton
        )
        XCTAssertEqual(
            Policy.memberUpdate(hasNonZeroKinematics: true,
                                transformChanged: true,
                                renderableReady: false),
            .evictToSingleton
        )
        XCTAssertEqual(
            Policy.memberUpdate(hasNonZeroKinematics: false,
                                transformChanged: true,
                                renderableReady: true),
            .refreshBounds
        )
        XCTAssertEqual(
            Policy.memberUpdate(hasNonZeroKinematics: false,
                                transformChanged: true,
                                renderableReady: false),
            .deferredUntilRenderableReady
        )
        XCTAssertEqual(
            Policy.memberUpdate(hasNonZeroKinematics: false,
                                transformChanged: false,
                                renderableReady: true),
            .unchanged
        )
    }

    func testShadowMotionDirty() {
        XCTAssertTrue(Policy.shadowMotionDirty(
            transformsChanged: true, memberMoved: false
        ))
        XCTAssertTrue(Policy.shadowMotionDirty(
            transformsChanged: false, memberMoved: true
        ))
        XCTAssertFalse(Policy.shadowMotionDirty(
            transformsChanged: false, memberMoved: false
        ))
    }

    func testIosParameters() {
        XCTAssertEqual(Policy.batchPoolCount, 1)
        XCTAssertFalse(Policy.viewportChangeInvalidatesBounds)
        XCTAssertFalse(Policy.touchPickUsesUnionBounds)
        XCTAssertTrue(Policy.touchPickUsesMemberSpheres)
        XCTAssertFalse(Policy.claimsEntitlement)
        XCTAssertEqual(Policy.minInstancesPerBatch, 2)
        XCTAssertEqual(Policy.maxInstancesPerBatch, 64)
        XCTAssertEqual(Policy.minimumBound, 0.05)
    }

    func testLifecycleRefreshSurvivesBackgrounding() {
        XCTAssertEqual(
            Policy.lifecycleRefresh(boundsDirty: false,
                                    isForeground: true),
            .none
        )
        XCTAssertEqual(
            Policy.lifecycleRefresh(boundsDirty: false,
                                    isForeground: false),
            .none
        )
        XCTAssertEqual(
            Policy.lifecycleRefresh(boundsDirty: true,
                                    isForeground: false),
            .persistDirtyWhileBackgrounded
        )
        XCTAssertEqual(
            Policy.lifecycleRefresh(boundsDirty: true,
                                    isForeground: true),
            .refreshBeforeFirstForegroundFrame
        )
    }

    func testThermalStopsNewBatchesOnly() {
        XCTAssertTrue(Policy.mayFormNewBatch(thermal: .nominal))
        XCTAssertTrue(Policy.mayFormNewBatch(thermal: .fair))
        XCTAssertFalse(Policy.mayFormNewBatch(thermal: .serious))
        XCTAssertFalse(Policy.mayFormNewBatch(thermal: .critical))
        // Eligibility itself is thermal-independent.
        var moving = Policy.Candidate()
        moving.velocity = Vec(x: 1, y: 0, z: 0)
        XCTAssertFalse(Policy.isEligible(moving))
        XCTAssertTrue(Policy.isEligible(Policy.Candidate()))
    }
}
