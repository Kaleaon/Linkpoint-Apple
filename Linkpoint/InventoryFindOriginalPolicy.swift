import Foundation

// MARK: - Find Original resolution (mirror cycle 675, iOS)
//
// Android PR #1086 (head 1b80152c, merge f32a5a38) added Find
// Original for inventory links: `canFindOriginal` on every
// AT_LINK (24) / AT_LINK_FOLDER (25) item -- including links in
// Current Outfit, Trash and Library -- plus the pure
// `resolveFindOriginal` / `resolveRevealTargetById` outcomes the
// action sheet and Outfits jump consume. This is that pure half
// in iOS parameters; the sheet row, scroll/highlight and Outfits
// button are queued wiring (no Places/inventory view claimed).
//
// Credited prior work, not duplicated: `InventoryItemInfo.isLink`
// (InventoryTabsSharingPolicy), `InventorySnapshot.resolveLinkedItem`
// / `linkTargetId` / `findItem` (Inventory.swift, AT_LINK chains
// cycle-safe via WearableResolutionPolicy).
//
// Apple snapshot has no libraryRootId/libraryOwnerId fields yet,
// so they are explicit parameters (nil = no Library tree, the
// current iOS state) instead of a faked snapshot field; the
// Library verdicts follow Android Models.kt exactly when the
// bridge supplies them. One Android defect is not copied: its
// folder-link branch only reports notYetLoaded when the folder
// skeleton is completely empty, so a missing target folder
// during an incomplete crawl reads as broken; here a valid
// missing folder id is notYetLoaded whenever the crawl is
// incomplete, matching the item-link branch.
//
// iOS parameters: value-type outcome for the single-window touch
// inventory sheet -- resolved carries the navigation path the
// NavigationStack should adopt (below the personal or Library
// root) and isLibrary picks the Library tab; notYetLoaded asks
// the crawler to keep going instead of showing a broken-link
// alert; broken is VoiceOver-readable failure, never colour
// alone. No lifecycle assumption: resolution is a pure function
// of the snapshot handed in. UNVERIFIED-ON-APPLE.
//
// Mirror cycle 676: the sheet row is wired (InventoryView
// inventory_sheet_find_original); `presentation(for:linkName:)`
// maps a resolution to what the single-window touch sheet does
// next -- navigate + highlight/scroll, or a readable message.
// A Library original is reported, not navigated to the wrong
// (personal) root, until the bridge supplies Library fields and
// a Library tab exists to adopt the path.

/// Pure outcome of a Find Original / reveal request.
enum FindOriginalResolution: Equatable {
    /// Target exists in the snapshot; navigate `navigationPath`
    /// (folder ids below the personal/Library root) and reveal
    /// `targetId` there.
    case resolved(targetId: UUID, isFolder: Bool, isLibrary: Bool,
                  navigationPath: [UUID])
    /// Target id is valid but not loaded while the folder crawl
    /// is still incomplete.
    case notYetLoaded(targetId: UUID?, isFolder: Bool)
    /// Target is missing after a complete crawl, cyclic, or has
    /// no valid UUID.
    case broken(targetId: UUID?, isFolder: Bool)
}

/// What the inventory sheet does with a resolution (cycle 676).
enum FindOriginalPresentation: Equatable {
    /// Adopt `navigationPath`, highlight and scroll to target.
    case navigate(targetId: UUID, isFolder: Bool, navigationPath: [UUID])
    /// Original lives in Library; no Library tab to reveal it in
    /// yet, so say so instead of navigating the personal tree.
    case libraryUnsupported(message: String)
    /// Crawl incomplete; keep loading, retry later.
    case stillLoading(message: String)
    /// Complete crawl / cycle / invalid id: readable failure.
    case brokenLink(message: String)
}

