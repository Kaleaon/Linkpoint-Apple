// ParcelInfoModel.swift — Pure-Swift snapshot of live `session.parcel`
// metadata for read-only `ParcelInfoView` (`MoreScreen.parcel` and the
// docked `parcel` panel) and `ParcelAdminGatingPolicy` integration.

import Foundation

/// Official Second Life `ParcelFlags` unsigned 32-bit constants
/// (`indra/llinventory/llparcelflags.h`), matching `Linkpoint-Android`
/// `Models.kt` bit for bit.
public enum ParcelFlags {
    public static let allowFly: UInt32 = 0x00000001
    public static let allowOtherScripts: UInt32 = 0x00000002
    public static let forSale: UInt32 = 0x00000008
    public static let allowLandmark: UInt32 = 0x00000010
    public static let allowTerraform: UInt32 = 0x00000020
    public static let allowDamage: UInt32 = 0x00000040
    public static let createObjects: UInt32 = 0x00000080
    public static let useAccessGroup: UInt32 = 0x00000100
    public static let useAccessList: UInt32 = 0x00000200
    public static let useBanList: UInt32 = 0x00000400
    public static let usePassList: UInt32 = 0x00000800
    public static let showDirectory: UInt32 = 0x00001000
    public static let allowDeedToGroup: UInt32 = 0x00002000
    public static let contributeWithDeed: UInt32 = 0x00004000
    public static let soundLocal: UInt32 = 0x00008000
    public static let forSaleObjects: UInt32 = 0x00010000
    public static let restrictPushObject: UInt32 = 0x00200000
    public static let denyAnonymous: UInt32 = 0x00400000
    public static let allowGroupScripts: UInt32 = 0x02000000
    public static let createGroupObjects: UInt32 = 0x04000000
    public static let allowAllObjectEntry: UInt32 = 0x08000000
    public static let allowGroupObjectEntry: UInt32 = 0x10000000
    public static let allowVoiceChat: UInt32 = 0x20000000
    public static let useEstateVoiceChan: UInt32 = 0x40000000
    public static let denyAgeUnverified: UInt32 = 0x80000000

    /// Reinterprets unsigned 32-bit flags as signed `Int32` for Objective-C /
    /// Kotlin-Native interop without trapping when bit 31 (`denyAgeUnverified`) is set.
    public static func toSignedInt32(_ flags: UInt32) -> Int32 {
        Int32(bitPattern: flags)
    }

    /// Reinterprets a signed `Int32` bit pattern from Objective-C / Kotlin-Native
    /// back into canonical unsigned `UInt32` flags without losing bit 31.
    public static func fromSignedInt32(_ raw: Int32) -> UInt32 {
        UInt32(bitPattern: raw)
    }

    /// Extracts the low 32 bits from an `Int64` value (such as `NSNumber.int64Value`)
    /// into canonical unsigned `UInt32` flags without trapping on bit 31.
    public static func fromRawInt64(_ raw: Int64) -> UInt32 {
        UInt32(truncatingIfNeeded: raw)
    }
}

/// Pure-Swift projection of live `session.parcel` (`linkpoint_base.ParcelInfo`)
/// metadata surfaced to `ParcelInfoView`.
struct ParcelSnapshot: Equatable, Sendable {
    let localId: Int
    let name: String
    let descriptionText: String
    let ownerId: UUID?
    let groupId: UUID?
    let isGroupOwned: Bool
    let area: Int?
    let flags: UInt32?
    let musicUrl: String?
    let mediaUrl: String?
    let obscureMusic: Bool
    let obscureMedia: Bool
    let maxPrims: Int?
    let totalPrims: Int?
    let salePrice: Int?
    let revision: Int64
    let estateOwnerId: UUID?
    let covenantId: UUID?
    let covenantText: String?
    let estateName: String?
    let authorizedBuyerId: UUID?
    let saleIncludesObjects: Bool

    init(
        localId: Int,
        name: String = "",
        descriptionText: String = "",
        ownerId: UUID? = nil,
        groupId: UUID? = nil,
        isGroupOwned: Bool = false,
        area: Int? = nil,
        flags: UInt32? = nil,
        musicUrl: String? = nil,
        mediaUrl: String? = nil,
        obscureMusic: Bool = false,
        obscureMedia: Bool = false,
        maxPrims: Int? = nil,
        totalPrims: Int? = nil,
        salePrice: Int? = nil,
        revision: Int64 = 0,
        estateOwnerId: UUID? = nil,
        covenantId: UUID? = nil,
        covenantText: String? = nil,
        estateName: String? = nil,
        authorizedBuyerId: UUID? = nil,
        saleIncludesObjects: Bool = false
    ) {
        self.localId = localId
        self.name = name
        self.descriptionText = descriptionText
        self.ownerId = ownerId
        self.groupId = groupId
        self.isGroupOwned = isGroupOwned
        self.area = area
        self.flags = flags
        self.musicUrl = musicUrl
        self.mediaUrl = mediaUrl
        self.obscureMusic = obscureMusic
        self.obscureMedia = obscureMedia
        self.maxPrims = maxPrims
        self.totalPrims = totalPrims
        self.salePrice = salePrice
        self.revision = revision
        self.estateOwnerId = estateOwnerId
        self.covenantId = covenantId
        self.covenantText = covenantText
        self.estateName = estateName
        self.authorizedBuyerId = authorizedBuyerId
        self.saleIncludesObjects = saleIncludesObjects
    }

