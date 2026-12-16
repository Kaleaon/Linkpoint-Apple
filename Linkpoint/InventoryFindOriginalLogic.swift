// InventoryFindOriginalLogic.swift — Pure-Swift link resolution for Inventory
// "Find Original" (ASSET_LINK = 24, ASSET_LINK_FOLDER = 25) across My Inventory,
// Current Outfit, Trash, and Library, with cycle-safe chain traversal.

import Foundation

/// Resolved target of a "Find Original" lookup.
enum InventoryFindOriginalTarget: Equatable, Sendable {
    case item(InventoryItemInfo)
    case folder(InventoryFolderInfo)

    var id: UUID {
        switch self {
        case .item(let item):
            return item.id
        case .folder(let folder):
            return folder.id
        }
    }

    var isFolder: Bool {
        if case .folder = self {
            return true
        }
        return false
    }

    var displayName: String {
        switch self {
        case .item(let item):
            return item.name
        case .folder(let folder):
            return folder.name
        }
    }
}

/// Reason why a "Find Original" resolution failed with `.broken`.
enum InventoryFindOriginalBrokenReason: Equatable, Sendable {
    case notALink
    case missingTargetId
    case cyclicLink
    case missingTarget

    var userMessage: String {
        switch self {
        case .notALink:
            return "This entry is already an original item, not a link."
        case .missingTargetId:
            return "Original target is missing (broken link)."
        case .cyclicLink:
            return "Cannot find original because this link references itself in a cycle."
        case .missingTarget:
            return "Original item or folder could not be found (it may have been deleted)."
        }
    }
}

/// Outcome of resolving an inventory link (`ASSET_LINK` / `ASSET_LINK_FOLDER`)
/// to its original item or folder.
enum InventoryFindOriginalResult: Equatable, Sendable {
    case resolved(
        target: InventoryFindOriginalTarget,
        containerFolderId: UUID,
        navigationPath: [UUID],
        isInLibrary: Bool
    )
    case notYetLoaded(targetId: UUID, isFolder: Bool)
    case broken(reason: InventoryFindOriginalBrokenReason)
}

/// Cross-screen request to reveal and highlight an original item or folder in
/// `InventoryView` (e.g. triggered from `OutfitsView` or `OutfitLookbookSheetView`).
struct InventoryRevealRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let targetId: UUID
    let isFolder: Bool
    let containerFolderId: UUID?
    let navigationPath: [UUID]
    let isInLibrary: Bool
    let label: String

    init(
        id: UUID = UUID(),
        targetId: UUID,
        isFolder: Bool,
        containerFolderId: UUID?,
        navigationPath: [UUID],
        isInLibrary: Bool,
        label: String
    ) {
        self.id = id
        self.targetId = targetId
        self.isFolder = isFolder
        self.containerFolderId = containerFolderId
        self.navigationPath = navigationPath
        self.isInLibrary = isInLibrary
        self.label = label
    }
}

/// Pure-Swift eligibility and resolution logic for Inventory "Find Original".
enum InventoryFindOriginalLogic {
    /// Second Life `AT_LINK` (item link).
    static let assetLink = 24
    /// Second Life `AT_LINK_FOLDER` (folder link).
    static let assetLinkFolder = 25
    /// Null UUID sentinel (`00000000-0000-0000-0000-000000000000`).
    static let nullUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    /// Maximum hop budget for defensive chain traversal.
    static let maxChainHops = 32

    /// True when `item` is an `ASSET_LINK` (24) or `ASSET_LINK_FOLDER` (25),
    /// regardless of whether it resides in My Inventory, Current Outfit, Trash, or Library.
    static func canFindOriginal(item: InventoryItemInfo) -> Bool {
        item.assetType == assetLink || item.assetType == assetLinkFolder
    }

    /// True when `target` is a link item eligible for "Find Original".
    static func canFindOriginal(target: InventoryTarget) -> Bool {
        switch target {
        case .folder:
            return false
        case .item(let item):
            return canFindOriginal(item: item)
        }
    }

