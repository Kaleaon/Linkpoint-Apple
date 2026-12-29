// Mirror cycle 540 (iOS): Android PR #329 (merge 7041e78b, head
// f06b32f0, base 9173f6b6, 6f +639/-85) "Unify avatar texture slot
// registry with on-demand BoM legacy baking", translated to iOS
// parameters: touch, single-window phone/tablet, safe areas, iOS
// scene lifecycle/entitlements. Never a copy of Android/macOS.
//
// Android delta: one canonical registry of all 34 wearable
// ETextureIndex slots (teIndex, wearable type, baked index,
// alpha-mask flag, label) covering, with the 11 baked slots, all
// 45 official indices 0...44 with no gaps/collisions; VisualParams
// editor slots derived from that registry (fixing its stale
// hand-written indices, e.g. socks 13 / universal 33...43);
// BakedTextureLayer grows 6 -> 11 channels (leftArm/leftLeg/
// aux1/aux2/aux3, isBomOnly, universal-only, transparent base),
// universal joins eyes/skirt/hair contributors, per-slot (not
// per-wearable-type) alpha-mask flags, hasSkirt via a valid
// universal skirt texture, BoM-only channels resolve to
// IMG_INVISIBLE on demand when no valid universal texture / no
// collected inputs instead of baking/uploading, and the legacy
// bake cache hash prefix bumps v1 -> v2.
//
// Credited prior iOS work, not duplicated: AvatarTextureSlots +
// AvatarAppearanceResolver (PredictiveTexturePreloader: baked TE
// slots, BoM sentinels, IMG_INVISIBLE/IMG_DEFAULT_AVATAR,
// isUnsetTexture), AppearanceBakeCasPolicy (cycle 536 bake
// serialisation/CAS), UnifiedShapeEditorPolicy (cycle 531 editor
// state + BoM resolver precedence), AppearanceWire148Policy
// (cycle 488). Cycle 538 closed #379 against c531. This file adds
// only the PR #329 delta: the wearable-slot registry, the
// 11-channel layer table, and the on-demand BoM bake decision.
// UNVERIFIED-ON-APPLE (no Xcode); Appetize verdict owed (G-540-2).

import Foundation
#if canImport(CryptoKit)
    import CryptoKit
#endif

/// The 15 textured wearable kinds that own registry slots.
/// Raw values are stable keys for the touch editor sheet grouping.
enum TextureWearableKind: String, CaseIterable, Equatable {
    case skin, hair, eyes, shirt, pants, shoes, socks, jacket
    case gloves, undershirt, underpants, skirt, tattoo, alpha
    case universal
}

/// One canonical wearable texture slot (LLAvatarAppearanceDefines
/// ETextureIndex): which wearable kind edits it, which baked
/// channel it composites onto, and whether it is an alpha mask.
/// The mask flag lives on the slot, not the wearable kind, so a
/// future non-mask alpha-kind slot cannot inherit masking.
struct WearableTextureSlotEntry: Equatable {
    let teIndex: Int
    let kind: TextureWearableKind
    let bakedIndex: Int
    let isAlphaMask: Bool
    let label: String

    init(_ teIndex: Int, _ kind: TextureWearableKind,
         _ bakedIndex: Int, isAlphaMask: Bool = false,
         _ label: String) {
        self.teIndex = teIndex
        self.kind = kind
        self.bakedIndex = bakedIndex
        self.isAlphaMask = isAlphaMask
        self.label = label
    }
}

/// The 11 EBakedTextureIndex channels (0...10) in wire order.
enum BakedTextureChannel: Int, CaseIterable, Equatable, Identifiable {
    case head = 0, upper, lower, eyes, skirt, hair
    case leftArm, leftLeg, aux1, aux2, aux3

    var id: Int { rawValue }

    /// TextureEntry face slot this channel bakes onto.
    var teSlot: Int {
        AvatarTextureSlotRegistryPolicy.bakedIndexToSlot[rawValue]
    }

    /// Android BOM_CHANNELS label (AvatarAppearance.kt,
    /// pinned dd00b7ab, session 1915), baked order.
    var label: String {
        switch self {
        case .head: return "Head"
        case .upper: return "Upper Body"
        case .lower: return "Lower Body"
        case .eyes: return "Eyes"
        case .skirt: return "Skirt"
        case .hair: return "Hair"
        case .leftArm: return "Left Arm"
        case .leftLeg: return "Left Leg"
        case .aux1: return "Aux 1"
        case .aux2: return "Aux 2"
        case .aux3: return "Aux 3"
        }
    }

