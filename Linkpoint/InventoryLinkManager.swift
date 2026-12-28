// InventoryLinkManager.swift — Pure-Swift reverse-link scanner, broken-link classifier,
// and cancellable create-before-delete bulk link coordinator (parity with Linkpoint-Android
// PR #1777 `InventoryLinkManager.kt`).

import Foundation

/// Scope filter for the Broken Links view in Link Manager.
enum BrokenLinkScope: String, CaseIterable, Equatable, Hashable, Sendable {
    case myOutfits
    case allInventory
}

/// Classification of why an inventory link is considered broken.
enum BrokenLinkReason: Equatable, Hashable, Sendable {
    case nullOrZeroTarget
    case selfOrCycle
    case targetMissing
}

/// A reverse-link match pointing to a target item or folder UUID.
struct LinkMatch: Identifiable, Equatable, Sendable {
    let linkItem: InventoryItemInfo
    let parentFolderId: UUID
    let parentFolderName: String
    let folderBreadcrumb: String
    let isInCurrentOutfit: Bool
    let isInLibrary: Bool
    let isInMyOutfits: Bool
    let preservesWearableLayerOrder: Bool

    var id: UUID { linkItem.id }

    /// True when this link can be safely replaced or deleted in bulk operations.
    var isMutableInBulk: Bool {
        !isInCurrentOutfit && !isInLibrary
    }
}

/// A confirmed dangling `AT_LINK` or `AT_LINK_FOLDER` entry.
struct BrokenLinkEntry: Identifiable, Equatable, Sendable {
    let linkItem: InventoryItemInfo
    let missingTargetId: UUID?
    let isFolderLink: Bool
    let parentFolderId: UUID
    let parentFolderName: String
    let folderBreadcrumb: String
    let isInCurrentOutfit: Bool
    let isInLibrary: Bool
    let isInMyOutfits: Bool
    let reason: BrokenLinkReason

    var id: UUID { linkItem.id }

    /// True when this broken link can be safely deleted in bulk operations.
    var isDeletableInBulk: Bool {
        !isInCurrentOutfit && !isInLibrary
    }
}

/// Incremental progress snapshot emitted between folder batch chunks.
struct LinkBulkProgress: Equatable, Sendable {
    let completedFolders: Int
    let totalFolders: Int
    let succeededCount: Int
    let skippedCount: Int
    let failedCount: Int
    let currentFolderName: String?

    init(
        completedFolders: Int,
        totalFolders: Int,
        succeededCount: Int,
        skippedCount: Int,
        failedCount: Int,
        currentFolderName: String? = nil
    ) {
        self.completedFolders = completedFolders
        self.totalFolders = totalFolders
        self.succeededCount = succeededCount
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.currentFolderName = currentFolderName
    }
}

/// Structured failure kind for a bulk inventory link operation.
enum LinkBulkFailureKind: Equatable, Hashable, Sendable {
    case partialCreate
    case createFailed
    case partialDelete
    case removeOldFailed
    case deleteFailed
    case unexpectedDeleteFailed
    case unexpectedReplaceFailed
}

/// Pure-Swift typed failure entry for `LinkBulkOperationResult`, preserving raw English
/// `debugMessage` for telemetry/logs while allowing localized UI formatting.
struct LinkBulkOperationError: Equatable, Sendable {
    let kind: LinkBulkFailureKind
    let folderId: UUID?
    let folderName: String?
    let detail: String?

    init(
        kind: LinkBulkFailureKind,
        folderId: UUID? = nil,
        folderName: String? = nil,
        detail: String? = nil
    ) {
        self.kind = kind
        self.folderId = folderId
        self.folderName = folderName
        self.detail = detail
    }

    /// Raw English diagnostic message preserved for telemetry logs and bug reports.
    var debugMessage: String {
        if let detail, !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return detail
        }
        let target = folderName ?? folderId?.uuidString ?? "folder"
        switch kind {
        case .partialCreate:
            return "Partial link creation failure in \(target)"
        case .createFailed:
            return "Could not create replacement links in \(target)"
        case .partialDelete:
            return "Partial link delete failure in \(target)"
        case .removeOldFailed:
            return "Could not remove old links in \(target)"
        case .deleteFailed:
            return "Could not delete links in \(target)"
        case .unexpectedDeleteFailed:
            return "Link deletion failed"
        case .unexpectedReplaceFailed:
            return "Link replacement failed"
        }
    }
}

/// Exact terminal outcome for a bulk link replace or delete operation.
struct LinkBulkOperationResult: Equatable, Sendable {
    let succeededCount: Int
    let skippedCount: Int
    let failedCount: Int
    let cancelled: Bool
    let affectedFolderIds: Set<UUID>
    let errors: [LinkBulkOperationError]