    /// Resolves a link `target` to its original item or folder.
    static func resolveFindOriginal(
        target: InventoryTarget,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil
    ) -> InventoryFindOriginalResult {
        switch target {
        case .folder:
            return .broken(reason: .notALink)
        case .item(let item):
            return resolveFindOriginal(
                item: item,
                in: snapshot,
                librarySnapshot: librarySnapshot
            )
        }
    }

    /// Resolves an `ASSET_LINK` (24) or `ASSET_LINK_FOLDER` (25) item to its
    /// original item or folder across `snapshot` and optional `librarySnapshot`.
    ///
    /// Safely handles:
    /// - Single-hop item links and folder links
    /// - Multi-hop chained links (`link -> link -> original`)
    /// - Self-referential and multi-node cyclic links (returns `.broken(reason: .cyclicLink)`)
    /// - Library targets (via `librarySnapshot` or a Library subtree inside `snapshot`)
    /// - Unloaded inventory folders (returns `.notYetLoaded` when the tree is not fully loaded)
    /// - Broken/deleted/null-UUID targets (returns `.broken`)
    static func resolveFindOriginal(
        item: InventoryItemInfo,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil
    ) -> InventoryFindOriginalResult {
        guard canFindOriginal(item: item) else {
            return .broken(reason: .notALink)
        }

        var current = item
        var visitedIds: Set<UUID> = [item.id]
        var hops = 0

        while hops < maxChainHops {
            hops += 1
            guard let targetId = current.assetId, targetId != nullUUID else {
                return .broken(reason: .missingTargetId)
            }

            if visitedIds.contains(targetId) {
                return .broken(reason: .cyclicLink)
            }
            visitedIds.insert(targetId)

            if current.assetType == assetLinkFolder {
                if let resolved = resolveFolderTarget(
                    folderId: targetId,
                    in: snapshot,
                    librarySnapshot: librarySnapshot
                ) {
                    return resolved
                }
                if hasUnloadedFolders(in: snapshot)
                    || (librarySnapshot.map { hasUnloadedFolders(in: $0) } ?? false) {
                    return .notYetLoaded(targetId: targetId, isFolder: true)
                }
                return .broken(reason: .missingTarget)
            }

            // ASSET_LINK (24): check items in user snapshot, then Library snapshot,
            // and fall back to folder lookup if the target ID is a folder.
            if let nextItem = snapshot.findItem(id: targetId) {
                if canFindOriginal(item: nextItem) {
                    current = nextItem
                    continue
                }
                let inLibrary = isFolderInLibrarySubtree(nextItem.parentId, in: snapshot)
                let path = snapshot.navigationPathTo(nextItem.parentId)
                return .resolved(
                    target: .item(nextItem),
                    containerFolderId: nextItem.parentId,
                    navigationPath: path,
                    isInLibrary: inLibrary
                )
            }

            if let librarySnapshot, let libraryItem = librarySnapshot.findItem(id: targetId) {
                if canFindOriginal(item: libraryItem) {
                    current = libraryItem
                    continue
                }
                let path = librarySnapshot.navigationPathTo(libraryItem.parentId)
                return .resolved(
                    target: .item(libraryItem),
                    containerFolderId: libraryItem.parentId,
                    navigationPath: path,
                    isInLibrary: true
                )
            }

            if let resolvedFolder = resolveFolderTarget(
                folderId: targetId,
                in: snapshot,
                librarySnapshot: librarySnapshot
            ) {
                return resolvedFolder
            }

            if hasUnloadedFolders(in: snapshot)
                || (librarySnapshot.map { hasUnloadedFolders(in: $0) } ?? false) {
                return .notYetLoaded(targetId: targetId, isFolder: false)
            }
            return .broken(reason: .missingTarget)
        }

        return .broken(reason: .cyclicLink)
    }

