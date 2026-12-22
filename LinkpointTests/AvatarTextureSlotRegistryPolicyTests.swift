// XCTest goldens for AvatarTextureSlotRegistryPolicy.swift
// (mirror cycle 540, Android PR #329 texture slot registry /
// on-demand BoM baking). UNVERIFIED-ON-APPLE: no Xcode on this
// VM; goldens cross-checked by python replica.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AvatarTextureSlotRegistryPolicyTests: XCTestCase {
    private typealias P = AvatarTextureSlotRegistryPolicy
    private let real = UUID(
        uuidString: "11111111-2222-3333-4444-555555555555"
    )!

    func testRegistryCoversAll45IndicesWithoutCollisions() {
        XCTAssertEqual(P.wearableSlots.count, 34)
        XCTAssertEqual(P.bakedIndexToSlot.count, 11)
        XCTAssertEqual(P.allTextureIndices, Set(0 ... 44))
        XCTAssertEqual(
            Set(P.wearableSlots.map(\.teIndex)).count, 34
        )
        XCTAssertTrue(Set(P.wearableSlots.map(\.teIndex))
            .isDisjoint(with: P.bakedIndexToSlot))
    }

    func testBakedIndexToSlotWireOrder() {
        XCTAssertEqual(P.bakedIndexToSlot,
                       [8, 9, 10, 11, 19, 20, 40, 41, 42, 43, 44])
        XCTAssertEqual(BakedTextureChannel.allCases.map(\.teSlot),
                       P.bakedIndexToSlot)
        XCTAssertNil(P.bakedChannel(11))
        XCTAssertNil(P.bakedChannel(-1))
    }

    func testStaleEditorIndicesAreCorrected() {
        // Pre-#329 hand table: socks 13, jacket 14/15, gloves 16,
        // undershirt 17, underpants 18, tattoo 25/26/27,
        // alpha 28...32, universal 33...43. Registry truth:
        XCTAssertEqual(P.slots(kind: .socks).map(\.teIndex), [12])
        XCTAssertEqual(P.slots(kind: .jacket).map(\.teIndex), [13, 14])
        XCTAssertEqual(P.slots(kind: .gloves).map(\.teIndex), [15])
        XCTAssertEqual(P.slots(kind: .undershirt).map(\.teIndex), [16])
        XCTAssertEqual(P.slots(kind: .underpants).map(\.teIndex), [17])
        XCTAssertEqual(P.slots(kind: .tattoo).map(\.teIndex),
                       [26, 27, 28])
        XCTAssertEqual(P.slots(kind: .universal).map(\.teIndex),
                       Array(29 ... 39))
    }

    func testAlphaMaskIsPerSlot() {
        let masks = P.wearableSlots.filter(\.isAlphaMask)
        XCTAssertEqual(masks.map(\.teIndex), [23, 22, 21, 24, 25])
        XCTAssertTrue(masks.allSatisfy { $0.kind == .alpha })
        XCTAssertEqual(P.slots(kind: .alpha).count, 5)
    }

    func testEveryKindHasSlotsAndLabelsAreUnique() {
        for kind in TextureWearableKind.allCases {
            XCTAssertFalse(P.slots(kind: kind).isEmpty, "\(kind)")
        }
        XCTAssertEqual(Set(P.wearableSlots.map(\.label)).count, 34)
    }

    func testChannelTableBomOnlyAndBase() {
        XCTAssertEqual(BakedTextureChannel.allCases.count, 11)
        XCTAssertEqual(
            BakedTextureChannel.allCases.filter(\.isBomOnly)
                .map(\.rawValue), [6, 7, 8, 9, 10]
        )
        XCTAssertEqual(BakedTextureChannel.head.baseRGBA,
                       [224, 184, 152, 255])
        XCTAssertEqual(BakedTextureChannel.eyes.baseRGBA,
                       [120, 150, 180, 255])
        XCTAssertEqual(BakedTextureChannel.aux3.baseRGBA, [0, 0, 0, 0])
    }

    func testOrderedSlotsFollowContributorOrder() {
        // Hair kind contributes no head slot: its texture slot
        // bakes onto the hair channel, not head.
        XCTAssertEqual(BakedTextureChannel.head.orderedSlots
            .map(\.teIndex), [0, 26, 29, 23])
        XCTAssertEqual(BakedTextureChannel.upper.orderedSlots
            .map(\.teIndex), [5, 27, 30, 16, 15, 1, 13, 22])
        XCTAssertEqual(BakedTextureChannel.lower.orderedSlots
            .map(\.teIndex), [6, 28, 31, 17, 12, 7, 2, 14, 21])
        XCTAssertEqual(BakedTextureChannel.eyes.orderedSlots
            .map(\.teIndex), [3, 34, 24])
        XCTAssertEqual(BakedTextureChannel.skirt.orderedSlots
            .map(\.teIndex), [18, 32])
        XCTAssertEqual(BakedTextureChannel.hair.orderedSlots
            .map(\.teIndex), [4, 33, 25])
        XCTAssertEqual(BakedTextureChannel.leftArm.orderedSlots
            .map(\.teIndex), [35])
    }

    func testValidBakeTextureRejectsSentinels() {
        XCTAssertTrue(P.isValidBakeTexture(real))
        XCTAssertFalse(P.isValidBakeTexture(AvatarTextureSlots.nullId))
        XCTAssertFalse(P.isValidBakeTexture(
            AvatarTextureSlots.imgDefaultAvatar
        ))
        XCTAssertFalse(P.isValidBakeTexture(
            AvatarTextureSlots.imgInvisible
        ))
    }

    func testHasValidUniversalTexture() {
        XCTAssertTrue(P.hasValidUniversalTexture(
            channel: .aux1, universalTextures: [37: real]
        ))
        XCTAssertFalse(P.hasValidUniversalTexture(
            channel: .aux1, universalTextures: [:]
        ))
        XCTAssertFalse(P.hasValidUniversalTexture(
            channel: .aux1,
            universalTextures: [37: AvatarTextureSlots.imgInvisible]
        ))
        // A valid texture on another channel's slot does not count.
        XCTAssertFalse(P.hasValidUniversalTexture(
            channel: .aux1, universalTextures: [35: real]
        ))
        // Unknown indices are ignored.
        XCTAssertFalse(P.hasValidUniversalTexture(
            channel: .aux1, universalTextures: [99: real]
        ))
    }

    func testHasSkirtViaUniversal() {
        XCTAssertTrue(P.hasSkirt(skirtWearableWorn: true,
                                 universalTextures: [:]))
        XCTAssertTrue(P.hasSkirt(skirtWearableWorn: false,
                                 universalTextures: [32: real]))
        XCTAssertFalse(P.hasSkirt(skirtWearableWorn: false,
                                  universalTextures: [:]))
        XCTAssertFalse(P.hasSkirt(
            skirtWearableWorn: false,
            universalTextures: [32: AvatarTextureSlots.nullId]
        ))
    }

    func testBomOnlyBakeDecision() {
        XCTAssertEqual(P.bakeDecision(
            channel: .leftLeg, universalTextures: [:],
            collectedInputCount: 1
        ), .invisibleNoValidUniversal)
        XCTAssertEqual(P.bakeDecision(
            channel: .leftLeg, universalTextures: [36: real],
            collectedInputCount: 0
        ), .invisibleNoInputs)
        XCTAssertEqual(P.bakeDecision(
            channel: .leftLeg, universalTextures: [36: real],
            collectedInputCount: 1
        ), .bake)
        // Classic channels bake regardless.
        XCTAssertEqual(P.bakeDecision(
            channel: .head, universalTextures: [:],
            collectedInputCount: 0
        ), .bake)
    }

    func testUnresolvedFaceAndLifecycleGate() {
        XCTAssertEqual(P.unresolvedFaceTexture(
            channel: .aux2, hasSkirt: true
        ),
        AvatarTextureSlots.imgInvisible)
        XCTAssertEqual(P.unresolvedFaceTexture(
            channel: .skirt, hasSkirt: false
        ),
        AvatarTextureSlots.imgInvisible)
        XCTAssertNil(P.unresolvedFaceTexture(
            channel: .skirt, hasSkirt: true
        ))
        XCTAssertNil(P.unresolvedFaceTexture(
            channel: .upper, hasSkirt: false
        ))
        XCTAssertTrue(P.shouldDispatch(decision: .bake,
                                       sceneActive: true))
        XCTAssertFalse(P.shouldDispatch(decision: .bake,
                                        sceneActive: false))
        XCTAssertEqual(P.bakeHashVersionPrefix,
                       "linkpoint-legacy-bake-v3")
    }
}

