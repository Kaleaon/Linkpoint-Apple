// XCTest goldens for ParentFramePolicy.swift (mirror cycle
// 541, Android PR #341 parent-frame handling).
// UNVERIFIED-ON-APPLE: no Xcode on this VM; goldens
// cross-checked by python replica.

import Foundation
import simd
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class ParentFramePolicyTests: XCTestCase {
    private typealias P = ParentFramePolicy
    private typealias V = ParentFramePolicy.Vec3

    private func kin(
        parent: UInt32, avatar: Bool,
        vel: V = .zero, acc: V = .zero, ang: V = .zero
    ) -> P.Kinematics {
        P.Kinematics(parentId: parent, isAvatar: avatar,
                     velocity: vel, acceleration: acc,
                     angularVelocity: ang)
    }

    func testSeatedAvatarEchoedVehicleKinematicsIgnored() {
        // Vehicle vel (12,0,0) acc (4,0,0) ang (0,0,1.5) echoed
        // onto the seated avatar: no local extrapolation at all.
        let k = kin(parent: 200, avatar: true,
                    vel: V(x: 12, y: 0, z: 0),
                    acc: V(x: 4, y: 0, z: 0),
                    ang: V(x: 0, y: 0, z: 1.5))
        XCTAssertFalse(P.hasActiveLocalLinear(k))
        XCTAssertFalse(P.hasActiveLocalAngular(k))
        XCTAssertFalse(P.hasActiveLocalKinematics(k))
        let e = P.extrapolation(k, dtSeconds: 0.25)
        XCTAssertFalse(e.linear)
        XCTAssertFalse(e.angular)
    }

    func testChildPrimKeepsLocalSpinNotLinear() {
        // Spinning wheel child: linear echo ignored, spin kept.
        let k = kin(parent: 300, avatar: false,
                    vel: V(x: 8, y: 0, z: 0),
                    ang: V(x: 0, y: 0, z: Float.pi / 2))
        XCTAssertFalse(P.hasActiveLocalLinear(k))
        XCTAssertTrue(P.hasActiveLocalAngular(k))
        XCTAssertTrue(P.hasActiveLocalKinematics(k))
    }

    func testRootAvatarAndPrimUseAllChannels() {
        let vel = V(x: 3, y: 0, z: 0)
        let ang = V(x: 0, y: 0, z: 1)
        for avatar in [true, false] {
            let k = kin(parent: 0, avatar: avatar, vel: vel, ang: ang)
            XCTAssertTrue(P.hasActiveLocalLinear(k))
            XCTAssertTrue(P.hasActiveLocalAngular(k))
        }
        // Acceleration alone activates linear for a root.
        let accOnly = kin(parent: 0, avatar: false,
                          acc: V(x: 0, y: 2, z: 0))
        XCTAssertTrue(P.hasActiveLocalLinear(accOnly))
    }

    func testEpsilonBoundaryAndNonFinite() {
        // Below eps^2 1e-6: inactive. (Float(0.001)^2 is
        // 1.0000001e-6 in Float32, strictly over eps, so the
        // decimal boundary itself counts as active.)
        let under = kin(parent: 0, avatar: false,
                        vel: V(x: 0.0009, y: 0, z: 0))
        XCTAssertFalse(P.hasActiveLocalLinear(under))
        let at = kin(parent: 0, avatar: false,
                     vel: V(x: 0.001, y: 0, z: 0))
        XCTAssertTrue(P.hasActiveLocalLinear(at))
        let over = kin(parent: 0, avatar: false,
                       vel: V(x: 0.002, y: 0, z: 0))
        XCTAssertTrue(P.hasActiveLocalLinear(over))
        let nan = kin(parent: 0, avatar: false,
                      vel: V(x: .nan, y: 0, z: 0),
                      ang: V(x: 0, y: 0, z: .infinity))
        XCTAssertFalse(P.hasActiveLocalKinematics(nan))
        let e = P.extrapolation(over, dtSeconds: 0)
        XCTAssertFalse(e.linear)
        XCTAssertFalse(P.extrapolation(over, dtSeconds: .nan).linear)
    }

    func testResolvePrefersSceneComposedPosition() {
        // Seat (180,90,25) + local (0,0,0.5) composed upstream.
        let r = P.resolveAvatarWorldPosition(
            sceneWorld: V(x: 180, y: 90, z: 25.5),
            coarse: V(x: 176, y: 88, z: 24)
        )
        XCTAssertEqual(r?.position, V(x: 180, y: 90, z: 25.5))
        XCTAssertEqual(r?.source, .scene)
    }

    func testResolveFallsBackToCoarseThenNil() {
        // Missing parent prim: coarse (210,120,40), never the
        // raw local offset.
        let r = P.resolveAvatarWorldPosition(
            sceneWorld: nil, coarse: V(x: 210, y: 120, z: 40)
        )
        XCTAssertEqual(r?.position, V(x: 210, y: 120, z: 40))
        XCTAssertEqual(r?.source, .coarse)
        XCTAssertNil(P.resolveAvatarWorldPosition(
            sceneWorld: nil, coarse: nil
        ))
        // Corrupt scene transform falls back, not NaN steering.
        let f = P.resolveAvatarWorldPosition(
            sceneWorld: V(x: .nan, y: 0, z: 0),
            coarse: V(x: 210, y: 120, z: 40)
        )
        XCTAssertEqual(f?.source, .coarse)
    }

    func testSeatedTargetDistanceIsWorldDistance() {
        let target = V(x: 180, y: 90, z: 25.5)
        let me = V(x: 170, y: 90, z: 25.5)
        XCTAssertEqual(P.distance(from: me, to: target) ?? -1,
                       10, accuracy: 1e-4)
        XCTAssertNil(P.distance(
            from: me, to: V(x: .infinity, y: 0, z: 0)
        ))
    }

    func testTeleportZClampIsCoarseOnly() {
        let coarse = P.ResolvedPosition(
            position: V(x: 210, y: 120, z: 40), source: .coarse
        )
        XCTAssertEqual(P.teleportTargetZ(coarse, agentZ: 55), 55)
        XCTAssertEqual(P.teleportTargetZ(coarse, agentZ: nil), 40)
        let low = P.ResolvedPosition(
            position: V(x: 10, y: 10, z: 8), source: .coarse
        )
        XCTAssertEqual(P.teleportTargetZ(low, agentZ: nil), 25)
        let scene = P.ResolvedPosition(
            position: V(x: 180, y: 90, z: 25.5), source: .scene
        )
        XCTAssertEqual(P.teleportTargetZ(scene, agentZ: 55), 25.5)
    }

    private var seatRotZ90: P.Quat {
        // +90 degrees about Z: local +X -> world +Y.
        P.Quat(x: 0, y: 0, z: sin(Float.pi / 4), w: cos(Float.pi / 4))
    }

    func testSitPoseRotatesOffsetsBySeatFrame() {
        var s = P.SitCameraState()
        XCTAssertFalse(s.applySitCamera(
            eye: V(x: -3, y: 0, z: 1.5),
            at: V(x: 1, y: 0, z: 0.8), forceMouselook: false
        ))
        XCTAssertTrue(s.updateFrame(P.seatFrame(
            ownParentId: 700,
            parentOrigin: V(x: 180, y: 90, z: 25),
            parentRotation: seatRotZ90
        )))
        let pose = s.pose(avatarPosition: V(x: 180, y: 90, z: 25.5),
                          head: V(x: 180, y: 90, z: 27.12))
        XCTAssertEqual(pose?.eye.x ?? -1, 180, accuracy: 1e-4)
        XCTAssertEqual(pose?.eye.y ?? -1, 87, accuracy: 1e-4)
        XCTAssertEqual(pose?.eye.z ?? -1, 26.5, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.x ?? -1, 180, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.y ?? -1, 91, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.z ?? -1, 25.8, accuracy: 1e-4)
    }

    func testSitPoseFallbackAndClear() {
        var s = P.SitCameraState()
        let avatar = V(x: 180, y: 90, z: 25.5)
        let head = V(x: 180, y: 90, z: 27.12)
        XCTAssertNil(s.pose(avatarPosition: avatar, head: head))
        s.applySitCamera(eye: V(x: -3, y: 0, z: 1.5),
                         at: V(x: 1, y: 0, z: 0.8),
                         forceMouselook: false)
        s.updateFrame(P.SitFrame(
            origin: V(x: 180, y: 90, z: 25), rotation: seatRotZ90
        ))
        s.updateFrame(nil)
        let pose = s.pose(avatarPosition: avatar, head: head)
        XCTAssertEqual(pose?.eye, V(x: 177, y: 90, z: 27))
        XCTAssertEqual(pose?.center.x ?? -1, 181, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.y ?? -1, 90, accuracy: 1e-4)
        XCTAssertEqual(pose?.center.z ?? -1, 26.3, accuracy: 1e-4)
        s.clear()
        XCTAssertNil(s.eyeOffset)
        XCTAssertNil(s.atOffset)
        XCTAssertNil(s.frame)
        XCTAssertNil(s.pose(avatarPosition: avatar, head: head))
    }

    func testForceMouselookAndDegenerateFrameRefused() {
        var s = P.SitCameraState()
        s.applySitCamera(eye: V(x: -3, y: 0, z: 1.5),
                         at: V(x: 1, y: 0, z: 0.8),
                         forceMouselook: false)
        s.updateFrame(P.SitFrame(
            origin: V(x: 180, y: 90, z: 25), rotation: seatRotZ90
        ))
        // Zero quaternion refused, previous frame kept.
        XCTAssertFalse(s.updateFrame(P.SitFrame(
            origin: .zero, rotation: P.Quat(x: 0, y: 0, z: 0, w: 0)
        )))
        XCTAssertEqual(s.frame?.origin, V(x: 180, y: 90, z: 25))
        // Non-unit quaternion normalised on accept.
        XCTAssertTrue(s.updateFrame(P.SitFrame(
            origin: V(x: 1, y: 2, z: 3),
            rotation: P.Quat(x: 0, y: 0, z: 0, w: 2)
        )))
        XCTAssertEqual(s.frame?.rotation, .identity)
        // Forced mouselook clears offsets and frame.
        XCTAssertTrue(s.applySitCamera(
            eye: .zero, at: .zero, forceMouselook: true
        ))
        XCTAssertNil(s.eyeOffset)
        XCTAssertNil(s.frame)
        // Non-finite offsets refused, state unchanged.
        XCTAssertFalse(s.applySitCamera(
            eye: V(x: .nan, y: 0, z: 0), at: .zero,
            forceMouselook: false
        ))
        XCTAssertNil(s.eyeOffset)
    }

    func testZeroAtLooksAtHeadAndBackgroundDropsFrame() {
        var s = P.SitCameraState()
        s.applySitCamera(eye: V(x: -3, y: 0, z: 1.5), at: .zero,
                         forceMouselook: false)
        s.updateFrame(P.SitFrame(
            origin: V(x: 180, y: 90, z: 25), rotation: seatRotZ90
        ))
        let head = V(x: 180, y: 90, z: 27.12)
        XCTAssertEqual(
            s.pose(avatarPosition: V(x: 180, y: 90, z: 25.5),
                   head: head)?.center, head
        )
        s.noteBackgrounded()
        XCTAssertNil(s.frame)
        XCTAssertNotNil(s.eyeOffset)
        // Both offsets zero: no sit pose, host orbits.
        var z = P.SitCameraState()
        z.applySitCamera(eye: .zero, at: .zero, forceMouselook: false)
        XCTAssertNil(z.pose(avatarPosition: .zero, head: head))
        // seatFrame gating: unseated or missing parent -> nil.
        XCTAssertNil(P.seatFrame(ownParentId: 0,
                                 parentOrigin: .zero,
                                 parentRotation: .identity))
        XCTAssertNil(P.seatFrame(ownParentId: 700,
                                 parentOrigin: nil,
                                 parentRotation: .identity))
    }

    func testSceneStoreAndXrCameraRigHostIntegration() {
        let store = SceneStore()
        let seat = SceneCullObject(
            localId: 700,
            fullId: UUID(),
            isAvatar: false,
            parentId: nil,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(100, 50, 22),
            rotation: simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1)),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .prim
        )
        let avatar = SceneCullObject(
            localId: 701,
            fullId: UUID(),
            isAvatar: true,
            parentId: 700,
            attachmentPoint: nil,
            isHud: false,
            position: SIMD3<Float>(1, 0, 0.5),
            rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: SIMD3<Float>(1, 1, 1),
            sculptKind: .prim
        )
        store.upsert(seat)
        store.upsert(avatar)

        // Seated avatar has no active local linear/angular kinematics.
        XCTAssertFalse(store.hasActiveLocalKinematics(
            localId: 701,
            velocity: SIMD3<Float>(2, 0, 0),
            acceleration: .zero,
            angularVelocity: SIMD3<Float>(0, 0, 1)
        ))
        let channels = store.extrapolationChannels(
            localId: 701,
            velocity: SIMD3<Float>(2, 0, 0),
            acceleration: .zero,
            angularVelocity: SIMD3<Float>(0, 0, 1),
            dtSeconds: 0.1
        )
        XCTAssertFalse(channels.linear)
        XCTAssertFalse(channels.angular)

        // World position composes seat transform (90 deg around Z: (1,0,0.5) -> (0,1,0.5)).
        let resolved = store.resolveAvatarWorldPosition(localId: 701)
        XCTAssertEqual(resolved?.source, .scene)
        XCTAssertEqual(resolved?.position.x ?? 0, 100, accuracy: 0.01)
        XCTAssertEqual(resolved?.position.y ?? 0, 51, accuracy: 0.01)
        XCTAssertEqual(resolved?.position.z ?? 0, 22.5, accuracy: 0.01)

        // Seat frame feeds XrCameraRig.sitEyeViews cleanly.
        guard let seatFrame = store.seatFrame(forAvatarLocalId: 701) else {
            XCTFail("Expected seatFrame for seated avatar")
            return
        }
        var sitState = P.SitCameraState()
        sitState.applySitCamera(
            eye: V(x: -3, y: 0, z: 1.5),
            at: V(x: 0, y: 0, z: 0.5),
            forceMouselook: false
        )
        sitState.updateFrame(seatFrame)
        let views = XrCameraRig.sitEyeViews(
            sitState: sitState,
            avatarPosition: resolved?.position ?? .zero,
            head: V(x: 100, y: 51, z: 24)
        )
        XCTAssertNotNil(views)
    }
}