enum InventoryFindOriginalPolicy {
    static let assetLink = 24
    static let assetLinkFolder = 25
    static let zeroUuid = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0,
                                      0, 0, 0, 0, 0, 0, 0, 0))

    /// Android `canFindOriginal = item.isLink`: every link and
    /// folder link, wherever it lives (Current Outfit, Trash and
    /// Library included); folders and plain items never.
    static func canFindOriginal(_ item: InventoryItemInfo) -> Bool {
        item.isLink
    }

    /// Android `resolveFindOriginal`. `isCrawlComplete` defaults
    /// to every known folder being loaded (Android: personal
    /// unloaded count plus Library unloaded count both zero).
    static func resolve(
        state: InventorySnapshot,
        item: InventoryItemInfo,
        libraryRootId: UUID? = nil,
        libraryOwnerId: UUID? = nil,
        isCrawlComplete: Bool? = nil
    ) -> FindOriginalResolution {
        let crawlComplete = isCrawlComplete
            ?? state.folders.keys.allSatisfy { state.loaded.contains($0) }
        switch item.assetType {
        case assetLinkFolder:
            if let targetId = item.assetId,
               let folder = state.folders[targetId] {
                let path = folder.parentId.map {
                    navigationPath(state: state, to: $0,
                                   libraryRootId: libraryRootId)
                } ?? []
                return .resolved(
                    targetId: targetId, isFolder: true,
                    isLibrary: isLibraryFolder(state: state,
                                               folderId: targetId,
                                               libraryRootId: libraryRootId),
                    navigationPath: path)
            }
            let missingId = item.assetId
            if let missingId, missingId != zeroUuid, !crawlComplete {
                return .notYetLoaded(targetId: missingId, isFolder: true)
            }
            return .broken(targetId: missingId, isFolder: true)
        case assetLink:
            let resolved = state.resolveLinkedItem(item)
            if resolved.id != item.id,
               resolved.assetType == assetLinkFolder {
                return resolve(state: state, item: resolved,
                               libraryRootId: libraryRootId,
                               libraryOwnerId: libraryOwnerId,
                               isCrawlComplete: crawlComplete)
            }
            if resolved.id != item.id, !resolved.isLink {
                return .resolved(
                    targetId: resolved.id, isFolder: false,
                    isLibrary: isLibraryItem(state: state, item: resolved,
                                             libraryRootId: libraryRootId,
                                             libraryOwnerId: libraryOwnerId),
                    navigationPath: navigationPath(
                        state: state, to: resolved.parentId,
                        libraryRootId: libraryRootId))
            }
            let missingId = resolved.assetId
            let invalidOrCycle = missingId == nil
                || missingId == zeroUuid
                || missingId == resolved.id
                || (missingId.map { state.findItem(id: $0) != nil } ?? false)
            if invalidOrCycle || crawlComplete {
                return .broken(targetId: missingId, isFolder: false)
            }
            return .notYetLoaded(targetId: missingId, isFolder: false)
        default:
            // Plain item (Outfits/worn reveal): reveal itself.
            return .resolved(
                targetId: state.linkTargetId(item), isFolder: false,
                isLibrary: isLibraryItem(state: state, item: item,
                                         libraryRootId: libraryRootId,
                                         libraryOwnerId: libraryOwnerId),
                navigationPath: navigationPath(
                    state: state, to: item.parentId,
                    libraryRootId: libraryRootId))
        }
    }

    /// Android `resolveRevealTargetById`: resolve a bare item id
    /// (worn wearable/attachment, saved outfit entry) to its
    /// reveal target.
    static func resolveRevealTargetById(
        state: InventorySnapshot,
        itemId: UUID,
        libraryRootId: UUID? = nil,
        libraryOwnerId: UUID? = nil,
        isCrawlComplete: Bool? = nil
    ) -> FindOriginalResolution {
        if itemId == zeroUuid {
            return .broken(targetId: itemId, isFolder: false)
        }
        if let found = state.findItem(id: itemId) {
            return resolve(state: state, item: found,
                           libraryRootId: libraryRootId,
                           libraryOwnerId: libraryOwnerId,
                           isCrawlComplete: isCrawlComplete)
        }
        let crawlComplete = isCrawlComplete
            ?? state.folders.keys.allSatisfy { state.loaded.contains($0) }
        return crawlComplete
            ? .broken(targetId: itemId, isFolder: false)
            : .notYetLoaded(targetId: itemId, isFolder: false)
    }

    /// Cycle 676 sheet presentation for a resolution.
    static func presentation(for resolution: FindOriginalResolution, linkName: String) -> FindOriginalPresentation {
        switch resolution {
        case .resolved(let targetId, let isFolder, let isLibrary, let navigationPath):
            if isLibrary {
                return .libraryUnsupported(message: "The original of \(linkName) is in the Library, which cannot be opened here yet.")
            }
            return .navigate(targetId: targetId, isFolder: isFolder, navigationPath: navigationPath)
        case .notYetLoaded:
            return .stillLoading(message: "The original of \(linkName) has not loaded yet. Try again once inventory finishes loading.")
        case .broken:
            return .brokenLink(message: "The original of \(linkName) could not be found. The link may be broken.")
        }
    }

    /// Android `isLibraryFolder`: the Library root or any folder
    /// in its subtree (parent walk, cycle-safe).
    static func isLibraryFolder(state: InventorySnapshot,
                                folderId: UUID,
                                libraryRootId: UUID?) -> Bool {
        guard let libraryRootId else { return false }
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let cur = current, visited.insert(cur).inserted {
            if cur == libraryRootId { return true }
            current = state.folders[cur]?.parentId
        }
        return false
    }

    /// Android `isLibraryItem`: parent in the Library subtree, or
    /// parent folder unknown and owner is the Library owner.
    static func isLibraryItem(state: InventorySnapshot,
                              item: InventoryItemInfo,
                              libraryRootId: UUID?,
                              libraryOwnerId: UUID?) -> Bool {
        if isLibraryFolder(state: state, folderId: item.parentId,
                           libraryRootId: libraryRootId) {
            return true
        }
        return state.folders[item.parentId] == nil
            && libraryOwnerId != nil
            && item.ownerId == libraryOwnerId
    }

    /// Android `navigationPathTo`: folder ids from immediately
    /// below the personal (or Library) root down to `folderId`.
    static func navigationPath(state: InventorySnapshot,
                               to folderId: UUID,
                               libraryRootId: UUID?) -> [UUID] {
        if folderId == state.rootId || folderId == libraryRootId {
            return []
        }
        var chain: [UUID] = []
        var current: UUID? = folderId
        var visited = Set<UUID>()
        while let cur = current, cur != state.rootId,
              cur != libraryRootId, visited.insert(cur).inserted {
            guard let folder = state.folders[cur] else { break }
            chain.append(folder.id)
            current = folder.parentId
        }
        return chain.reversed()
    }
}