    init(
        succeededCount: Int,
        skippedCount: Int,
        failedCount: Int,
        cancelled: BooleanLiteralType = false,
        affectedFolderIds: Set<UUID> = [],
        errors: [LinkBulkOperationError] = []
    ) {
        self.succeededCount = succeededCount
        self.skippedCount = skippedCount
        self.failedCount = failedCount
        self.cancelled = cancelled
        self.affectedFolderIds = affectedFolderIds
        self.errors = errors
    }
}

/// Segmented tabs inside `InventoryLinkManagerSheetView`.
enum LinkManagerTab: String, CaseIterable, Equatable, Hashable, Sendable {
    case findLinks
    case replace
    case brokenLinks
}

/// Source item or folder descriptor passed into `InventoryLinkManagerSheetView`.
struct LinkManagerSource: Equatable, Hashable, Sendable {
    let targetId: UUID
    let displayName: String
    let folderBreadcrumb: String
    let isFolder: Bool
    let isBrokenSource: Bool
    let assetType: Int

    init(
        targetId: UUID,
        displayName: String,
        folderBreadcrumb: String,
        isFolder: Bool = false,
        isBrokenSource: Bool = false,
        assetType: Int = InventoryLinkScanner.assetClothing
    ) {
        self.targetId = targetId
        self.displayName = displayName
        self.folderBreadcrumb = folderBreadcrumb
        self.isFolder = isFolder
        self.isBrokenSource = isBrokenSource
        self.assetType = assetType
    }
}

/// Launch configuration for opening `InventoryLinkManagerSheetView` from Inventory or Outfits.
struct LinkManagerLaunchRequest: Identifiable, Equatable, Sendable {
    let id: UUID
    let initialTab: LinkManagerTab
    let source: LinkManagerSource?
    let initialBrokenScope: BrokenLinkScope

    init(
        id: UUID = UUID(),
        initialTab: LinkManagerTab = .findLinks,
        source: LinkManagerSource? = nil,
        initialBrokenScope: BrokenLinkScope = .myOutfits
    ) {
        self.id = id
        self.initialTab = initialTab
        self.source = source
        self.initialBrokenScope = initialBrokenScope
    }
}

/// Progress snapshot for on-demand inventory folder crawling before broken-link auditing.
struct InventoryLinkCrawlProgress: Equatable, Sendable {
    let completedFolders: Int
    let totalFolders: Int
    let isCrawling: Bool
    let isComplete: Bool
    let errorCount: Int

    init(
        completedFolders: Int = 0,
        totalFolders: Int = 0,
        isCrawling: Bool = false,
        isComplete: Bool = false,
        errorCount: Int = 0
    ) {
        self.completedFolders = completedFolders
        self.totalFolders = totalFolders
        self.isCrawling = isCrawling
        self.isComplete = isComplete
        self.errorCount = errorCount
    }
}

/// Optional structured error thrown by a transport when only a subset of replacement links
/// in a folder batch were created.
struct InventoryLinkPartialCreateError: Error, Sendable {
    let createdIds: [UUID?]
    let detail: String?

    init(createdIds: [UUID?], detail: String? = nil) {
        self.createdIds = createdIds
        self.detail = detail
    }
}

/// Pure, on-demand reverse-link scanner and broken-link classifier over loaded
/// `InventorySnapshot` entries. Intentionally does not add a persistent reverse-link map
/// to `InventorySnapshot`.
enum InventoryLinkScanner {
    static let assetClothing = 5
    static let assetBodyPart = 13
    static let assetLink = 24
    static let assetLinkFolder = 25
    static let invTypeWearable = 18
    static let folderTypeMyOutfits = 48
    static let maxChainHops = 32
    static let nullUUID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// True when `item` is an `AT_LINK` (24) or `AT_LINK_FOLDER` (25).
    static func isLink(_ item: InventoryItemInfo) -> Bool {
        item.assetType == assetLink || item.assetType == assetLinkFolder
    }

