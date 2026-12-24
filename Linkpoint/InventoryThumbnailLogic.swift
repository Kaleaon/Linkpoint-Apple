// InventoryThumbnailLogic.swift — Pure-Swift AISv3 thumbnail target model,
// eligibility guardrails, and error definitions.
//
// Pure Foundation (no UIKit or `linkpoint_base` imports) so `Package.swift`
// compiles and unit-tests it directly on macOS and Linux.

import Foundation

/// Target for an AISv3 thumbnail read/write operation or `ChangeThumbnailSheetView`.
enum InventoryThumbnailTarget: Identifiable, Equatable, Hashable, Sendable {
    case folder(InventoryFolderInfo)
    case item(InventoryItemInfo)

    var id: UUID {
        switch self {
        case .folder(let folder): return folder.id
        case .item(let item): return item.id
        }
    }

    var name: String {
        switch self {
        case .folder(let folder): return folder.name
        case .item(let item): return item.name
        }
    }

    var thumbnailId: UUID? {
        switch self {
        case .folder(let folder): return LlsdXmlCodec.normalizeThumbnailId(folder.thumbnailId)
        case .item(let item): return LlsdXmlCodec.normalizeThumbnailId(item.thumbnailId)
        }
    }

    var isFolder: Bool {
        if case .folder = self { return true }
        return false
    }
}

/// Specific guardrail rejection reason when an inventory folder or item is
/// ineligible for AISv3 thumbnail updates (mirrors Android `ViewerSession.kt`).
enum InventoryThumbnailRejectionReason: Equatable, Sendable {
    case libraryFolderReadOnly
    case libraryItemReadOnly
    case folderInTrash
    case itemInTrash
    case inventoryLinkReadOnly
    case itemInCurrentOutfit

    var l10nKey: L10nKey {
        switch self {
        case .libraryFolderReadOnly:
            return L10n.Shell.Thumbnail.errorLibraryFolderReadOnly
        case .libraryItemReadOnly:
            return L10n.Shell.Thumbnail.errorLibraryItemReadOnly
        case .folderInTrash:
            return L10n.Shell.Thumbnail.errorFolderInTrash
        case .itemInTrash:
            return L10n.Shell.Thumbnail.errorItemInTrash
        case .inventoryLinkReadOnly:
            return L10n.Shell.Thumbnail.errorInventoryLinkReadOnly
        case .itemInCurrentOutfit:
            return L10n.Shell.Thumbnail.errorItemInCurrentOutfit
        }
    }

    var defaultMessage: String {
        switch self {
        case .libraryFolderReadOnly:
            return "Library folders are read-only and cannot be modified."
        case .libraryItemReadOnly:
            return "Library items are read-only and cannot be modified."
        case .folderInTrash:
            return "Move this folder out of Trash before changing its thumbnail."
        case .itemInTrash:
            return "Move this item out of Trash before changing its thumbnail."
        case .inventoryLinkReadOnly:
            return "Inventory links are read-only and cannot be modified."
        case .itemInCurrentOutfit:
            return "Items in Current Outfit cannot be modified directly."
        }
    }
}

/// Errors thrown by AISv3 thumbnail mutation methods on `CommerceInventoryStore`.
enum InventoryThumbnailError: Error, LocalizedError, Equatable, Sendable {
    case notConnected
    case folderNotFound(UUID)
    case itemNotFound(UUID)
    case ineligible(InventoryThumbnailRejectionReason)
    case invalidCapabilityUrl
    case httpStatus(Int)
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Not connected to a grid."
        case .folderNotFound:
            return "Inventory folder was not found."
        case .itemNotFound:
            return "Inventory item was not found."
        case .ineligible(let reason):
            return reason.defaultMessage
        case .invalidCapabilityUrl:
            return "InventoryAPIv3 capability URL is invalid or blocked by security policy."
        case .httpStatus(let code):
            return "Thumbnail update failed with HTTP \(code)."
        case .networkFailure(let detail):
            return detail.isEmpty ? "Network request failed while updating thumbnail." : detail
        }
    }
}

/// Pure-Swift eligibility guardrails and helpers for AISv3 inventory thumbnail
/// updates, matching Android `ViewerSession.updateInventoryFolderThumbnailAsync`
/// and `updateInventoryItemThumbnailAsync`.
enum InventoryThumbnailLogic {
    /// Returns a rejection reason if `folderId` cannot have its thumbnail
    /// modified, or `nil` when eligible.
    static func folderRejectionReason(
        folderId: UUID,
        in snapshot: InventorySnapshot
    ) -> InventoryThumbnailRejectionReason? {
        if InventorySharePickerPolicy.isLibraryFolder(state: snapshot, folderId: folderId) {
            return .libraryFolderReadOnly
        }
        if snapshot.isInTrashSubtree(folderId) {
            return .folderInTrash
        }
        return nil
    }

    /// Returns a rejection reason if `item` cannot have its thumbnail
    /// modified, or `nil` when eligible.
    static func itemRejectionReason(
        item: InventoryItemInfo,
        in snapshot: InventorySnapshot
    ) -> InventoryThumbnailRejectionReason? {
        if InventorySharePickerPolicy.isLibraryFolder(state: snapshot, folderId: item.parentId) {
            return .libraryItemReadOnly
        }
        if item.isLink {
            return .inventoryLinkReadOnly
        }
        if snapshot.isItemInTrash(item) {
            return .itemInTrash
        }
        if snapshot.isItemInCurrentOutfit(item) {
            return .itemInCurrentOutfit
        }
        return nil
    }

