// ParcelInfoModel.swift — Pure-Swift snapshot of live `session.parcel`
// metadata for read-only `ParcelInfoView` (`MoreScreen.parcel` and the
// docked `parcel` panel) and `ParcelAdminGatingPolicy` integration.

import Foundation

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
    let flags: Int?
    let musicUrl: String?
    let mediaUrl: String?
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
        flags: Int? = nil,
        musicUrl: String? = nil,
        mediaUrl: String? = nil,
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

    /// Second Life `PF_FOR_SALE` bit (`1 << 7`) or a positive sale price.
    var isForSale: Bool {
        let flagForSale = ((flags ?? 0) & (1 << 7)) != 0
        let hasPrice = (salePrice ?? 0) > 0
        return flagForSale || hasPrice
    }

    /// Second Life `PF_FOR_SALE_OBJECTS` bit (`1 << 16`) or explicit flag.
    var includesObjectsInSale: Bool {
        saleIncludesObjects || (((flags ?? 0) & (1 << 16)) != 0)
    }

    /// Second Life `PF_ALLOW_DEED_TO_GROUP` bit (`1 << 24`).
    var allowsDeedToGroup: Bool {
        ((flags ?? 0) & (1 << 24)) != 0
    }

    /// Second Life `PF_CONTRIBUTE_WITH_DEED` bit (`1 << 29`).
    var defaultContributeWithDeed: Bool {
        ((flags ?? 0) & (1 << 29)) != 0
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
        let known: [(bit: Int, label: String)] = [
            (1 << 0, "Allow Fly"),
            (1 << 1, "Allow Scripts"),
            (1 << 3, "Allow Landmark"),
            (1 << 5, "Safe (No Damage)"),
            (1 << 6, "Allow Create Objects"),
            (1 << 7, "For Sale"),
            (1 << 9, "Use Access Group"),
            (1 << 10, "Use Access List"),
            (1 << 11, "Use Ban List"),
            (1 << 12, "Use Pass List"),
            (1 << 13, "Show in Search"),
            (1 << 15, "Allow Voice"),
            (1 << 20, "Mature / Moderate"),
            (1 << 21, "Restrict Push"),
            (1 << 25, "Allow Group Scripts"),
            (1 << 26, "Allow Group Objects"),
        ]
        return known.compactMap { entry in
            (flags & entry.bit) != 0 ? entry.label : nil
        }
    }
}

/// Second Life parcel sale flag bits (`llparcelflags.h`).
public enum ParcelSaleFlags {
    /// `PF_FOR_SALE` (`1 << 7`).
    public static let forSale: Int = 1 << 7
    /// `PF_FOR_SALE_OBJECTS` (`1 << 16`).
    public static let forSaleObjects: Int = 1 << 16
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