    /// Scan all currently loaded personal and Library folders and return every `AT_LINK` or
    /// `AT_LINK_FOLDER` item pointing to `targetId` (directly via `assetId`, via resolved chain
    /// target, or by exact broken-link `item.id` when `targetId` is a broken link with null/zero
    /// `assetId`).
    static func findAllLinks(
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil,
        targetId: UUID
    ) -> [LinkMatch] {
        let myOutfitsId = snapshot.myOutfitsFolderId()
        var matches: [LinkMatch] = []
        var seenLinkIds = Set<UUID>()
        var breadcrumbCache: [UUID: String] = [:]

        func scanSnapshot(_ sourceSnapshot: InventorySnapshot, forceLibrary: Bool) {
            for (folderId, folderItems) in sourceSnapshot.items {
                for item in folderItems {
                    guard isLink(item) else { continue }
                    let pointsToTarget: Bool
                    switch item.assetType {
                    case assetLinkFolder:
                        pointsToTarget = item.assetId == targetId || item.id == targetId
                    case assetLink:
                        let resolvedTarget = resolveLinkChainTargetId(
                            for: item,
                            in: snapshot,
                            librarySnapshot: librarySnapshot
                        )
                        let hasEmptyTarget = item.assetId == nil || item.assetId == nullUUID
                        pointsToTarget = item.assetId == targetId
                            || resolvedTarget == targetId
                            || (hasEmptyTarget && item.id == targetId)
                    default:
                        pointsToTarget = false
                    }
                    guard pointsToTarget else { continue }
                    guard seenLinkIds.insert(item.id).inserted else { continue }

                    let parentId = item.parentId
                    let parentName = nonBlankName(sourceSnapshot.folders[parentId]?.name)
                        ?? nonBlankName(sourceSnapshot.folders[folderId]?.name)
                        ?? "Inventory"
                    let breadcrumb: String
                    if let cached = breadcrumbCache[parentId] {
                        breadcrumb = cached
                    } else {
                        let computed = folderBreadcrumb(in: sourceSnapshot, folderId: parentId)
                        breadcrumbCache[parentId] = computed
                        breadcrumb = computed
                    }
                    let inCof = !forceLibrary && snapshot.isItemInCurrentOutfit(item)
                    let inLib = forceLibrary || isLibraryFolder(parentId, in: sourceSnapshot)
                    let inMyOutfits = !inLib
                        && myOutfitsId.map { snapshot.isInSubtree(parentId, $0) } ?? false

                    matches.append(
                        LinkMatch(
                            linkItem: item,
                            parentFolderId: parentId,
                            parentFolderName: parentName,
                            folderBreadcrumb: breadcrumb,
                            isInCurrentOutfit: inCof,
                            isInLibrary: inLib,
                            isInMyOutfits: inMyOutfits,
                            preservesWearableLayerOrder: hasStackableWearableLayerOrder(item)
                        )
                    )
                }
            }
        }

        scanSnapshot(snapshot, forceLibrary: false)
        if let librarySnapshot {
            scanSnapshot(librarySnapshot, forceLibrary: true)
        }

        matches.sort { lhs, rhs in
            let leftProtected = lhs.isInCurrentOutfit || lhs.isInLibrary
            let rightProtected = rhs.isInCurrentOutfit || rhs.isInLibrary
            if leftProtected != rightProtected {
                return !leftProtected && rightProtected
            }
            if lhs.isInMyOutfits != rhs.isInMyOutfits {
                return lhs.isInMyOutfits && !rhs.isInMyOutfits
            }
            let leftCrumb = lhs.folderBreadcrumb.lowercased()
            let rightCrumb = rhs.folderBreadcrumb.lowercased()
            if leftCrumb != rightCrumb {
                return leftCrumb < rightCrumb
            }
            let leftName = lhs.linkItem.name.lowercased()
            let rightName = rhs.linkItem.name.lowercased()
            if leftName != rightName {
                return leftName < rightName
            }
            return lhs.linkItem.id.uuidString < rhs.linkItem.id.uuidString
        }
        return matches
    }

    /// Scan loaded personal folders in `snapshot` and return confirmed broken `AT_LINK` and
    /// `AT_LINK_FOLDER` entries matching `scope`.
    ///
    /// Safety guardrail: when `isCrawlComplete` is `false`, an unresolved link is NEVER marked
    /// broken unless its `assetId` is nil, `nullUUID`, self-referencing, or part of a cycle.
    static func findBrokenLinks(
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil,
        scope: BrokenLinkScope,
        isCrawlComplete: Bool
    ) -> [BrokenLinkEntry] {
        let myOutfitsId = snapshot.myOutfitsFolderId()
        var broken: [BrokenLinkEntry] = []
        var seenLinkIds = Set<UUID>()
        var breadcrumbCache: [UUID: String] = [:]

        for (folderId, folderItems) in snapshot.items {
            if isLibraryFolder(folderId, in: snapshot) { continue }
            for item in folderItems {
                guard isLink(item) else { continue }
                let parentId = item.parentId
                if isLibraryFolder(parentId, in: snapshot) { continue }

                let inMyOutfits = myOutfitsId.map { snapshot.isInSubtree(parentId, $0) } ?? false
                if scope == .myOutfits && !inMyOutfits { continue }

                guard let reason = classifyBrokenLink(
                    item,
                    in: snapshot,
                    librarySnapshot: librarySnapshot,
                    isCrawlComplete: isCrawlComplete
                ) else {
                    continue
                }
                guard seenLinkIds.insert(item.id).inserted else { continue }

                let parentName = nonBlankName(snapshot.folders[parentId]?.name)
                    ?? nonBlankName(snapshot.folders[folderId]?.name)
                    ?? "Inventory"
                let breadcrumb: String
                if let cached = breadcrumbCache[parentId] {
                    breadcrumb = cached
                } else {
                    let computed = folderBreadcrumb(in: snapshot, folderId: parentId)
                    breadcrumbCache[parentId] = computed
                    breadcrumb = computed
                }
                let inCof = snapshot.isItemInCurrentOutfit(item)

                broken.append(
                    BrokenLinkEntry(
                        linkItem: item,
                        missingTargetId: item.assetId,
                        isFolderLink: item.assetType == assetLinkFolder,
                        parentFolderId: parentId,
                        parentFolderName: parentName,
                        folderBreadcrumb: breadcrumb,
                        isInCurrentOutfit: inCof,
                        isInLibrary: false,
                        isInMyOutfits: inMyOutfits,
                        reason: reason
                    )
                )
            }
        }

        broken.sort { lhs, rhs in
            if lhs.isInCurrentOutfit != rhs.isInCurrentOutfit {
                return !lhs.isInCurrentOutfit && rhs.isInCurrentOutfit
            }
            if lhs.isInMyOutfits != rhs.isInMyOutfits {
                return lhs.isInMyOutfits && !rhs.isInMyOutfits
            }
            let leftCrumb = lhs.folderBreadcrumb.lowercased()
            let rightCrumb = rhs.folderBreadcrumb.lowercased()
            if leftCrumb != rightCrumb {
                return leftCrumb < rightCrumb
            }
            let leftName = lhs.linkItem.name.lowercased()
            let rightName = rhs.linkItem.name.lowercased()
            if leftName != rightName {
                return leftName < rightName
            }
            return lhs.linkItem.id.uuidString < rhs.linkItem.id.uuidString
        }
        return broken
    }