    /// Validates folder eligibility, throwing `InventoryThumbnailError` when
    /// missing or ineligible.
    static func validateFolderThumbnailEdit(
        folderId: UUID,
        in snapshot: InventorySnapshot
    ) throws -> InventoryFolderInfo {
        guard let folder = snapshot.folders[folderId] else {
            throw InventoryThumbnailError.folderNotFound(folderId)
        }
        if let reason = folderRejectionReason(folderId: folderId, in: snapshot) {
            throw InventoryThumbnailError.ineligible(reason)
        }
        return folder
    }

    /// Validates item eligibility, throwing `InventoryThumbnailError` when
    /// missing or ineligible.
    static func validateItemThumbnailEdit(
        itemId: UUID,
        in snapshot: InventorySnapshot
    ) throws -> InventoryItemInfo {
        guard let item = snapshot.findItem(id: itemId) else {
            throw InventoryThumbnailError.itemNotFound(itemId)
        }
        if let reason = itemRejectionReason(item: item, in: snapshot) {
            throw InventoryThumbnailError.ineligible(reason)
        }
        return item
    }

    /// Returns `true` when `target` is eligible for AISv3 thumbnail updates.
    static func canEditThumbnail(
        target: InventoryThumbnailTarget,
        in snapshot: InventorySnapshot
    ) -> Bool {
        switch target {
        case .folder(let folder):
            return snapshot.folders[folder.id] != nil
                && folderRejectionReason(folderId: folder.id, in: snapshot) == nil
        case .item(let item):
            return itemRejectionReason(item: item, in: snapshot) == nil
        }
    }

    /// Returns `true` when `target` (an `InventoryTarget` from `InventoryView`)
    /// is eligible for AISv3 thumbnail updates.
    static func canEditThumbnail(
        inventoryTarget: InventoryTarget,
        in snapshot: InventorySnapshot
    ) -> Bool {
        switch inventoryTarget {
        case .folder(let folder):
            return canEditThumbnail(target: .folder(folder), in: snapshot)
        case .item(let item):
            return canEditThumbnail(target: .item(item), in: snapshot)
        }
    }

    /// Sanitizes a thumbnail upload name for `NewFileAgentInventory` (clamped
    /// to Second Life's 63-character inventory name limit; session 1668:
    /// localized through `labels`, English seam unchanged).
    static func uploadTextureName(
        for targetName: String,
        labels: UploadDefaultAndThumbnailAssetLabels = .english
    ) -> String {
        labels.thumbnailName(targetName: targetName)
    }
}

/// Mirror cycle 1016 (Android 4a689822): outfit remote
/// thumbnail resolution in Official Viewer priority
/// order - server-synced folder thumbnail first, then
/// the legacy texture link inside the outfit folder.
/// A BoM sentinel (IMG_USE_BAKED_*) names no thumbnail
/// texture in either slot: a BoM synced id falls
/// through to the legacy scan, and a BoM legacy
/// candidate continues the scan instead of being
/// fetched/cached as synced provenance. Blank and
/// invisible stay real thumbnail textures. iOS already
/// masked BoM in the synced slot via normalizeThumbnailId
/// (s1880) but had no legacy fall-through at all, so a
/// legacy-only outfit thumbnail never resolved.
/// Touch/single-window shell: resolution only; the
/// lookbook sheet/card rendering is unchanged.
/// UNVERIFIED-ON-APPLE (Linux, no Xcode).
enum OutfitRemoteTexturePolicy {
    static let assetTexture = 0  // ASSET_TEXTURE

    /// Defense for direct callers (Android
    /// resolveOutfitThumbnailBitmap): null/BoM normalize
    /// to cleared, blank/invisible/real pass through.
    static func normalizedRemoteId(_ assetId: UUID?) -> UUID? {
        LlsdXmlCodec.normalizeThumbnailId(assetId)
    }

    static func resolveRemoteTextureId(
        folder: InventoryFolderInfo,
        snapshot: InventorySnapshot
    ) -> UUID? {
        if let synced = normalizedRemoteId(folder.thumbnailId) {
            return synced
        }
        for item in snapshot.items[folder.id] ?? [] {
            let resolved = snapshot.resolveLinkedItem(item)
            if resolved.assetType
                == WearableResolutionPolicy.assetLink {
                continue
            }
            guard snapshot.effectiveAssetType(resolved)
                == assetTexture else {
                continue
            }
            // Android candidate order exactly: resolved
            // non-null id wins, else the item's; a BoM
            // candidate is skipped (scan continues), it
            // does not fall back to the other slot.
            let candidate: UUID?
            if let resolvedId = resolved.assetId,
               resolvedId != AvatarTextureSlots.nullId {
                candidate = resolvedId
            } else if let itemId = item.assetId,
                      itemId != AvatarTextureSlots.nullId {
                candidate = itemId
            } else {
                candidate = nil
            }
            if let assetId = normalizedRemoteId(candidate) {
                return assetId
            }
        }
        return nil
    }
}
