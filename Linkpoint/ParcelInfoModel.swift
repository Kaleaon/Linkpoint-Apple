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
    /// ParcelMediaUpdate MediaID texture id
    /// (Android Incoming.ParcelMediaUpdate.mediaId);
    /// nil until the base gateway populates it.
    /// Masked at init (session 1883, Android
    /// 9d6f706d): a BoM sentinel names no parcel
    /// media texture and masks like the null UUID,
    /// while blank/invisible stay real. A `let`, so
    /// no later assignment reintroduces a sentinel.
    let mediaId: UUID?
    let obscureMusic: Bool
    let obscureMedia: Bool
    let maxPrims: Int?
    let totalPrims: Int?
    let salePrice: Int?
    let passPrice: Int?
    let passHours: Double?
    let revision: Int64
    let estateOwnerId: UUID?
    let covenantId: UUID?
    let covenantText: String?
    let estateName: String?
    let authorizedBuyerId: UUID?
    let saleIncludesObjects: Bool
    /// Whether avatars on the parcel are visible from outside
    /// (`ParcelProperties.SeeAVs`). Nil when the backend did not report
    /// provenance — never fabricated.
    let seeAvatars: Bool?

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
        mediaId: UUID? = nil,
        obscureMusic: Bool = false,
        obscureMedia: Bool = false,
        maxPrims: Int? = nil,
        totalPrims: Int? = nil,
        salePrice: Int? = nil,
        passPrice: Int? = nil,
        passHours: Double? = nil,
        revision: Int64 = 0,
        estateOwnerId: UUID? = nil,
        covenantId: UUID? = nil,
        covenantText: String? = nil,
        estateName: String? = nil,
        authorizedBuyerId: UUID? = nil,
        saleIncludesObjects: Bool = false,
        seeAvatars: Bool? = nil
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
        self.mediaId = CapabilityAssetSentinelPolicy
            .parcelMediaId(mediaId)
        self.obscureMusic = obscureMusic
        self.obscureMedia = obscureMedia
        self.maxPrims = maxPrims
        self.totalPrims = totalPrims
        self.salePrice = salePrice
        self.passPrice = passPrice
        self.passHours = passHours
        self.revision = revision
        self.estateOwnerId = estateOwnerId
        self.covenantId = covenantId
        self.covenantText = covenantText
        self.estateName = estateName
        self.authorizedBuyerId = authorizedBuyerId
        self.saleIncludesObjects = saleIncludesObjects
        self.seeAvatars = seeAvatars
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

    /// Second Life `PF_USE_PASS_LIST` bit (`0x00000800`).
    var usesPassList: Bool {
        ((flags ?? 0) & ParcelFlags.usePassList) != 0
    }

    /// True when the parcel sells timed access passes (`PF_USE_PASS_LIST` and positive `passPrice`).
    var canBuyPass: Bool {
        usesPassList && (passPrice ?? 0) > 0
    }

    /// Human-readable pass duration label (e.g. `"2 hours"` or `"1.5 hours"`).
    var formattedPassDuration: String? {
        guard let hours = passHours, hours > 0 else { return nil }
        if hours.rounded() == hours {
            let whole = Int(hours)
            return whole == 1 ? "1 hour" : "\(whole) hours"
        }
        return String(format: "%.1f hours", hours)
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

/// Sort order for the parcel Object Owners list (`ParcelObjectOwnersSheetView`).
enum ParcelObjectOwnersSortOrder: String, CaseIterable, Equatable, Sendable {
    case count
    case name
    case timestamp

    var label: String {
        switch self {
        case .count: return "Count"
        case .name: return "Name"
        case .timestamp: return "Recent"
        }
    }
}

/// Per-owner parcel object count entry decoded from `ParcelObjectOwnersReply` (Low 57).
struct ParcelObjectOwnerEntry: Identifiable, Equatable, Sendable {
    let ownerId: UUID
    let isGroupOwned: Bool
    let objectCount: Int
    let mostRecentTimestamp: Date?
    var displayName: String

    var id: UUID { ownerId }

    init(
        ownerId: UUID,
        isGroupOwned: Bool = false,
        objectCount: Int,
        mostRecentTimestamp: Date? = nil,
        displayName: String = ""
    ) {
        self.ownerId = ownerId
        self.isGroupOwned = isGroupOwned
        self.objectCount = max(0, objectCount)
        self.mostRecentTimestamp = mostRecentTimestamp
        self.displayName = displayName
    }

    /// Human-readable display name with a short UUID fallback when name resolution is pending.
    var effectiveDisplayName: String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let shortId = String(ownerId.uuidString.prefix(8))
        return isGroupOwned ? "Group (\(shortId))" : "Resident (\(shortId))"
    }

    /// Maps this owner entry and the target parcel to the exact `ParcelAdminAction`
    /// required by `ParcelAdminGatingPolicy.canPerform`.
    func requiredReturnAction(for parcel: ParcelAdminParcel) -> ParcelAdminAction {
        if isGroupOwned {
            return .returnGroupOwned
        }
        if let groupId = parcel.groupId, ownerId == groupId {
            return .returnGroupSet
        }
        if !parcel.isGroupOwned, let parcelOwnerId = parcel.ownerId, ownerId == parcelOwnerId {
            return .returnGroupSet
        }
        return .returnNonGroup
    }

    /// Sorts object owner entries according to the chosen `ParcelObjectOwnersSortOrder`.
    static func sorted(
        _ entries: [ParcelObjectOwnerEntry],
        by order: ParcelObjectOwnersSortOrder
    ) -> [ParcelObjectOwnerEntry] {
        entries.sorted { lhs, rhs in
            switch order {
            case .count:
                if lhs.objectCount != rhs.objectCount {
                    return lhs.objectCount > rhs.objectCount
                }
                return lhs.effectiveDisplayName.localizedCaseInsensitiveCompare(rhs.effectiveDisplayName) == .orderedAscending
            case .name:
                let cmp = lhs.effectiveDisplayName.localizedCaseInsensitiveCompare(rhs.effectiveDisplayName)
                if cmp != .orderedSame {
                    return cmp == .orderedAscending
                }
                return lhs.objectCount > rhs.objectCount
            case .timestamp:
                let lhsDate = lhs.mostRecentTimestamp ?? .distantPast
                let rhsDate = rhs.mostRecentTimestamp ?? .distantPast
                if lhsDate != rhsDate {
                    return lhsDate > rhsDate
                }
                return lhs.objectCount > rhs.objectCount
            }
        }
    }
}