    /// Build the `AisLinkRequest` for replacing `existingLink` with a link to `replacementTarget`,
    /// preserving `@<type_code><layer_index>` descriptions on stackable wearable links.
    static func buildReplacementLinkRequest(
        existingLink: InventoryItemInfo,
        replacementTarget: InventoryItemInfo
    ) -> AisLinkRequest {
        let resolvedInvType: Int
        if replacementTarget.assetType == assetClothing
            || replacementTarget.assetType == assetBodyPart {
            resolvedInvType = invTypeWearable
        } else {
            resolvedInvType = replacementTarget.invType
        }
        let preservedDescription = resolveReplacementDescription(
            existingLink: existingLink,
            replacementTarget: replacementTarget
        )
        return AisLinkRequest(
            targetId: replacementTarget.id.uuidString.lowercased(),
            assetType: assetLink,
            invType: resolvedInvType,
            name: replacementTarget.name,
            description: preservedDescription
        )
    }

    /// True when `link` carries a valid stackable `@<type_code><layer_index>` layer-order token.
    static func hasStackableWearableLayerOrder(_ link: InventoryItemInfo) -> Bool {
        guard let parsed = WearableLayerOrderCodec.parse(link.description) else { return false }
        return parsed.wearableType.allowsMultipleLayers
    }

    /// Resolve the description to store on the replacement link: preserves a valid stackable
    /// `@<type_code><layer_index>` ordering token from `existingLink`, otherwise falls back to
    /// `replacementTarget`'s description. Routed through
    /// `WearableLayerOrderPlanner.resolveLinkDescription` (mirror
    /// cycle 1195) so replacement links share the planner's
    /// stackable-slot / valid-token / fallback contract with
    /// outfit saves: the parsed slot gates stackability, the
    /// trimmed existing token is the COF description, and no
    /// desired plan overrides it.
    static func resolveReplacementDescription(
        existingLink: InventoryItemInfo,
        replacementTarget: InventoryItemInfo
    ) -> String {
        WearableLayerOrderPlanner.resolveLinkDescription(
            slot: WearableLayerOrderCodec
                .parse(existingLink.description)?.wearableType,
            targetId: replacementTarget.id,
            desiredDescriptions: [:],
            cofLinkDescription: existingLink.description
                .trimmingCharacters(in: .whitespacesAndNewlines),
            fallbackDescription: replacementTarget.description)
    }

    /// Build a human-readable breadcrumb path (`Folder / Subfolder`) for `folderId`, omitting the
    /// personal inventory root when child segments exist (matching Android `InventoryLinkScanner`).
    static func folderBreadcrumb(in snapshot: InventorySnapshot, folderId: UUID) -> String {
        var parts: [String] = []
        var visited = Set<UUID>()
        var current: UUID? = folderId
        while let id = current, visited.insert(id).inserted {
            guard let folder = snapshot.folders[id] else { break }
            if id == snapshot.rootId && !parts.isEmpty { break }
            parts.append(nonBlankName(folder.name) ?? "Inventory")
            current = folder.parentId
        }
        guard !parts.isEmpty else { return "Inventory" }
        return parts.reversed().joined(separator: " / ")
    }

    /// True when `folderId` resides inside a Library folder subtree in `snapshot`
    /// (detected by a top-level folder named "Library" distinct from `snapshot.rootId`).
    static func isLibraryFolder(_ folderId: UUID, in snapshot: InventorySnapshot) -> Bool {
        var currentId: UUID? = folderId
        var seen = Set<UUID>()
        while let id = currentId, seen.insert(id).inserted {
            guard let folder = snapshot.folders[id] else { break }
            if id != snapshot.rootId,
               folder.parentId == nil,
               folder.name.caseInsensitiveCompare("Library") == .orderedSame {
                return true
            }
            currentId = folder.parentId
        }
        return false
    }

