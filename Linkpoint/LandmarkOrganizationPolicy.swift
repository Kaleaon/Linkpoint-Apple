// LandmarkOrganizationPolicy.swift — Pure-Swift landmark folder tree, filtering,
// date-bucketed teleport history, SLURL formatting, asset parsing, and favorite
// eligibility policy compiled into `LinkpointCore`.

import Foundation

/// Indented destination folder entry for the Places Move-to-Folder picker.
struct LandmarkDestinationFolder: Identifiable, Equatable, Hashable, Sendable {
    var id: UUID { folderId }
    let folderId: UUID
    let name: String
    let path: String
    let depth: Int
}

/// One folder node in the recursive Places Landmarks tree (or the virtual
/// `Other Folders` group for landmarks outside the Landmarks subtree).
struct LandmarkFolderNode: Identifiable, Equatable, Hashable, Sendable {
    var id: String {
        if isVirtualOther {
            return "virtual:other_folders"
        }
        return folderId?.uuidString.lowercased() ?? "folder:\(path)"
    }

    let folderId: UUID?
    let name: String
    let path: String
    let depth: Int
    let isVirtualOther: Bool
    let isLoaded: Bool
    let directLandmarks: [InventoryItemInfo]
    let subfolders: [LandmarkFolderNode]

    var totalLandmarkCount: Int {
        directLandmarks.count + subfolders.reduce(0) { $0 + $1.totalLandmarkCount }
    }
}

/// Complete hierarchical landmark tree extracted from an `InventorySnapshot`.
struct LandmarkFolderTree: Equatable, Sendable {
    let rootFolderId: UUID?
    let rootName: String
    let rootLandmarks: [InventoryItemInfo]
    let subfolders: [LandmarkFolderNode]
    let otherFoldersNode: LandmarkFolderNode?
    let folderPathByItemId: [UUID: String]
    let destinationFolders: [LandmarkDestinationFolder]

    var allLandmarks: [InventoryItemInfo] {
        var collected: [InventoryItemInfo] = rootLandmarks
        func appendSubfolder(_ node: LandmarkFolderNode) {
            collected.append(contentsOf: node.directLandmarks)
            for child in node.subfolders {
                appendSubfolder(child)
            }
        }
        for folder in subfolders {
            appendSubfolder(folder)
        }
        if let other = otherFoldersNode {
            collected.append(contentsOf: other.directLandmarks)
        }
        return collected
    }

    var isEmpty: Bool {
        rootLandmarks.isEmpty && subfolders.isEmpty && otherFoldersNode == nil
    }
}

/// Date bucket for Places Teleport History grouping.
enum LandmarkHistoryDateBucket: String, CaseIterable, Equatable, Hashable, Sendable {
    case today
    case yesterday
    case earlier
}

/// Date-grouped section of teleport history entries.
struct LandmarkHistoryDateSection: Identifiable, Equatable {
    var id: LandmarkHistoryDateBucket { bucket }
    let bucket: LandmarkHistoryDateBucket
    let entries: [TeleportHistoryEntry]
}

/// Parsed Second Life / OpenSimulator `Landmark version 2` (or `version 1`) asset payload.
struct ParsedLandmarkAssetData: Equatable, Hashable, Sendable {
    let version: Int
    let regionId: UUID?
    let regionHandle: UInt64?
    let gridX: Int?
    let gridY: Int?
    let localX: Float
    let localY: Float
    let localZ: Float
}

/// Resolved destination and formatted SLURL for a landmark item.
struct ResolvedLandmarkDestinationInfo: Equatable, Hashable {
    let destination: SlurlDestination
    let slurl: String
    let regionHandle: UInt64?
}

/// Pure-Swift policy powering Places landmark folder trees, search filtering,
/// date-bucketed Teleport History, SLURL formatting, landmark asset parsing,
/// and favorite toggle eligibility.
enum LandmarkOrganizationPolicy {
    private static let landmarkFolderType = 3
    private static let landmarkAssetType = 3
    private static let trashFolderType = 14
    private static let favoritesFolderType = 23
    private static let rootFolderType = 8

