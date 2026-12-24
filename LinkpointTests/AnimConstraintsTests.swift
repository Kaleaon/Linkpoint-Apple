import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Pins `.anim` joint-constraint application — the Swift mirror of
/// the trunk's `AnimConstraintsTest` (Linkpoint-Android remote main
/// e62cc9fb, 12 tests). 9 of the 12 are mirrored here; the other 3
/// need iOS pieces that do not exist yet and are recorded in the
/// spec doc, not faked:
/// - `decoderReadsOneConstraintRecord` — needs AnimDecoder (O-SL-2).
/// - `playerCollectsLiveConstraintsWithSampleTime` — needs
///   AnimationPlayer (O-SL-2).
/// - `computePoseMovesConstrainedHandTowardTarget` — needs
///   AvatarRig.computePose; mirrored below as
///   `solverMovesConstrainedHandTowardTargetOverFullRig`, which
///   runs the same constraint over the full joint table through a
///   local FK instead of the rig's procedural pose.
/// The pinned values below are hand-computed from Second Life's
/// `LLKeyframeMotion::applyConstraint`, not from the implementation.
final class AnimConstraintsTests: XCTestCase {
    private func constraint(
        chainLength: Int = 1,
        type: Int = AnimConstraints.constraintTypePoint,
        sourceVolume: String = "B",
        sourceOffset: CameraVec3 = .zero,
        targetVolume: String = "R",
        targetOffset: CameraVec3 = .zero,
        easeInStart: Float = 0,
        easeInStop: Float = 1,
        easeOutStart: Float = 9,
        easeOutStop: Float = 10
    ) -> AnimConstraint {
        AnimConstraint(
            chainLength: chainLength,
            constraintType: type,
            sourceVolume: sourceVolume,
            sourceOffset: sourceOffset,
            targetVolume: targetVolume,
            targetOffset: targetOffset,
            targetDir: .zero,
            easeInStart: easeInStart,
            easeInStop: easeInStop,
            easeOutStart: easeOutStart,
            easeOutStop: easeOutStop
        )
    }

    // A straight 3-joint chain on the X axis: R at the origin, A at x=1, B at x=2.
    private let chainJoints = [
        AnimJointDef(name: "R", parent: nil, pos: .zero),
        AnimJointDef(name: "A", parent: "R", pos: CameraVec3(x: 1, y: 0, z: 0)),
        AnimJointDef(name: "B", parent: "A", pos: CameraVec3(x: 1, y: 0, z: 0)),
    ]
    private var chainOffsets: [CameraVec3] { chainJoints.map { $0.pos } }

    /// Minimal FK for the synthetic chain (no normalisation — the solver normalises its outputs).
    private func fk(
        joints: [AnimJointDef],
        offsets: [CameraVec3],
        rotations: [String: CameraQuat],
        extraPositions: [String: CameraVec3] = [:]
    ) -> ([CameraVec3], [CameraQuat]) {
        var idx: [String: Int] = [:]
        for (i, joint) in joints.enumerated() { idx[joint.name] = i }
        var pos = [CameraVec3](repeating: .zero, count: joints.count)
        var rot = [CameraQuat](repeating: .identity, count: joints.count)
        for (i, joint) in joints.enumerated() {
            let lr = rotations[joint.name] ?? .identity
            let off = offsets[i] + (extraPositions[joint.name] ?? .zero)
            if let parent = joint.parent, let p = idx[parent] {
                pos[i] = pos[p] + rot[p].rotate(off)
                rot[i] = rot[p] * lr
            } else {
                pos[i] = off
                rot[i] = lr
            }
        }
        return (pos, rot)
    }