    /// True when every known folder in `snapshot` has been fetched.
    static func isInventoryCrawlComplete(in snapshot: InventorySnapshot) -> Bool {
        if snapshot.folders.isEmpty {
            return snapshot.rootId == nil || !snapshot.loaded.isEmpty
        }
        return InventoryDeepSearchLogic.unloadedFolderIds(in: snapshot).isEmpty
    }

    /// Build a `LinkManagerSource` from an inventory item or link in `snapshot`.
    static func linkManagerSource(
        for item: InventoryItemInfo,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil
    ) -> LinkManagerSource {
        let itemIsLink = isLink(item)
        let resolved: InventoryItemInfo
        if itemIsLink {
            resolved = snapshot.resolveLinkedItem(item)
        } else {
            resolved = item
        }
        let isBroken: Bool
        if !itemIsLink {
            isBroken = false
        } else if item.assetType == assetLinkFolder {
            let folderTarget = item.assetId
            let existsInPersonal = folderTarget.map { snapshot.folders[$0] != nil } ?? false
            let existsInLibrary = folderTarget.map { librarySnapshot?.folders[$0] != nil } ?? false
            isBroken = !(existsInPersonal || existsInLibrary)
        } else {
            isBroken = resolved.id == item.id
                && (item.assetId.flatMap { librarySnapshot?.findItem(id: $0) } == nil)
        }

        let targetId: UUID
        switch item.assetType {
        case assetLinkFolder:
            targetId = item.assetId ?? item.id
        case assetLink:
            targetId = resolveLinkChainTargetId(
                for: item,
                in: snapshot,
                librarySnapshot: librarySnapshot
            ) ?? item.assetId ?? item.id
        default:
            targetId = item.id
        }

        let breadcrumb = folderBreadcrumb(
            in: snapshot,
            folderId: isBroken ? item.parentId : resolved.parentId
        )
        let isFolder = item.assetType == assetLinkFolder
        let displayName = isBroken ? item.name : (nonBlankName(resolved.name) ?? item.name)
        let assetType = isBroken ? item.assetType : snapshot.effectiveAssetType(resolved)

        return LinkManagerSource(
            targetId: targetId,
            displayName: displayName,
            folderBreadcrumb: breadcrumb,
            isFolder: isFolder,
            isBrokenSource: isBroken,
            assetType: assetType
        )
    }

    /// Build a `LinkManagerSource` from an inventory folder in `snapshot`.
    static func linkManagerSource(
        forFolderId folderId: UUID,
        in snapshot: InventorySnapshot
    ) -> LinkManagerSource {
        let folder = snapshot.folders[folderId]
        let parentBreadcrumb = folder?.parentId.map { folderBreadcrumb(in: snapshot, folderId: $0) }
            ?? "My Inventory"
        return LinkManagerSource(
            targetId: folderId,
            displayName: nonBlankName(folder?.name) ?? "Folder",
            folderBreadcrumb: parentBreadcrumb,
            isFolder: true,
            isBrokenSource: false,
            assetType: assetLinkFolder
        )
    }

    // MARK: - Private helpers

    private static func nonBlankName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : raw
    }

    private static func resolveLinkChainTargetId(
        for item: InventoryItemInfo,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot?
    ) -> UUID? {
        var current = item
        var visited = Set<UUID>()
        var hops = 0
        while current.assetType == assetLink && hops < maxChainHops {
            hops += 1
            guard visited.insert(current.id).inserted else { return nil }
            guard let nextId = current.assetId, nextId != nullUUID else { return nil }
            if visited.contains(nextId) { return nil }
            if let nextItem = snapshot.findItem(id: nextId) ?? librarySnapshot?.findItem(id: nextId) {
                current = nextItem
            } else {
                return nextId
            }
        }
        if current.assetType == assetLinkFolder {
            return current.assetId ?? current.id
        }
        return current.id
    }

    private static func classifyBrokenLink(
        _ item: InventoryItemInfo,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot?,
        isCrawlComplete: Bool
    ) -> BrokenLinkReason? {
        switch item.assetType {
        case assetLinkFolder:
            guard let targetFolderId = item.assetId, targetFolderId != nullUUID else {
                return .nullOrZeroTarget
            }
            if snapshot.folders[targetFolderId] != nil
                || librarySnapshot?.folders[targetFolderId] != nil {
                return nil
            }
            return isCrawlComplete ? .targetMissing : nil

        case assetLink:
            guard let initialTarget = item.assetId, initialTarget != nullUUID else {
                return .nullOrZeroTarget
            }
            if initialTarget == item.id {
                return .selfOrCycle
            }

            var current = item
            var visited = Set<UUID>()
            var hops = 0
            while current.assetType == assetLink && hops < maxChainHops {
                hops += 1
                guard visited.insert(current.id).inserted else {
                    return .selfOrCycle
                }
                guard let nextTargetId = current.assetId, nextTargetId != nullUUID else {
                    return .nullOrZeroTarget
                }
                if visited.contains(nextTargetId) {
                    return .selfOrCycle
                }
                if let nextItem = snapshot.findItem(id: nextTargetId)
                    ?? librarySnapshot?.findItem(id: nextTargetId) {
                    current = nextItem
                } else if snapshot.folders[nextTargetId] != nil
                    || librarySnapshot?.folders[nextTargetId] != nil {
                    return nil
                } else {
                    return isCrawlComplete ? .targetMissing : nil
                }
            }

            if current.assetType == assetLink {
                return .selfOrCycle
            }
            if current.assetType == assetLinkFolder {
                return classifyBrokenLink(
                    current,
                    in: snapshot,
                    librarySnapshot: librarySnapshot,
                    isCrawlComplete: isCrawlComplete
                )
            }
            return nil

        default:
            return nil
        }
    }
}