    /// Android BOM_CHANNELS shortLabel, same order;
    /// all eleven unique and non-blank (pinned 1915).
    var shortLabel: String {
        switch self {
        case .head: return "Head"
        case .upper: return "Upper"
        case .lower: return "Lower"
        case .eyes: return "Eyes"
        case .skirt: return "Skirt"
        case .hair: return "Hair"
        case .leftArm: return "L. Arm"
        case .leftLeg: return "L. Leg"
        case .aux1: return "Aux 1"
        case .aux2: return "Aux 2"
        case .aux3: return "Aux 3"
        }
    }

    /// Left-arm/left-leg/aux channels exist only for BoM universal
    /// wearables; with no valid universal texture they resolve to
    /// IMG_INVISIBLE instead of baking a transparent upload.
    var isBomOnly: Bool { rawValue >= 6 }

    /// Composite order: contributors in this order, registry order
    /// within a kind. Alpha always last where present.
    var contributingKinds: [TextureWearableKind] {
        switch self {
        // Android HEAD excludes hair (c903): hair bakes
        // on the hair channel, never onto head.
        case .head: return [.skin, .tattoo, .universal, .alpha]
        case .upper:
            return [.skin, .tattoo, .universal, .undershirt,
                    .gloves, .shirt, .jacket, .alpha]
        case .lower:
            return [.skin, .tattoo, .universal, .underpants,
                    .socks, .shoes, .pants, .jacket, .alpha]
        case .eyes: return [.eyes, .universal, .alpha]
        case .skirt: return [.skirt, .universal]
        case .hair: return [.hair, .universal, .alpha]
        case .leftArm, .leftLeg, .aux1, .aux2, .aux3:
            return [.universal]
        }
    }

    /// Base RGBA the composite starts from (transparent for
    /// skirt and the BoM-only channels).
    var baseRGBA: [UInt8] {
        switch self {
        case .head, .upper, .lower: return [224, 184, 152, 255]
        case .eyes: return [120, 150, 180, 255]
        case .hair: return [96, 72, 52, 255]
        case .skirt, .leftArm, .leftLeg, .aux1, .aux2, .aux3:
            return [0, 0, 0, 0]
        }
    }

    /// Ordered registry entries compositing onto this channel.
    var orderedSlots: [WearableTextureSlotEntry] {
        contributingKinds.flatMap {
            AvatarTextureSlotRegistryPolicy.slots(
                bakedIndex: rawValue, kind: $0
            )
        }
    }
}

/// What the legacy baker should do with one channel this pass.
enum BomBakeDecision: Equatable {
    /// Composite the collected inputs and upload.
    case bake
    /// BoM-only channel with no valid universal texture:
    /// resolve IMG_INVISIBLE, bake nothing, upload nothing.
    case invisibleNoValidUniversal
    /// BoM-only channel whose inputs all fell away (unset,
    /// invisible, or undecodable): same invisible resolution.
    case invisibleNoInputs
}

enum AvatarTextureSlotRegistryPolicy {
    /// EBakedTextureIndex (0...10) -> TextureEntry face slot.
    static let bakedIndexToSlot: [Int] =
        [8, 9, 10, 11, 19, 20, 40, 41, 42, 43, 44]

    /// Official ETextureIndex NUM_INDICES (Android
    /// fc6406bf pin, session 1916): wearable + baked
    /// indices cover 0..<45 exactly once.
    static let numTextureIndices = 45

    /// Legacy bake cache-hash version. Bumped with the registry
    /// so hashes minted against the 6-channel/stale-slot tables
    /// can never alias an 11-channel bake.
    static let bakeHashVersionPrefix = "linkpoint-legacy-bake-v3"

