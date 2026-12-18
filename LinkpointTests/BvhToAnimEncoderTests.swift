// BvhToAnimEncoderTests.swift — Unit tests for pure-Swift BVH parsing,
// Second Life & Bento joint aliasing, Euler-to-quaternion conversion,
// binary `.anim` v1.0 serialization, limit enforcement, and multi-file
// batch upload queue helpers.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BvhToAnimEncoderTests: XCTestCase {
    // MARK: - Fixtures

    private static let minimalValidBvh = """
    HIERARCHY
    ROOT hip
    {
        OFFSET 0.00 0.00 0.00
        CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation
        JOINT abdomen
        {
            OFFSET 0.00 3.42 0.00
            CHANNELS 3 Zrotation Xrotation Yrotation
            JOINT chest
            {
                OFFSET 0.00 5.42 0.00
                CHANNELS 3 Zrotation Xrotation Yrotation
                JOINT lCollar
                {
                    OFFSET 3.50 4.00 0.00
                    CHANNELS 3 Zrotation Xrotation Yrotation
                    JOINT lShldr
                    {
                        OFFSET 3.20 0.00 0.00
                        CHANNELS 3 Zrotation Xrotation Yrotation
                        End Site
                        {
                            OFFSET 10.00 0.00 0.00
                        }
                    }
                }
            }
        }
    }
    MOTION
    Frames: 3
    Frame Time: 0.5
    0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0
    0.0 10.0 0.0  0.0 0.0 90.0  0.0 0.0 0.0  0.0 45.0 0.0  0.0 0.0 0.0  90.0 0.0 0.0
    0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0  0.0 0.0 0.0
    """

    private static let bentoBvh = """
    HIERARCHY
    ROOT mPelvis
    {
        OFFSET 0.0 0.0 0.0
        CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation
        JOINT mHandIndex1Left
        {
            OFFSET 0.038 0.097 0.015
            CHANNELS 3 Zrotation Xrotation Yrotation
            JOINT mFaceJaw
            {
                OFFSET 0.005 0.0 -0.044
                CHANNELS 3 Zrotation Xrotation Yrotation
                JOINT CustomIgnoredHelperBone
                {
                    OFFSET 0.0 0.0 0.0
                    CHANNELS 3 Zrotation Xrotation Yrotation
                    End Site
                    {
                        OFFSET 0.0 1.0 0.0
                    }
                }
            }
        }
    }
    MOTION
    Frames: 2
    Frame Time: 0.25
    0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 15.0 20.0 25.0
    0.0 0.0 0.0 0.0 0.0 0.0 30.0 0.0 0.0 0.0 15.0 0.0 45.0 50.0 55.0
    """

    // MARK: - Header & Round-Trip Verification

    func testEncodeWritesValidAnimV1HeaderAndMetadata() throws {
        let bvhData = Data(Self.minimalValidBvh.utf8)
        let options = BvhAnimationOptions(
            priority: 5,
            loop: true,
            loopInPercent: 20.0,
            loopOutPercent: 80.0,
            easeInSeconds: 0.4,
            easeOutSeconds: 0.6,
            handPose: .fist,
            emote: .smile
        )

        let animBytes = try BvhToAnimEncoder.encode(bvhData, options: options)
        let decoded = try PoserAnimEncoder.decode(animBytes)

        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.subVersion, 0)
        XCTAssertEqual(decoded.basePriority, 5)
        XCTAssertEqual(decoded.duration, 1.5, accuracy: 0.0001)
        XCTAssertTrue(decoded.loop)
        XCTAssertEqual(decoded.loopIn, 0.3, accuracy: 0.0001)
        XCTAssertEqual(decoded.loopOut, 1.2, accuracy: 0.0001)
        XCTAssertEqual(decoded.easeIn, 0.4, accuracy: 0.0001)
        XCTAssertEqual(decoded.easeOut, 0.6, accuracy: 0.0001)
        XCTAssertEqual(decoded.handPose, BvhHandPose.fist.rawValue)
        XCTAssertEqual(decoded.emoteName, BvhFacialExpression.smile.rawValue)
        XCTAssertEqual(decoded.constraintCount, 0)

        let jointNames = decoded.joints.map(\.jointName)
        XCTAssertEqual(jointNames, ["mPelvis", "mTorso", "mChest", "mCollarLeft", "mShoulderLeft"])
        for joint in decoded.joints {
            XCTAssertEqual(joint.priority, 5)
            XCTAssertGreaterThanOrEqual(joint.rotationKeys.count, 2)
        }
    }

    // MARK: - Joint Alias Resolution

    func testJointAliasResolutionCoversPoserMixamoStandardAndBentoJoints() {
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("hip"), "mPelvis")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("abdomen"), "mTorso")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("chest"), "mChest")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("lCollar"), "mCollarLeft")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("lShldr"), "mShoulderLeft")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("lForeArm"), "mElbowLeft")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("lHand"), "mWristLeft")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("rThigh"), "mHipRight")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("rShin"), "mKneeRight")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("rFoot"), "mAnkleRight")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("mixamorig:Hips"), "mPelvis")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("mHandIndex1Left"), "mHandIndex1Left")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("mFaceJaw"), "mFaceJaw")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("mWing2Right"), "mWing2Right")
        XCTAssertEqual(BvhToAnimEncoder.resolveJointName("mTail3"), "mTail3")
        XCTAssertNil(BvhToAnimEncoder.resolveJointName("CustomUnknownBone"))
    }

    func testBentoJointsEncodeWhileUnknownJointsAreSkippedCleanly() throws {
        let animBytes = try BvhToAnimEncoder.encode(Data(Self.bentoBvh.utf8))
        let decoded = try PoserAnimEncoder.decode(animBytes)

        XCTAssertEqual(decoded.joints.map(\.jointName), ["mPelvis", "mHandIndex1Left", "mFaceJaw"])
        XCTAssertEqual(decoded.duration, 0.5, accuracy: 0.0001)
    }

    // MARK: - Quaternion & Position Keyframe Output

    func testEulerToSlQuaternionConversionProducesExpectedAxisRotations() throws {
        let animBytes = try BvhToAnimEncoder.encode(Data(Self.minimalValidBvh.utf8))
        let decoded = try PoserAnimEncoder.decode(animBytes)

        // Frame 1 (middle frame): hip has Yrotation = 90 deg -> SL Z axis (0, 0, sin(45), cos(45))
        let pelvis = try XCTUnwrap(decoded.joints.first { $0.jointName == "mPelvis" })
        XCTAssertEqual(pelvis.rotationKeys.count, 3)
        XCTAssertEqual(pelvis.positionKeyCount, 3)

        let midPelvisQuat = PoserAnimEncoder.dequantizeQuaternion(
            x: pelvis.rotationKeys[1].x,
            y: pelvis.rotationKeys[1].y,
            z: pelvis.rotationKeys[1].z
        )
        let sin45 = Float(sqrt(0.5))
        XCTAssertEqual(midPelvisQuat.x, 0, accuracy: 0.002)
        XCTAssertEqual(midPelvisQuat.y, 0, accuracy: 0.002)
        XCTAssertEqual(midPelvisQuat.z, sin45, accuracy: 0.002)
        XCTAssertEqual(midPelvisQuat.w, sin45, accuracy: 0.002)

        // Frame 1: lShldr (mShoulderLeft) has Zrotation = 90 deg -> SL X axis (sin(45), 0, 0, cos(45))
        let shoulder = try XCTUnwrap(decoded.joints.first { $0.jointName == "mShoulderLeft" })
        XCTAssertEqual(shoulder.rotationKeys.count, 3)
        let midShoulderQuat = PoserAnimEncoder.dequantizeQuaternion(
            x: shoulder.rotationKeys[1].x,
            y: shoulder.rotationKeys[1].y,
            z: shoulder.rotationKeys[1].z
        )
        XCTAssertEqual(midShoulderQuat.x, sin45, accuracy: 0.002)
        XCTAssertEqual(midShoulderQuat.y, 0, accuracy: 0.002)
        XCTAssertEqual(midShoulderQuat.z, 0, accuracy: 0.002)
        XCTAssertEqual(midShoulderQuat.w, sin45, accuracy: 0.002)
    }

    // MARK: - Validation & Limit Enforcement

    func testRejectsOver60SecondBvhAndBlocksGridUpload() {
        let tooLongBvh = Data("""
        HIERARCHY
        ROOT hip
        {
            OFFSET 0.0 0.0 0.0
            CHANNELS 3 Zrotation Xrotation Yrotation
        }
        MOTION
        Frames: 1801
        Frame Time: 0.0333333
        """.utf8)

        XCTAssertThrowsError(try BvhToAnimEncoder.encode(tooLongBvh)) { error in
            guard case BvhEncoderError.durationTooLong = error else {
                XCTFail("Expected durationTooLong, got \(error)")
                return
            }
        }

        let validationMsg = BvhToAnimEncoder.validateBvhForUpload(tooLongBvh)
        XCTAssertNotNil(validationMsg)
        XCTAssertTrue(validationMsg?.contains("60 seconds") == true)

        let inspection = AssetInspection.animation(
            AssetUploadLogic.inspectAnimation(bytes: tooLongBvh, fileName: "long_dance.bvh")
        )
        XCTAssertFalse(
            AssetUploadLogic.isReadyForGridUpload(
                kind: .animation,
                meshStage: .noFile,
                inspection: inspection,
                rawBytes: tooLongBvh,
                parseError: nil,
                fileName: "long_dance.bvh"
            )
        )
    }

    func testRejectsEmptyMalformedAndInvalidPriorityInputs() {
        XCTAssertThrowsError(try BvhToAnimEncoder.encode(Data())) { error in
            XCTAssertEqual(error as? BvhEncoderError, .emptyInput)
        }

        XCTAssertThrowsError(try BvhToAnimEncoder.encode(Data("not a bvh".utf8))) { error in
            XCTAssertEqual(error as? BvhEncoderError, .missingHierarchy)
        }

        XCTAssertThrowsError(
            try BvhToAnimEncoder.encode(
                Data(Self.minimalValidBvh.utf8),
                options: BvhAnimationOptions(priority: 7)
            )
        ) { error in
            XCTAssertEqual(error as? BvhEncoderError, .invalidPriority(7))
        }

        let truncatedFrames = Data("""
        HIERARCHY
        ROOT hip
        {
            OFFSET 0.0 0.0 0.0
            CHANNELS 3 Zrotation Xrotation Yrotation
        }
        MOTION
        Frames: 2
        Frame Time: 0.1
        0.0 0.0 0.0
        """.utf8)
        XCTAssertThrowsError(try BvhToAnimEncoder.encode(truncatedFrames)) { error in
            guard case BvhEncoderError.insufficientFrameData = error else {
                XCTFail("Expected insufficientFrameData, got \(error)")
                return
            }
        }
    }

    // MARK: - AssetUploadLogic Integration & Batch Fee Confirmation

    func testValidBvhClearsUnsupportedMessageAndEnablesGridUpload() throws {
        let bvhBytes = Data(Self.minimalValidBvh.utf8)
        let inspection = AssetInspection.animation(
            AssetUploadLogic.inspectAnimation(bytes: bvhBytes, fileName: "wave.bvh")
        )

        XCTAssertNil(
            AssetUploadLogic.unsupportedRawEncodingMessage(
                kind: .animation,
                fileName: "wave.bvh",
                bytes: bvhBytes,
                inspection: inspection
            )
        )
        XCTAssertTrue(
            AssetUploadLogic.isReadyForGridUpload(
                kind: .animation,
                meshStage: .noFile,
                inspection: inspection,
                rawBytes: bvhBytes,
                parseError: nil,
                fileName: "wave.bvh"
            )
        )

        let prepared = try AssetUploadPayloadPreparer.prepare(
            kind: .animation,
            name: "Wave.bvh",
            description: "Wave animation",
            bytes: bvhBytes,
            inspection: inspection,
            animationOptions: BvhAnimationOptions(priority: 4, loop: true)
        )
        XCTAssertEqual(prepared.assetType, "animation")
        XCTAssertEqual(prepared.inventoryType, "animation")
        let decoded = try PoserAnimEncoder.decode(prepared.payload)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.subVersion, 0)
        XCTAssertEqual(decoded.basePriority, 4)
        XCTAssertTrue(decoded.loop)
    }

    func testBatchFeeConfirmationHelpersPreserveFailClosedContract() {
        XCTAssertTrue(AssetUploadLogic.requiresBatchFeeConfirmation(totalQuotedPrice: 40, totalExpectedPrice: 40))
        XCTAssertTrue(AssetUploadLogic.requiresBatchFeeConfirmation(totalQuotedPrice: 0, totalExpectedPrice: 10))
        XCTAssertFalse(AssetUploadLogic.requiresBatchFeeConfirmation(totalQuotedPrice: 0, totalExpectedPrice: 0))

        let message = AssetUploadLogic.aggregateFeeConfirmationMessage(
            itemCount: 4,
            totalQuotedPrice: 40,
            totalExpectedPrice: 40
        )
        XCTAssertTrue(message.contains("L$40"))
        XCTAssertTrue(message.contains("4 assets"))
    }
}