/// Transport abstraction for `InventoryLinkManagerCoordinator` so unit tests in `LinkpointCore`
/// can exercise create-before-delete ordering, partial failures, and cancellation deterministically.
protocol InventoryLinkOperationTransport: Sendable {
    /// Creates replacement links in `folderId` and returns per-slot created link UUIDs
    /// (`nil` for any slot whose creation was not verified).
    func createLinks(folderId: UUID, requests: [AisLinkRequest]) async throws -> [UUID?]
    /// Deletes a single link item in `parentFolderId`, returning `true` when deletion succeeded.
    func deleteItem(itemId: UUID, parentFolderId: UUID) async throws -> Bool
}

/// Closure-backed transport adapter for wiring `CommerceInventoryStore` into
/// `InventoryLinkManagerCoordinator`.
struct ClosureInventoryLinkTransport: InventoryLinkOperationTransport {
    private let createHandler: @Sendable (UUID, [AisLinkRequest]) async throws -> [UUID?]
    private let deleteHandler: @Sendable (UUID, UUID) async throws -> Bool

    init(
        createLinks: @escaping @Sendable (UUID, [AisLinkRequest]) async throws -> [UUID?],
        deleteItem: @escaping @Sendable (UUID, UUID) async throws -> Bool
    ) {
        self.createHandler = createLinks
        self.deleteHandler = deleteItem
    }

    func createLinks(folderId: UUID, requests: [AisLinkRequest]) async throws -> [UUID?] {
        try await createHandler(folderId, requests)
    }

    func deleteItem(itemId: UUID, parentFolderId: UUID) async throws -> Bool {
        try await deleteHandler(itemId, parentFolderId)
    }
}

/// Pure-Swift coordinator for safe, folder-batched, cancellable bulk link replacement and deletion.
///
/// Safety rules (matching Android `InventoryLinkManagerCoordinator` / Firestorm `LLFloaterLinkReplace`):
/// 1. Always skips links inside Current Outfit Folder and Library.
/// 2. Creates replacement links in each folder BEFORE deleting old links in that folder, and NEVER
///    deletes an old link unless `createLinks` returns a non-nil created link UUID for that slot.
/// 3. Checks `Task.isCancelled` between folder batch chunks and reports exact succeeded, skipped,
///    and failed counts.
struct InventoryLinkManagerCoordinator: Sendable {
    private let transport: any InventoryLinkOperationTransport

    init(transport: any InventoryLinkOperationTransport) {
        self.transport = transport
    }