    /// All 34 wearable slots across the 15 textured wearable
    /// kinds. Together with bakedIndexToSlot this covers 0...44
    /// exactly once; bakedIndex stays in 0...10, labels are
    /// non-blank and unique, and only the five alpha slots are
    /// alpha masks (pinned by XCTest, mirror cycle 1034).
    static let wearableSlots: [WearableTextureSlotEntry] = [
        .init(0, .skin, 0, "Head Texture"),
        .init(5, .skin, 1, "Upper Body Texture"),
        .init(6, .skin, 2, "Lower Body Texture"),
        .init(4, .hair, 5, "Hair Texture"),
        .init(3, .eyes, 3, "Iris Texture"),
        .init(1, .shirt, 1, "Shirt Fabric"),
        .init(2, .pants, 2, "Pants Fabric"),
        .init(7, .shoes, 2, "Shoes Fabric"),
        .init(12, .socks, 2, "Socks Fabric"),
        .init(13, .jacket, 1, "Upper Jacket Fabric"),
        .init(14, .jacket, 2, "Lower Jacket Fabric"),
        .init(15, .gloves, 1, "Gloves Fabric"),
        .init(16, .undershirt, 1, "Undershirt Fabric"),
        .init(17, .underpants, 2, "Underpants Fabric"),
        .init(18, .skirt, 4, "Skirt Fabric"),
        .init(26, .tattoo, 0, "Head Tattoo"),
        .init(27, .tattoo, 1, "Upper Body Tattoo"),
        .init(28, .tattoo, 2, "Lower Body Tattoo"),
        .init(23, .alpha, 0, isAlphaMask: true, "Head Alpha"),
        .init(22, .alpha, 1, isAlphaMask: true, "Upper Body Alpha"),
        .init(21, .alpha, 2, isAlphaMask: true, "Lower Body Alpha"),
        .init(24, .alpha, 3, isAlphaMask: true, "Eye Alpha"),
        .init(25, .alpha, 5, isAlphaMask: true, "Hair Alpha"),
        .init(29, .universal, 0, "Head Universal"),
        .init(30, .universal, 1, "Upper Body Universal"),
        .init(31, .universal, 2, "Lower Body Universal"),
        .init(32, .universal, 4, "Skirt Universal"),
        .init(33, .universal, 5, "Hair Universal"),
        .init(34, .universal, 3, "Eyes Universal"),
        .init(35, .universal, 6, "Left Arm Universal"),
        .init(36, .universal, 7, "Left Leg Universal"),
        .init(37, .universal, 8, "Aux 1 Universal"),
        .init(38, .universal, 9, "Aux 2 Universal"),
        .init(39, .universal, 10, "Aux 3 Universal"),
    ]

    /// Every official index, wearable + baked (0...44).
    static var allTextureIndices: Set<Int> {
        Set(wearableSlots.map(\.teIndex) + bakedIndexToSlot)
    }

    static func bakedChannel(_ bakedIndex: Int) -> BakedTextureChannel? {
        BakedTextureChannel(rawValue: bakedIndex)
    }

    static func slot(teIndex: Int) -> WearableTextureSlotEntry? {
        wearableSlots.first { $0.teIndex == teIndex }
    }

    /// Editor-sheet grouping for one wearable kind (touch UI
    /// derives its rows from here, never a hand-written table).
    static func slots(kind: TextureWearableKind)
        -> [WearableTextureSlotEntry] {
        wearableSlots.filter { $0.kind == kind }
    }

    static func slots(bakedIndex: Int) -> [WearableTextureSlotEntry] {
        wearableSlots.filter { $0.bakedIndex == bakedIndex }
    }

    static func slots(bakedIndex: Int, kind: TextureWearableKind)
        -> [WearableTextureSlotEntry] {
        wearableSlots.filter {
            $0.bakedIndex == bakedIndex && $0.kind == kind
        }
    }

    /// A texture counts toward a bake only when it is a real
    /// image: unset (null / default avatar) and IMG_INVISIBLE
    /// never composite. Origin collected invisible inputs when
    /// another slot was valid; that is not copied.
    static func isValidBakeTexture(_ id: UUID) -> Bool {
        !AvatarTextureSlots.isUnsetTexture(id)
            && id != AvatarTextureSlots.imgInvisible
    }

