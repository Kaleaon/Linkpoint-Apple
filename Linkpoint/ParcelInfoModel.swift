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
        estateOwnerId: UUID? = nil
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