    /// Replace `links` across their parent folders with new links pointing to `replacementTarget`.
    func replaceLinks(
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil,
        links: [InventoryItemInfo],
        replacementTarget: InventoryItemInfo,
        onProgress: @Sendable (LinkBulkProgress) -> Void = { _ in }
    ) async -> LinkBulkOperationResult {
        var skippedCount = 0
        var mutableLinks: [InventoryItemInfo] = []
        mutableLinks.reserveCapacity(links.count)
        var seenIds = Set<UUID>()

        for link in links {
            guard seenIds.insert(link.id).inserted else { continue }
            if shouldSkipInBulk(link, in: snapshot, librarySnapshot: librarySnapshot) {
                skippedCount += 1
            } else {
                mutableLinks.append(link)
            }
        }

        if mutableLinks.isEmpty {
            return LinkBulkOperationResult(
                succeededCount: 0,
                skippedCount: skippedCount,
                failedCount: 0,
                cancelled: false,
                affectedFolderIds: []
            )
        }

        let folderBatches = groupByFolderPreservingOrder(mutableLinks)
        let totalFolders = folderBatches.count
        var completedFolders = 0
        var succeededCount = 0
        var failedCount = 0
        var cancelled = false
        var affectedFolderIds = Set<UUID>()
        var errors: [LinkBulkOperationError] = []

        for (folderId, folderLinks) in folderBatches {
            if Task.isCancelled {
                cancelled = true
                break
            }

            let folderName = nonBlankName(snapshot.folders[folderId]?.name)
            onProgress(
                LinkBulkProgress(
                    completedFolders: completedFolders,
                    totalFolders: totalFolders,
                    succeededCount: succeededCount,
                    skippedCount: skippedCount,
                    failedCount: failedCount,
                    currentFolderName: folderName
                )
            )

            let requests = folderLinks.map { existingLink in
                InventoryLinkScanner.buildReplacementLinkRequest(
                    existingLink: existingLink,
                    replacementTarget: replacementTarget
                )
            }

            // Step 1: Create replacement links BEFORE deleting old links in this folder.
            var createdMask = Array(repeating: false, count: folderLinks.count)
            do {
                let createdIds = try await transport.createLinks(
                    folderId: folderId,
                    requests: requests
                )
                var anySlotFailed = false
                for index in folderLinks.indices {
                    let createdId = index < createdIds.count ? createdIds[index] : nil
                    let valid = isVerifiedCreatedLinkId(
                        createdId,
                        folderId: folderId,
                        targetId: replacementTarget.id
                    )
                    createdMask[index] = valid
                    if !valid {
                        anySlotFailed = true
                    }
                }
                if anySlotFailed {
                    errors.append(
                        LinkBulkOperationError(
                            kind: .partialCreate,
                            folderId: folderId,
                            folderName: folderName
                        )
                    )
                }
            } catch is CancellationError {
                cancelled = true
                break
            } catch let partial as InventoryLinkPartialCreateError {
                let limit = min(folderLinks.count, partial.createdIds.count)
                for index in 0 ..< limit {
                    createdMask[index] = isVerifiedCreatedLinkId(
                        partial.createdIds[index],
                        folderId: folderId,
                        targetId: replacementTarget.id
                    )
                }
                errors.append(
                    LinkBulkOperationError(
                        kind: .partialCreate,
                        folderId: folderId,
                        folderName: folderName,
                        detail: partial.detail
                    )
                )
            } catch {
                if Task.isCancelled {
                    cancelled = true
                    break
                }
                failedCount += folderLinks.count
                errors.append(
                    LinkBulkOperationError(
                        kind: .createFailed,
                        folderId: folderId,
                        folderName: folderName,
                        detail: error.localizedDescription
                    )
                )
                completedFolders += 1
                onProgress(
                    LinkBulkProgress(
                        completedFolders: completedFolders,
                        totalFolders: totalFolders,
                        succeededCount: succeededCount,
                        skippedCount: skippedCount,
                        failedCount: failedCount,
                        currentFolderName: folderName
                    )
                )
                continue
            }

            // Guardrail: never delete an old link unless createLinks returned a valid UUID.
            var oldLinksToDelete: [InventoryItemInfo] = []
            oldLinksToDelete.reserveCapacity(folderLinks.count)
            for index in folderLinks.indices {
                if createdMask[index] {
                    oldLinksToDelete.append(folderLinks[index])
                } else {
                    failedCount += 1
                }
            }

            if !oldLinksToDelete.isEmpty {
                affectedFolderIds.insert(folderId)
                // Step 2: Delete only old links whose replacement link was verified.
                var folderDeleteFailures = 0
                var folderDeleteSuccesses = 0
                var firstDeleteErrorDetail: String?

                for oldLink in oldLinksToDelete {
                    if Task.isCancelled {
                        cancelled = true
                        break
                    }
                    do {
                        let deleted = try await transport.deleteItem(
                            itemId: oldLink.id,
                            parentFolderId: folderId
                        )
                        if deleted {
                            succeededCount += 1
                            folderDeleteSuccesses += 1
                        } else {
                            failedCount += 1
                            folderDeleteFailures += 1
                        }
                    } catch is CancellationError {
                        cancelled = true
                        break
                    } catch {
                        if Task.isCancelled {
                            cancelled = true
                            break
                        }
                        failedCount += 1
                        folderDeleteFailures += 1
                        if firstDeleteErrorDetail == nil {
                            firstDeleteErrorDetail = error.localizedDescription
                        }
                    }
                }

                if cancelled {
                    break
                }

                if folderDeleteFailures > 0 {
                    errors.append(
                        LinkBulkOperationError(
                            kind: folderDeleteSuccesses > 0 ? .partialDelete : .removeOldFailed,
                            folderId: folderId,
                            folderName: folderName,
                            detail: firstDeleteErrorDetail
                        )
                    )
                }
            }

            completedFolders += 1
            onProgress(
                LinkBulkProgress(
                    completedFolders: completedFolders,
                    totalFolders: totalFolders,
                    succeededCount: succeededCount,
                    skippedCount: skippedCount,
                    failedCount: failedCount,
                    currentFolderName: folderName
                )
            )
        }

        return LinkBulkOperationResult(
            succeededCount: succeededCount,
            skippedCount: skippedCount,
            failedCount: failedCount,
            cancelled: cancelled,
            affectedFolderIds: affectedFolderIds,
            errors: errors
        )
    }