    /// True when any worn universal wearable carries a valid
    /// texture on one of this channel's universal slots.
    /// `universalTextures` is the merged teIndex -> id map across
    /// worn universal wearables (host fetches/parses; policy only
    /// judges). Unknown teIndices are ignored, never trusted.
    static func hasValidUniversalTexture(
        channel: BakedTextureChannel,
        universalTextures: [Int: UUID]
    ) -> Bool {
        slots(bakedIndex: channel.rawValue, kind: .universal)
            .contains { entry in
                guard let id = universalTextures[entry.teIndex]
                else { return false }
                return isValidBakeTexture(id)
            }
    }

    /// Skirt geometry shows for a worn skirt wearable OR a valid
    /// universal skirt texture (BoM skirt without a skirt item).
    static func hasSkirt(
        skirtWearableWorn: Bool,
        universalTextures: [Int: UUID]
    ) -> Bool {
        skirtWearableWorn || hasValidUniversalTexture(
            channel: .skirt, universalTextures: universalTextures
        )
    }

    /// On-demand BoM decision. Classic channels always bake
    /// (their base is opaque); BoM-only channels bake only with
    /// a valid universal texture and at least one collected
    /// input, else they resolve IMG_INVISIBLE with no upload.
    static func bakeDecision(
        channel: BakedTextureChannel,
        universalTextures: [Int: UUID],
        collectedInputCount: Int
    ) -> BomBakeDecision {
        guard channel.isBomOnly else { return .bake }
        guard hasValidUniversalTexture(
            channel: channel, universalTextures: universalTextures
        )
        else { return .invisibleNoValidUniversal }
        guard collectedInputCount > 0 else {
            return .invisibleNoInputs
        }
        return .bake
    }

    /// iOS lifecycle gate composing cycle 536: a bake dispatch
    /// (or invisible resolution publish) only runs while the
    /// single scene is active; backgrounding holds it for the
    /// activation flush instead of stranding it in suspension.
    /// The host owns scenePhase, the safe-area editor sheet, and
    /// entitlements; this policy owns only the decision.
    static func shouldDispatch(
        decision: BomBakeDecision, sceneActive: Bool
    ) -> Bool {
        sceneActive
    }

    /// Face resolution when no baked id landed: skirt without a
    /// skirt and every BoM-only channel hide via IMG_INVISIBLE;
    /// classic channels stay unresolved (nil) for fallback.
    static func unresolvedFaceTexture(
        channel: BakedTextureChannel, hasSkirt: Bool
    ) -> UUID? {
        if channel.isBomOnly { return AvatarTextureSlots.imgInvisible }
        if channel == .skirt && !hasSkirt {
            return AvatarTextureSlots.imgInvisible
        }
        return nil
    }
}

// Mirror cycle 902 (iOS): bake-hash scope (Android c69a200d).
enum LegacyBakeHashScopePolicy {
    /// Android c69a200d prefix; v2 hashes must never alias v3.
    static let hashVersionPrefix = "linkpoint-legacy-bake-v3"