    /// Extracts a recursive `LandmarkFolderTree` from `snapshot` rooted at the
    /// personal Landmarks system folder (`typeDefault == 3`), excluding Trash
    /// (`typeDefault == 14`) and Library folders, resolving `AT_LINK` items,
    /// tracking `isLoaded` per folder, grouping outside landmarks under a
    /// virtual `Other Folders` node, and building indented destination folders
    /// for Move-to-Folder.
    static func extractLandmarkFolderTree(
        from snapshot: InventorySnapshot,
        libraryFolderIds: Set<UUID> = []
    ) -> LandmarkFolderTree {
        let trashId = snapshot.trashFolderId()
        let libraryIds = resolveLibraryFolderIds(in: snapshot, explicitLibraryIds: libraryFolderIds)
        let favoritesId = personalSystemFolderId(
            typeDefault: favoritesFolderType,
            in: snapshot,
            trashId: trashId,
            libraryIds: libraryIds
        )
        let landmarksRootId = personalSystemFolderId(
            typeDefault: landmarkFolderType,
            in: snapshot,
            trashId: trashId,
            libraryIds: libraryIds
        )

        var visitedLandmarksSubtree = Set<UUID>()
        var folderPathByItemId: [UUID: String] = [:]
        var destinationFolders: [LandmarkDestinationFolder] = []
        var seenAssetIds = Set<UUID>()
        var seenNameDesc = Set<String>()

        func isExcludedFolder(_ folderId: UUID) -> Bool {
            if folderId == trashId || snapshot.isInTrashSubtree(folderId) {
                return true
            }
            if libraryIds.contains(folderId) {
                return true
            }
            return false
        }

        func dedupeKey(for item: InventoryItemInfo) -> String {
            "\(item.name.lowercased())\u{001F}\(item.description.lowercased())"
        }

        func directLandmarksIn(_ folderId: UUID) -> [InventoryItemInfo] {
            guard let candidates = snapshot.items[folderId], !candidates.isEmpty else {
                return []
            }
            var result: [InventoryItemInfo] = []
            result.reserveCapacity(candidates.count)
            for item in candidates {
                guard snapshot.effectiveAssetType(item) == landmarkAssetType else {
                    continue
                }
                let resolved = snapshot.resolveLinkedItem(item)
                result.append(item)
                if let assetId = resolved.assetId ?? item.assetId {
                    seenAssetIds.insert(assetId)
                }
                seenNameDesc.insert(dedupeKey(for: item))
            }
            if result.count > 1 {
                result.sort { $0.name.lowercased() < $1.name.lowercased() }
            }
            return result
        }

        func buildSubfolderNode(
            folderId: UUID,
            parentPath: String,
            uiDepth: Int,
            pickerDepth: Int
        ) -> LandmarkFolderNode {
            visitedLandmarksSubtree.insert(folderId)
            let rawName = snapshot.folders[folderId]?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let folderName = rawName.isEmpty ? "Folder" : rawName
            let path = parentPath.isEmpty ? folderName : "\(parentPath) / \(folderName)"
            destinationFolders.append(
                LandmarkDestinationFolder(
                    folderId: folderId,
                    name: folderName,
                    path: path,
                    depth: pickerDepth
                )
            )
            let direct = directLandmarksIn(folderId)
            for item in direct {
                folderPathByItemId[item.id] = path
            }
            let childFolders = snapshot.children(of: folderId)
                .filter { child in
                    !visitedLandmarksSubtree.contains(child.id) && !isExcludedFolder(child.id)
                }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
                .map { child in
                    buildSubfolderNode(
                        folderId: child.id,
                        parentPath: path,
                        uiDepth: uiDepth + 1,
                        pickerDepth: pickerDepth + 1
                    )
                }
            return LandmarkFolderNode(
                folderId: folderId,
                name: folderName,
                path: path,
                depth: uiDepth,
                isVirtualOther: false,
                isLoaded: snapshot.loaded.contains(folderId),
                directLandmarks: direct,
                subfolders: childFolders
            )
        }

        let rootName: String
        let rootLandmarks: [InventoryItemInfo]
        let rootSubfolders: [LandmarkFolderNode]
        if let landmarksRootId {
            visitedLandmarksSubtree.insert(landmarksRootId)
            let rawRootName = snapshot.folders[landmarksRootId]?.name
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            rootName = rawRootName.isEmpty ? "Landmarks" : rawRootName
            destinationFolders.append(
                LandmarkDestinationFolder(
                    folderId: landmarksRootId,
                    name: rootName,
                    path: rootName,
                    depth: 0
                )
            )
            rootLandmarks = directLandmarksIn(landmarksRootId)
            for item in rootLandmarks {
                folderPathByItemId[item.id] = rootName
            }
            rootSubfolders = snapshot.children(of: landmarksRootId)
                .filter { child in
                    !visitedLandmarksSubtree.contains(child.id) && !isExcludedFolder(child.id)
                }
                .sorted { $0.name.lowercased() < $1.name.lowercased() }
                .map { child in
                    buildSubfolderNode(
                        folderId: child.id,
                        parentPath: rootName,
                        uiDepth: 0,
                        pickerDepth: 1
                    )
                }
        } else {
            rootName = "Landmarks"
            rootLandmarks = []
            rootSubfolders = []
        }

        func folderPathFor(_ folderId: UUID) -> String {
            var segments: [String] = []
            var current: UUID? = folderId
            var visited = Set<UUID>()
            while let cur = current, cur != snapshot.rootId, visited.insert(cur).inserted {
                guard let folder = snapshot.folders[cur] else { break }
                let trimmed = folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    segments.append(trimmed)
                }
                current = folder.parentId
            }
            if segments.isEmpty {
                return "Other Folders"
            }
            return segments.reversed().joined(separator: " / ")
        }