final class LocalScenePrimTransform1918Tests: XCTestCase {
    private typealias T = LocalScenePrimTransformPolicy
    private typealias V = ParentFramePolicy.Vec3
    private typealias Q = ParentFramePolicy.Quat

    private func zRot(_ degrees: Double) -> Q {
        let half = degrees * Double.pi / 360
        return Q(x: 0, y: 0, z: Float(sin(half)),
                 w: Float(cos(half)))
    }

    private func prim(
        _ id: Int64, parent: Int64 = 0,
        _ x: Float, _ y: Float, _ z: Float,
        rot: Q = .identity
    ) -> T.Prim {
        T.Prim(localId: id, parentId: parent,
               position: V(x: x, y: y, z: z), rotation: rot)
    }

    private func assertPos(
        _ t: T.WorldTransform?,
        _ x: Float, _ y: Float, _ z: Float
    ) {
        XCTAssertEqual(t?.position.x ?? -999, x, accuracy: 1e-4)
        XCTAssertEqual(t?.position.y ?? -999, y, accuracy: 1e-4)
        XCTAssertEqual(t?.position.z ?? -999, z, accuracy: 1e-4)
    }

    func testRootAndRotatedLinkedChild1918() {
        let root = prim(1, 128, 128, 25, rot: zRot(90))
        let child = prim(2, parent: 1, 2, 0, 1, rot: zRot(-45))
        let resolved = T.resolveAll([child, root])
        assertPos(resolved[1], 128, 128, 25)
        // +90 deg Z rotates local (2, 0, 1) to (0, 2, 1);
        // composed rotation is +45 deg Z.
        assertPos(resolved[2], 128, 130, 26)
        let expected = zRot(45)
        let got = resolved[2]?.rotation ?? .identity
        let dot = abs(expected.x * got.x + expected.y * got.y
            + expected.z * got.z + expected.w * got.w)
        XCTAssertGreaterThanOrEqual(dot, 1 - 1e-4)
    }