    /// Distinct, sorted wire indices owned by the channel's
    /// contributing kinds. Kinds absent from the injected table
    /// contribute nothing; non-contributing kinds (shape,
    /// physics, ...) are never consulted.
    static func scopedWireIndices(
        channel: BakedTextureChannel,
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [Int] {
        var seen = Set<Int>()
        var indices: [Int] = []
        for kind in channel.contributingKinds {
            for index in wireIndicesByKind[kind] ?? [] {
                if seen.insert(index).inserted {
                    indices.append(index)
                }
            }
        }
        return indices.sorted()
    }

    /// Hash input bytes for one channel: for each scoped wire
    /// index present in `visualParams`, big-endian Int32 index
    /// followed by the param byte (Android paramBuf framing).
    /// Empty/truncated arrays and negative indices hash cleanly
    /// (skipped), never trap.
    static func scopedParamBytes(
        channel: BakedTextureChannel,
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [UInt8] {
        guard !visualParams.isEmpty else { return [] }
        var bytes: [UInt8] = []
        for index in scopedWireIndices(
            channel: channel,
            wireIndicesByKind: wireIndicesByKind
        ) where index >= 0 && index < visualParams.count {
            let value = UInt32(index)
            bytes.append(UInt8((value >> 24) & 0xFF))
            bytes.append(UInt8((value >> 16) & 0xFF))
            bytes.append(UInt8((value >> 8) & 0xFF))
            bytes.append(UInt8(value & 0xFF))
            bytes.append(visualParams[index])
        }
        return bytes
    }

    /// Channels whose scoped bytes change when the given kind's
    /// params change: exactly the channels listing it as a
    /// contributor (shirt -> upper; skin -> head/upper/lower).
    static func affectedChannels(
        kind: TextureWearableKind
    ) -> [BakedTextureChannel] {
        BakedTextureChannel.allCases.filter {
            $0.contributingKinds.contains(kind)
        }
    }
}

// Mirror cycle 903 (iOS): MD5 bake-hash caller, the
// caller half owed since c902. Byte-for-byte Android
// LegacyBakeHasher.computeCacheHash @06182b08: v3
// prefix, bake-index byte, then per contributing kind
// in channel order each worn wearable's kind code +
// effective id (assetId, or itemId when assetId is
// the null UUID) as 16 big-endian bytes, then the
// c902 scoped visual-param framing. MD5 digest bytes
// become the UUID directly (Android ByteBuffer longs).
// The host still supplies the wire-index table from
// its shape-params source; no indices invented here.
extension TextureWearableKind {
    /// Android WearableType.code verbatim (Models.kt).
    var wireCode: UInt8 {
        switch self {
        case .skin: return 1
        case .hair: return 2
        case .eyes: return 3
        case .shirt: return 4
        case .pants: return 5
        case .shoes: return 6
        case .socks: return 7
        case .jacket: return 8
        case .gloves: return 9
        case .undershirt: return 10
        case .underpants: return 11
        case .skirt: return 12
        case .alpha: return 13
        case .tattoo: return 14
        case .universal: return 16
        }
    }
}

/// One worn wearable as the bake hash sees it
/// (Android WornWearable item/asset pair).
struct LegacyBakeWornWearable: Equatable {
    let itemId: UUID
    let assetId: UUID

    init(itemId: UUID,
         assetId: UUID = AvatarTextureSlots.nullId) {
        self.itemId = itemId
        self.assetId = assetId
    }
}

extension LegacyBakeHashScopePolicy {
    private static func uuidBytes(_ id: UUID) -> [UInt8] {
        withUnsafeBytes(of: id.uuid) { Array($0) }
    }

    /// Deterministic cache hash for one channel.
    /// Non-contributing kinds (hair for head, shirt
    /// for head, shape/physics absent here) never
    /// enter the digest, so editing them cannot
    /// invalidate this channel's cached bake.
    static func computeCacheHash(
        channel: BakedTextureChannel,
        wearables: [TextureWearableKind:
            [LegacyBakeWornWearable]],
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> UUID {
        var bytes = Array(hashVersionPrefix.utf8)
        bytes.append(UInt8(channel.rawValue))
        for kind in channel.contributingKinds {
            for worn in wearables[kind] ?? [] {
                bytes.append(kind.wireCode)
                let effectiveId =
                    worn.assetId != AvatarTextureSlots.nullId
                        ? worn.assetId : worn.itemId
                bytes.append(contentsOf: uuidBytes(effectiveId))
            }
        }
        bytes.append(contentsOf: scopedParamBytes(
            channel: channel,
            visualParams: visualParams,
            wireIndicesByKind: wireIndicesByKind
        ))
        #if canImport(CryptoKit)
            let digest = Array(Insecure.MD5.hash(data: Data(bytes)))
            return UUID(uuid: (
                digest[0], digest[1], digest[2], digest[3],
                digest[4], digest[5], digest[6], digest[7],
                digest[8], digest[9], digest[10], digest[11],
                digest[12], digest[13], digest[14], digest[15]
            ))
        #else
            return AvatarTextureSlots.nullId
        #endif
    }

    /// (bakeIndex, hash) for every channel, wire order
    /// (Android computeAllHashes).
    static func computeAllHashes(
        wearables: [TextureWearableKind:
            [LegacyBakeWornWearable]],
        visualParams: [UInt8],
        wireIndicesByKind: [TextureWearableKind: [Int]]
    ) -> [(bakeIndex: Int, hash: UUID)] {
        BakedTextureChannel.allCases.map { channel in
            (bakeIndex: channel.rawValue,
             hash: computeCacheHash(
                 channel: channel, wearables: wearables,
                 visualParams: visualParams,
                 wireIndicesByKind: wireIndicesByKind
             ))
        }
    }
}
