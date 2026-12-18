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
    let landingTypeCode: Int
    let userLocation: ParcelDraftVec
    let userLookAt: ParcelDraftVec
    let otherCleanTime: Int
    let passPrice: Int
    let passHours: Double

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
        saleIncludesObjects: Bool = false,
        landingTypeCode: Int = 0,
        userLocation: ParcelDraftVec = .zero,
        userLookAt: ParcelDraftVec = .zero,
        otherCleanTime: Int = 0,
        passPrice: Int = 0,
        passHours: Double = 0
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
        self.landingTypeCode = landingTypeCode
        self.userLocation = userLocation
        self.userLookAt = userLookAt
        self.otherCleanTime = otherCleanTime
        self.passPrice = passPrice
        self.passHours = passHours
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

/// Second Life `LLParcel::ELandingType` values.
public enum ParcelLandingType: Int, CaseIterable, Equatable, Sendable {
    case blocked = 0
    case landingPoint = 1
    case anywhere = 2

    public var label: String {
        switch self {
        case .blocked: return "Blocked"
        case .landingPoint: return "Landing Point"
        case .anywhere: return "Anywhere"
        }
    }

    public static func fromCode(_ code: Int) -> ParcelLandingType {
        ParcelLandingType(rawValue: code) ?? .anywhere
    }
}

/// Pure-Swift helper for mapping raw key-value parcel metadata (matching
/// `SessionBridge.mapParcelSnapshot`) into a `ParcelSnapshot`.
extension ParcelSnapshot {
    static func fromRawFields(
        localId: Int,
        stringForKeys: ([String]) -> String?,
        intForKeys: ([String]) -> Int?,
        doubleForKeys: ([String]) -> Double?,
        boolForKeys: ([String]) -> Bool,
        uuidForKeys: ([String]) -> UUID?,
        vecForKeys: ([String]) -> ParcelDraftVec?
    ) -> ParcelSnapshot {
        let parcelFlags = intForKeys(["flags", "parcelFlags"])
        return ParcelSnapshot(
            localId: localId,
            name: stringForKeys(["name"]) ?? "",
            descriptionText: stringForKeys(["description_", "desc"]) ?? "",
            ownerId: uuidForKeys(["ownerId", "ownerID"]),
            groupId: uuidForKeys(["groupId", "groupID"]),
            isGroupOwned: boolForKeys(["isGroupOwned", "groupOwned"]),
            area: intForKeys(["areaSqm", "area"]),
            flags: parcelFlags,
            musicUrl: stringForKeys(["musicUrl", "musicURL"]),
            mediaUrl: stringForKeys(["mediaUrl", "mediaURL"]),
            maxPrims: intForKeys(["maxPrims", "simWideMaxPrims"]),
            totalPrims: intForKeys(["totalPrims", "simWideTotalPrims"]),
            salePrice: intForKeys(["salePrice"]),
            revision: Int64(intForKeys(["revision", "parcelPropertiesRevision"]) ?? 0),
            estateOwnerId: uuidForKeys(["estateOwnerId", "estateOwnerID"]),
            covenantId: uuidForKeys(["covenantId", "covenantID", "estateCovenantId"]),
            covenantText: stringForKeys(["covenantText", "estateCovenantText", "covenant"]),
            estateName: stringForKeys(["estateName", "estate"]),
            authorizedBuyerId: uuidForKeys(["authorizedBuyerId", "authBuyerId", "saleBuyerId", "authorizedBuyerID"]),
            saleIncludesObjects: boolForKeys(["saleIncludesObjects", "forSaleObjects", "sellWithObjects"])
                || (((parcelFlags ?? 0) & (1 << 16)) != 0),
            landingTypeCode: intForKeys(["landingTypeCode", "landingType"]) ?? 0,
            userLocation: vecForKeys(["userLocation", "landingLocation", "landingPoint"]) ?? .zero,
            userLookAt: vecForKeys(["userLookAt", "landingLookAt"]) ?? .zero,
            otherCleanTime: max(0, intForKeys(["otherCleanTime", "autoReturnMinutes", "autoReturnTime"]) ?? 0),
            passPrice: max(0, intForKeys(["passPrice"]) ?? 0),
            passHours: max(0, doubleForKeys(["passHours"]) ?? 0)
        )
    }
}

/// Source tab for the parcel access-list resident picker.
enum ParcelResidentPickerSource: String, CaseIterable, Equatable, Sendable {
    case nearby = "Nearby"
    case friends = "Friends"
    case people = "People"

    var label: String {
        switch self {
        case .nearby: return "Nearby"
        case .friends: return "Friends"
        case .people: return "People"
        }
    }
}

/// A resident candidate surfaced in `ParcelAccessListSheetView`.
struct ParcelResidentCandidate: Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let subtitle: String
    let alreadyInList: Bool

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? id.uuidString : trimmed
    }
}

/// Pure-Swift resident picker model backed by Nearby residents, Friends, and
/// People directory search results.
enum ParcelResidentPickerModel {
    static func candidates(
        source: ParcelResidentPickerSource,
        query: String,
        friends: [FriendRow],
        nearbyResidents: [NearbyResidentRow],
        peopleResults: [GridSearchPersonResult],
        existingEntryIds: Set<UUID>
    ) -> [ParcelResidentCandidate] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var seen = Set<UUID>()
        var raw: [ParcelResidentCandidate] = []

        switch source {
        case .nearby:
            for resident in nearbyResidents where seen.insert(resident.id).inserted {
                let subtitle: String
                if let distance = resident.distanceMetres {
                    subtitle = String(format: "%.0f m away", max(0, distance))
                } else {
                    subtitle = "Nearby"
                }
                raw.append(ParcelResidentCandidate(
                    id: resident.id,
                    name: resident.name,
                    subtitle: subtitle,
                    alreadyInList: existingEntryIds.contains(resident.id)
                ))
            }
        case .friends:
            for friend in friends where seen.insert(friend.id).inserted {
                raw.append(ParcelResidentCandidate(
                    id: friend.id,
                    name: friend.name,
                    subtitle: friend.online ? "Online" : "Offline",
                    alreadyInList: existingEntryIds.contains(friend.id)
                ))
            }
        case .people:
            for person in peopleResults {
                guard let uuid = UUID(uuidString: person.id.trimmingCharacters(in: .whitespacesAndNewlines)),
                      seen.insert(uuid).inserted
                else { continue }
                let subtitle: String
                if !person.username.isEmpty && person.username.lowercased() != person.displayName.lowercased() {
                    subtitle = person.username
                } else {
                    subtitle = person.isOnline ? "Online" : "Directory"
                }
                raw.append(ParcelResidentCandidate(
                    id: uuid,
                    name: person.displayName,
                    subtitle: subtitle,
                    alreadyInList: existingEntryIds.contains(uuid)
                ))
            }
        }

        guard !trimmedQuery.isEmpty, source != .people else {
            return raw
        }
        return raw.filter { candidate in
            candidate.displayName.lowercased().contains(trimmedQuery)
                || candidate.id.uuidString.lowercased().contains(trimmedQuery)
        }
    }
}
