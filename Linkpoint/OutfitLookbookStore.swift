// OutfitLookbookStore.swift — Pure-Swift per-account Outfit Lookbook store
// managing pinned favorite outfit folders, proportionally downscaled portrait
// thumbnails (<= 256x320 px), pinned-first sorting, and orphan cleanup.

import Foundation
import Observation
#if canImport(UIKit)
    import UIKit
#endif

/// Filter tabs for the Outfit Lookbook grid/list.
enum OutfitLookbookFilter: String, CaseIterable, Equatable, Sendable {
    case all
    case pinned
}

/// Display layout mode for the Outfits screen.
enum OutfitLookbookDisplayMode: String, CaseIterable, Equatable, Sendable {
    case grid
    case list
}

/// Supported local thumbnail file formats for outfit lookbook cards.
enum OutfitLookbookThumbnailFormat: String, CaseIterable, Equatable, Sendable {
    case jpeg = "jpg"
    case heic
    case png

    var fileExtension: String { rawValue }
}

/// Pure-Swift pixel dimensions for lookbook thumbnail downscaling.
struct OutfitLookbookPixelSize: Equatable, Sendable {
    let width: Int
    let height: Int
}

/// Pure-Swift proportional portrait thumbnail downscaling math (`<= 256x320` px).
enum OutfitLookbookThumbnailBounds {
    static let maxWidth = 256
    static let maxHeight = 320
    static let defaultJpegQuality: Double = 0.82

    /// Returns true when both dimensions are positive and within `256x320` px.
    static func isWithinBounds(width: Int, height: Int) -> Bool {
        width > 0 && height > 0 && width <= maxWidth && height <= maxHeight
    }

    /// Proportionally downscales `(width, height)` to fit within `maxWidth x maxHeight`
    /// (`<= 256x320` px) without upscaling images already within bounds.
    /// Returns `nil` when either input dimension is `<= 0`.
    static func scaledSize(
        width: Int,
        height: Int,
        maxWidth: Int = OutfitLookbookThumbnailBounds.maxWidth,
        maxHeight: Int = OutfitLookbookThumbnailBounds.maxHeight
    ) -> OutfitLookbookPixelSize? {
        guard width > 0, height > 0, maxWidth > 0, maxHeight > 0 else {
            return nil
        }
        if width <= maxWidth, height <= maxHeight {
            return OutfitLookbookPixelSize(width: width, height: height)
        }
        let widthRatio = Double(maxWidth) / Double(width)
        let heightRatio = Double(maxHeight) / Double(height)
        let scale = min(widthRatio, heightRatio)
        let scaledW = max(1, min(maxWidth, Int((Double(width) * scale).rounded(.down))))
        let scaledH = max(1, min(maxHeight, Int((Double(height) * scale).rounded(.down))))
        return OutfitLookbookPixelSize(width: scaledW, height: scaledH)
    }

    #if canImport(UIKit)
        /// Proportionally downscales `image` to `<= 256x320` px (scale 1.0) and encodes
        /// it as JPEG (with PNG fallback if JPEG encoding fails).
        static func encodeThumbnail(
            from image: UIImage,
            quality: Double = defaultJpegQuality
        ) -> (data: Data, format: OutfitLookbookThumbnailFormat)? {
            let sourceWidth = Int((image.size.width * image.scale).rounded())
            let sourceHeight = Int((image.size.height * image.scale).rounded())
            guard let target = scaledSize(width: sourceWidth, height: sourceHeight) else {
                return nil
            }
            let targetSize = CGSize(width: target.width, height: target.height)
            let rendererFormat = UIGraphicsImageRendererFormat()
            rendererFormat.scale = 1.0
            rendererFormat.opaque = false
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: rendererFormat)
            let resized = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            if let jpegData = resized.jpegData(compressionQuality: CGFloat(quality)) {
                return (jpegData, .jpeg)
            }
            if let pngData = resized.pngData() {
                return (pngData, .png)
            }
            return nil
        }
    #endif
}

/// View-ready projection of a saved outfit folder for Lookbook grid and list cards.
struct OutfitLookbookEntry: Identifiable, Equatable, Sendable {
    let folder: InventoryFolderInfo
    let itemCount: Int
    let isPinned: Bool
    let isActive: Bool
    let hasThumbnail: Bool
    let hasUnsavedChanges: Bool

    var id: UUID { folder.id }

    init(
        folder: InventoryFolderInfo,
        itemCount: Int,
        isPinned: Bool,
        isActive: Bool,
        hasThumbnail: Bool,
        hasUnsavedChanges: Bool = false
    ) {
        self.folder = folder
        self.itemCount = itemCount
        self.isPinned = isPinned
        self.isActive = isActive
        self.hasThumbnail = hasThumbnail
        self.hasUnsavedChanges = hasUnsavedChanges
    }
}

