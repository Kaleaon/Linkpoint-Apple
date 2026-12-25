// BulkUploadQueueAndBvhEncoderTests.swift — Pure-Swift unit tests for
// `BvhAnimationEncoder`, `AssetUploadLogic.prepareAnimationPayload`,
// `AssetUploadPayloadPreparer` `.bvh` compilation, and `AssetUploadQueueState`
// multi-file queue transitions, aggregate fee confirmation, and balance gating.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class BulkUploadQueueAndBvhEncoderTests: XCTestCase {
    // MARK: - Test Fixtures

    private func makeSampleBvh(
        frameCount: Int = 4,
        frameTime: Float = 0.25,
        hipPositionMoves: Bool = true,
        staticHead: Bool = false
    ) -> Data {
        var lines: [String] = [
            "HIERARCHY",
            "ROOT hip",
            "{",
            "  OFFSET 0.0 0.0 0.0",
            "  CHANNELS 6 Xposition Yposition Zposition Zrotation Xrotation Yrotation",
            "  JOINT abdomen",
            "  {",
            "    OFFSET 0.0 3.4 0.0",
            "    CHANNELS 3 Zrotation Xrotation Yrotation",
            "    JOINT head",
            "    {",
            "      OFFSET 0.0 18.0 0.0",
            "      CHANNELS 3 Zrotation Xrotation Yrotation",
            "      End Site",
            "      {",
            "        OFFSET 0.0 5.0 0.0",
            "      }",
            "    }",
            "  }",
            "}",
            "MOTION",
            "Frames: \(frameCount)",
            "Frame Time: \(frameTime)",
        ]

        for i in 0 ..< frameCount {
            let t = Float(i)
            let px: Float = hipPositionMoves ? t * 4.0 : 0.0
            let py: Float = hipPositionMoves ? t * 2.0 : 0.0
            let pz: Float = hipPositionMoves ? t * 1.0 : 0.0
            let hipRz: Float = t * 5.0
            let hipRx: Float = 0.0
            let hipRy: Float = 0.0
            // Non-linear bend on abdomen so optimizer keeps intermediate bend key.
            let abdRz: Float = (i == 1) ? 35.0 : 0.0
            let abdRx: Float = 0.0
            let abdRy: Float = 0.0
            let headRz: Float = staticHead ? 10.0 : t * 15.0
            let headRx: Float = staticHead ? -5.0 : 0.0
            let headRy: Float = 0.0
            let row = [
                px, py, pz, hipRz, hipRx, hipRy,
                abdRz, abdRx, abdRy,
                headRz, headRx, headRy,
            ].map { String(format: "%.3f", $0) }.joined(separator: " ")
            lines.append(row)
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func makeValidPreEncodedAnim() -> Data {
        Data([
            0x01, 0x00, // version = 1
            0x00, 0x00, // subVersion = 0
            0x03, 0x00, 0x00, 0x00, // basePriority = 3
            0x00, 0x00, 0x80, 0x3F, // duration = 1.0
        ])
    }

    // MARK: - BVH Joint Mapping & Quaternion Math

    func testBvhJointNameMappingCoversPoserAndPreservesSecondLifeNames() {
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("hip"), "mPelvis")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("HIP"), "mPelvis")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("abdomen"), "mTorso")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("chest"), "mChest")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("lShldr"), "mShoulderLeft")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("rForeArm"), "mElbowRight")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("lHand"), "mWristLeft")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("rThigh"), "mHipRight")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("lShin"), "mKneeLeft")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("rFoot"), "mAnkleRight")
        // Direct SL & Bento bone names pass through unchanged.
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("mPelvis"), "mPelvis")
        XCTAssertEqual(BvhAnimationEncoder.mapJointName("mHandIndex1Left"), "mHandIndex1Left")
    }

    func testEulerToSlQuaternionProducesCanonicalUnitQuaternionsAndRespectsOrder() {
        let identity = BvhAnimationEncoder.eulerToSlQuaternion(
            channels: [.zRotation, .xRotation, .yRotation],
            values: [0, 0, 0]
        )
        XCTAssertEqual(identity.x, 0, accuracy: 0.0001)
        XCTAssertEqual(identity.y, 0, accuracy: 0.0001)
        XCTAssertEqual(identity.z, 0, accuracy: 0.0001)
        XCTAssertEqual(identity.w, 1, accuracy: 0.0001)

        let qZxy = BvhAnimationEncoder.eulerToSlQuaternion(
            channels: [.zRotation, .xRotation, .yRotation],
            values: [45, 30, 60]
        )
        let qXyz = BvhAnimationEncoder.eulerToSlQuaternion(
            channels: [.xRotation, .yRotation, .zRotation],
            values: [30, 60, 45]
        )
        let lenZxy = sqrt(qZxy.x * qZxy.x + qZxy.y * qZxy.y + qZxy.z * qZxy.z + qZxy.w * qZxy.w)
        XCTAssertEqual(lenZxy, 1.0, accuracy: 0.0001)
        XCTAssertGreaterThanOrEqual(qZxy.w, 0.0)
        XCTAssertNotEqual(qZxy, qXyz)
    }

    // MARK: - BVH-to-Anim v1.0 Binary Round-Trip & Optimization

    func testBvhEncodeProducesValidSecondLifeAnimV10BinaryPayload() throws {
        let bvhData = makeSampleBvh(frameCount: 4, frameTime: 0.25, hipPositionMoves: true, staticHead: true)
        let options = BvhAnimationOptions(
            priority: 4,
            loop: true,
            loopInPercent: 25,
            loopOutPercent: 75,
            easeInSeconds: 0.4,
            easeOutSeconds: 0.6,
            handPose: .peaceRight,
            emote: .smile
        )

        let animBytes = try BvhAnimationEncoder.encode(bvhData, options: options)

        // Verify compatibility with AssetUploadLogic.inspectAnimation.
        let inspection = AssetUploadLogic.inspectAnimation(bytes: animBytes, fileName: "dance.anim")
        XCTAssertEqual(inspection.formatLabel, "Second Life Binary (.anim v1.0)")
        XCTAssertEqual(inspection.priority, 4)
        XCTAssertEqual(inspection.durationSec ?? -1, 1.0, accuracy: 0.001)
        XCTAssertNil(inspection.warning)

        // Verify full binary structure via PoserAnimEncoder.decode round-trip.
        let decoded = try PoserAnimEncoder.decode(animBytes)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.subVersion, 0)
        XCTAssertEqual(decoded.basePriority, 4)
        XCTAssertEqual(decoded.duration, 1.0, accuracy: 0.001)
        XCTAssertEqual(decoded.emoteName, "Express_Smile")
        XCTAssertTrue(decoded.loop)
        XCTAssertEqual(decoded.loopIn, 0.25, accuracy: 0.001)
        XCTAssertEqual(decoded.loopOut, 0.75, accuracy: 0.001)
        XCTAssertEqual(decoded.easeIn, 0.4, accuracy: 0.001)
        XCTAssertEqual(decoded.easeOut, 0.6, accuracy: 0.001)
        XCTAssertEqual(decoded.handPose, BvhHandPose.peaceRight.rawValue)
        XCTAssertEqual(decoded.constraintCount, 0)
        XCTAssertEqual(decoded.joints.map(\.jointName), ["mPelvis", "mTorso", "mHead"])

        // Root joint has position keys when hip translates.
        XCTAssertGreaterThan(decoded.joints[0].positionKeyCount, 0)
        // Non-root joints have zero position keys.
        XCTAssertEqual(decoded.joints[1].positionKeyCount, 0)
        XCTAssertEqual(decoded.joints[2].positionKeyCount, 0)
        // Static head track collapses to 1 rotation key via keyframe optimization.
        XCTAssertEqual(decoded.joints[2].rotationKeys.count, 1)
        // Non-linear abdomen track keeps intermediate bend keyframe.
        XCTAssertGreaterThanOrEqual(decoded.joints[1].rotationKeys.count, 3)
    }

    func testBvhValidationRejectsMalformedAndOverlongFiles() {
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(Data())) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .emptyInput)
        }

        let noHierarchy = Data("MOTION\nFrames: 1\nFrame Time: 0.033\n0 0 0\n".utf8)
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(noHierarchy)) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .missingHierarchy)
        }

        let noMotion = Data("HIERARCHY\nROOT hip\n{\n  CHANNELS 3 Zrotation Xrotation Yrotation\n}\n".utf8)
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(noMotion)) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .missingMotion)
        }

        let noChannels = Data("HIERARCHY\nROOT hip\n{\n}\nMOTION\nFrames: 1\nFrame Time: 0.033\n".utf8)
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(noChannels)) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .noValidJoints)
        }

        let zeroFrames = Data(
            "HIERARCHY\nROOT hip\n{\n  CHANNELS 3 Zrotation Xrotation Yrotation\n}\nMOTION\nFrames: 0\nFrame Time: 0.033\n".utf8
        )
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(zeroFrames)) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .zeroFrames)
        }

        let overSixtySeconds = makeSampleBvh(frameCount: 100, frameTime: 0.65)
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(overSixtySeconds)) { error in
            guard case .durationTooLong = error as? BvhAnimationEncoderError else {
                return XCTFail("Expected durationTooLong, got \(error)")
            }
        }

        let truncatedMotion = Data(
            "HIERARCHY\nROOT hip\n{\n  CHANNELS 3 Zrotation Xrotation Yrotation\n}\nMOTION\nFrames: 2\nFrame Time: 0.1\n0 0 0\n".utf8
        )
        XCTAssertThrowsError(try BvhAnimationEncoder.parse(truncatedMotion)) { error in
            guard case .insufficientFrameData(expected: 6, actual: 3) = error as? BvhAnimationEncoderError else {
                return XCTFail("Expected insufficientFrameData(6, 3), got \(error)")
            }
        }
    }

    func testAssetUploadLogicAndPayloadPreparerSupportValidBvhAndAnimPassthrough() throws {
        let validBvh = makeSampleBvh(frameCount: 3, frameTime: 0.2)
        let bvhInspection = AssetInspection.animation(
            AssetUploadLogic.inspectAnimation(bytes: validBvh, fileName: "wave.bvh")
        )
        XCTAssertNil(
            AssetUploadLogic.unsupportedRawEncodingMessage(
                kind: .animation,
                fileName: "wave.bvh",
                bytes: validBvh,
                inspection: bvhInspection
            )
        )
        XCTAssertTrue(
            AssetUploadLogic.isReadyForGridUpload(
                kind: .animation,
                meshStage: .noFile,
                inspection: bvhInspection,
                rawBytes: validBvh,
                parseError: nil,
                fileName: "wave.bvh"
            )
        )

        let compiled = try AssetUploadLogic.prepareAnimationPayload(
            bytes: validBvh,
            fileName: "wave.bvh",
            options: BvhAnimationOptions(priority: 5, loop: true)
        )
        let compiledInspection = AssetUploadLogic.inspectAnimation(bytes: compiled, fileName: "wave.anim")
        XCTAssertEqual(compiledInspection.formatLabel, "Second Life Binary (.anim v1.0)")
        XCTAssertEqual(compiledInspection.priority, 5)
        XCTAssertNil(compiledInspection.warning)

        let preparedFromBvh = try AssetUploadPayloadPreparer.prepare(
            kind: .animation,
            name: "Wave",
            description: "Compiled BVH",
            bytes: validBvh,
            inspection: bvhInspection,
            fileName: "wave.bvh",
            animationOptions: BvhAnimationOptions(priority: 2)
        )
        let decodedFromPreparer = try PoserAnimEncoder.decode(preparedFromBvh.payload)
        XCTAssertEqual(decodedFromPreparer.version, 1)
        XCTAssertEqual(decodedFromPreparer.subVersion, 0)
        XCTAssertEqual(decodedFromPreparer.basePriority, 2)

        // Pre-encoded .anim passes through byte-for-byte unchanged.
        let preEncoded = makeValidPreEncodedAnim()
        let passthrough = try AssetUploadLogic.prepareAnimationPayload(
            bytes: preEncoded,
            fileName: "idle.anim"
        )
        XCTAssertEqual(passthrough, preEncoded)
    }

    // MARK: - Bulk Upload Queue State Machine & Balance Gating

    func testBulkQueueExcludesInvalidItemsAndClampsMetadata() {
        var queue = AssetUploadQueueState()
        let validBvh = makeSampleBvh(frameCount: 3, frameTime: 0.2)
        let tooLongBvh = makeSampleBvh(frameCount: 100, frameTime: 0.7)
        let notecardBytes = Data("Hello Second Life!".utf8)

        let ids = queue.enqueue(
            files: [
                (data: validBvh, fileName: "dance.bvh"),
                (data: tooLongBvh, fileName: "marathon.bvh"),
                (data: notecardBytes, fileName: "readme.txt"),
                (data: Data(), fileName: "empty.txt"),
            ],
            fallbackKind: .text
        )

        XCTAssertEqual(ids.count, 4)
        XCTAssertEqual(queue.count, 4)
        XCTAssertEqual(queue.selectedItem?.id, ids[0])

        // Valid BVH (L$10) and notecard (L$0) are ready; overlong BVH and empty file are invalid.
        XCTAssertEqual(queue.readyItems.map(\.id), [ids[0], ids[2]])
        XCTAssertEqual(queue.invalidItems.map(\.id), [ids[1], ids[3]])
        XCTAssertEqual(queue.estimatedTotalCostLinden, 10)
        XCTAssertNotNil(queue.item(for: ids[0])?.animationOptions)
        XCTAssertNotNil(queue.item(for: ids[1])?.validationError)
        XCTAssertNotNil(queue.item(for: ids[3])?.validationError)

        // Name clamps to 63 chars, description clamps to 127 chars.
        queue.updateName(id: ids[0], name: String(repeating: "A", count: 90))
        queue.updateDescription(id: ids[0], description: String(repeating: "B", count: 180))
        XCTAssertEqual(queue.item(for: ids[0])?.assetName.count, 63)
        XCTAssertEqual(queue.item(for: ids[0])?.assetDescription.count, 127)
    }

    func testBulkQueueStatusTransitionsAndFailedRetry() {
        var queue = AssetUploadQueueState()
        let ids = queue.enqueue(
            files: [
                (data: Data("Note 1".utf8), fileName: "note1.txt"),
                (data: Data("Note 2".utf8), fileName: "note2.txt"),
            ],
            fallbackKind: .text
        )
        let id1 = ids[0]
        let id2 = ids[1]

        queue.markQuoting(id: id1)
        XCTAssertEqual(queue.item(for: id1)?.status, .quoting)
        queue.markQuoted(id: id1, uploadPrice: 10)
        XCTAssertEqual(queue.item(for: id1)?.status, .quoted(uploadPrice: 10))

        // Editing an item invalidates its quoted state back to ready.
        queue.updateName(id: id1, name: "Renamed Note 1")
        XCTAssertEqual(queue.item(for: id1)?.status, .ready)

        // Simulate one succeeded upload and one failed upload.
        let assetId = UUID()
        queue.markUploading(id: id1)
        queue.markSucceeded(id: id1, assetId: assetId)
        queue.markFailed(id: id2, error: "Region upload timeout")

        XCTAssertEqual(queue.succeededItems.map(\.id), [id1])
        XCTAssertEqual(queue.failedItems.map(\.id), [id2])
        XCTAssertTrue(queue.hasFailedItems)

        // Retry resets only failed items back to .ready while preserving succeeded items.
        let retried = queue.resetFailedForRetry()
        XCTAssertEqual(retried, [id2])
        XCTAssertEqual(queue.item(for: id2)?.status, .ready)
        XCTAssertEqual(queue.item(for: id1)?.status, .succeeded(assetId: assetId))
        XCTAssertEqual(queue.readyItems.map(\.id), [id2])

        // Clearing completed removes succeeded items only.
        queue.clearCompleted()
        XCTAssertEqual(queue.items.map(\.id), [id2])
    }

    func testBatchQuoteSummaryConfirmationAndBalanceShortfallGating() {
        // Paid batch within balance -> requires confirmation, allowed to proceed.
        let affordable = AssetUploadQueueState.summarizeBatchQuotes(
            quotedItems: [
                (quotedPrice: 10, expectedPrice: 10),
                (quotedPrice: 10, expectedPrice: 10),
                (quotedPrice: 0, expectedPrice: 0),
            ],
            lindenBalance: 50
        )
        XCTAssertEqual(affordable.quotedItemCount, 3)
        XCTAssertEqual(affordable.totalQuotedPrice, 20)
        XCTAssertEqual(affordable.totalExpectedPrice, 20)
        XCTAssertTrue(affordable.requiresConfirmation)
        XCTAssertTrue(affordable.canProceedWithBalance)
        XCTAssertNil(affordable.balanceShortfall)

        // Paid batch exceeding balance -> reports exact shortfall and blocks Step 2.
        let unaffordable = AssetUploadQueueState.summarizeBatchQuotes(
            quotedItems: [
                (quotedPrice: 10, expectedPrice: 10),
                (quotedPrice: 10, expectedPrice: 10),
                (quotedPrice: 10, expectedPrice: 10),
            ],
            lindenBalance: 15
        )
        XCTAssertEqual(unaffordable.totalQuotedPrice, 30)
        XCTAssertEqual(unaffordable.balanceShortfall, 15)
        XCTAssertFalse(unaffordable.canProceedWithBalance)
        XCTAssertTrue(unaffordable.shortfallMessage?.contains("L$15") == true)

        // Free batch matching estimate -> no confirmation required.
        let freeBatch = AssetUploadQueueState.summarizeBatchQuotes(
            quotedItems: [
                (quotedPrice: 0, expectedPrice: 0),
                (quotedPrice: 0, expectedPrice: 0),
            ],
            lindenBalance: 0
        )
        XCTAssertFalse(freeBatch.requiresConfirmation)
        XCTAssertTrue(freeBatch.canProceedWithBalance)

        // Free quote that differs from expected cost -> still requires confirmation.
        let unexpectedFree = AssetUploadQueueState.summarizeBatchQuotes(
            quotedItems: [(quotedPrice: 0, expectedPrice: 10)],
            lindenBalance: 0
        )
        XCTAssertTrue(unexpectedFree.requiresConfirmation)
        XCTAssertTrue(unexpectedFree.canProceedWithBalance)
    }

    // MARK: - Upload Gating, BOM Detection & Batch Fee Confirmation

    func testIsBvhDataDetectsFileExtensionAndUtf8BomHeader() {
        let bvhBytes = makeSampleBvh(frameCount: 2, frameTime: 0.25)
        XCTAssertTrue(BvhAnimationEncoder.isBvhData(bvhBytes))
        XCTAssertTrue(BvhAnimationEncoder.isBvhData(Data(), fileName: "dance.BVH"))

        var bomBytes = Data([0xEF, 0xBB, 0xBF])
        bomBytes.append(bvhBytes)
        XCTAssertTrue(BvhAnimationEncoder.isBvhData(bomBytes))
        XCTAssertFalse(BvhAnimationEncoder.isBvhData(makeValidPreEncodedAnim(), fileName: "idle.anim"))
    }

    func testRejectsOver60SecondBvhAndBlocksGridUpload() {
        let tooLongBvh = Data("""
        HIERARCHY
        ROOT hip
        {
            OFFSET 0.0 0.0 0.0
            CHANNELS 3 Zrotation Xrotation Yrotation
        }
        MOTION
        Frames: 1810
        Frame Time: 0.0333333
        """.utf8)

        XCTAssertThrowsError(try BvhAnimationEncoder.encode(tooLongBvh)) { error in
            guard case BvhAnimationEncoderError.durationTooLong = error else {
                XCTFail("Expected durationTooLong, got \(error)")
                return
            }
        }

        let validationMsg = BvhAnimationEncoder.validateBvhForUpload(tooLongBvh)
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

    func testRejectsInvalidPriorityWhenEncodingBvh() {
        let validBvh = makeSampleBvh(frameCount: 2, frameTime: 0.25)
        XCTAssertThrowsError(
            try BvhAnimationEncoder.encode(
                validBvh,
                options: BvhAnimationOptions(priority: 7)
            )
        ) { error in
            XCTAssertEqual(error as? BvhAnimationEncoderError, .invalidPriority(7))
        }
    }

    func testValidBvhClearsUnsupportedMessageAndEnablesGridUpload() throws {
        let bvhBytes = makeSampleBvh(frameCount: 3, frameTime: 0.5)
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

    // MARK: - Mesh Quoted Fee Policy & Quote Invalidation

    func testMeshUploadFeePolicyRequiresServerQuoteAndInvalidatesOnConfigChange() throws {
        XCTAssertEqual(UploadAssetKind.mesh.uploadFeePolicy, .quotedByServer)
        XCTAssertTrue(UploadAssetKind.mesh.requiresServerFeeQuote)
        XCTAssertEqual(UploadAssetKind.mesh.expectedUploadCostLinden, 0)
        XCTAssertEqual(AssetUploadLogic.wireDescriptor(for: .mesh).expectedUploadCost, 0)

        let simpleDae = Data("""
        <COLLADA version="1.4.1">
          <library_geometries>
            <geometry id="g1" name="Crate">
              <mesh>
                <source id="p">
                  <float_array id="pa" count="9">0 0 0 1 0 0 0 1 0</float_array>
                  <technique_common><accessor source="#pa" count="3" stride="3"/></technique_common>
                </source>
                <vertices id="v"><input semantic="POSITION" source="#p"/></vertices>
                <triangles count="1"><input semantic="VERTEX" source="#v" offset="0"/><p>0 1 2</p></triangles>
              </mesh>
            </geometry>
          </library_geometries>
        </COLLADA>
        """.utf8)
        let inspection = try AssetUploadLogic.convertColladaToGltfAndPrepareMesh(
            daeBytes: simpleDae,
            fileName: "crate.dae"
        )

        var queue = AssetUploadQueueState()
        let ids = queue.enqueue(files: [(simpleDae, "crate.dae")], fallbackKind: .mesh)
        let id = try XCTUnwrap(ids.first)
        queue.updateInspection(id: id, inspection: .mesh(inspection), meshStage: .gltfReady, validationError: nil)

        // Before server quote: mesh item is ready for quoting, but primary upload button is gated.
        XCTAssertTrue(queue.hasReadyItems)
        XCTAssertEqual(queue.meshItemsNeedingQuote.count, 1)
        XCTAssertFalse(queue.canSubmitPrimaryUpload)

        // After server returns a live quote with Land Impact weights: primary upload unlocks.
        let quote = NewFileAgentInventoryQuote(
            uploaderURL: URL(string: "https://sim.secondlife.com/cap/mesh-uploader")!,
            uploadPrice: 17,
            targetFolderId: UUID(),
            assetType: "mesh",
            inventoryType: "mesh",
            expectedUploadCost: 0,
            landImpactWeights: MeshLandImpactWeights(downloadWeight: 3.2, physicsWeight: 1.4, serverWeight: 0.5)
        )
        queue.markQuoted(id: id, uploadPrice: quote.uploadPrice, quote: quote)
        XCTAssertTrue(queue.meshItemsNeedingQuote.isEmpty)
        XCTAssertTrue(queue.canSubmitPrimaryUpload)
        XCTAssertEqual(queue.estimatedTotalCostLinden, 17)

        // Changing physics mode to Bounding Box Hull re-encodes LLMesh and invalidates the cached quote!
        var updatedConfig = inspection.configuration
        updatedConfig.physicsMode = .boundingBoxHull
        try queue.updateMeshConfiguration(id: id, configuration: updatedConfig)
        XCTAssertFalse(queue.canSubmitPrimaryUpload)
        XCTAssertEqual(queue.meshItemsNeedingQuote.count, 1)
        XCTAssertNil(queue.item(for: id)?.meshQuote)
        if case let .mesh(rebuilt) = queue.item(for: id)?.inspection {
            XCTAssertNotNil(rebuilt.blockSizes.physicsConvex)
            XCTAssertGreaterThan(rebuilt.blockSizes.physicsConvex ?? 0, 0)
        } else {
            XCTFail("Expected rebuilt mesh inspection")
        }
    }

    // Session 1929: bulk-upload bounded parallelism.
    func testBulkUploadConcurrency1929() {
        typealias Policy = BulkUploadConcurrencyPolicy
        XCTAssertEqual(Policy.concurrency(forTier: .constrained), 2)
        XCTAssertEqual(Policy.concurrency(forTier: .standard), 4)
        XCTAssertEqual(Policy.concurrency(forTier: .highEnd), 4)
        XCTAssertEqual(Policy.permits(requested: 0), 1)
        XCTAssertEqual(Policy.permits(requested: -3), 1)
        XCTAssertEqual(Policy.permits(requested: 4), 4)
        XCTAssertEqual(
            Policy.initiallyAdmittedIndices(itemCount: 9, permits: 4),
            [0, 1, 2, 3])
        XCTAssertEqual(
            Policy.initiallyAdmittedIndices(itemCount: 2, permits: 4),
            [0, 1])
        XCTAssertEqual(
            Policy.initiallyAdmittedIndices(itemCount: 0, permits: 4),
            [])
        XCTAssertEqual(
            Policy.nextIndexToAdmit(itemCount: 9, admittedCount: 4), 4)
        XCTAssertNil(
            Policy.nextIndexToAdmit(itemCount: 9, admittedCount: 9))
    }

    func testBulkUploadOrderedOutcomesAndFolderSync1929() {
        typealias Policy = BulkUploadConcurrencyPolicy
        // Completion order 2,0,1 still reports input order.
        let ordered = Policy.orderedOutcomes(
            itemCount: 4,
            succeededByIndex: [2: 30, 0: 10],
            failedByIndex: [1: (id: 20, message: "boom")])
        XCTAssertEqual(ordered.succeeded, [10, 30])
        XCTAssertEqual(ordered.failed.map(\.id), [20])
        XCTAssertEqual(ordered.failed.first?.message, "boom")
        let folderA = UUID()
        let folderB = UUID()
        let nullUUID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000")!
        XCTAssertEqual(
            Policy.foldersToSync(
                touchedFolderIds: [folderA, nullUUID, folderB, folderA]),
            [folderA, folderB])
        XCTAssertEqual(
            Policy.foldersToSync(touchedFolderIds: [nullUUID]), [])
        XCTAssertEqual(Policy.foldersToSync(touchedFolderIds: []), [])
    }
}