/// Pure-Swift reducer for multi-packet `ParcelObjectOwnersReply` (Low 57) streams.
/// Filters empty-parcel zero-UUID sentinels (`00000000-0000-0000-0000-000000000000`
/// with count 0) and coalesces duplicate owner rows across packets.
enum ParcelObjectOwnersReplyReducer {
    private static let zeroUUIDString = "00000000-0000-0000-0000-000000000000"

    static func merge(_ rawEntries: [ParcelObjectOwnerEntry]) -> [ParcelObjectOwnerEntry] {
        var byOwner: [UUID: ParcelObjectOwnerEntry] = [:]
        var orderedIds: [UUID] = []

        for entry in rawEntries {
            if entry.ownerId.uuidString == zeroUUIDString, entry.objectCount == 0 {
                continue
            }
            if var existing = byOwner[entry.ownerId] {
                let mergedTimestamp: Date?
                switch (existing.mostRecentTimestamp, entry.mostRecentTimestamp) {
                case (let lhs?, let rhs?):
                    mergedTimestamp = max(lhs, rhs)
                case (let lhs?, nil):
                    mergedTimestamp = lhs
                case (nil, let rhs?):
                    mergedTimestamp = rhs
                case (nil, nil):
                    mergedTimestamp = nil
                }
                let mergedName = existing.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? entry.displayName
                    : existing.displayName
                existing = ParcelObjectOwnerEntry(
                    ownerId: existing.ownerId,
                    isGroupOwned: existing.isGroupOwned || entry.isGroupOwned,
                    objectCount: existing.objectCount + entry.objectCount,
                    mostRecentTimestamp: mergedTimestamp,
                    displayName: mergedName
                )
                byOwner[entry.ownerId] = existing
            } else {
                byOwner[entry.ownerId] = entry
                orderedIds.append(entry.ownerId)
            }
        }

        return orderedIds.compactMap { byOwner[$0] }
    }
}

