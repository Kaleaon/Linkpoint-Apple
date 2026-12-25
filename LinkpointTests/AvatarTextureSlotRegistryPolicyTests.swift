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

    func testRemainingOfficialTextureIndexValues1916() {
        // Android fc6406bf: pin every remaining official
        // ETextureIndex value beside the baked/fallback
        // ones, so two symbolic-only constants cannot swap
        // values unnoticed. iOS form: (teIndex, kind,
        // bakedIndex) triples via the registry lookup --
        // shoes/socks/jacket/gloves/undershirt/underpants,
        // alpha, tattoo, and universal (note universal
        // skirt/hair/eyes baked channels 4/5/3, not TE
        // order), plus NUM_INDICES and the official
        // EBakedTextureIndex raw values 0...10.
        let expected: [(Int, TextureWearableKind, Int)] = [
            (7, .shoes, 2), (12, .socks, 2),
            (13, .jacket, 1), (14, .jacket, 2),
            (15, .gloves, 1), (16, .undershirt, 1),
            (17, .underpants, 2),
            (21, .alpha, 2), (22, .alpha, 1),
            (23, .alpha, 0), (24, .alpha, 3),
            (25, .alpha, 5),
            (26, .tattoo, 0), (27, .tattoo, 1),
            (28, .tattoo, 2),
            (29, .universal, 0), (30, .universal, 1),
            (31, .universal, 2), (32, .universal, 4),
            (33, .universal, 5), (34, .universal, 3),
            (35, .universal, 6), (36, .universal, 7),
            (37, .universal, 8), (38, .universal, 9),
            (39, .universal, 10),
        ]
        for (teIndex, kind, bakedIndex) in expected {
            let slot = P.slot(teIndex: teIndex)
            XCTAssertEqual(slot?.kind, kind, "te \(teIndex)")
            XCTAssertEqual(
                slot?.bakedIndex, bakedIndex, "te \(teIndex)")
        }
        XCTAssertEqual(P.numTextureIndices, 45)
        XCTAssertEqual(
            BakedTextureChannel.allCases.map(\.rawValue),
            Array(0 ... 10))
        XCTAssertEqual(BakedTextureChannel.head.rawValue, 0)
        XCTAssertEqual(BakedTextureChannel.skirt.rawValue, 4)
        XCTAssertEqual(BakedTextureChannel.hair.rawValue, 5)
        XCTAssertEqual(BakedTextureChannel.aux3.rawValue, 10)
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

    func testWearableSlotRegistryInvariants1034() {
        // Android 67eb6dc7 registry invariants, iOS parameters:
        // 34 slots across exactly the 15 textured wearable kinds,
        // every baked layer in 0...10, non-blank unique labels
        // for the touch editor sheet, and exactly the five alpha
        // slots flagged as masks so baking never treats a tattoo,
        // universal, or fabric slot as a mask.
        XCTAssertEqual(TextureWearableKind.allCases.count, 15)
        XCTAssertEqual(
            Set(P.wearableSlots.map(\.kind)).count, 15
        )
        XCTAssertTrue(P.wearableSlots.allSatisfy {
            (0 ... 10).contains($0.bakedIndex)
        })
        XCTAssertTrue(P.wearableSlots.allSatisfy {
            !$0.label.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
        })
        XCTAssertEqual(
            Set(P.wearableSlots.filter(\.isAlphaMask)
                .map(\.teIndex)),
            [23, 22, 21, 24, 25]
        )
        XCTAssertTrue(P.wearableSlots.filter(\.isAlphaMask)
            .allSatisfy { $0.kind == .alpha })
        XCTAssertFalse(P.wearableSlots.filter {
            $0.kind == .tattoo || $0.kind == .universal
        }.contains(where: \.isAlphaMask))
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
            "linkpoint-legacy-bake-v3"
        )
    }

    func testScopedIndicesDistinctSortedContributorsOnly() {
        // Head contributes skin/tattoo/universal/alpha
        // (c903: hair excluded, Android HEAD): skin {2,0}
        // + universal {7,0} -> 0,2,7. Hair (9) and shirt
        // (5) are not head contributors, never included.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedWireIndices(
                channel: .head, wireIndicesByKind: table
            ),
            [0, 2, 7]
        )
        // BoM-only channels consult universal alone.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedWireIndices(
                channel: .aux1, wireIndicesByKind: table
            ),
            [0, 7]
        )
    }

    func testScopedBytesFramingAndTruncation() {
        let params: [UInt8] = [10, 11, 12]
        // Head indices 0,2 in range; 7,9 truncated away.
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedParamBytes(
                channel: .head, visualParams: params,
                wireIndicesByKind: table
            ),
            [0, 0, 0, 0, 10, 0, 0, 0, 2, 12]
        )
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.scopedParamBytes(
                channel: .head, visualParams: [],
                wireIndicesByKind: table
            ),
            []
        )
    }

    func testAffectedChannelsMatchAndroidContract() {
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(kind: .shirt),
            [.upper]
        )
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(kind: .skin),
            [.head, .upper, .lower]
        )
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.affectedChannels(
                kind: .universal
            ).count,
            11
        )
    }
}