        var otherLandmarks: [InventoryItemInfo] = []
        let sortedItemFolderIds = snapshot.items.keys.sorted { $0.uuidString < $1.uuidString }
        for folderId in sortedItemFolderIds {
            if visitedLandmarksSubtree.contains(folderId)
                || folderId == favoritesId
                || isExcludedFolder(folderId) {
                continue
            }
            guard let candidates = snapshot.items[folderId], !candidates.isEmpty else {
                continue
            }
            let pathLabel = folderPathFor(folderId)
            for item in candidates {
                guard snapshot.effectiveAssetType(item) == landmarkAssetType else {
                    continue
                }
                let resolved = snapshot.resolveLinkedItem(item)
                otherLandmarks.append(item)
                folderPathByItemId[item.id] = pathLabel
                if let assetId = resolved.assetId ?? item.assetId {
                    seenAssetIds.insert(assetId)
                }
                seenNameDesc.insert(dedupeKey(for: item))
            }
        }

        if let favoritesId, let favCandidates = snapshot.items[favoritesId] {
            let rawFavName = snapshot.folders[favoritesId]?.name
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let favLabel = rawFavName.isEmpty ? "Favorites" : rawFavName
            for item in favCandidates {
                guard snapshot.effectiveAssetType(item) == landmarkAssetType else {
                    continue
                }
                let resolved = snapshot.resolveLinkedItem(item)
                let resolvedAssetId = resolved.assetId ?? item.assetId
                let alreadyPresent = (resolvedAssetId.map { seenAssetIds.contains($0) } ?? false)
                    || seenNameDesc.contains(dedupeKey(for: item))
                if !alreadyPresent {
                    otherLandmarks.append(item)
                    folderPathByItemId[item.id] = favLabel
                }
            }
        }

        if otherLandmarks.count > 1 {
            otherLandmarks.sort { $0.name.lowercased() < $1.name.lowercased() }
        }

        let otherNode: LandmarkFolderNode? = otherLandmarks.isEmpty
            ? nil
            : LandmarkFolderNode(
                folderId: nil,
                name: "Other Folders",
                path: "Other Folders",
                depth: 0,
                isVirtualOther: true,
                isLoaded: true,
                directLandmarks: otherLandmarks,
                subfolders: []
            )

