// PoserAnimEncoderAndSellLandTests.swift — Unit tests for pure-Swift SL binary
// `.anim` v1.0 live poser encoding, `CameraDirectorStore` publish lifecycle,
// `ParcelAdminAction.sellLand` authorization, `ParcelSaleDraftPolicy`, and
// `TeleportStore` sell-land gating.

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class PoserAnimEncoderAndSellLandTests: XCTestCase {
    private let selfId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let otherId = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
    private let groupId = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
    private let buyerId = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
    private let zeroId = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    // MARK: - `.anim` v1.0 Binary Encoder

    func testAnimEncoderRoundTripAndBinaryHeaderLayout() throws {
        var overrides = PoseRiggedUnifyPolicy.SelfPoserOverrides()
        let headQuat = PoserEulerAngles(pitchDegrees: -10, yawDegrees: 20, rollDegrees: 5).toPoserQuat()
        let chestQuat = PoserEulerAngles(pitchDegrees: 6, yawDegrees: -12, rollDegrees: 2).toPoserQuat()
        let shoulderQuat = PoserEulerAngles(pitchDegrees: -45, yawDegrees: 15, rollDegrees: 30).toPoserQuat()
        _ = overrides.set(
            [
                "mShoulderRight": shoulderQuat,
                "mHead": headQuat,
                "mChest": chestQuat,
            ],
            trackedAvatarIds: []
        )

        let options = PoserAnimOptions(
            priority: 5,
            duration: 2.5,
            loop: true,
            loopIn: 0.25,
            loopOut: 2.0,
            easeIn: 0.4,
            easeOut: 0.5,
            handPose: 2,
            emoteName: "smile"
        )
        let data = try PoserAnimEncoder.encode(overrides: overrides, options: options)

        // Verify raw little-endian header bytes directly.
        XCTAssertGreaterThan(data.count, 40)
        let version = UInt16(data[0]) | (UInt16(data[1]) << 8)
        let subVersion = UInt16(data[2]) | (UInt16(data[3]) << 8)
        let rawPriority = UInt32(data[4])
            | (UInt32(data[5]) << 8)
            | (UInt32(data[6]) << 16)
            | (UInt32(data[7]) << 24)
        let rawDuration = UInt32(data[8])
            | (UInt32(data[9]) << 8)
            | (UInt32(data[10]) << 16)
            | (UInt32(data[11]) << 24)
        XCTAssertEqual(version, 1)
        XCTAssertEqual(subVersion, 0)
        XCTAssertEqual(Int32(bitPattern: rawPriority), 5)
        XCTAssertEqual(Float(bitPattern: rawDuration), 2.5, accuracy: 0.0001)

        // Round-trip decode verifies deterministic joint ordering and all header fields.
        let decoded = try PoserAnimEncoder.decode(data)
        XCTAssertEqual(decoded.version, 1)
        XCTAssertEqual(decoded.subVersion, 0)
        XCTAssertEqual(decoded.basePriority, 5)
        XCTAssertEqual(decoded.duration, 2.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.emoteName, "smile")
        XCTAssertEqual(decoded.loopIn, 0.25, accuracy: 0.0001)
        XCTAssertEqual(decoded.loopOut, 2.0, accuracy: 0.0001)
        XCTAssertTrue(decoded.loop)
        XCTAssertEqual(decoded.easeIn, 0.4, accuracy: 0.0001)
        XCTAssertEqual(decoded.easeOut, 0.5, accuracy: 0.0001)
        XCTAssertEqual(decoded.handPose, 2)
        XCTAssertEqual(decoded.constraintCount, 0)
        XCTAssertEqual(decoded.joints.map(\.jointName), ["mChest", "mHead", "mShoulderRight"])

        for joint in decoded.joints {
            XCTAssertEqual(joint.priority, 5)
            XCTAssertEqual(joint.positionKeyCount, 0)
            XCTAssertEqual(joint.rotationKeys.count, 1)
            XCTAssertEqual(joint.rotationKeys[0].time, 0)
        }

        // Verify compatibility with AssetUploadLogic's pre-flight animation inspector.
        let inspection = AssetUploadLogic.inspectAnimation(bytes: data, fileName: "LivePose.anim")
        XCTAssertEqual(inspection.formatLabel, "Second Life Binary (.anim v1.0)")
        XCTAssertEqual(inspection.priority, 5)
        XCTAssertEqual(inspection.durationSec ?? -1, 2.5, accuracy: 0.001)
        XCTAssertNil(inspection.warning)
    }

    func testAnimEncoderQuaternionQuantizationAndNegativeWCanonicalization() {
        XCTAssertEqual(PoserAnimEncoder.quantizeUnitComponent(-1.0), 0)
        XCTAssertEqual(PoserAnimEncoder.quantizeUnitComponent(1.0), 65535)
        XCTAssertEqual(
            PoserAnimEncoder.dequantizeUnitComponent(PoserAnimEncoder.quantizeUnitComponent(0.0)),
            0.0,
            accuracy: 0.0001
        )

        // Non-unit quaternion and its negated hemisphere (-w) must quantize identically.
        let positiveW = PoserQuat(x: 0.2, y: -0.4, z: 0.3, w: 0.8)
        let negativeW = PoserQuat(x: -0.4, y: 0.8, z: -0.6, w: -1.6)
        let qPos = PoserAnimEncoder.quantizeQuaternion(positiveW)
        let qNeg = PoserAnimEncoder.quantizeQuaternion(negativeW)
        XCTAssertEqual(qPos.x, qNeg.x)
        XCTAssertEqual(qPos.y, qNeg.y)
        XCTAssertEqual(qPos.z, qNeg.z)

        let reconstructed = PoserAnimEncoder.dequantizeQuaternion(x: qPos.x, y: qPos.y, z: qPos.z)
        let len = sqrt(0.2 * 0.2 + 0.4 * 0.4 + 0.3 * 0.3 + 0.8 * 0.8)
        XCTAssertEqual(Double(reconstructed.x), 0.2 / len, accuracy: 0.001)
        XCTAssertEqual(Double(reconstructed.y), -0.4 / len, accuracy: 0.001)
        XCTAssertEqual(Double(reconstructed.z), 0.3 / len, accuracy: 0.001)
        XCTAssertEqual(Double(reconstructed.w), 0.8 / len, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(reconstructed.w, 0.0)
    }

    func testAnimEncoderValidationErrorsAndTruncatedDecode() {
        XCTAssertThrowsError(try PoserAnimEncoder.encode(rotations: [:])) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .emptyPose)
        }
        XCTAssertThrowsError(try PoserAnimEncoder.encode(rotations: ["   ": .identity])) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .emptyPose)
        }
        XCTAssertThrowsError(
            try PoserAnimEncoder.encode(
                rotations: ["mHead": .identity],
                options: PoserAnimOptions(priority: -1)
            )
        ) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .invalidPriority)
        }
        XCTAssertThrowsError(
            try PoserAnimEncoder.encode(
                rotations: ["mHead": .identity],
                options: PoserAnimOptions(priority: 7)
            )
        ) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .invalidPriority)
        }
        XCTAssertThrowsError(
            try PoserAnimEncoder.encode(
                rotations: ["mHead": .identity],
                options: PoserAnimOptions(duration: 0.01)
            )
        ) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .invalidDuration)
        }
        XCTAssertThrowsError(
            try PoserAnimEncoder.encode(
                rotations: ["mHead": .identity],
                options: PoserAnimOptions(duration: 61.0)
            )
        ) { error in
            XCTAssertEqual(error as? PoserAnimEncoderError, .invalidDuration)
        }
        XCTAssertThrowsError(try PoserAnimEncoder.decode(Data([1, 0]))) { error in
            guard case .invalidData = error as? PoserAnimEncoderError else {
                return XCTFail("Expected invalidData error, got \(error)")
            }
        }
        XCTAssertThrowsError(try PoserAnimEncoder.decode(Data([2, 0, 0, 0]))) { error in
            guard case .invalidData = error as? PoserAnimEncoderError else {
                return XCTFail("Expected invalidData error, got \(error)")
            }
        }
    }

    func testAnimEncoderPositionQuantizationAndBentoMixedRoundTrip() throws {
        XCTAssertEqual(PoserAnimEncoder.quantizePositionComponent(-5.0), 0)
        XCTAssertEqual(PoserAnimEncoder.quantizePositionComponent(5.0), 65535)
        XCTAssertEqual(
            PoserAnimEncoder.dequantizePositionComponent(PoserAnimEncoder.quantizePositionComponent(0.0)),
            0.0,
            accuracy: 0.0005
        )
        XCTAssertEqual(
            PoserAnimEncoder.dequantizePositionComponent(PoserAnimEncoder.quantizePositionComponent(0.012)),
            0.012,
            accuracy: 0.0005
        )
        XCTAssertEqual(
            PoserAnimEncoder.dequantizePositionComponent(PoserAnimEncoder.quantizePositionComponent(-0.007)),
            -0.007,
            accuracy: 0.0005
        )

        // Position-only Bento facial track (zero rotation keys, one position key)
        let posOnlyBytes = try PoserAnimEncoder.encode(
            rotations: [:],
            positions: [
                "mFaceCheekLowerLeft": PoserPositionOffset(x: 0.006, y: 0.007, z: -0.002),
            ]
        )
        let decodedPosOnly = try PoserAnimEncoder.decode(posOnlyBytes)
        XCTAssertEqual(decodedPosOnly.joints.count, 1)
        let cheekTrack = decodedPosOnly.joints[0]
        XCTAssertEqual(cheekTrack.jointName, "mFaceCheekLowerLeft")
        XCTAssertTrue(cheekTrack.rotationKeys.isEmpty)
        XCTAssertEqual(cheekTrack.positionKeyCount, 1)
        XCTAssertEqual(cheekTrack.positionKeys.count, 1)
        let decodedCheekPos = PoserAnimEncoder.dequantizePosition(
            x: cheekTrack.positionKeys[0].x,
            y: cheekTrack.positionKeys[0].y,
            z: cheekTrack.positionKeys[0].z
        )
        XCTAssertEqual(decodedCheekPos.x, 0.006, accuracy: 0.0005)
        XCTAssertEqual(decodedCheekPos.y, 0.007, accuracy: 0.0005)
        XCTAssertEqual(decodedCheekPos.z, -0.002, accuracy: 0.0005)

        // Mixed rotation + position Bento tracks via SelfPoserOverrides
        var overrides = PoseRiggedUnifyPolicy.SelfPoserOverrides()
        let jawQuat = PoserEulerAngles(pitchDegrees: 18, yawDegrees: -4, rollDegrees: 0).toPoserQuat()
        let lipQuat = PoserEulerAngles(pitchDegrees: -6, yawDegrees: -8, rollDegrees: 9).toPoserQuat()
        _ = overrides.set(
            rotations: [
                "mFaceJaw": jawQuat,
                "mFaceLipCornerLeft": lipQuat,
                "mHead": PoserEulerAngles(pitchDegrees: -5, yawDegrees: 10, rollDegrees: 0).toPoserQuat(),
            ],
            positions: [
                "mFaceJaw": PoserPositionOffset(x: 0.004, y: -0.002, z: -0.003),
                "mFaceLipCornerLeft": PoserPositionOffset(x: -0.004, y: 0.006, z: 0.007),
                "mFaceNoseLeft": PoserPositionOffset(x: 0.0, y: 0.002, z: 0.005),
            ],
            trackedAvatarIds: []
        )

        let mixedBytes = try PoserAnimEncoder.encode(overrides: overrides)
        let decodedMixed = try PoserAnimEncoder.decode(mixedBytes)
        XCTAssertEqual(
            decodedMixed.joints.map(\.jointName),
            ["mFaceJaw", "mFaceLipCornerLeft", "mFaceNoseLeft", "mHead"]
        )

        let byName = Dictionary(uniqueKeysWithValues: decodedMixed.joints.map { ($0.jointName, $0) })
        XCTAssertEqual(byName["mFaceJaw"]?.rotationKeys.count, 1)
        XCTAssertEqual(byName["mFaceJaw"]?.positionKeys.count, 1)
        XCTAssertEqual(byName["mFaceLipCornerLeft"]?.rotationKeys.count, 1)
        XCTAssertEqual(byName["mFaceLipCornerLeft"]?.positionKeys.count, 1)
        XCTAssertEqual(byName["mFaceNoseLeft"]?.rotationKeys.count, 0)
        XCTAssertEqual(byName["mFaceNoseLeft"]?.positionKeys.count, 1)
        XCTAssertEqual(byName["mHead"]?.rotationKeys.count, 1)
        XCTAssertEqual(byName["mHead"]?.positionKeys.count, 0)

        let inspection = AssetUploadLogic.inspectAnimation(bytes: mixedBytes, fileName: "BentoFace.anim")
        XCTAssertEqual(inspection.formatLabel, "Second Life Binary (.anim v1.0)")
        XCTAssertNil(inspection.warning)
    }

    // MARK: - CameraDirectorStore Live Poser State

    @MainActor
    func testCameraDirectorStoreLivePoserPublishLifecycleAndLogoutReset() throws {
        let store = CameraDirectorStore()
        XCTAssertTrue(store.supportsLiveAvatarPoser)
        XCTAssertEqual(store.livePoserPublishPhase, .idle)
        XCTAssertNil(store.activePublishedPoseAssetId)

        _ = store.applySelfPoserPreset(.wave)
        XCTAssertTrue(store.hasActiveSelfPoserOverrides)

        let payload = try store.encodeCurrentSelfPoserAnim(
            options: PoserAnimOptions(priority: 4, duration: 1.0, loop: true)
        )
        let decoded = try PoserAnimEncoder.decode(payload)
        XCTAssertEqual(decoded.joints.count, SelfPoserPreset.wave.boneAngles.count)

        store.beginLivePoseQuote()
        XCTAssertEqual(store.livePoserPublishPhase, .quoting)
        XCTAssertTrue(store.livePoserPublishPhase.isBusy)

        let quote = NewFileAgentInventoryQuote(
            uploaderURL: URL(string: "https://sim.example.com/upload/pose")!,
            uploadPrice: 10,
            targetFolderId: UUID(),
            assetType: "animatn",
            inventoryType: "animatn",
            expectedUploadCost: 10
        )
        store.stageLivePoseQuote(quote, payload: payload, poseName: "Wave Pose")
        XCTAssertEqual(store.pendingLivePoseQuote, quote)
        XCTAssertEqual(store.pendingLivePosePayload, payload)
        XCTAssertEqual(store.pendingLivePoseName, "Wave Pose")
        XCTAssertEqual(
            store.livePoserPublishPhase,
            .awaitingConfirmation(quote: quote, poseName: "Wave Pose", payloadByteCount: payload.count)
        )
        XCTAssertFalse(store.livePoserPublishPhase.isBusy)

        store.cancelPendingLivePoseQuote()
        XCTAssertNil(store.pendingLivePoseQuote)
        XCTAssertNil(store.pendingLivePosePayload)
        XCTAssertNil(store.pendingLivePoseName)
        XCTAssertEqual(store.livePoserPublishPhase, .idle)

        store.stageLivePoseQuote(quote, payload: payload, poseName: "Wave Pose")
        store.beginLivePoseUpload()
        XCTAssertEqual(store.livePoserPublishPhase, .uploading)
        XCTAssertTrue(store.livePoserPublishPhase.isBusy)

        let assetId = UUID()
        store.markLivePosePublished(assetId: assetId, poseName: "Wave Pose")
        XCTAssertEqual(store.activePublishedPoseAssetId, assetId)
        XCTAssertEqual(store.activePublishedPoseName, "Wave Pose")
        XCTAssertNil(store.pendingLivePoseQuote)
        XCTAssertEqual(store.livePoserPublishPhase, .published(assetId: assetId, poseName: "Wave Pose"))

        store.clearActivePublishedPose()
        XCTAssertNil(store.activePublishedPoseAssetId)
        XCTAssertNil(store.activePublishedPoseName)
        XCTAssertEqual(store.livePoserPublishPhase, .idle)

        store.markLivePosePublished(assetId: assetId, poseName: "Wave Pose")
        store.resetForLogout()
        XCTAssertNil(store.activePublishedPoseAssetId)
        XCTAssertNil(store.activePublishedPoseName)
        XCTAssertNil(store.pendingLivePoseQuote)
        XCTAssertEqual(store.livePoserPublishPhase, .idle)
        XCTAssertFalse(store.hasActiveSelfPoserOverrides)
    }

    // MARK: - ParcelAdminAction.sellLand Authorization

    func testParcelAdminActionSellLandAuthorizationMatrix() {
        XCTAssertEqual(ParcelAdminAction.sellLand.requiredPowers, .landSetSaleInfo)
        XCTAssertEqual(ParcelGroupPowers.landSetSaleInfo.rawValue, 1 << 14)
        XCTAssertFalse(ParcelAdminAction.sellLand.isLandSetting)

        let ownedParcel = ParcelAdminParcel(localId: 10, ownerId: selfId)
        let otherParcel = ParcelAdminParcel(localId: 11, ownerId: otherId)
        let groupOwnedParcel = ParcelAdminParcel(
            localId: 12,
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true
        )
        let groupSetOnlyParcel = ParcelAdminParcel(
            localId: 13,
            ownerId: otherId,
            groupId: groupId,
            isGroupOwned: false
        )

        // Direct owner, estate owner, and godlike are authorized.
        XCTAssertTrue(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: ownedParcel,
                selfId: selfId,
                groups: []
            )
        )
        XCTAssertTrue(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                estateOwnerId: selfId
            )
        )
        XCTAssertTrue(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: otherParcel,
                selfId: selfId,
                groups: [],
                isGodlike: true
            )
        )

        // Visitors, nil/zero selfId, and unowned parcels are denied.
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: otherParcel,
                selfId: selfId,
                groups: []
            )
        )
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: ownedParcel,
                selfId: nil,
                groups: []
            )
        )
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: ownedParcel,
                selfId: zeroId,
                groups: []
            )
        )

        // Group officer holding ONLY landSetSaleInfo (outside manageParcelMask) is authorized
        // on a group-owned parcel, while landAdmin / landChangeIdentity alone do not grant sellLand.
        let saleOfficer = ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landSetSaleInfo.rawValue
        )
        let adminOfficer = ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landAdmin.rawValue
        )
        let identityOfficer = ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landChangeIdentity.rawValue
        )
        let fullOfficer = ParcelAdminGroup(
            id: groupId,
            powers: (ParcelGroupPowers.manageParcelMask.union(.landSetSaleInfo)).rawValue
        )

        XCTAssertTrue(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: groupOwnedParcel,
                selfId: selfId,
                groups: [saleOfficer]
            )
        )
        XCTAssertTrue(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: groupOwnedParcel,
                selfId: selfId,
                groups: [fullOfficer]
            )
        )
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: groupOwnedParcel,
                selfId: selfId,
                groups: [adminOfficer]
            )
        )
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: groupOwnedParcel,
                selfId: selfId,
                groups: [identityOfficer]
            )
        )
        // Group-set (non-group-owned) parcels do not authorize group officers to sell.
        XCTAssertFalse(
            ParcelAdminGatingPolicy.canPerform(
                .sellLand,
                parcel: groupSetOnlyParcel,
                selfId: selfId,
                groups: [saleOfficer]
            )
        )
    }

    // MARK: - ParcelSaleDraftPolicy

    func testParcelSaleDraftPolicyValidationAndFlagPreservation() {
        XCTAssertEqual(ParcelSaleDraftPolicy.parseSalePrice("0"), .success(0))
        XCTAssertEqual(ParcelSaleDraftPolicy.parseSalePrice(" 2500 "), .success(2500))
        XCTAssertEqual(ParcelSaleDraftPolicy.parseSalePrice("-1"), .failure(.negativePrice))
        XCTAssertEqual(ParcelSaleDraftPolicy.parseSalePrice(""), .failure(.invalidPriceText))
        XCTAssertEqual(ParcelSaleDraftPolicy.parseSalePrice("abc"), .failure(.invalidPriceText))

        XCTAssertEqual(ParcelSaleDraftPolicy.parseAuthorizedBuyerInput(""), .success(nil))
        XCTAssertEqual(ParcelSaleDraftPolicy.parseAuthorizedBuyerInput("   "), .success(nil))
        XCTAssertEqual(
            ParcelSaleDraftPolicy.parseAuthorizedBuyerInput(zeroId.uuidString),
            .success(nil)
        )
        XCTAssertEqual(
            ParcelSaleDraftPolicy.parseAuthorizedBuyerInput(buyerId.uuidString),
            .success(buyerId)
        )
        XCTAssertEqual(
            ParcelSaleDraftPolicy.parseAuthorizedBuyerInput("not-a-uuid"),
            .failure(.invalidAuthorizedBuyerUuid)
        )

        let baseFlags: UInt32 = ParcelFlags.allowFly | ParcelFlags.allowOtherScripts
        let parcel = ParcelSnapshot(
            localId: 42,
            name: "Meadow Lot",
            descriptionText: "Quiet parcel",
            ownerId: selfId,
            flags: baseFlags,
            musicUrl: "https://stream.example.com/music",
            mediaUrl: "https://media.example.com/page"
        )

        // Listing with objects and specific buyer sets both sale bits and preserves base flags.
        let listResult = ParcelSaleDraftPolicy.makeSaleDraft(
            parcel: parcel,
            isForSale: true,
            salePrice: 3500,
            includeObjects: true,
            authorizedBuyerId: buyerId
        )
        guard case .success(let listDraft) = listResult else {
            return XCTFail("Expected valid sale draft")
        }
        XCTAssertEqual(listDraft.name, "Meadow Lot")
        XCTAssertEqual(listDraft.descriptionText, "Quiet parcel")
        XCTAssertEqual(listDraft.musicUrl, "https://stream.example.com/music")
        XCTAssertEqual(listDraft.mediaUrl, "https://media.example.com/page")
        XCTAssertEqual(listDraft.salePrice, 3500)
        XCTAssertEqual(listDraft.authorizedBuyerId, buyerId)
        XCTAssertTrue(listDraft.updatesSaleInfo)
        XCTAssertEqual(listDraft.flags & baseFlags, baseFlags)
        XCTAssertNotEqual(listDraft.flags & ParcelSaleFlags.forSale, 0)
        XCTAssertNotEqual(listDraft.flags & ParcelSaleFlags.forSaleObjects, 0)

        // Listing without objects and with zero UUID clears PF_FOR_SALE_OBJECTS and normalizes buyer to nil.
        let listedParcel = ParcelSnapshot(
            localId: 42,
            name: "Meadow Lot",
            ownerId: selfId,
            flags: listDraft.flags,
            salePrice: 3500,
            authorizedBuyerId: buyerId,
            saleIncludesObjects: true
        )
        let editResult = ParcelSaleDraftPolicy.makeSaleDraft(
            parcel: listedParcel,
            isForSale: true,
            salePrice: 1200,
            includeObjects: false,
            authorizedBuyerId: zeroId
        )
        guard case .success(let editDraft) = editResult else {
            return XCTFail("Expected valid edited sale draft")
        }
        XCTAssertEqual(editDraft.salePrice, 1200)
        XCTAssertNil(editDraft.authorizedBuyerId)
        XCTAssertNotEqual(editDraft.flags & ParcelSaleFlags.forSale, 0)
        XCTAssertEqual(editDraft.flags & ParcelSaleFlags.forSaleObjects, 0)
        XCTAssertEqual(editDraft.flags & baseFlags, baseFlags)

        // Negative price is rejected when listing for sale.
        XCTAssertEqual(
            ParcelSaleDraftPolicy.makeSaleDraft(
                parcel: parcel,
                isForSale: true,
                salePrice: -50,
                includeObjects: false,
                authorizedBuyerId: nil
            ),
            .failure(.negativePrice)
        )

        // Cancelling a sale clears both sale bits, sets salePrice = 0 and buyer = nil, and preserves base flags.
        let cancelResult = ParcelSaleDraftPolicy.makeSaleDraft(
            parcel: listedParcel,
            isForSale: false,
            salePrice: 3500,
            includeObjects: true,
            authorizedBuyerId: buyerId
        )
        guard case .success(let cancelDraft) = cancelResult else {
            return XCTFail("Expected valid cancel sale draft")
        }
        XCTAssertEqual(cancelDraft.salePrice, 0)
        XCTAssertNil(cancelDraft.authorizedBuyerId)
        XCTAssertTrue(cancelDraft.updatesSaleInfo)
        XCTAssertEqual(cancelDraft.flags & ParcelSaleFlags.forSale, 0)
        XCTAssertEqual(cancelDraft.flags & ParcelSaleFlags.forSaleObjects, 0)
        XCTAssertEqual(cancelDraft.flags & baseFlags, baseFlags)
    }

    // MARK: - TeleportStore Sell Land Gating & Capabilities

    @MainActor
    func testTeleportStoreSellLandGatingAndDispatch() async {
        XCTAssertFalse(LinkpointBaseCapabilities.none.sellParcel)
        XCTAssertTrue(LinkpointBaseCapabilities.allLive.sellParcel)
        let sellOnlyCaps = LinkpointBaseCapabilities(sellParcel: true)
        XCTAssertTrue(sellOnlyCaps.supportsAnyLandTransfer)
        XCTAssertTrue(sellOnlyCaps.supportsSlice2AnyParcelMutation)

        let store = TeleportStore()
        store.parcelSaveWaitTimeoutSeconds = 0.05
        store.parcelSaveWaitPollIntervalNs = 10_000_000
        store.bindSession(gridKey: "sl", name: "Group Officer")

        let baseFlags = (1 << 0) | (1 << 1)
        let groupParcel = ParcelSnapshot(
            localId: 77,
            name: "Group Harbor",
            descriptionText: "Harbor parcel",
            ownerId: groupId,
            groupId: groupId,
            isGroupOwned: true,
            flags: baseFlags,
            musicUrl: "",
            mediaUrl: "",
            revision: 1
        )
        store.applyParcelInfo(groupParcel)

        let saleOfficer = ParcelAdminGroup(
            id: groupId,
            powers: ParcelGroupPowers.landSetSaleInfo.rawValue
        )

        var dispatchedRequests: [ParcelPropertiesUpdateRequest] = []
        store.saveParcelPropertiesHandler = { req, _ in
            dispatchedRequests.append(req)
            return .sent
        }

        // 1. Older build without sellParcel (even if updateParcelProperties is true) must fail closed.
        store.applyParcelCapabilities(LinkpointBaseCapabilities(updateParcelProperties: true, sellParcel: false))
        let unsupportedOutcome = await store.updateParcelSale(
            isForSale: true,
            salePrice: 2500,
            includeObjects: true,
            authorizedBuyerId: buyerId,
            selfId: selfId,
            groups: [saleOfficer]
        )
        XCTAssertEqual(unsupportedOutcome, .notAuthorized)
        XCTAssertTrue(dispatchedRequests.isEmpty)
        XCTAssertTrue(store.parcelAdminStatusMessage?.contains("not supported") == true)

        // 2. Unauthorized visitor is blocked even when sellParcel capability is enabled.
        store.applyParcelCapabilities(sellOnlyCaps)
        let visitorOutcome = await store.updateParcelSale(
            isForSale: true,
            salePrice: 2500,
            includeObjects: false,
            authorizedBuyerId: nil,
            selfId: otherId,
            groups: []
        )
        XCTAssertEqual(visitorOutcome, .notAuthorized)
        XCTAssertTrue(dispatchedRequests.isEmpty)

        // 3. Authorized group officer with ONLY landSetSaleInfo dispatches sale update with .sellLand.
        store.saveParcelPropertiesHandler = { [weak store] req, _ in
            dispatchedRequests.append(req)
            // Simulate simulator echo bumping revision.
            store?.applyParcelInfo(
                ParcelSnapshot(
                    localId: 77,
                    name: "Group Harbor",
                    descriptionText: "Harbor parcel",
                    ownerId: self.groupId,
                    groupId: self.groupId,
                    isGroupOwned: true,
                    flags: req.flags,
                    musicUrl: "",
                    mediaUrl: "",
                    salePrice: req.salePrice,
                    revision: 2,
                    authorizedBuyerId: req.authorizedBuyerId,
                    saleIncludesObjects: ((req.flags ?? 0) & ParcelSaleFlags.forSaleObjects) != 0
                )
            )
            return .sent
        }

        let listedOutcome = await store.updateParcelSale(
            isForSale: true,
            salePrice: 2500,
            includeObjects: true,
            authorizedBuyerId: buyerId,
            selfId: selfId,
            groups: [saleOfficer]
        )
        XCTAssertEqual(listedOutcome, .confirmed)
        XCTAssertEqual(dispatchedRequests.count, 1)
        let listReq = dispatchedRequests[0]
        XCTAssertEqual(listReq.parcelLocalId, 77)
        XCTAssertEqual(listReq.requiredAction, .sellLand)
        XCTAssertTrue(listReq.updatesSaleInfo)
        XCTAssertEqual(listReq.salePrice, 2500)
        XCTAssertEqual(listReq.authorizedBuyerId, buyerId)
        XCTAssertNotEqual((listReq.flags ?? 0) & ParcelSaleFlags.forSale, 0)
        XCTAssertNotEqual((listReq.flags ?? 0) & ParcelSaleFlags.forSaleObjects, 0)
        XCTAssertEqual((listReq.flags ?? 0) & baseFlags, baseFlags)

        // 4. Cancelling the sale clears sale bits, price, and buyer while preserving base flags.
        store.saveParcelPropertiesHandler = { [weak store] req, _ in
            dispatchedRequests.append(req)
            store?.applyParcelInfo(
                ParcelSnapshot(
                    localId: 77,
                    name: "Group Harbor",
                    descriptionText: "Harbor parcel",
                    ownerId: self.groupId,
                    groupId: self.groupId,
                    isGroupOwned: true,
                    flags: req.flags,
                    musicUrl: "",
                    mediaUrl: "",
                    salePrice: req.salePrice,
                    revision: 3
                )
            )
            return .sent
        }

        let cancelOutcome = await store.updateParcelSale(
            isForSale: false,
            salePrice: 0,
            includeObjects: false,
            authorizedBuyerId: nil,
            selfId: selfId,
            groups: [saleOfficer]
        )
        XCTAssertEqual(cancelOutcome, .confirmed)
        XCTAssertEqual(dispatchedRequests.count, 2)
        let cancelReq = dispatchedRequests[1]
        XCTAssertEqual(cancelReq.requiredAction, .sellLand)
        XCTAssertTrue(cancelReq.updatesSaleInfo)
        XCTAssertEqual(cancelReq.salePrice, 0)
        XCTAssertNil(cancelReq.authorizedBuyerId)
        XCTAssertEqual((cancelReq.flags ?? 0) & ParcelSaleFlags.forSale, 0)
        XCTAssertEqual((cancelReq.flags ?? 0) & ParcelSaleFlags.forSaleObjects, 0)
        XCTAssertEqual((cancelReq.flags ?? 0) & baseFlags, baseFlags)
    }
}