    private static let zeroUUIDString = "00000000-0000-0000-0000-000000000000"

    /// Second Life `PF_FOR_SALE` bit (`0x00000008`) or a positive sale price.
    var isForSale: Bool {
        let flagForSale = ((flags ?? 0) & ParcelFlags.forSale) != 0
        let hasPrice = (salePrice ?? 0) > 0
        return flagForSale || hasPrice
    }

    /// Second Life `PF_FOR_SALE_OBJECTS` bit (`0x00010000`) or explicit flag.
    var includesObjectsInSale: Bool {
        saleIncludesObjects || (((flags ?? 0) & ParcelFlags.forSaleObjects) != 0)
    }

    /// Second Life `PF_ALLOW_DEED_TO_GROUP` bit (`0x00002000`).
    var allowsDeedToGroup: Bool {
        ((flags ?? 0) & ParcelFlags.allowDeedToGroup) != 0
    }

    /// Second Life `PF_CONTRIBUTE_WITH_DEED` bit (`0x00004000`).
    var defaultContributeWithDeed: Bool {
        ((flags ?? 0) & ParcelFlags.contributeWithDeed) != 0
    }

    /// Second Life `PF_SOUND_LOCAL` bit (`0x00008000`).
    var isSoundLocal: Bool {
        ((flags ?? 0) & ParcelFlags.soundLocal) != 0
    }

    /// Second Life `PF_ALLOW_VOICE_CHAT` bit (`0x20000000`).
    var allowsVoiceChat: Bool {
        ((flags ?? 0) & ParcelFlags.allowVoiceChat) != 0
    }

    /// Second Life `PF_USE_ESTATE_VOICE_CHAN` bit (`0x40000000`).
    var usesEstateVoiceChannel: Bool {
        ((flags ?? 0) & ParcelFlags.useEstateVoiceChan) != 0
    }

    /// True when parcel voice is enabled and restricted to the parcel (`!PF_USE_ESTATE_VOICE_CHAN`).
    var isVoiceRestrictedToParcel: Bool {
        allowsVoiceChat && !usesEstateVoiceChannel
    }

    /// Second Life `PF_DENY_ANONYMOUS` bit (`0x00400000`).
    var deniesAnonymous: Bool {
        ((flags ?? 0) & ParcelFlags.denyAnonymous) != 0
    }

    /// Second Life `PF_DENY_AGEUNVERIFIED` bit (`0x80000000`).
    var deniesAgeUnverified: Bool {
        ((flags ?? 0) & ParcelFlags.denyAgeUnverified) != 0
    }

