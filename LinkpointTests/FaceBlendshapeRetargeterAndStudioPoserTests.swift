// FaceBlendshapeRetargeterAndStudioPoserTests.swift — Deterministic unit tests
// for pure-Foundation `FaceBlendshapeRetargeter`, `FaceVisionLandmarkEstimator`,
// and `CameraDirectorStore` studio poser controls (6 tabs, Bento positions,
// L/R symmetry mirroring, undo/redo, custom presets, self-only scoping).

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class FaceBlendshapeRetargeterAndStudioPoserTests: XCTestCase {
    // MARK: - FaceBlendshapeRetargeter

    func testCanonicalBlendshapeAndFacialBoneCatalogCounts() {
        XCTAssertEqual(FaceBlendshapeRetargeter.arkitBlendshapeNames.count, 52)
        XCTAssertEqual(Set(FaceBlendshapeRetargeter.arkitBlendshapeNames).count, 52)
        XCTAssertEqual(FaceBlendshapeRetargeter.facialBones.count, 31)
    }

    func testRetargetMapsSmileJawBlinkAndPreservesNonFacialBodyOverrides() {
        let existingBodyRotations: [String: PoserEulerAngles] = [
            "mPelvis": PoserEulerAngles(pitchDegrees: 0, yawDegrees: -15, rollDegrees: 0),
            "mShoulderLeft": PoserEulerAngles(pitchDegrees: -30, yawDegrees: 10, rollDegrees: -20),
            "mHandIndex1Right": PoserEulerAngles(pitchDegrees: 25, yawDegrees: 0, rollDegrees: 0),
        ]
        let existingBodyPositions: [String: PoserPositionOffset] = [
            "mPelvis": PoserPositionOffset(x: 0.01, y: 0.0, z: 0.02),
        ]

        let frame = FaceCaptureFrame(
            blendshapes: [
                "jawOpen": 0.8,
                "mouthSmileLeft": 0.9,
                "mouthSmileRight": 0.85,
                "eyeBlinkLeft": 1.0,
                "browInnerUp": 0.7,
                "cheekPuff": 0.6,
                "noseSneerRight": 0.5,
            ],
            headEulerDegrees: FaceHeadEulerDegrees(pitchDegrees: -8, yawDegrees: 12, rollDegrees: 5)
        )

        let result = FaceBlendshapeRetargeter.retarget(
            frame: frame,
            currentRotations: existingBodyRotations,
            currentPositions: existingBodyPositions,
            options: FaceRetargetOptions(mirrorCamera: false, smoothingAlpha: 1.0, includeHeadRotation: true)
        )

        XCTAssertEqual(result.activeBlendshapeCount, 7)

        // Existing body overrides are preserved untouched
        XCTAssertEqual(result.rotations["mPelvis"], existingBodyRotations["mPelvis"])
        XCTAssertEqual(result.rotations["mShoulderLeft"], existingBodyRotations["mShoulderLeft"])
        XCTAssertEqual(result.rotations["mHandIndex1Right"], existingBodyRotations["mHandIndex1Right"])
        XCTAssertEqual(result.positions["mPelvis"], existingBodyPositions["mPelvis"])

        // Head and Bento facial bones are populated
        XCTAssertEqual(result.rotations["mHead"]?.pitchDegrees ?? 0, -8, accuracy: 0.01)
        XCTAssertEqual(result.rotations["mHead"]?.yawDegrees ?? 0, 12, accuracy: 0.01)
        XCTAssertGreaterThan(result.rotations["mFaceJaw"]?.pitchDegrees ?? 0, 10)
        XCTAssertGreaterThan(result.positions["mFaceLipCornerLeft"]?.z ?? 0, 0.003)
        XCTAssertGreaterThan(result.rotations["mFaceEyeLidUpperLeft"]?.pitchDegrees ?? 0, 15)
        XCTAssertGreaterThan(result.positions["mFaceEyebrowInnerLeft"]?.z ?? 0, 0.003)
        XCTAssertGreaterThan(result.positions["mFaceCheekLowerLeft"]?.x ?? 0, 0.002)
        XCTAssertGreaterThan(result.positions["mFaceNoseRight"]?.z ?? 0, 0.001)
    }

    func testRetargetMirrorCameraSwapsLeftRightAndNegatesHeadYawRoll() {
        let frame = FaceCaptureFrame(
            blendshapes: [
                "eyeBlinkLeft": 1.0,
                "mouthSmileLeft": 0.9,
            ],
            headEulerDegrees: FaceHeadEulerDegrees(pitchDegrees: 6, yawDegrees: 18, rollDegrees: 10)
        )

        let mirrored = FaceBlendshapeRetargeter.retarget(
            frame: frame,
            options: FaceRetargetOptions(mirrorCamera: true, smoothingAlpha: 1.0, includeHeadRotation: true)
        )

        // Left blink/smile in camera maps to Right avatar eyelid/lip corner
        XCTAssertGreaterThan(mirrored.rotations["mFaceEyeLidUpperRight"]?.pitchDegrees ?? 0, 15)
        XCTAssertNil(mirrored.rotations["mFaceEyeLidUpperLeft"])
        XCTAssertGreaterThan(mirrored.positions["mFaceLipCornerRight"]?.z ?? 0, 0.004)
        XCTAssertNil(mirrored.positions["mFaceLipCornerLeft"])

        // Head yaw & roll negated when mirrored, pitch preserved
        XCTAssertEqual(mirrored.rotations["mHead"]?.pitchDegrees ?? 0, 6, accuracy: 0.01)
        XCTAssertEqual(mirrored.rotations["mHead"]?.yawDegrees ?? 0, -18, accuracy: 0.01)
        XCTAssertEqual(mirrored.rotations["mHead"]?.rollDegrees ?? 0, -10, accuracy: 0.01)
    }

    func testRetargetAppliesEmaSmoothingAndClampsExtremeInputs() {
        let extremeFrame = FaceCaptureFrame(
            blendshapes: [
                "jawOpen": 5.0,
                "mouthSmileLeft": 3.0,
                "mouthPucker": 3.0,
                "mouthFunnel": 3.0,
                "cheekPuff": 4.0,
                "eyeBlinkLeft": 4.0,
            ],
            headEulerDegrees: FaceHeadEulerDegrees(pitchDegrees: 95, yawDegrees: -120, rollDegrees: 80)
        )

        let unsmoothed = FaceBlendshapeRetargeter.retarget(
            frame: extremeFrame,
            options: FaceRetargetOptions(mirrorCamera: false, smoothingAlpha: 1.0, includeHeadRotation: true)
        )

        // Verify strict clamping bounds
        XCTAssertLessThanOrEqual(abs(unsmoothed.rotations["mHead"]?.pitchDegrees ?? 0), FaceBlendshapeRetargeter.maxHeadPitchDegrees)
        XCTAssertLessThanOrEqual(abs(unsmoothed.rotations["mHead"]?.yawDegrees ?? 0), FaceBlendshapeRetargeter.maxHeadYawDegrees)
        XCTAssertLessThanOrEqual(abs(unsmoothed.rotations["mHead"]?.rollDegrees ?? 0), FaceBlendshapeRetargeter.maxHeadRollDegrees)

        if let jaw = unsmoothed.rotations["mFaceJaw"] {
            XCTAssertGreaterThanOrEqual(jaw.pitchDegrees, FaceBlendshapeRetargeter.minJawPitchDegrees)
            XCTAssertLessThanOrEqual(jaw.pitchDegrees, FaceBlendshapeRetargeter.maxJawPitchDegrees)
            XCTAssertLessThanOrEqual(abs(jaw.yawDegrees), FaceBlendshapeRetargeter.maxJawYawRollDegrees)
        }

        for (bone, rot) in unsmoothed.rotations where bone.hasPrefix("mFace") && bone != "mFaceJaw" {
            XCTAssertLessThanOrEqual(abs(rot.pitchDegrees), FaceBlendshapeRetargeter.maxFaceJointRotationDegrees)
            XCTAssertLessThanOrEqual(abs(rot.yawDegrees), FaceBlendshapeRetargeter.maxFaceJointRotationDegrees)
            XCTAssertLessThanOrEqual(abs(rot.rollDegrees), FaceBlendshapeRetargeter.maxFaceJointRotationDegrees)
        }

        for (_, pos) in unsmoothed.positions {
            XCTAssertLessThanOrEqual(abs(pos.x), FaceBlendshapeRetargeter.maxFaceOffsetMeters + 1e-6)
            XCTAssertLessThanOrEqual(abs(pos.y), FaceBlendshapeRetargeter.maxFaceOffsetMeters + 1e-6)
            XCTAssertLessThanOrEqual(abs(pos.z), FaceBlendshapeRetargeter.maxFaceOffsetMeters + 1e-6)
        }

        // Verify EMA smoothing interpolates toward target
        let smoothed = FaceBlendshapeRetargeter.retarget(
            frame: extremeFrame,
            currentRotations: [:],
            currentPositions: [:],
            options: FaceRetargetOptions(mirrorCamera: false, smoothingAlpha: 0.4, includeHeadRotation: true)
        )
        let fullJawPitch = unsmoothed.rotations["mFaceJaw"]?.pitchDegrees ?? 0
        let smoothedJawPitch = smoothed.rotations["mFaceJaw"]?.pitchDegrees ?? 0
        XCTAssertEqual(smoothedJawPitch, fullJawPitch * 0.4, accuracy: 0.1)
    }

    func testExtractHeadEulerAndVisionLandmarkFallback() {
        let identity: [Float] = [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1,
        ]
        XCTAssertTrue(FaceBlendshapeRetargeter.extractHeadEulerDegrees(fromColumnMajorMatrix4x4: identity).isZero)
        XCTAssertTrue(FaceBlendshapeRetargeter.extractHeadEulerDegrees(fromColumnMajorMatrix4x4: [Float.nan]).isZero)

        let metrics = FaceVisionLandmarkMetrics(
            leftEyeAspectRatio: 0.06,
            rightEyeAspectRatio: 0.28,
            leftBrowLiftRatio: 0.85,
            rightBrowLiftRatio: 0.85,
            mouthOpenRatio: 0.36,
            mouthCornerLiftRatio: 0.14,
            mouthWidthRatio: 0.90,
            headEulerDegrees: FaceHeadEulerDegrees(pitchDegrees: -4, yawDegrees: 8, rollDegrees: 3)
        )
        let frame = FaceVisionLandmarkEstimator.estimateFrame(from: metrics)
        XCTAssertGreaterThan(frame.blendshapes["eyeBlinkLeft"] ?? 0, 0.7)
        XCTAssertNil(frame.blendshapes["eyeBlinkRight"])
        XCTAssertGreaterThan(frame.blendshapes["jawOpen"] ?? 0, 0.6)
        XCTAssertGreaterThan(frame.blendshapes["mouthSmileLeft"] ?? 0, 0.7)
        XCTAssertGreaterThan(frame.blendshapes["browInnerUp"] ?? 0, 0.5)

        let retargeted = FaceBlendshapeRetargeter.retarget(frame: frame)
        XCTAssertFalse(retargeted.rotations.isEmpty)
        XCTAssertFalse(retargeted.positions.isEmpty)
    }

    // MARK: - CameraDirectorStore Studio Poser Controls

    @MainActor
    func testJointCatalogHasSixTabsWithBodyFaceAndHandJoints() {
        XCTAssertEqual(SelfPoserJointGroup.allCases.count, 6)
        for group in SelfPoserJointGroup.allCases {
            XCTAssertFalse(SelfPoserJoint.joints(in: group).isEmpty, "Group \(group) should not be empty")
        }
        XCTAssertTrue(SelfPoserJoint.joints(in: .face).contains(.mFaceJaw))
        XCTAssertTrue(SelfPoserJoint.joints(in: .face).contains(.mFaceLipCornerLeft))
        XCTAssertTrue(SelfPoserJoint.joints(in: .hands).contains(.mHandThumb1Left))
        XCTAssertTrue(SelfPoserJoint.joints(in: .hands).contains(.mHandIndex1Right))
        XCTAssertTrue(SelfPoserJoint.mFaceJaw.supportsPositionOffset)
        XCTAssertFalse(SelfPoserJoint.mShoulderLeft.supportsPositionOffset)
    }

    @MainActor
    func testMirrorSymmetryUndoRedoCustomPresetsAndSelfOnlyScoping() {
        let suiteName = "linkpoint.tests.poser.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = CameraDirectorStore(customPresetsDefaults: defaults)
        XCTAssertFalse(store.selfPoserCanUndo)
        XCTAssertFalse(store.selfPoserCanRedo)

        // Enable L/R symmetry mirroring
        store.setSelfPoserMirrorSymmetry(true)
        store.setSelfPoserBoneRotation(
            boneName: SelfPoserJoint.mShoulderLeft.rawValue,
            pitchDegrees: 15,
            yawDegrees: 20,
            rollDegrees: -30,
            recordUndo: true
        )
        XCTAssertEqual(store.selfPoserAngles(for: "mShoulderLeft"), PoserEulerAngles(pitchDegrees: 15, yawDegrees: 20, rollDegrees: -30))
        XCTAssertEqual(store.selfPoserAngles(for: "mShoulderRight"), PoserEulerAngles(pitchDegrees: 15, yawDegrees: -20, rollDegrees: 30))

        // Mirrored Bento facial position offset (clamped to ±12 mm, Y negated on twin)
        store.setSelfPoserBonePosition(
            boneName: SelfPoserJoint.mFaceLipCornerLeft.rawValue,
            x: 0.005,
            y: 0.025, // exceeds 12 mm -> clamped to 0.012
            z: 0.007,
            recordUndo: true
        )
        let leftPos = store.selfPoserPosition(for: "mFaceLipCornerLeft")
        let rightPos = store.selfPoserPosition(for: "mFaceLipCornerRight")
        XCTAssertEqual(leftPos.x, 0.005, accuracy: 1e-5)
        XCTAssertEqual(leftPos.y, 0.012, accuracy: 1e-5)
        XCTAssertEqual(leftPos.z, 0.007, accuracy: 1e-5)
        XCTAssertEqual(rightPos.x, 0.005, accuracy: 1e-5)
        XCTAssertEqual(rightPos.y, -0.012, accuracy: 1e-5)
        XCTAssertEqual(rightPos.z, 0.007, accuracy: 1e-5)

        // Self-only scoping for both rotations and positions
        XCTAssertFalse(store.selfPoserOverridesForAvatar(isSelf: true).isEmpty)
        XCTAssertTrue(store.selfPoserOverridesForAvatar(isSelf: false).isEmpty)
        XCTAssertFalse(store.selfPoserPositionOverridesForAvatar(isSelf: true).isEmpty)
        XCTAssertTrue(store.selfPoserPositionOverridesForAvatar(isSelf: false).isEmpty)

        // Custom preset save & persistence reload
        let saved = store.saveCustomSelfPoserPreset(name: "Studio Smile")
        XCTAssertNotNil(saved)
        XCTAssertEqual(store.customSelfPoserPresets.count, 1)

        let reloadedStore = CameraDirectorStore(customPresetsDefaults: defaults)
        XCTAssertEqual(reloadedStore.customSelfPoserPresets.count, 1)
        XCTAssertEqual(reloadedStore.customSelfPoserPresets.first?.name, "Studio Smile")
        reloadedStore.applyCustomSelfPoserPreset(reloadedStore.customSelfPoserPresets[0])
        XCTAssertEqual(reloadedStore.selfPoserPosition(for: "mFaceLipCornerLeft").z, 0.007, accuracy: 1e-5)

        // Undo & Redo
        XCTAssertTrue(store.selfPoserCanUndo)
        store.undoSelfPoser()
        XCTAssertTrue(store.selfPoserPosition(for: "mFaceLipCornerLeft").isZero)
        XCTAssertTrue(store.selfPoserCanRedo)
        store.redoSelfPoser()
        XCTAssertEqual(store.selfPoserPosition(for: "mFaceLipCornerLeft").z, 0.007, accuracy: 1e-5)

        // Delete custom preset
        if let savedId = saved?.id {
            store.deleteCustomSelfPoserPreset(id: savedId)
        }
        XCTAssertTrue(store.customSelfPoserPresets.isEmpty)
    }
}