    func testMultiLevelChainCapsAtDepth81918() {
        let prims = (1...10).map { idx in
            prim(Int64(idx), parent: idx == 1 ? 0 : Int64(idx - 1),
                 1, 0, 0)
        }
        let byId = Dictionary(
            uniqueKeysWithValues: prims.map { ($0.localId, $0) }
        )
        // 8 hops from prim 9 reaches prim 1: x = 9.
        assertPos(T.resolve(prims[8], primsByLocalId: byId),
                  9, 0, 0)
        // Prim 10 has 9 ancestors; cap keeps x = 9.
        assertPos(T.resolve(prims[9], primsByLocalId: byId),
                  9, 0, 0)
        XCTAssertEqual(T.maxParentDepth, 8)
    }

    func testMissingParentAndCycles1918() {
        let orphan = prim(10, parent: 999, 5, 6, 7, rot: zRot(30))
        let selfCycle = prim(20, parent: 20, 3, 4, 5,
                             rot: zRot(45))
        let cycleA = prim(30, parent: 31, 1, 0, 0)
        let cycleB = prim(31, parent: 30, 2, 0, 0)
        let resolved = T.resolveAll(
            [orphan, selfCycle, cycleA, cycleB]
        )
        assertPos(resolved[10], 5, 6, 7)
        assertPos(resolved[20], 3, 4, 5)
        // 2-node cycle stops on revisit, either entry.
        assertPos(resolved[30], 3, 0, 0)
        assertPos(resolved[31], 3, 0, 0)
    }
}