    /// Delete `links` in batches grouped by parent folder, skipping Current Outfit Folder and Library.
    func deleteLinks(
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot? = nil,
        links: [InventoryItemInfo],
        onProgress: @Sendable (LinkBulkProgress) -> Void = { _ in }
    ) async -> LinkBulkOperationResult {
        var skippedCount = 0
        var mutableLinks: [InventoryItemInfo] = []
        mutableLinks.reserveCapacity(links.count)
        var seenIds = Set<UUID>()

        for link in links {
            guard seenIds.insert(link.id).inserted else { continue }
            if shouldSkipInBulk(link, in: snapshot, librarySnapshot: librarySnapshot) {
                skippedCount += 1
            } else {
                mutableLinks.append(link)
            }
        }

        if mutableLinks.isEmpty {
            return LinkBulkOperationResult(
                succeededCount: 0,
                skippedCount: skippedCount,
                failedCount: 0,
                cancelled: false,
                affectedFolderIds: []
            )
        }

        let folderBatches = groupByFolderPreservingOrder(mutableLinks)
        let totalFolders = folderBatches.count
        var completedFolders = 0
        var succeededCount = 0
        var failedCount = 0
        var cancelled = false
        var affectedFolderIds = Set<UUID>()
        var errors: [LinkBulkOperationError] = []

        for (folderId, folderLinks) in folderBatches {
            if Task.isCancelled {
                cancelled = true
                break
            }

            let folderName = nonBlankName(snapshot.folders[folderId]?.name)
            onProgress(
                LinkBulkProgress(
                    completedFolders: completedFolders,
                    totalFolders: totalFolders,
                    succeededCount: succeededCount,
                    skippedCount: skippedCount,
                    failedCount: failedCount,
                    currentFolderName: folderName
                )
            )

            var folderDeleteSuccesses = 0
            var folderDeleteFailures = 0
            var firstErrorDetail: String?

            for link in folderLinks {
                if Task.isCancelled {
                    cancelled = true
                    break
                }
                do {
                    let deleted = try await transport.deleteItem(
                        itemId: link.id,
                        parentFolderId: folderId
                    )
                    if deleted {
                        succeededCount += 1
                        folderDeleteSuccesses += 1
                        affectedFolderIds.insert(folderId)
                    } else {
                        failedCount += 1
                        folderDeleteFailures += 1
                    }
                } catch is CancellationError {
                    cancelled = true
                    break
                } catch {
                    if Task.isCancelled {
                        cancelled = true
                        break
                    }
                    failedCount += 1
                    folderDeleteFailures += 1
                    if firstErrorDetail == nil {
                        firstErrorDetail = error.localizedDescription
                    }
                }
            }

            if cancelled {
                break
            }

            if folderDeleteFailures > 0 {
                errors.append(
                    LinkBulkOperationError(
                        kind: folderDeleteSuccesses > 0 ? .partialDelete : .deleteFailed,
                        folderId: folderId,
                        folderName: folderName,
                        detail: firstErrorDetail
                    )
                )
            }

            completedFolders += 1
            onProgress(
                LinkBulkProgress(
                    completedFolders: completedFolders,
                    totalFolders: totalFolders,
                    succeededCount: succeededCount,
                    skippedCount: skippedCount,
                    failedCount: failedCount,
                    currentFolderName: folderName
                )
            )
        }

        return LinkBulkOperationResult(
            succeededCount: succeededCount,
            skippedCount: skippedCount,
            failedCount: failedCount,
            cancelled: cancelled,
            affectedFolderIds: affectedFolderIds,
            errors: errors
        )
    }

    // MARK: - Private helpers

    private func shouldSkipInBulk(
        _ link: InventoryItemInfo,
        in snapshot: InventorySnapshot,
        librarySnapshot: InventorySnapshot?
    ) -> Bool {
        if snapshot.isItemInCurrentOutfit(link) {
            return true
        }
        if InventoryLinkScanner.isLibraryFolder(link.parentId, in: snapshot) {
            return true
        }
        if let librarySnapshot,
           librarySnapshot.folders[link.parentId] != nil || librarySnapshot.findItem(id: link.id) != nil {
            return true
        }
        return false
    }

    private func isVerifiedCreatedLinkId(
        _ createdId: UUID?,
        folderId: UUID,
        targetId: UUID
    ) -> Bool {
        guard let createdId else { return false }
        return createdId != InventoryLinkScanner.nullUUID
            && createdId != folderId
            && createdId != targetId
    }

    private func groupByFolderPreservingOrder(
        _ links: [InventoryItemInfo]
    ) -> [(UUID, [InventoryItemInfo])] {
        var order: [UUID] = []
        var grouped: [UUID: [InventoryItemInfo]] = [:]
        for link in links {
            if grouped[link.parentId] == nil {
                order.append(link.parentId)
                grouped[link.parentId] = [link]
            } else {
                grouped[link.parentId]?.append(link)
            }
        }
        return order.compactMap { folderId in
            grouped[folderId].map { (folderId, $0) }
        }
    }

    private func nonBlankName(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : raw
    }
}