    private func solve(
        joints: [AnimJointDef],
        offsets: [CameraVec3],
        rotations: [String: CameraQuat],
        applications: [AnimConstraints.ConstraintApplication],
        jointPriorities: [String: Int] = [:],
        jointWeights: [String: Float] = [:]
    ) -> AnimConstraints.SolvedConstraints {
        let (worldPos, worldRot) = fk(joints: joints, offsets: offsets, rotations: rotations)
        return AnimConstraints.apply(
            joints: joints,
            localOffsets: offsets,
            localRotations: rotations,
            worldPositions: worldPos,
            worldRotations: worldRot,
            applications: applications,
            jointPriorities: jointPriorities,
            jointWeights: jointWeights
        ) { rots, extras in
            fk(joints: joints, offsets: offsets, rotations: rots, extraPositions: extras)
        }
    }

    private func dist(_ a: CameraVec3, _ b: CameraVec3) -> Float {
        (a - b).length()
    }

    func testConstraintWeightFollowsEaseWindows() {
        let c = constraint(easeInStart: 1, easeInStop: 2, easeOutStart: 8, easeOutStop: 9)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 0.5), 0, accuracy: 1e-6)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 1.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 5), 1, accuracy: 1e-6)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 8.5), 0.5, accuracy: 1e-6)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 9.5), 0, accuracy: 1e-6)
    }

    func testConstraintWeightEaseOutStopZeroMatchesViewerQuirk() {
        // llkeyframemotion.cpp: `if (time > mEaseOutStopTime) return;` runs
        // before the weight formula's `easeOutStop == 0 ? 1 : ...` branch, so
        // a constraint with easeOutStop == 0 never applies for time > 0.
        let c = constraint(easeInStart: 0, easeInStop: 0, easeOutStart: 0, easeOutStop: 0)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 0.5), 0, accuracy: 1e-6)
        XCTAssertEqual(AnimConstraints.constraintWeight(c, 0), 1, accuracy: 1e-6)
    }

    func testShortestArcQuarterTurnAboutZ() {
        let q = AnimConstraints.shortestArc(
            CameraVec3(x: 1, y: 0, z: 0), CameraVec3(x: 0, y: 1, z: 0)
        )
        XCTAssertEqual(q.z, 0.70710677, accuracy: 1e-5)
        XCTAssertEqual(q.w, 0.70710677, accuracy: 1e-5)
        let mapped = q.rotate(CameraVec3(x: 1, y: 0, z: 0))
        XCTAssertEqual(mapped.x, 0, accuracy: 1e-5)
        XCTAssertEqual(mapped.y, 1, accuracy: 1e-5)
    }

    func testShortestArcParallelAndOpposite() {
        XCTAssertEqual(
            AnimConstraints.shortestArc(CameraVec3(x: 1, y: 0, z: 0), CameraVec3(x: 2, y: 0, z: 0)),
            .identity
        )
        let q = AnimConstraints.shortestArc(
            CameraVec3(x: 1, y: 0, z: 0), CameraVec3(x: -1, y: 0, z: 0)
        )
        let mapped = q.rotate(CameraVec3(x: 1, y: 0, z: 0))
        XCTAssertEqual(mapped.x, -1, accuracy: 1e-5)
        XCTAssertEqual(mapped.y, 0, accuracy: 1e-5)
        XCTAssertEqual(mapped.z, 0, accuracy: 1e-5)
    }

    func testChainConstraintRotatesRootAndPreservesEndOrientation() {
        // Source B at (2,0,0), target R + (0,2,0) = (0,2,0), chain length 1:
        // the chain is R (root) <- A (end joint, keeps world orientation).
        // The viewer's fixup rotates R by +90 deg about Z so A points at the
        // target; A then counter-rotates by -90 deg so its world orientation
        // is unchanged; B lands at (1,1,0), sqrt(2) from the target.
        var c = constraint(easeInStart: 0, easeInStop: 1, easeOutStart: 9, easeOutStop: 10)
        c.sourceVolume = "B"
        c.targetVolume = "R"
        c.targetOffset = CameraVec3(x: 0, y: 2, z: 0)
        let app = AnimConstraints.ConstraintApplication(constraint: c, sampleTimeSec: 5)
        let solved = solve(joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: [app])
        let rootRot = solved.rotations["R"]!
        XCTAssertEqual(rootRot.z, 0.70710677, accuracy: 1e-4)
        XCTAssertEqual(rootRot.w, 0.70710677, accuracy: 1e-4)
        let endRot = solved.rotations["A"]!
        XCTAssertEqual(endRot.z, -0.70710677, accuracy: 1e-4)
        XCTAssertEqual(endRot.w, 0.70710677, accuracy: 1e-4)
        let (finalPos, finalRot) = fk(
            joints: chainJoints, offsets: chainOffsets,
            rotations: solved.rotations, extraPositions: solved.positions
        )
        // A kept its world orientation (identity) despite the root turning.
        XCTAssertEqual(finalRot[1].x, 0, accuracy: 1e-4)
        XCTAssertEqual(finalRot[1].y, 0, accuracy: 1e-4)
        XCTAssertEqual(finalRot[1].z, 0, accuracy: 1e-4)
        XCTAssertEqual(finalRot[1].w, 1, accuracy: 1e-4)
        XCTAssertEqual(dist(finalPos[2], CameraVec3(x: 0, y: 2, z: 0)), Float(sqrt(2)), accuracy: 1e-3)
        XCTAssertTrue(dist(finalPos[2], CameraVec3(x: 0, y: 2, z: 0)) < 2)
    }

    func testChainLengthZeroMovesSourceJointByExactDelta() {
        // Source A at (1,0,0), target B at (2,0,0): the positional delta is
        // (1,0,0) in A's parent (R) space, applied exactly at weight 1.
        let c = constraint(chainLength: 0, sourceVolume: "A", targetVolume: "B")
        let app = AnimConstraints.ConstraintApplication(constraint: c, sampleTimeSec: 5)
        let solved = solve(joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: [app])
        XCTAssertEqual(solved.positions["A"], CameraVec3(x: 1, y: 0, z: 0))
        XCTAssertTrue(solved.rotations.isEmpty)
    }

    func testChainLengthZeroDeltaIsConvertedToParentSpace() {
        // R rotated +90 deg about Z: A sits at (0,1,0), B at (0,2,0), so the
        // world delta is (0,1,0) — in R's space that is (1,0,0).
        let rots = ["R": CameraQuat(x: 0, y: 0, z: 0.70710677, w: 0.70710677)]
        let c = constraint(chainLength: 0, sourceVolume: "A", targetVolume: "B")
        let app = AnimConstraints.ConstraintApplication(constraint: c, sampleTimeSec: 5)
        let solved = solve(joints: chainJoints, offsets: chainOffsets, rotations: rots, applications: [app])
        XCTAssertEqual(solved.positions["A"]!.x, 1, accuracy: 1e-4)
        XCTAssertEqual(solved.positions["A"]!.y, 0, accuracy: 1e-4)
        let (finalPos, _) = fk(
            joints: chainJoints, offsets: chainOffsets,
            rotations: solved.rotations, extraPositions: solved.positions
        )
        XCTAssertEqual(finalPos[1].x, 0, accuracy: 1e-4)
        XCTAssertEqual(finalPos[1].y, 2, accuracy: 1e-4)
    }

    func testUnreachableTargetAppliesNothing() {
        // Target (0,10,0) is 10 m from the root; the chain is 3 m long, so
        // the viewer's reachability term kills the constraint.
        var c = constraint(sourceVolume: "B", targetVolume: "R")
        c.targetOffset = CameraVec3(x: 0, y: 10, z: 0)
        let app = AnimConstraints.ConstraintApplication(constraint: c, sampleTimeSec: 5)
        let solved = solve(joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: [app])
        XCTAssertTrue(solved.rotations.isEmpty)
        XCTAssertTrue(solved.positions.isEmpty)
    }

    func testInvalidConstraintsAreSkipped() {
        let badSource = constraint(sourceVolume: "NOPE")
        let badTarget = constraint(targetVolume: "NOPE")
        let badType = constraint(type: 2)
        let badChain = constraint(chainLength: 4)
        let ground = constraint(targetVolume: "GROUND")
        let zeroWeight = constraint(easeInStart: 6)
        let apps = [badSource, badTarget, badType, badChain, ground, zeroWeight].map {
            AnimConstraints.ConstraintApplication(constraint: $0, sampleTimeSec: 5)
        }
        let solved = solve(joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: apps)
        XCTAssertTrue(solved.rotations.isEmpty)
        XCTAssertTrue(solved.positions.isEmpty)
    }

    func testSolverMovesConstrainedHandTowardTargetOverFullRig() {
        // The trunk's end-to-end rig test, adapted: no AvatarRig.computePose
        // exists on iOS yet, so the same constraint (left hand at the chest,
        // chain length 2, reachable: shoulder-to-chest ~0.18 m, chain ~0.55 m)
        // runs through the solver over the full 157-joint table with a bind
        // (identity) pose and a local FK. The hand must end closer to the
        // chest than the unconstrained pose, deterministically.
        let joints = AnimRigJoints.joints
        let offsets = joints.map { $0.pos }
        let c = constraint(chainLength: 2, sourceVolume: "L_HAND", targetVolume: "CHEST")
        let app = AnimConstraints.ConstraintApplication(constraint: c, sampleTimeSec: 5)
        let solved = solve(joints: joints, offsets: offsets, rotations: [:], applications: [app])
        let (beforePos, _) = fk(joints: joints, offsets: offsets, rotations: [:])
        let (afterPos, _) = fk(
            joints: joints, offsets: offsets,
            rotations: solved.rotations, extraPositions: solved.positions
        )
        let idx = AnimRigJoints.index
        let chest = beforePos[idx["CHEST"]!]
        let before = dist(beforePos[idx["L_HAND"]!], chest)
        let after = dist(afterPos[idx["L_HAND"]!], chest)
        XCTAssertTrue(after < before, "hand did not move toward chest: \(before) -> \(after)")
        XCTAssertNotEqual(before, after)
        let again = solve(joints: joints, offsets: offsets, rotations: [:], applications: [app])
        XCTAssertEqual(solved.rotations, again.rotations)
        XCTAssertEqual(solved.positions, again.positions)
    }

    func testConstraintsOnlyPoseIsNonNull() {
        // The trunk's AvatarRenderer rule: a pose with no joint tracks
        // but live constraints still contributes — it is non-null.
        var pose = AnimBlendedPose()
        XCTAssertTrue(pose.isNull)
        pose.constraints = [
            AnimConstraints.ConstraintApplication(constraint: constraint(), sampleTimeSec: 5),
        ]
        XCTAssertFalse(pose.isNull)
        XCTAssertFalse(pose.hasActiveKeyframeTracks)
    }

    // Mirror cycle 672: IK-constraint arbitration (Android PR #1105).

    func testTrackWeightScalesEaseWeightAndNonFiniteSuppresses() {
        let c = constraint(chainLength: 0, sourceVolume: "A", targetVolume: "B")
        let quarter = AnimConstraints.ConstraintApplication(
            constraint: c, sampleTimeSec: 5, trackWeight: 0.25
        )
        let solved = solve(
            joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: [quarter]
        )
        XCTAssertEqual(solved.positions["A"], CameraVec3(x: 0.25, y: 0, z: 0))
        let nan = AnimConstraints.ConstraintApplication(
            constraint: c, sampleTimeSec: 5, trackWeight: .nan
        )
        let suppressed = solve(
            joints: chainJoints, offsets: chainOffsets, rotations: [:], applications: [nan]
        )
        XCTAssertTrue(suppressed.positions.isEmpty)
    }

    func testHigherPriorityConstraintWinsAndSuppressesLower() {
        // Listed low-first on purpose: descending (priority,
        // sequenceId) order must run the priority-2 pull toward R
        // first at full weight, leaving no leftover for priority 1.
        let low = AnimConstraints.ConstraintApplication(
            constraint: constraint(chainLength: 0, sourceVolume: "A", targetVolume: "B"),
            sampleTimeSec: 5, priority: 1, sequenceId: 9
        )
        let high = AnimConstraints.ConstraintApplication(
            constraint: constraint(chainLength: 0, sourceVolume: "A", targetVolume: "R"),
            sampleTimeSec: 5, priority: 2, sequenceId: 1
        )
        let solved = solve(
            joints: chainJoints, offsets: chainOffsets, rotations: [:],
            applications: [low, high]
        )
        XCTAssertEqual(solved.positions["A"], CameraVec3(x: -1, y: 0, z: 0))
    }

    func testHigherPriorityKeyframeClaimLeavesOnlyLeftoverWeight() {
        let c = constraint(chainLength: 0, sourceVolume: "A", targetVolume: "B")
        let app = AnimConstraints.ConstraintApplication(
            constraint: c, sampleTimeSec: 5, priority: 1
        )
        let solved = solve(
            joints: chainJoints, offsets: chainOffsets, rotations: [:],
            applications: [app],
            jointPriorities: ["A": 5], jointWeights: ["A": 0.75]
        )
        XCTAssertEqual(solved.positions["A"], CameraVec3(x: 0.25, y: 0, z: 0))
        // An equal-priority keyframe claim does not suppress.
        let equal = solve(
            joints: chainJoints, offsets: chainOffsets, rotations: [:],
            applications: [app],
            jointPriorities: ["A": 1], jointWeights: ["A": 0.75]
        )
        XCTAssertEqual(equal.positions["A"], CameraVec3(x: 1, y: 0, z: 0))
    }

    func testAvailableWeightSamePriorityClaimsTakeMaxNotSum() {
        // Keyframe and constraint claims at the same priority:
        // only the larger counts, so 0.6/0.4 leaves 0.4, not 0.
        let avail = AnimConstraints.availableJointWeight(
            jointIdx: 0, priority: 1, sequenceId: 0,
            kfPriorities: [3], kfWeights: [0.6],
            cPriorities: [3], cSequenceIds: [7], cWeights: [0.4]
        )
        XCTAssertEqual(avail, 0.4, accuracy: 1e-6)
        var priorities = [Int.min]
        var sequences = [Int.min]
        var weights: [Float] = [0]
        AnimConstraints.recordConstraintClaim(
            jointIdx: 0, priority: 2, sequenceId: 1, weight: 0.5,
            cPriorities: &priorities, cSequenceIds: &sequences, cWeights: &weights
        )
        AnimConstraints.recordConstraintClaim(
            jointIdx: 0, priority: 2, sequenceId: 1, weight: 0.25,
            cPriorities: &priorities, cSequenceIds: &sequences, cWeights: &weights
        )
        XCTAssertEqual(weights[0], 0.5, accuracy: 1e-6)
    }

    func testRigJointTableIsCompleteAndOrdered() {
        // The trunk's AvatarRig.JOINTS, verbatim: 157 joints,
        // parent-before-child, mPelvis first with no parent, and
        // the collision volumes the constraints name.
        XCTAssertEqual(AnimRigJoints.joints.count, 157)
        XCTAssertEqual(Set(AnimRigJoints.joints.map { $0.name }).count, 157)
        XCTAssertEqual(AnimRigJoints.joints.first?.name, "mPelvis")
        XCTAssertNil(AnimRigJoints.joints.first?.parent)
        XCTAssertNotNil(AnimRigJoints.index["L_HAND"])
        XCTAssertNotNil(AnimRigJoints.index["CHEST"])
        XCTAssertNotNil(AnimRigJoints.index["R_HAND"])
        // GROUND is a reserved target-volume name, not a joint.
        XCTAssertNil(AnimRigJoints.index["GROUND"])
        for (i, joint) in AnimRigJoints.joints.enumerated() {
            if let parent = joint.parent {
                let parentIdx = AnimRigJoints.index[parent]
                XCTAssertNotNil(parentIdx, "missing parent \(parent) for \(joint.name)")
                XCTAssertTrue(parentIdx! < i, "parent \(parent) after child \(joint.name)")
            }
        }
    }
}