/// Outcome of an `OutfitLookbookStore.reclaimBytes` pass (Android
/// `PurgeResult` shape for the lookbook store).
struct OutfitLookbookReclaimResult: Equatable, Sendable {
    var filesRemoved: Int = 0
    var bytesFreed: Int64 = 0
}

/// Per-account Outfit Lookbook store holding pinned favorite outfit folder UUIDs
/// (`outfit_pinned_v1_<accountScope>`) and app-private portrait thumbnails
/// (`<= 256x320` px) keyed by account scope and outfit folder UUID.
@MainActor
@Observable
final class OutfitLookbookStore {
    static let storageCategory = "outfit-lookbook"
    static let pinnedKeyPrefix = "outfit_pinned_v1_"

    /// Android `DEFAULT_OUTFIT_LOOKBOOK_MAX_BYTES` (16 MiB global ceiling
    /// across every account's thumbnails).
    static let defaultMaxTotalBytes: Int64 = 16 * 1024 * 1024
    /// Android `DEFAULT_OUTFIT_LOOKBOOK_MAX_FILES_PER_ACCOUNT`.
    static let defaultMaxFilesPerAccount = 128
    /// Android `CONSTRAINED_OUTFIT_LOOKBOOK_MAX_BYTES`
    /// (4 MiB, session 1493 DeviceTier propagation).
    static let constrainedMaxTotalBytes: Int64 = 4 * 1024 * 1024
    /// Android
    /// `CONSTRAINED_OUTFIT_LOOKBOOK_MAX_FILES_PER_ACCOUNT`.
    static let constrainedMaxFilesPerAccount = 64

    /// Currently active account's pinned outfit folder UUIDs.
    private(set) var pinnedFolderIds: Set<UUID> = []

    /// Monotonically incremented whenever thumbnails change so SwiftUI views refresh.
    private(set) var thumbnailRevision: Int = 0

    /// Currently bound account `(gridKey, name)` or `nil` when signed out.
    private(set) var activeAccount: (gridKey: String, name: String)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileStore: AccountFileStore
    @ObservationIgnored private let fileManager: FileManager

    /// Global thumbnail byte ceiling across all accounts; `<= 0` disables.
    @ObservationIgnored private(set) var maxTotalBytes: Int64
    /// Per-account thumbnail file cap; `<= 0` disables.
    @ObservationIgnored private(set) var maxFilesPerAccount: Int