final class LegacyBakeHashCallerTests: XCTestCase {
    private let table: [TextureWearableKind: [Int]] = [
        .skin: [0, 2], .hair: [9], .shirt: [5],
    ]
    private func id(_ suffix: String) -> UUID {
        UUID(uuidString:
            "11111111-2222-3333-4444-5555555555" + suffix)!
    }

    func testHairEditKeepsHeadHashButChangesHairHash() {
        // Android contract @06182b08: HEAD excludes HAIR.
        XCTAssertFalse(BakedTextureChannel.head
            .contributingKinds.contains(.hair))
        let skin = LegacyBakeWornWearable(
            itemId: id("01"), assetId: id("02")
        )
        let outfitA: [TextureWearableKind:
            [LegacyBakeWornWearable]] = [
            .skin: [skin],
            .hair: [LegacyBakeWornWearable(
                itemId: id("03"), assetId: id("04")
            )],
        ]
        var outfitB = outfitA
        outfitB[.hair] = [LegacyBakeWornWearable(
            itemId: id("03"), assetId: id("05")
        )]
        let params: [UInt8] = [10, 11, 12, 0, 0, 0, 0, 0, 0, 99]
        XCTAssertEqual(
            LegacyBakeHashScopePolicy.computeCacheHash(
                channel: .head, wearables: outfitA,
                visualParams: params,
                wireIndicesByKind: table
            ),
            LegacyBakeHashScopePolicy.computeCacheHash(
                channel: .head, wearables: outfitB,
                visualParams: params,
                wireIndicesByKind: table
            )
        )
        XCTAssertNotEqual(
            LegacyBakeHashScopePolicy.computeCacheHash(
                channel: .hair, wearables: outfitA,
                visualParams: params,
                wireIndicesByKind: table
            ),
            LegacyBakeHashScopePolicy.computeCacheHash(
                channel: .hair, wearables: outfitB,
                visualParams: params,
                wireIndicesByKind: table
            )
        )
    }

    func testNullAssetFallsBackToItemAndDeterministic() {
        let byItem: [TextureWearableKind:
            [LegacyBakeWornWearable]] = [
            .skin: [LegacyBakeWornWearable(itemId: id("01"))],
        ]
        let byAsset: [TextureWearableKind:
            [LegacyBakeWornWearable]] = [
            .skin: [LegacyBakeWornWearable(
                itemId: id("09"), assetId: id("01")
            )],
        ]
        let hash = LegacyBakeHashScopePolicy.computeCacheHash(
            channel: .head, wearables: byItem,
            visualParams: [], wireIndicesByKind: table
        )
        XCTAssertEqual(hash,
                       LegacyBakeHashScopePolicy.computeCacheHash(
                           channel: .head, wearables: byAsset,
                           visualParams: [], wireIndicesByKind: table
                       ))
        XCTAssertNotEqual(hash, AvatarTextureSlots.nullId)
        // Non-contributor shirt never enters head digest.
        var withShirt = byItem
        withShirt[.shirt] = [LegacyBakeWornWearable(
            itemId: id("07"), assetId: id("08")
        )]
        XCTAssertEqual(hash,
                       LegacyBakeHashScopePolicy.computeCacheHash(
                           channel: .head, wearables: withShirt,
                           visualParams: [], wireIndicesByKind: table
                       ))
    }

    func testComputeAllHashesWireOrderAndWireCodes() {
        XCTAssertEqual(TextureWearableKind.skin.wireCode, 1)
        XCTAssertEqual(TextureWearableKind.alpha.wireCode, 13)
        XCTAssertEqual(TextureWearableKind.tattoo.wireCode, 14)
        XCTAssertEqual(
            TextureWearableKind.universal.wireCode, 16
        )
        let all = LegacyBakeHashScopePolicy.computeAllHashes(
            wearables: [:], visualParams: [],
            wireIndicesByKind: [:]
        )
        XCTAssertEqual(all.map(\.bakeIndex),
                       Array(0 ... 10))
        XCTAssertEqual(Set(all.map(\.hash)).count, 11)
    }
}