// MARK: - Session 1903 shared morph buffer cache

final class Session1903SharedMorphBufferCacheTests:
    XCTestCase {
    private final class FakeBuffer {}

    func testReuseEvictSweepAndDestroyAll() {
        let cache = SharedMorphTargetBufferCache<FakeBuffer>()
        var createCount = 0
        var destroyed: [FakeBuffer] = []
        let first = cache.getOrCreate {
            createCount += 1
            return FakeBuffer()
        }
        let reused = cache.getOrCreate {
            createCount += 1
            return FakeBuffer()
        }
        XCTAssertTrue(first === reused)
        XCTAssertEqual(createCount, 1)
        XCTAssertTrue(cache.current === first)
        // Evict while a live renderable references it.
        XCTAssertTrue(cache.evict())
        XCTAssertNil(cache.current)
        XCTAssertEqual(cache.pendingRetirementCount, 1)
        XCTAssertEqual(
            cache.sweepPending(activeBuffers: [first]) {
                destroyed.append($0)
            }, 0)
        XCTAssertTrue(destroyed.isEmpty)
        // Renderable gone: sweep destroys it.
        XCTAssertEqual(
            cache.sweepPending(activeBuffers: []) {
                destroyed.append($0)
            }, 1)
        XCTAssertEqual(destroyed.count, 1)
        XCTAssertTrue(destroyed[0] === first)
        XCTAssertEqual(cache.pendingRetirementCount, 0)
        // destroyAll cleans cached + pending together.
        let second = cache.getOrCreate {
            createCount += 1
            return FakeBuffer()
        }
        XCTAssertTrue(cache.evict())
        let third = cache.getOrCreate {
            createCount += 1
            return FakeBuffer()
        }
        XCTAssertEqual(createCount, 3)
        cache.destroyAll { destroyed.append($0) }
        XCTAssertNil(cache.current)
        XCTAssertEqual(cache.pendingRetirementCount, 0)
        XCTAssertEqual(destroyed.count, 3)
        XCTAssertTrue(destroyed.contains { $0 === second })
        XCTAssertTrue(destroyed.contains { $0 === third })
    }

    func testEvictEmptyAndSweepOrderAndDedupe() {
        let cache = SharedMorphTargetBufferCache<FakeBuffer>()
        XCTAssertFalse(cache.evict())
        var destroyed: [FakeBuffer] = []
        XCTAssertEqual(
            cache.sweepPending(activeBuffers: []) {
                destroyed.append($0)
            }, 0)
        let a = cache.getOrCreate { FakeBuffer() }
        XCTAssertTrue(cache.evict())
        // Re-caching the same object and evicting again
        // must not queue it twice.
        _ = cache.getOrCreate { a }
        XCTAssertTrue(cache.evict())
        XCTAssertEqual(cache.pendingRetirementCount, 1)
        let b = cache.getOrCreate { FakeBuffer() }
        XCTAssertTrue(cache.evict())
        XCTAssertEqual(cache.pendingRetirementCount, 2)
        // Sweep destroys newest first (Android reverse
        // walk); an active buffer is skipped in place.
        XCTAssertEqual(
            cache.sweepPending(activeBuffers: [a]) {
                destroyed.append($0)
            }, 1)
        XCTAssertTrue(destroyed[0] === b)
        XCTAssertEqual(cache.pendingRetirementCount, 1)
        cache.destroyAll { destroyed.append($0) }
        XCTAssertEqual(destroyed.count, 2)
        XCTAssertTrue(destroyed[1] === a)
    }
}