// Session 1710 (iOS): parcel rights flag labels and
// ban/allowed request feedback, mirroring Android
// ced67ac7. The 14 flag labels and 3 request strings are
// catalogued x11 (world_parcel_flag_*,
// settings_parcel_admin_*_requested*); resolution is in
// the in-app locale with per-field English degradation.
public enum ParcelFlagLabels {
    private static let entries: [(bit: UInt32, key: L10nKey, english: String)] = [
        (ParcelFlags.allowFly, L10n.World.parcelFlagAllowFly, "Allow Flying"),
        (ParcelFlags.allowTerraform, L10n.World.parcelFlagAllowTerraform, "Allow Edit Terrain"),
        (ParcelFlags.createObjects, L10n.World.parcelFlagCreateObjects, "Allow Anyone to Build"),
        (ParcelFlags.createGroupObjects, L10n.World.parcelFlagCreateGroupObjects, "Allow Group to Build"),
        (ParcelFlags.allowAllObjectEntry, L10n.World.parcelFlagAllowAllObjectEntry, "Allow Object Entry"),
        (ParcelFlags.allowGroupObjectEntry, L10n.World.parcelFlagAllowGroupObjectEntry, "Allow Group Object Entry"),
        (ParcelFlags.allowOtherScripts, L10n.World.parcelFlagAllowOtherScripts, "Allow Scripts (Everyone)"),
        (ParcelFlags.allowGroupScripts, L10n.World.parcelFlagAllowGroupScripts, "Allow Group Scripts"),
        (ParcelFlags.allowLandmark, L10n.World.parcelFlagAllowLandmark, "Allow Creating Landmarks"),
        (ParcelFlags.allowVoiceChat, L10n.World.parcelFlagAllowVoiceChat, "Enable Parcel Voice"),
        (ParcelFlags.restrictPushObject, L10n.World.parcelFlagRestrictPushobject, "Restrict Push"),
        (ParcelFlags.allowDamage, L10n.World.parcelFlagAllowDamage, "Allow Damage (Combat)"),
        (ParcelFlags.useAccessList, L10n.World.parcelFlagUseAccessList, "Restrict Access to Allowed List"),
        (ParcelFlags.useBanList, L10n.World.parcelFlagUseBanList, "Enforce Ban List"),
    ]

    public static func label(bit: UInt32, locale: Locale) -> String? {
        guard let entry = entries.first(where: { $0.bit == bit }) else {
            return nil
        }
        let resolved = entry.key.localized(in: locale)
        if resolved.isEmpty || resolved == entry.key.rawValue {
            return entry.english
        }
        return resolved
    }
}

extension ParcelSnapshot {
    /// Read-only flag labels in `locale`: the 14 Android
    /// ced67ac7 bits localize via ParcelFlagLabels, the
    /// remaining known bits keep their English labels.
    func flagLabels(locale: Locale) -> [String] {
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
            guard (flags & entry.bit) != 0 else { return nil }
            return ParcelFlagLabels.label(bit: entry.bit, locale: locale)
                ?? entry.label
        }
    }
}

public enum ParcelAccessRequestLabels {
    /// Android ced67ac7 feedback. Returns nil for the
    /// unnamed-allowed case, which Android has no string
    /// for; callers keep their generic confirmation.
    public static func message(
        isBan: Bool, name: String, locale: Locale
    ) -> String? {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if trimmed.isEmpty {
            guard isBan else { return nil }
            let resolved = L10n.Parcel.adminBanRequested
                .localized(in: locale)
            return resolved.isEmpty
                || resolved == L10n.Parcel.adminBanRequested.rawValue
                ? "Requested adding resident to Ban list."
                : resolved
        }
        let key = isBan
            ? L10n.Parcel.adminBanRequestedNamed
            : L10n.Parcel.adminAllowedRequestedNamed
        let resolved = key.localized(in: locale)
            .replacingOccurrences(of: "%1$@", with: trimmed)
        if resolved.isEmpty || resolved == key.rawValue
            || resolved.contains("%") {
            return isBan
                ? "Requested adding \(trimmed) to Ban list."
                : "Requested adding \(trimmed) to Allowed list."
        }
        return resolved
    }
}