// Mirror cycle 950 (iOS): BoM sentinel UUID pin, the
// Swift twin of Android BomSentinelUuidTest. Two iOS
// literals had drifted from the official IMG_USE_BAKED
// table (bomHead ...e7a83, bomLeftLeg ...89fd0), so
// head/left-leg BoM faces never resolved to their
// baked slot. All eleven pinned verbatim.
final class BomSentinelUuid950Tests: XCTestCase {
    func testBomSentinelsMatchOfficialImgUseBakedTable() {
        let expected: [(UUID, String)] = [
            (AvatarTextureSlots.bomHead,
             "5a9f4a74-30f2-821c-b88d-70499d3e7183"),
            (AvatarTextureSlots.bomUpper,
             "ae2de45c-d252-50b8-5c6e-19f39ce79317"),
            (AvatarTextureSlots.bomLower,
             "24daea5f-0539-cfcf-047f-fbc40b2786ba"),
            (AvatarTextureSlots.bomEyes,
             "52cc6bb6-2ee5-e632-d3ad-50197b1dcb8a"),
            (AvatarTextureSlots.bomSkirt,
             "43529ce8-7faa-ad92-165a-bc4078371687"),
            (AvatarTextureSlots.bomHair,
             "09aac1fb-6bce-0bee-7d44-caac6dbb6c63"),
            (AvatarTextureSlots.bomLeftArm,
             "ff62763f-d60a-9855-890b-0c96f8f8cd98"),
            (AvatarTextureSlots.bomLeftLeg,
             "8e915e25-31d1-cc95-ae08-d58a47488251"),
            (AvatarTextureSlots.bomAux1,
             "9742065b-19b5-297c-858a-29711d539043"),
            (AvatarTextureSlots.bomAux2,
             "03642e83-2bd1-4eb9-34b4-4c47ed586d2d"),
            (AvatarTextureSlots.bomAux3,
             "edd51b77-fc10-ce7a-4b3d-011dfc349e4f"),
        ]
        XCTAssertEqual(expected.count, 11)
        for (actual, uuid) in expected {
            XCTAssertEqual(actual, UUID(uuidString: uuid))
        }
        XCTAssertEqual(
            AvatarTextureSlots.bomUUIDToSlot.count, 11
        )
        XCTAssertEqual(
            AvatarTextureSlots.bomUUIDToSlot[
                AvatarTextureSlots.bomHead
            ],
            AvatarTextureSlots.headBaked
        )
        XCTAssertEqual(
            AvatarTextureSlots.bomUUIDToSlot[
                AvatarTextureSlots.bomLeftLeg
            ],
            AvatarTextureSlots.leftLegBaked
        )
    }