    /// Whether a non-zero covenant ID or non-empty covenant text is present.
    var hasCovenantMetadata: Bool {
        let hasNonZeroCovenantId = covenantId.map { $0.uuidString != Self.zeroUUIDString } ?? false
        let hasCovenantText = !(covenantText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasEstateName = !(estateName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasNonZeroCovenantId || hasCovenantText || hasEstateName
    }

    /// Whether estate covenant acceptance is required before buying.
    var requiresCovenantAcceptance: Bool {
        covenantId.map { $0.uuidString != Self.zeroUUIDString } ?? false
    }

    /// True when the parcel is for sale to anyone or specifically to `buyerId`.
    func isAuthorizedBuyer(_ buyerId: UUID?) -> Bool {
        guard let authorizedBuyerId,
              authorizedBuyerId.uuidString != Self.zeroUUIDString
        else {
            return true
        }
        return authorizedBuyerId == buyerId
    }

    /// Projection consumed by `ParcelAdminGatingPolicy`.
    var adminParcel: ParcelAdminParcel {
        ParcelAdminParcel(
            localId: localId,
            ownerId: ownerId,
            groupId: groupId,
            isGroupOwned: isGroupOwned
        )
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Parcel #\(localId)" : trimmed
    }

    /// Human-readable labels for standard Second Life parcel flags
    /// (`llparcelflags.h`) when `flags` is reported by the region.
    var flagLabels: [String] {
        guard let flags else { return [] }
        let known: [(bit: UInt32, label: String)] = [
            (ParcelFlags.allowFly, "Allow Fly"),
            (ParcelFlags.allowOtherScripts, "Allow Scripts"),
            (ParcelFlags.forSale, "For Sale"),
            (ParcelFlags.allowLandmark, "Allow Landmark"),
            (ParcelFlags.allowTerraform, "Allow Terraform"),
            (ParcelFlags.allowDamage, "Allow Damage"),
            (ParcelFlags.createObjects, "Allow Create Objects"),
            (ParcelFlags.useAccessGroup, "Use Access Group"),
            (ParcelFlags.useAccessList, "Use Access List"),
            (ParcelFlags.useBanList, "Use Ban List"),
            (ParcelFlags.usePassList, "Use Pass List"),
            (ParcelFlags.showDirectory, "Show in Search"),
            (ParcelFlags.allowDeedToGroup, "Allow Deed to Group"),
            (ParcelFlags.soundLocal, "Restrict Sound to Parcel"),
            (ParcelFlags.restrictPushObject, "Restrict Push"),
            (ParcelFlags.denyAnonymous, "Require Payment Info on File"),
            (ParcelFlags.allowGroupScripts, "Allow Group Scripts"),
            (ParcelFlags.createGroupObjects, "Allow Group Objects"),
            (ParcelFlags.allowVoiceChat, "Allow Voice"),
            (ParcelFlags.denyAgeUnverified, "Require Age Verification"),
        ]
        return known.compactMap { entry in
            (flags & entry.bit) != 0 ? entry.label : nil
        }
    }
}

/// Second Life parcel sale flag bits (`llparcelflags.h`).
public enum ParcelSaleFlags {
    /// `PF_FOR_SALE` (`0x00000008`).
    public static let forSale: UInt32 = ParcelFlags.forSale
    /// `PF_FOR_SALE_OBJECTS` (`0x00010000`).
    public static let forSaleObjects: UInt32 = ParcelFlags.forSaleObjects
}

/// Validation errors for listing or updating a parcel sale.
public enum ParcelSaleValidationError: Error, Equatable, Sendable {
    case negativePrice
    case invalidPriceText
    case invalidAuthorizedBuyerUuid
}

/// Pure-Swift validation and draft builder for Sell Land / Cancel Sale flows.
enum ParcelSaleDraftPolicy {
    private static let zeroUUIDString = "00000000-0000-0000-0000-000000000000"

    /// Parses a user-entered Linden Dollar sale price string (must be a non-negative integer).
    static func parseSalePrice(_ raw: String) -> Result<Int, ParcelSaleValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed) else {
            return .failure(.invalidPriceText)
        }
        guard value >= 0 else {
            return .failure(.negativePrice)
        }
        return .success(value)
    }

    /// Parses an optional authorized buyer UUID string. Blank or all-zero UUID means anyone.
    static func parseAuthorizedBuyerInput(_ raw: String) -> Result<UUID?, ParcelSaleValidationError> {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .success(nil)
        }
        guard let uuid = UUID(uuidString: trimmed) else {
            return .failure(.invalidAuthorizedBuyerUuid)
        }
        if uuid.uuidString == zeroUUIDString {
            return .success(nil)
        }
        return .success(uuid)
    }

    /// Builds a validated `ParcelPropertyUpdateDraft` that preserves existing parcel
    /// identity/media/non-sale flags while applying the requested sale listing or cancellation.
    static func makeSaleDraft(
        parcel: ParcelSnapshot,
        isForSale: Bool,
        salePrice: Int,
        includeObjects: Bool,
        authorizedBuyerId: UUID?
    ) -> Result<ParcelPropertyUpdateDraft, ParcelSaleValidationError> {
        if isForSale, salePrice < 0 {
            return .failure(.negativePrice)
        }

        var updatedFlags = parcel.flags ?? 0
        let normalizedPrice: Int
        let normalizedBuyer: UUID?

        if isForSale {
            updatedFlags |= ParcelSaleFlags.forSale
            if includeObjects {
                updatedFlags |= ParcelSaleFlags.forSaleObjects
            } else {
                updatedFlags &= ~ParcelSaleFlags.forSaleObjects
            }
            normalizedPrice = salePrice
            if let authorizedBuyerId, authorizedBuyerId.uuidString != zeroUUIDString {
                normalizedBuyer = authorizedBuyerId
            } else {
                normalizedBuyer = nil
            }
        } else {
            updatedFlags &= ~ParcelSaleFlags.forSale
            updatedFlags &= ~ParcelSaleFlags.forSaleObjects
            normalizedPrice = 0
            normalizedBuyer = nil
        }

        return .success(
            ParcelPropertyUpdateDraft(
                name: parcel.name,
                descriptionText: parcel.descriptionText,
                musicUrl: parcel.musicUrl ?? "",
                mediaUrl: parcel.mediaUrl ?? "",
                obscureMusic: parcel.obscureMusic,
                obscureMedia: parcel.obscureMedia,
                flags: updatedFlags,
                salePrice: normalizedPrice,
                authorizedBuyerId: normalizedBuyer,
                updatesSaleInfo: true
            )
        )
    }
}