    init(
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default,
        maxTotalBytes: Int64 = OutfitLookbookStore.defaultMaxTotalBytes,
        maxFilesPerAccount: Int = OutfitLookbookStore.defaultMaxFilesPerAccount
    ) {
        self.defaults = defaults
        self.fileManager = fileManager
        self.maxTotalBytes = max(0, maxTotalBytes)
        self.maxFilesPerAccount = max(0, maxFilesPerAccount)
        self.fileStore = AccountFileStore(
            category: Self.storageCategory,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
    }

    // MARK: - Account Scope & Persistence Keys

    /// Canonical sanitized account scope `<sanitizedGrid>_<sanitizedName>`.
    static func accountScope(gridKey: String, name: String) -> String {
        let sanitizedGrid = AccountFileStore.sanitize(gridKey, policy: .preserveUnderscoreRuns)
        let sanitizedName = AccountFileStore.sanitize(name, policy: .preserveUnderscoreRuns)
        return "\(sanitizedGrid)_\(sanitizedName)"
    }

    /// `UserDefaults` key for an account's pinned outfit folder UUIDs.
    static func pinnedDefaultsKey(gridKey: String, name: String) -> String {
        "\(pinnedKeyPrefix)\(accountScope(gridKey: gridKey, name: name))"
    }

    /// File name for a folder thumbnail in the given format.
    static func thumbnailFileName(
        folderId: UUID,
        format: OutfitLookbookThumbnailFormat = .jpeg
    ) -> String {
        "\(folderId.uuidString.lowercased()).\(format.fileExtension)"
    }

    /// Sidecar file name storing the synced Second Life texture asset UUID
    /// for an outfit folder (matches Android's `<folderId>.asset_id`).
    static func syncedAssetIdFileName(folderId: UUID) -> String {
        "\(folderId.uuidString.lowercased()).asset_id"
    }

    /// Session 1977 (Android b70f95be): the nil UUID is no
    /// outfit folder. A nil-stem thumbnail/sidecar file, a
    /// persisted nil pin, or a save for the nil folder must
    /// never list, pin, or persist as a real folder.
    /// Partial-zero UUIDs are real ids and are kept.
    static func isNilFolderId(_ id: UUID) -> Bool {
        id.uuidString.lowercased()
            == "00000000-0000-0000-0000-000000000000"
    }

    static func validFolderId(_ id: UUID?) -> UUID? {
        guard let id, !isNilFolderId(id) else { return nil }
        return id
    }

    /// Parses a thumbnail or `.asset_id` sidecar file name back to its outfit folder UUID.
    static func folderId(fromSidecarFileName fileName: String) -> UUID? {
        let lower = fileName.lowercased()
        let suffix = ".asset_id"
        guard lower.hasSuffix(suffix) else { return nil }
        let stem = String(lower.dropLast(suffix.count))
        return validFolderId(UUID(uuidString: stem))
    }

    /// Parses a thumbnail file name back to its outfit folder UUID when valid.
    static func folderId(fromThumbnailFileName fileName: String) -> UUID? {
        let lower = fileName.lowercased()
        for format in OutfitLookbookThumbnailFormat.allCases {
            let suffix = ".\(format.fileExtension)"
            if lower.hasSuffix(suffix) {
                let stem = String(lower.dropLast(suffix.count))
                return validFolderId(UUID(uuidString: stem))
            }
        }
        return nil
    }

    // MARK: - Session Binding

    /// Binds the store to `(gridKey, name)` and loads that account's pinned favorites.
    func bindAccount(gridKey: String, name: String) {
        activeAccount = (gridKey: gridKey, name: name)
        pinnedFolderIds = loadPinnedIds(gridKey: gridKey, name: name)
        thumbnailRevision &+= 1
    }

    /// Clears in-memory state on logout without deleting persisted per-account files.
    func unbindAccount() {
        activeAccount = nil
        pinnedFolderIds = []
        thumbnailRevision &+= 1
    }

    // MARK: - Pinned Favorites

    func isPinned(_ folderId: UUID) -> Bool {
        !Self.isNilFolderId(folderId)
            && pinnedFolderIds.contains(folderId)
    }

    @discardableResult
    func togglePin(_ folderId: UUID) -> Bool {
        guard !Self.isNilFolderId(folderId) else { return false }
        let nowPinned = !pinnedFolderIds.contains(folderId)
        setPinned(folderId, pinned: nowPinned)
        return nowPinned
    }

    func setPinned(_ folderId: UUID, pinned: Bool) {
        if pinned, !Self.isNilFolderId(folderId) {
            pinnedFolderIds.insert(folderId)
        } else {
            pinnedFolderIds.remove(folderId)
        }
        persistPinnedIds()
    }

    // MARK: - Thumbnail Storage

    /// Saves pre-encoded thumbnail bytes (JPEG/HEIC/PNG) for `folderId` under the
    /// active account as a local-only preview, removing any stale sibling format
    /// file and any `.asset_id` synced sidecar for the same folder.
    @discardableResult
    func saveThumbnailData(
        _ data: Data,
        for folderId: UUID,
        format: OutfitLookbookThumbnailFormat = .jpeg
    ) -> Bool {
        let saved = saveThumbnailDataInternal(data, for: folderId, format: format)
        if saved, let account = activeAccount {
            fileStore.remove(
                fileName: Self.syncedAssetIdFileName(folderId: folderId),
                gridKey: account.gridKey,
                name: account.name,
                missingSucceeds: true
            )
            thumbnailRevision &+= 1
        }
        return saved
    }

    /// Saves pre-encoded thumbnail bytes (JPEG/HEIC/PNG) for `folderId` and
    /// records `assetId` as the synced Second Life texture UUID so repeated
    /// loads reuse the cached image without re-downloading.
    @discardableResult
    func saveSyncedThumbnailData(
        _ data: Data,
        assetId: UUID,
        for folderId: UUID,
        format: OutfitLookbookThumbnailFormat = .jpeg
    ) -> Bool {
        guard let normalizedAssetId = LlsdXmlCodec.normalizeThumbnailId(assetId),
              let account = activeAccount else {
            return false
        }
        let saved = saveThumbnailDataInternal(data, for: folderId, format: format)
        if saved {
            _ = fileStore.saveData(
                Data(normalizedAssetId.uuidString.lowercased().utf8),
                fileName: Self.syncedAssetIdFileName(folderId: folderId),
                gridKey: account.gridKey,
                name: account.name
            )
            thumbnailRevision &+= 1
        }
        return saved
    }

    /// Returns the synced Second Life texture asset UUID cached for `folderId`
    /// under the active account, or `nil` when absent or local-only.
    func syncedThumbnailAssetId(for folderId: UUID) -> UUID? {
        guard let account = activeAccount,
              let data = fileStore.loadData(
                  fileName: Self.syncedAssetIdFileName(folderId: folderId),
                  gridKey: account.gridKey,
                  name: account.name
              ),
              let raw = String(data: data, encoding: .utf8)?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              let parsed = UUID(uuidString: raw) else {
            return nil
        }
        return LlsdXmlCodec.normalizeThumbnailId(parsed)
    }

    /// Returns `true` when `remoteAssetId` is a non-nil texture UUID that is
    /// not yet cached on disk for `folderId` (or whose cached asset UUID differs).
    func needsSyncedThumbnailDownload(for folderId: UUID, remoteAssetId: UUID?) -> Bool {
        guard let normalized = LlsdXmlCodec.normalizeThumbnailId(remoteAssetId) else {
            return false
        }
        if hasThumbnail(for: folderId), syncedThumbnailAssetId(for: folderId) == normalized {
            return false
        }
        return true
    }

    /// Reconciles local cache when the server reports `remoteAssetId == nil`:
    /// removes a previously synced thumbnail (preserving local-only thumbnails).
    @discardableResult
    func clearSyncedThumbnailIfRemovedRemotely(for folderId: UUID, remoteAssetId: UUID?) -> Bool {
        guard LlsdXmlCodec.normalizeThumbnailId(remoteAssetId) == nil,
              syncedThumbnailAssetId(for: folderId) != nil else {
            return false
        }
        removeThumbnail(for: folderId)
        return true
    }

    private func saveThumbnailDataInternal(
        _ data: Data,
        for folderId: UUID,
        format: OutfitLookbookThumbnailFormat
    ) -> Bool {
        guard !data.isEmpty, !Self.isNilFolderId(folderId),
              let account = activeAccount else {
            return false
        }
        for other in OutfitLookbookThumbnailFormat.allCases where other != format {
            let staleName = Self.thumbnailFileName(folderId: folderId, format: other)
            fileStore.remove(
                fileName: staleName,
                gridKey: account.gridKey,
                name: account.name,
                missingSucceeds: true
            )
        }
        let fileName = Self.thumbnailFileName(folderId: folderId, format: format)
        let saved = fileStore.saveData(
            data,
            fileName: fileName,
            gridKey: account.gridKey,
            name: account.name
        )
        if saved {
            let protectedURL = fileStore.fileURL(
                fileName: fileName,
                gridKey: account.gridKey,
                name: account.name
            )
            enforceLimits(
                targetAccountDir: fileStore.directory(
                    gridKey: account.gridKey,
                    name: account.name
                ),
                protectedURL: protectedURL
            )
        }
        return saved
    }

    /// Loads raw thumbnail bytes for `folderId` under the active account, checking
    /// JPEG, HEIC, and PNG formats.
    func thumbnailData(for folderId: UUID) -> Data? {
        guard let account = activeAccount else {
            return nil
        }
        for format in OutfitLookbookThumbnailFormat.allCases {
            let fileName = Self.thumbnailFileName(folderId: folderId, format: format)
            if let data = fileStore.loadData(
                fileName: fileName,
                gridKey: account.gridKey,
                name: account.name
            ) {
                return data
            }
        }
        return nil
    }

    /// True when any local thumbnail file exists on disk for `folderId`.
    func hasThumbnail(for folderId: UUID) -> Bool {
        guard let account = activeAccount else {
            return false
        }
        for format in OutfitLookbookThumbnailFormat.allCases {
            let fileName = Self.thumbnailFileName(folderId: folderId, format: format)
            if fileStore.exists(
                fileName: fileName,
                gridKey: account.gridKey,
                name: account.name
            ) {
                return true
            }
        }
        return false
    }

    /// Removes any stored thumbnail files for `folderId` under the active account.
    func removeThumbnail(for folderId: UUID) {
        guard let account = activeAccount else {
            return
        }
        var removedAny = false
        for format in OutfitLookbookThumbnailFormat.allCases {
            let fileName = Self.thumbnailFileName(folderId: folderId, format: format)
            if fileStore.exists(fileName: fileName, gridKey: account.gridKey, name: account.name),
               fileStore.remove(
                   fileName: fileName,
                   gridKey: account.gridKey,
                   name: account.name,
                   missingSucceeds: true
               ) {
                removedAny = true
            }
        }
        let sidecarName = Self.syncedAssetIdFileName(folderId: folderId)
        if fileStore.exists(fileName: sidecarName, gridKey: account.gridKey, name: account.name),
           fileStore.remove(
               fileName: sidecarName,
               gridKey: account.gridKey,
               name: account.name,
               missingSucceeds: true
           ) {
            removedAny = true
        }
        if removedAny {
            thumbnailRevision &+= 1
        }
    }

    #if canImport(UIKit)
        /// Proportionally downscales `image` to `<= 256x320` px and persists it for `folderId`.
        @discardableResult
        func saveThumbnail(image: UIImage, for folderId: UUID) -> Bool {
            guard let encoded = OutfitLookbookThumbnailBounds.encodeThumbnail(from: image) else {
                return false
            }
            return saveThumbnailData(encoded.data, for: folderId, format: encoded.format)
        }

        /// Proportionally downscales `image` to `<= 256x320` px, persists it for
        /// `folderId`, and records `assetId` as the synced Second Life texture UUID.
        @discardableResult
        func saveSyncedThumbnail(image: UIImage, assetId: UUID, for folderId: UUID) -> Bool {
            guard let encoded = OutfitLookbookThumbnailBounds.encodeThumbnail(from: image) else {
                return false
            }
            return saveSyncedThumbnailData(
                encoded.data,
                assetId: assetId,
                for: folderId,
                format: encoded.format
            )
        }

        /// Loads the stored thumbnail `UIImage` for `folderId`, or `nil` when absent.
        func thumbnailImage(for folderId: UUID) -> UIImage? {
            guard let data = thumbnailData(for: folderId) else {
                return nil
            }
            return UIImage(data: data)
        }
    #endif

    // MARK: - Bounded Store (Android 5726655a)

    /// Updates the global byte ceiling and per-account thumbnail file cap
    /// in place and immediately enforces both across all stored accounts.
    /// Non-positive values disable that limit (Android `updateLimits`).
    func updateLimits(maxTotalBytes: Int64, maxFilesPerAccount: Int) {
        self.maxTotalBytes = max(0, maxTotalBytes)
        self.maxFilesPerAccount = max(0, maxFilesPerAccount)
        if enforceLimits(targetAccountDir: nil, protectedURL: nil) > 0 {
            thumbnailRevision &+= 1
        }
    }

    /// Total bytes occupied by persisted thumbnails across all accounts.
    func totalBytesOnDisk() -> Int64 {
        collectAllThumbnails().reduce(Int64(0)) { $0 + $1.sizeBytes }
    }

    /// Reclaims up to `bytesToFree` bytes of cached thumbnails, evicting
    /// oldest unpinned thumbnails first and preserving pinned favorites
    /// longest (Android `reclaimBytes`).
    @discardableResult
    func reclaimBytes(_ bytesToFree: Int64) -> OutfitLookbookReclaimResult {
        guard bytesToFree > 0 else {
            return OutfitLookbookReclaimResult()
        }
        var result = OutfitLookbookReclaimResult()
        for entry in collectAllThumbnails().sorted(by: Self.evictionOrder) {
            if result.bytesFreed >= bytesToFree {
                break
            }
            if (try? fileManager.removeItem(at: entry.url)) != nil {
                result.filesRemoved += 1
                result.bytesFreed += entry.sizeBytes
                pruneEmptyAccountDir(entry.url.deletingLastPathComponent(), protectedDir: nil)
            }
        }
        if result.filesRemoved > 0 {
            thumbnailRevision &+= 1
        }
        return result
    }

    private struct ThumbnailEntry {
        let url: URL
        let sizeBytes: Int64
        let modifiedAt: Date
        let isPinned: Bool
    }

    /// Oldest unpinned first; pinned favorites are evicted last.
    private static func evictionOrder(_ lhs: ThumbnailEntry, _ rhs: ThumbnailEntry) -> Bool {
        if lhs.isPinned != rhs.isPinned {
            return !lhs.isPinned
        }
        if lhs.modifiedAt != rhs.modifiedAt {
            return lhs.modifiedAt < rhs.modifiedAt
        }
        return lhs.url.path < rhs.url.path
    }

    private func pinnedIds(accountDirName: String) -> Set<UUID> {
        var ids = Set(
            (defaults.stringArray(forKey: Self.pinnedKeyPrefix + accountDirName) ?? [])
                .compactMap(UUID.init(uuidString:))
                .filter { !Self.isNilFolderId($0) }
        )
        if let account = activeAccount,
           Self.accountScope(gridKey: account.gridKey, name: account.name) == accountDirName {
            ids.formUnion(pinnedFolderIds)
        }
        return ids
    }

    private func collectThumbnails(inAccountDir dir: URL) -> [ThumbnailEntry] {
        guard let files = try? fileManager.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        let pinned = pinnedIds(accountDirName: dir.lastPathComponent)
        var entries: [ThumbnailEntry] = []
        for url in files {
            guard let folderId = Self.folderId(fromThumbnailFileName: url.lastPathComponent),
                  let attributes = try? fileManager.attributesOfItem(atPath: url.path),
                  (attributes[.type] as? FileAttributeType) == .typeRegular else {
                continue
            }
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            entries.append(
                ThumbnailEntry(
                    url: url,
                    sizeBytes: max(0, size),
                    modifiedAt: (attributes[.modificationDate] as? Date) ?? .distantPast,
                    isPinned: pinned.contains(folderId)
                )
            )
        }
        return entries
    }

    private func collectAllThumbnails() -> [ThumbnailEntry] {
        accountDirs().flatMap { collectThumbnails(inAccountDir: $0) }
    }

    private func accountDirs() -> [URL] {
        guard let categoryDir = fileStore.categoryDirectory(),
              let children = try? fileManager.contentsOfDirectory(
                  at: categoryDir,
                  includingPropertiesForKeys: nil
              ) else {
            return []
        }
        return children.filter { url in
            var isDirectory: ObjCBool = false
            return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
                && isDirectory.boolValue
        }
    }

    /// Enforces the per-account file cap (target account only when given)
    /// then the global byte cap, oldest unpinned first; the just-saved
    /// `protectedURL` is never evicted. Returns files removed.
    @discardableResult
    private func enforceLimits(targetAccountDir: URL?, protectedURL: URL?) -> Int {
        let protectedPath = protectedURL?.standardizedFileURL.path
        let protectedDir = protectedURL?.deletingLastPathComponent()
        var removed = 0

        if maxFilesPerAccount > 0 {
            let dirs = targetAccountDir.map { [$0] } ?? accountDirs()
            for dir in dirs {
                let entries = collectThumbnails(inAccountDir: dir)
                var remaining = entries.count
                guard remaining > maxFilesPerAccount else {
                    continue
                }
                for entry in entries.sorted(by: Self.evictionOrder) {
                    if remaining <= maxFilesPerAccount {
                        break
                    }
                    if entry.url.standardizedFileURL.path == protectedPath {
                        continue
                    }
                    if (try? fileManager.removeItem(at: entry.url)) != nil {
                        remaining -= 1
                        removed += 1
                    }
                }
                pruneEmptyAccountDir(dir, protectedDir: protectedDir)
            }
        }

        if maxTotalBytes > 0 {
            let entries = collectAllThumbnails()
            var total = entries.reduce(Int64(0)) { $0 + $1.sizeBytes }
            if total > maxTotalBytes {
                for entry in entries.sorted(by: Self.evictionOrder) {
                    if total <= maxTotalBytes {
                        break
                    }
                    if entry.url.standardizedFileURL.path == protectedPath {
                        continue
                    }
                    if (try? fileManager.removeItem(at: entry.url)) != nil {
                        total = max(0, total - entry.sizeBytes)
                        removed += 1
                        pruneEmptyAccountDir(
                            entry.url.deletingLastPathComponent(),
                            protectedDir: protectedDir
                        )
                    }
                }
            }
        }
        return removed
    }

    private func pruneEmptyAccountDir(_ dir: URL, protectedDir: URL?) {
        guard dir.standardizedFileURL.path != protectedDir?.standardizedFileURL.path,
              dir.standardizedFileURL.path
              != fileStore.categoryDirectory()?.standardizedFileURL.path,
              let children = try? fileManager.contentsOfDirectory(
                  at: dir,
                  includingPropertiesForKeys: nil
              ),
              children.isEmpty else {
            return
        }
        try? fileManager.removeItem(at: dir)
    }

    // MARK: - Orphan Cleanup & Account Removal

    /// Removes pinned state and thumbnail files for a deleted outfit folder.
    func removeOutfitArtifacts(for folderId: UUID) {
        if pinnedFolderIds.remove(folderId) != nil {
            persistPinnedIds()
        }
        removeThumbnail(for: folderId)
    }

    /// Removes orphaned pins and thumbnail files whose outfit folders no longer exist.
    @discardableResult
    func pruneOrphans(validFolderIds: Set<UUID>) -> Int {
        guard let account = activeAccount else {
            return 0
        }
        var removedCount = 0

        let orphanedPins = pinnedFolderIds.subtracting(validFolderIds)
        if !orphanedPins.isEmpty {
            pinnedFolderIds.subtract(orphanedPins)
            persistPinnedIds()
            removedCount += orphanedPins.count
        }

        var removedThumbnail = false
        for fileName in fileStore.listFileNames(gridKey: account.gridKey, name: account.name) {
            let folderId = Self.folderId(fromThumbnailFileName: fileName)
                ?? Self.folderId(fromSidecarFileName: fileName)
            guard let folderId else {
                continue
            }
            if !validFolderIds.contains(folderId) {
                if fileStore.remove(
                    fileName: fileName,
                    gridKey: account.gridKey,
                    name: account.name,
                    missingSucceeds: true
                ) {
                    removedThumbnail = true
                    removedCount += 1
                }
            }
        }
        if removedThumbnail {
            thumbnailRevision &+= 1
        }
        return removedCount
    }

    /// Permanently deletes all pinned favorites and thumbnail files for an account
    /// (e.g. when a saved account is removed from the device).
    func clearAccountData(gridKey: String, name: String) {
        let key = Self.pinnedDefaultsKey(gridKey: gridKey, name: name)
        defaults.removeObject(forKey: key)

        if let dir = fileStore.directory(gridKey: gridKey, name: name),
           fileManager.fileExists(atPath: dir.path) {
            try? fileManager.removeItem(at: dir)
        }

        if let current = activeAccount,
           Self.accountScope(gridKey: current.gridKey, name: current.name)
           == Self.accountScope(gridKey: gridKey, name: name) {
            pinnedFolderIds = []
            thumbnailRevision &+= 1
        }
    }

    /// Removes persisted pinned favorites and thumbnail files for an account
    /// without requiring an active `OutfitLookbookStore` instance (e.g. when a
    /// saved account is removed from `SessionLifecycleStore`).
    static func clearPersistedAccountData(
        gridKey: String,
        name: String,
        defaults: UserDefaults = .standard,
        rootDirectory: URL? = nil,
        fileManager: FileManager = .default
    ) {
        let key = Self.pinnedDefaultsKey(gridKey: gridKey, name: name)
        defaults.removeObject(forKey: key)

        let store = AccountFileStore(
            category: Self.storageCategory,
            sanitizationPolicy: .preserveUnderscoreRuns,
            rootDirectory: rootDirectory,
            fileManager: fileManager
        )
        if let dir = store.directory(gridKey: gridKey, name: name),
           fileManager.fileExists(atPath: dir.path) {
            try? fileManager.removeItem(at: dir)
        }
    }

    // MARK: - Sorting, Filtering & Active Outfit Resolution

    /// Resolves the currently active base outfit folder UUID from Current Outfit's
    /// `AT_LINK_FOLDER` (assetType 25) entry when present.
    static func activeOutfitFolderId(in snapshot: InventorySnapshot) -> UUID? {
        guard let cofId = snapshot.currentOutfitFolderId() else {
            return nil
        }
        let cofItems = snapshot.items[cofId] ?? []
        guard let baseLink = cofItems.first(where: {
            $0.assetType == InventoryFindOriginalLogic.assetLinkFolder && $0.assetId != nil
        }) else {
            return nil
        }
        return baseLink.assetId
    }

    /// Returns `true` when both the Current Outfit Folder and the active base outfit
    /// folder are loaded and their deduplicated target item ID sets differ (matching
    /// Firestorm's `LLAppearanceMgr::isOutfitDirty()`).
    /// Returns `false` when no active outfit is set or either folder has not loaded yet
    /// so unloaded folders never surface a false dirty badge.
    static func isActiveOutfitDirty(in snapshot: InventorySnapshot) -> Bool {
        guard let cofId = snapshot.currentOutfitFolderId(),
              let activeFolderId = activeOutfitFolderId(in: snapshot),
              snapshot.loaded.contains(cofId),
              snapshot.loaded.contains(activeFolderId) else {
            return false
        }
        let cofTargets = deduplicatedOutfitTargetIds(
            items: snapshot.items[cofId] ?? [],
            in: snapshot
        )
        let activeTargets = deduplicatedOutfitTargetIds(
            items: snapshot.items[activeFolderId] ?? [],
            in: snapshot
        )
        return cofTargets != activeTargets
    }

    /// Deduplicates target item UUIDs for an outfit folder or COF, skipping
    /// `AT_LINK_FOLDER` (25) base-outfit pointer links.
    static func deduplicatedOutfitTargetIds(
        items: [InventoryItemInfo],
        in snapshot: InventorySnapshot
    ) -> Set<UUID> {
        var targets = Set<UUID>()
        targets.reserveCapacity(items.count)
        for item in items {
            if item.assetType == InventoryFindOriginalLogic.assetLinkFolder {
                continue
            }
            targets.insert(snapshot.linkTargetId(item))
        }
        return targets
    }

    /// Produces pinned-first sorted lookbook entries filtered by `filter` and search `query`.
    func sortedEntries(
        folders: [InventoryFolderInfo],
        itemCounts: [UUID: Int] = [:],
        activeFolderId: UUID? = nil,
        isActiveDirty: Bool = false,
        filter: OutfitLookbookFilter = .all,
        query: String = ""
    ) -> [OutfitLookbookEntry] {
        // Touch thumbnailRevision so SwiftUI views observing sortedEntries re-render on thumbnail updates.
        _ = thumbnailRevision
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filtered = folders.filter { folder in
            if filter == .pinned, !pinnedFolderIds.contains(folder.id) {
                return false
            }
            if !trimmedQuery.isEmpty,
               !folder.name.lowercased().contains(trimmedQuery) {
                return false
            }
            return true
        }

        let sorted = filtered.sorted { lhs, rhs in
            let lhsPinned = pinnedFolderIds.contains(lhs.id)
            let rhsPinned = pinnedFolderIds.contains(rhs.id)
            if lhsPinned != rhsPinned {
                return lhsPinned
            }
            let nameOrder = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if nameOrder != .orderedSame {
                return nameOrder == .orderedAscending
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        return sorted.map { folder in
            let isActive = activeFolderId == folder.id
            return OutfitLookbookEntry(
                folder: folder,
                itemCount: itemCounts[folder.id] ?? 0,
                isPinned: pinnedFolderIds.contains(folder.id),
                isActive: isActive,
                hasThumbnail: hasThumbnail(for: folder.id),
                hasUnsavedChanges: isActive && isActiveDirty
            )
        }
    }

    /// Counts how many of `folders` are currently pinned.
    func pinnedCount(in folders: [InventoryFolderInfo]) -> Int {
        folders.reduce(into: 0) { count, folder in
            if pinnedFolderIds.contains(folder.id) {
                count += 1
            }
        }
    }

    /// Read-only local lookbook projection for disconnected browsing in `OfflineCompanionHubView`.
    struct OfflineLookbookFolderEntry: Identifiable, Equatable, Sendable {
        let folderId: UUID
        let isPinned: Bool
        let thumbnailURL: URL?

        var id: UUID { folderId }
    }

    /// Lists locally pinned and/or thumbnail-cached outfit folder IDs for `(gridKey, name)`
    /// without mutating `activeAccount` or touching any network session.
    func offlineLookbookFolders(gridKey: String, name: String) -> [OfflineLookbookFolderEntry] {
        let trimmedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedGrid.isEmpty, !trimmedName.isEmpty else { return [] }

        let pinned = loadPinnedIds(gridKey: trimmedGrid, name: trimmedName)
        var thumbnailsById: [UUID: URL] = [:]
        if let dir = fileStore.accountDirectory(gridKey: trimmedGrid, name: trimmedName),
           let urls = try? fileManager.contentsOfDirectory(
               at: dir,
               includingPropertiesForKeys: [.isRegularFileKey],
               options: [.skipsHiddenFiles]
           ) {
            for url in urls {
                if let folderId = Self.folderId(fromThumbnailFileName: url.lastPathComponent),
                   thumbnailsById[folderId] == nil {
                    thumbnailsById[folderId] = url
                }
            }
        }

        let allIds = pinned.union(thumbnailsById.keys)
        return allIds
            .map { folderId in
                OfflineLookbookFolderEntry(
                    folderId: folderId,
                    isPinned: pinned.contains(folderId),
                    thumbnailURL: thumbnailsById[folderId]
                )
            }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned {
                    return lhs.isPinned && !rhs.isPinned
                }
                return lhs.folderId.uuidString < rhs.folderId.uuidString
            }
    }

    // MARK: - Private Helpers

    private func loadPinnedIds(gridKey: String, name: String) -> Set<UUID> {
        let key = Self.pinnedDefaultsKey(gridKey: gridKey, name: name)
        guard let rawStrings = defaults.stringArray(forKey: key) else {
            return []
        }
        return Set(
            rawStrings.compactMap(UUID.init(uuidString:))
                .filter { !Self.isNilFolderId($0) }
        )
    }

    private func persistPinnedIds() {
        guard let account = activeAccount else {
            return
        }
        let key = Self.pinnedDefaultsKey(gridKey: account.gridKey, name: account.name)
        let sortedStrings = pinnedFolderIds
            .filter { !Self.isNilFolderId($0) }
            .map { $0.uuidString.lowercased() }.sorted()
        defaults.set(sortedStrings, forKey: key)
    }
}