    // Session 1915 (Android dd00b7ab): baked-channel
    // tables pinned beside the c1034 registry
    // invariants. bakedIndexToSlot wire order was
    // already pinned; the gaps were channel labels,
    // the exact fallback table, and every BoM
    // sentinel resolving to its own slot (only head
    // and left-leg were spot-checked before).
    func testBakedChannelTables1915() {
        let channels = BakedTextureChannel.allCases
        XCTAssertEqual(channels.count, 11)
        XCTAssertEqual(
            channels.map(\.label),
            ["Head", "Upper Body", "Lower Body", "Eyes",
             "Skirt", "Hair", "Left Arm", "Left Leg",
             "Aux 1", "Aux 2", "Aux 3"])
        XCTAssertEqual(
            channels.map(\.shortLabel),
            ["Head", "Upper", "Lower", "Eyes", "Skirt",
             "Hair", "L. Arm", "L. Leg", "Aux 1",
             "Aux 2", "Aux 3"])
        XCTAssertEqual(
            Set(channels.map(\.shortLabel)).count, 11)
        XCTAssertTrue(channels.allSatisfy {
            !$0.shortLabel.trimmingCharacters(
                in: .whitespaces).isEmpty
        })
        // Channel order walks the baked slots exactly.
        XCTAssertEqual(
            channels.map(\.teSlot),
            AvatarTextureSlotRegistryPolicy
                .bakedIndexToSlot)
        // Every sentinel resolves back to its own slot.
        let sentinels: [(UUID, Int)] = [
            (AvatarTextureSlots.bomHead,
             AvatarTextureSlots.headBaked),
            (AvatarTextureSlots.bomUpper,
             AvatarTextureSlots.upperBaked),
            (AvatarTextureSlots.bomLower,
             AvatarTextureSlots.lowerBaked),
            (AvatarTextureSlots.bomEyes,
             AvatarTextureSlots.eyesBaked),
            (AvatarTextureSlots.bomSkirt,
             AvatarTextureSlots.skirtBaked),
            (AvatarTextureSlots.bomHair,
             AvatarTextureSlots.hairBaked),
            (AvatarTextureSlots.bomLeftArm,
             AvatarTextureSlots.leftArmBaked),
            (AvatarTextureSlots.bomLeftLeg,
             AvatarTextureSlots.leftLegBaked),
            (AvatarTextureSlots.bomAux1,
             AvatarTextureSlots.aux1Baked),
            (AvatarTextureSlots.bomAux2,
             AvatarTextureSlots.aux2Baked),
            (AvatarTextureSlots.bomAux3,
             AvatarTextureSlots.aux3Baked),
        ]
        XCTAssertEqual(sentinels.count, 11)
        for (sentinel, slot) in sentinels {
            XCTAssertEqual(
                AvatarTextureSlots.bomUUIDToSlot[sentinel],
                slot)
        }
        // Exact classic fallback table: six channels,
        // shirt/pants before bodypaint, no BoM-only
        // (left-arm/left-leg/aux) entries.
        XCTAssertEqual(
            AvatarTextureSlots.fallbackSlots,
            [
                AvatarTextureSlots.headBaked: [
                    AvatarTextureSlots.headBodypaint],
                AvatarTextureSlots.upperBaked: [
                    AvatarTextureSlots.upperShirt,
                    AvatarTextureSlots.upperBodypaint],
                AvatarTextureSlots.lowerBaked: [
                    AvatarTextureSlots.lowerPants,
                    AvatarTextureSlots.lowerBodypaint],
                AvatarTextureSlots.eyesBaked: [
                    AvatarTextureSlots.eyesIris],
                AvatarTextureSlots.hairBaked: [
                    AvatarTextureSlots.hair],
                AvatarTextureSlots.skirtBaked: [
                    AvatarTextureSlots.skirt],
            ])
        for slot in [AvatarTextureSlots.leftArmBaked,
                     AvatarTextureSlots.leftLegBaked,
                     AvatarTextureSlots.aux1Baked,
                     AvatarTextureSlots.aux2Baked,
                     AvatarTextureSlots.aux3Baked] {
            XCTAssertNil(
                AvatarTextureSlots.fallbackSlots[slot])
        }
    }

    func testIsUnsetTextureExactSentinelSet1912() {
        // Android 66251240: isUnsetTexture is exactly null +
        // default-avatar. Blank is a real fetchable texture;
        // invisible/transparent/BoM sentinels resolve through
        // their own paths and are not unset.
        let unset: [UUID] = [
            AvatarTextureSlots.nullId,
            AvatarTextureSlots.imgDefaultAvatar,
        ]
        let notUnset: [UUID] = [
            AvatarTextureSlots.blankId,
            AvatarTextureSlots.imgInvisible,
            AvatarTextureSlots.imgTransparent,
            AvatarTextureSlots.bomHead,
            AvatarTextureSlots.bomUpper,
            AvatarTextureSlots.bomAux3,
            real,
        ]
        for id in unset {
            XCTAssertTrue(
                AvatarTextureSlots.isUnsetTexture(id), "\(id)"
            )
            XCTAssertTrue(
                AppearanceWire148Policy.isUnsetTexture(id),
                "\(id)"
            )
        }
        for id in notUnset {
            XCTAssertFalse(
                AvatarTextureSlots.isUnsetTexture(id), "\(id)"
            )
            XCTAssertFalse(
                AppearanceWire148Policy.isUnsetTexture(id),
                "\(id)"
            )
        }
        // The two predicates must never drift apart.
        for id in unset + notUnset {
            XCTAssertEqual(
                AvatarTextureSlots.isUnsetTexture(id),
                AppearanceWire148Policy.isUnsetTexture(id),
                "\(id)"
            )
        }
        XCTAssertEqual(
            AvatarTextureSlots.nullId,
            AppearanceWire148Policy.nullId
        )
        XCTAssertEqual(
            AvatarTextureSlots.imgDefaultAvatar,
            AppearanceWire148Policy.imgDefaultAvatar
        )
    }
}