        return LandmarkFolderTree(
            rootFolderId: landmarksRootId,
            rootName: rootName,
            rootLandmarks: rootLandmarks,
            subfolders: rootSubfolders,
            otherFoldersNode: otherNode,
            folderPathByItemId: folderPathByItemId,
            destinationFolders: destinationFolders
        )
    }

    /// Filters landmarks in `tree` by case-insensitive substring match against
    /// landmark name, folder path, or description.
    static func filterLandmarks(
        _ tree: LandmarkFolderTree,
        query: String
    ) -> [InventoryItemInfo] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let all = tree.allLandmarks
        guard !needle.isEmpty else { return all }
        return all.filter { item in
            if item.name.lowercased().contains(needle) {
                return true
            }
            if item.description.lowercased().contains(needle) {
                return true
            }
            if let folderPath = tree.folderPathByItemId[item.id],
               folderPath.lowercased().contains(needle) {
                return true
            }
            return false
        }
    }

    /// Groups teleport history entries into `Today`, `Yesterday`, and `Earlier`
    /// buckets using `calendar`'s start-of-day boundaries relative to `nowMs`.
    static func groupHistoryByDate(
        _ entries: [TeleportHistoryEntry],
        nowMs: Int64,
        calendar: Calendar = .current
    ) -> [LandmarkHistoryDateSection] {
        guard !entries.isEmpty else { return [] }
        let nowDate = Date(timeIntervalSince1970: TimeInterval(nowMs) / 1000.0)
        let startOfToday = calendar.startOfDay(for: nowDate)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)
            ?? startOfToday.addingTimeInterval(-86_400)
        let startOfTodayMs = Int64(startOfToday.timeIntervalSince1970 * 1000.0)
        let startOfYesterdayMs = Int64(startOfYesterday.timeIntervalSince1970 * 1000.0)

        var today: [TeleportHistoryEntry] = []
        var yesterday: [TeleportHistoryEntry] = []
        var earlier: [TeleportHistoryEntry] = []

        for entry in entries {
            if entry.timestampMs >= startOfTodayMs {
                today.append(entry)
            } else if entry.timestampMs >= startOfYesterdayMs {
                yesterday.append(entry)
            } else {
                earlier.append(entry)
            }
        }

        var sections: [LandmarkHistoryDateSection] = []
        if !today.isEmpty {
            sections.append(LandmarkHistoryDateSection(bucket: .today, entries: today))
        }
        if !yesterday.isEmpty {
            sections.append(LandmarkHistoryDateSection(bucket: .yesterday, entries: yesterday))
        }
        if !earlier.isEmpty {
            sections.append(LandmarkHistoryDateSection(bucket: .earlier, entries: earlier))
        }
        return sections
    }

    /// Formats a canonical SLURL (`secondlife://Region/x/y/z` or
    /// `hop://gridHost/Region/x/y/z`) with percent-encoded region names.
    static func formatSlurl(
        region: String,
        x: Int,
        y: Int,
        z: Int,
        gridHost: String? = nil
    ) -> String {
        let trimmedRegion = region.trimmingCharacters(in: .whitespacesAndNewlines)
        let encodedRegion = trimmedRegion.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
            ?? trimmedRegion
        let clampedX = max(SlurlParser.minXY, min(SlurlParser.maxXY, x))
        let clampedY = max(SlurlParser.minXY, min(SlurlParser.maxXY, y))
        let clampedZ = max(SlurlParser.minZ, min(SlurlParser.maxZ, z))
        if let trimmedHost = gridHost?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedHost.isEmpty {
            return "hop://\(trimmedHost)/\(encodedRegion)/\(clampedX)/\(clampedY)/\(clampedZ)"
        }
        return "secondlife://\(encodedRegion)/\(clampedX)/\(clampedY)/\(clampedZ)"
    }

    /// Formats a canonical SLURL for a `SlurlDestination`.
    static func formatSlurl(for destination: SlurlDestination) -> String {
        formatSlurl(
            region: destination.region,
            x: destination.x,
            y: destination.y,
            z: destination.z,
            gridHost: destination.gridHost
        )
    }

    /// Formats a canonical SLURL for a `TeleportHistoryEntry`.
    static func formatSlurl(
        for entry: TeleportHistoryEntry,
        gridHost: String? = nil
    ) -> String {
        formatSlurl(
            region: entry.regionName,
            x: Int(entry.x),
            y: Int(entry.y),
            z: Int(entry.z),
            gridHost: gridHost
        )
    }

    /// Returns `true` when `item` belongs to `snapshot` and is not an embedded
    /// notecard landmark (`parentId == InventoryStreaming.nullUuid`).
    static func canToggleLandmarkFavorite(
        _ item: InventoryItemInfo,
        in snapshot: InventorySnapshot
    ) -> Bool {
        item.parentId != InventoryStreaming.nullUuid && snapshot.findItem(id: item.id) != nil
    }

    /// Parses a standard Second Life / OpenSimulator `Landmark version 2` (or `1`)
    /// asset text payload into `ParsedLandmarkAssetData`.
    static func parseLandmarkAsset(_ raw: String) -> ParsedLandmarkAssetData? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }

        var version = 0
        var regionId: UUID?
        var regionHandle: UInt64?
        var localX: Float = 128
        var localY: Float = 128
        var localZ: Float = 30
        var hasPos = false

        for line in lines {
            let parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !parts.isEmpty else { continue }
            switch parts[0].lowercased() {
            case "landmark":
                if parts.count >= 3, parts[1].lowercased() == "version", let parsed = Int(parts[2]) {
                    version = parsed
                }
            case "region_id":
                if parts.count >= 2 {
                    regionId = UUID(uuidString: parts[1])
                }
            case "region_handle":
                if parts.count >= 2 {
                    if let unsigned = UInt64(parts[1]), unsigned > 0 {
                        regionHandle = unsigned
                    } else if let signed = Int64(parts[1]), signed > 0 {
                        regionHandle = UInt64(bitPattern: signed)
                    }
                }
            case "local_pos":
                if parts.count >= 4,
                   let x = Float(parts[1]),
                   let y = Float(parts[2]),
                   let z = Float(parts[3]),
                   x.isFinite, y.isFinite, z.isFinite {
                    localX = min(255, max(0, x))
                    localY = min(255, max(0, y))
                    localZ = max(0, z)
                    hasPos = true
                }
            default:
                break
            }
        }

        if version == 0 && regionHandle == nil && !hasPos {
            return nil
        }

        var gridX: Int?
        var gridY: Int?
        if let handle = regionHandle {
            let grid = MinimapGeometry.regionGridXY(handle: Int64(bitPattern: handle))
            gridX = grid.x
            gridY = grid.y
        }

        return ParsedLandmarkAssetData(
            version: version > 0 ? version : 2,
            regionId: regionId,
            regionHandle: regionHandle,
            gridX: gridX,
            gridY: gridY,
            localX: localX,
            localY: localY,
            localZ: localZ
        )
    }

    /// Synchronously resolves a landmark destination from `cachedDestinations`
    /// or `SlurlParser.parseUrl` / parenthesized coordinate hints in the item's
    /// description or name.
    static func resolveCachedOrHintDestination(
        item: InventoryItemInfo,
        snapshot: InventorySnapshot,
        cachedDestinations: [UUID: SlurlDestination],
        gridHost: String? = nil
    ) -> ResolvedLandmarkDestinationInfo? {
        let resolvedItem = snapshot.resolveLinkedItem(item)
        if let cached = cachedDestinations[item.id] ?? cachedDestinations[resolvedItem.id] {
            let trimmedRegion = cached.region.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedRegion.isEmpty {
                let effectiveDest = SlurlDestination(
                    region: trimmedRegion,
                    x: cached.x,
                    y: cached.y,
                    z: cached.z,
                    gridHost: cached.gridHost ?? gridHost
                )
                return ResolvedLandmarkDestinationInfo(
                    destination: effectiveDest,
                    slurl: formatSlurl(for: effectiveDest),
                    regionHandle: nil
                )
            }
        }

        if let hint = parseLocationHint(
            name: resolvedItem.name,
            description: resolvedItem.description,
            gridHost: gridHost
        ) ?? parseLocationHint(
            name: item.name,
            description: item.description,
            gridHost: gridHost
        ) {
            return ResolvedLandmarkDestinationInfo(
                destination: hint,
                slurl: formatSlurl(for: hint),
                regionHandle: nil
            )
        }

        return nil
    }

    // MARK: - Private helpers

    private static let parenthesizedCoordsRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(?:.*,\s*)?([^,(]+?)\s*\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,5})\s*\)\s*$"#
    )

    private static let embeddedSlurlRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:secondlife://|hop://|https?://maps\.secondlife\.com/secondlife/)[^\s<>\]"']+"#,
        options: [.caseInsensitive]
    )

    private static func parseSlurlCandidate(_ candidate: String, gridHost: String?) -> SlurlDestination? {
        if let parsed = SlurlParser.parseUrl(candidate) {
            return SlurlDestination(
                region: parsed.region,
                x: parsed.x,
                y: parsed.y,
                z: parsed.z,
                gridHost: parsed.gridHost ?? gridHost
            )
        }
        guard let regex = embeddedSlurlRegex else { return nil }
        let range = NSRange(candidate.startIndex ..< candidate.endIndex, in: candidate)
        if let match = regex.firstMatch(in: candidate, range: range),
           let tokenRange = Range(match.range, in: candidate),
           let parsed = SlurlParser.parseUrl(String(candidate[tokenRange])) {
            return SlurlDestination(
                region: parsed.region,
                x: parsed.x,
                y: parsed.y,
                z: parsed.z,
                gridHost: parsed.gridHost ?? gridHost
            )
        }
        return nil
    }

    private static func parseLocationHint(
        name: String,
        description: String,
        gridHost: String?
    ) -> SlurlDestination? {
        if let parsed = parseSlurlCandidate(description, gridHost: gridHost) {
            return parsed
        }
        if let parsed = parseSlurlCandidate(name, gridHost: gridHost) {
            return parsed
        }
        for candidate in [description, name] {
            let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let regex = parenthesizedCoordsRegex else { continue }
            let range = NSRange(trimmed.startIndex ..< trimmed.endIndex, in: trimmed)
            guard let match = regex.firstMatch(in: trimmed, range: range),
                  match.numberOfRanges == 5,
                  let regionRange = Range(match.range(at: 1), in: trimmed),
                  let xRange = Range(match.range(at: 2), in: trimmed),
                  let yRange = Range(match.range(at: 3), in: trimmed),
                  let zRange = Range(match.range(at: 4), in: trimmed),
                  let x = Int(trimmed[xRange]),
                  let y = Int(trimmed[yRange]),
                  let z = Int(trimmed[zRange])
            else {
                continue
            }
            let region = String(trimmed[regionRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !region.isEmpty else { continue }
            return SlurlDestination(
                region: region,
                x: max(SlurlParser.minXY, min(SlurlParser.maxXY, x)),
                y: max(SlurlParser.minXY, min(SlurlParser.maxXY, y)),
                z: max(SlurlParser.minZ, min(SlurlParser.maxZ, z)),
                gridHost: gridHost
            )
        }
        return nil
    }

    private static func resolveLibraryFolderIds(
        in snapshot: InventorySnapshot,
        explicitLibraryIds: Set<UUID>
    ) -> Set<UUID> {
        var libraryRoots = explicitLibraryIds
        for folder in snapshot.folders.values {
            let isSeparateRoot = folder.parentId == nil
                || folder.parentId == InventoryStreaming.nullUuid
            if isSeparateRoot, let rootId = snapshot.rootId, folder.id != rootId {
                libraryRoots.insert(folder.id)
            } else if isSeparateRoot,
                      folder.name.trimmingCharacters(in: .whitespacesAndNewlines)
                          .caseInsensitiveCompare("Library") == .orderedSame {
                libraryRoots.insert(folder.id)
            } else if folder.typeDefault == rootFolderType,
                      let rootId = snapshot.rootId,
                      folder.id != rootId {
                libraryRoots.insert(folder.id)
            }
        }
        guard !libraryRoots.isEmpty else { return [] }
        var excluded = Set<UUID>()
        for root in libraryRoots {
            excluded.formUnion(snapshot.subtreeFolderIds(root))
        }
        return excluded
    }

    private static func personalSystemFolderId(
        typeDefault: Int,
        in snapshot: InventorySnapshot,
        trashId: UUID?,
        libraryIds: Set<UUID>
    ) -> UUID? {
        let matching = snapshot.folders.values
            .filter { folder in
                folder.typeDefault == typeDefault
                    && folder.id != trashId
                    && !snapshot.isInTrashSubtree(folder.id)
                    && !libraryIds.contains(folder.id)
            }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        return matching.first?.id
    }
}

/// Pure `ViewerAsset` landmark download URL builder
/// (`?landmark_id=<uuid>`) with `EndpointSecurityPolicy`
/// enforcement (session 1832), mirroring
/// `GestureViewerAssetURL` / `NotecardViewerAssetURL`:
/// an opted-in cleartext custom grid's cap validates, a
/// strict grid rejects it, and a stale `landmark_id`
/// query item is replaced, never duplicated. Android
/// core requests the same `landmark_id=` form
/// (LandmarkResolutionTest).
enum LandmarkViewerAssetURL {
    static func build(
        capUrl: String,
        assetId: UUID,
        policy: EndpointSecurityPolicy
    ) -> URL? {
        let trimmed = capUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              (try? policy.validateUrl(trimmed)) != nil,
              var components = URLComponents(string: trimmed) else {
            return nil
        }
        var items = components.queryItems ?? []
        items.removeAll { $0.name == "landmark_id" }
        items.append(URLQueryItem(name: "landmark_id", value: assetId.uuidString.lowercased()))
        components.queryItems = items
        guard let url = components.url,
              (try? policy.validateUrl(url.absoluteString)) != nil else {
            return nil
        }
        return url
    }
}