final class LegacyBakeHashScopePolicyTests: XCTestCase {
    private let table: [TextureWearableKind: [Int]] = [
        .skin: [2, 0, 2],
        .shirt: [5],
        .hair: [9],
        .universal: [7, 0],
    ]

    func testPrefixIsV3() {
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.hashVersionPrefix,
            "linkpoint-legacy-bake-v3")
    }

    func testScopedIndicesDistinctSortedContributorsOnly() {
        // Head contributes skin/hair/tattoo/universal/alpha:
        // skin {2,0} + hair {9} + universal {7,0} -> 0,2,7,9.
        // Shirt (5) is not a head contributor, never included.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedWireIndices(
                channel: .head, wireIndicesByKind: table),
            [0, 2, 7, 9])
        // BoM-only channels consult universal alone.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedWireIndices(
                channel: .aux1, wireIndicesByKind: table),
            [0, 7])
    }

    func testScopedBytesFramingAndTruncation() {
        let params: [UInt8] = [10, 11, 12]
        // Head indices 0,2 in range; 7,9 truncated away.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedParamBytes(
                channel: .head, visualParams: params,
                wireIndicesByKind: table),
            [0, 0, 0, 0, 10, 0, 0, 0, 2, 12])
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedParamBytes(
                channel: .head, visualParams: [],
                wireIndicesByKind: table),
            [])
    }

    func testAffectedChannelsMatchAndroidContract() {
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(kind: .shirt),
            [.upper])
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(kind: .skin),
            [.head, .upper, .lower])
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(
                kind: .universal).count,
            11)
    }
}