    /// Resolves a direct (non-link) inventory item ID — useful for worn wearables or
    /// attachments where `WornWearable` already carries the original `itemId`.
    static func resolveDirectItem(
        itemId: UUID,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil
    ) -> InventoryFindOriginalResult {
        guard itemId != nullUUID else {
            return .broken(reason: .missingTargetId)
        }
        if let item = snapshot.findItem(id: itemId) {
            if canFindOriginal(item: item) {
                return resolveFindOriginal(
                    item: item,
                    in: snapshot,
                    librarySnapshot: librarySnapshot
                )
            }
            let inLibrary = isFolderInLibrarySubtree(item.parentId, in: snapshot)
            return .resolved(
                target: .item(item),
                containerFolderId: item.parentId,
                navigationPath: snapshot.navigationPathTo(item.parentId),
                isInLibrary: inLibrary
            )
        }
        if let librarySnapshot, let libraryItem = librarySnapshot.findItem(id: itemId) {
            if canFindOriginal(item: libraryItem) {
                return resolveFindOriginal(
                    item: libraryItem,
                    in: snapshot,
                    librarySnapshot: librarySnapshot
                )
            }
            return .resolved(
                target: .item(libraryItem),
                containerFolderId: libraryItem.parentId,
                navigationPath: librarySnapshot.navigationPathTo(libraryItem.parentId),
                isInLibrary: true
            )
        }
        if hasUnloadedFolders(in: snapshot)
            || (librarySnapshot.map { hasUnloadedFolders(in: $0) } ?? false) {
            return .notYetLoaded(targetId: itemId, isFolder: false)
        }
        return .broken(reason: .missingTarget)
    }

    /// Builds an `InventoryRevealRequest` from a `.resolved` result, or `nil` otherwise.
    static func makeRevealRequest(from result: InventoryFindOriginalResult) -> InventoryRevealRequest? {
        guard case .resolved(
            let target,
            let containerFolderId,
            let navigationPath,
            let isInLibrary
        ) = result else {
            return nil
        }
        return InventoryRevealRequest(
            targetId: target.id,
            isFolder: target.isFolder,
            containerFolderId: containerFolderId,
            navigationPath: navigationPath,
            isInLibrary: isInLibrary,
            label: target.displayName
        )
    }

    // MARK: - Helpers

    private static func resolveFolderTarget(
        folderId: UUID,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot?
    ) -> InventoryFindOriginalResult? {
        if let folder = snapshot.folders[folderId] {
            let containerId = folder.parentId ?? folder.id
            let path = folder.parentId.map { snapshot.navigationPathTo($0) } ?? []
            let inLibrary = isFolderInLibrarySubtree(folder.id, in: snapshot)
            return .resolved(
                target: .folder(folder),
                containerFolderId: containerId,
                navigationPath: path,
                isInLibrary: inLibrary
            )
        }
        if let librarySnapshot, let libraryFolder = librarySnapshot.folders[folderId] {
            let containerId = libraryFolder.parentId ?? libraryFolder.id
            let path = libraryFolder.parentId.map { librarySnapshot.navigationPathTo($0) } ?? []
            return .resolved(
                target: .folder(libraryFolder),
                containerFolderId: containerId,
                navigationPath: path,
                isInLibrary: true
            )
        }
        return nil
    }

    private static func hasUnloadedFolders(in snapshot: InventorySnapshot) -> Bool {
        if snapshot.folders.isEmpty {
            return snapshot.rootId != nil && snapshot.loaded.isEmpty
        }
        for folderId in snapshot.folders.keys where !snapshot.loaded.contains(folderId) {
            return true
        }
        return false
    }

    /// True when `folderId` resides inside a Library folder subtree in `snapshot`
    /// (detected by a top-level folder named "Library" distinct from `snapshot.rootId`).
    private static func isFolderInLibrarySubtree(
        _ folderId: UUID,
        in snapshot: InventorySnapshot
    ) -> Bool {
        var currentId: UUID? = folderId
        var seen: Set<UUID> = []
        while let id = currentId, seen.insert(id).inserted {
            guard let folder = snapshot.folders[id] else {
                break
            }
            if id != snapshot.rootId,
               folder.parentId == nil,
               folder.name.caseInsensitiveCompare("Library") == .orderedSame {
                return true
            }
            currentId = folder.parentId
        }
        return false
    }
}
