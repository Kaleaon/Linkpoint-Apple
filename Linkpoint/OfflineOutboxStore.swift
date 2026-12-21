// Linkpoint for iOS — encrypted per-account offline outbox & IM peer cache
// (parity with Android PR #1875 `OfflineOutboxStore.kt`).
//
// File layout under app-private Application Support (matching ChatLogStore.swift):
//   Application Support/linkpoint/offline_outbox/<sanitizedAccountScope>/outbox.enc
//   Application Support/linkpoint/offline_outbox/<sanitizedAccountScope>/peers.enc
//
// Security guarantees:
// - Every queued item and cached IM peer is encrypted at rest with CryptoKit
//   AES-256-GCM (12-byte nonce, 16-byte authentication tag) using a device-only
//   256-bit SymmetricKey stored in KeychainStore (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`,
//   no iCloud Keychain sync).
// - Fail-closed: if KeychainStore returns an error (e.g., `errSecInteractionNotAllowed`)
//   or AES.GCM fails, nothing is written to disk and there is no plaintext fallback.
// - Storage hygiene: `offline_outbox/` is excluded from iCloud backup
//   (`isExcludedFromBackup = true`), and message bodies, notecard text, and peer
//   names are never logged in diagnostics.

import Foundation
#if canImport(CryptoKit)
    import CryptoKit
#endif

/// Lifecycle state of a queued offline outbox action.
enum OfflineOutboxItemStatus: String, Codable, Equatable, Sendable {
    case pending
    case syncing
    case failed
}

/// Typed failure codes persisted when a post-login replay attempt fails.
enum OfflineOutboxSyncFailureCode: String, Codable, Equatable, Sendable {
    case invalidRecipient
    case invalidOutfitFolder
    case notConnected
    case inventoryNotReady
    case outfitBlockedByRlva
    case outfitMandatoryBodyPart
    case outfitUnsupportedItem
    case outfitNotWorn
    case outfitEquipFailed
    case networkTimeout
    case networkError
    case syncFailed
}

/// Supported offline outbox payload kinds (matching Android PR #1875).
/// Group chat messages, local chat broadcasts, and notecard embedded inventory
/// assets are intentionally out of scope.
enum OfflineOutboxPayload: Codable, Equatable, Sendable {
    case queuedImReply(peerId: String, peerDisplayName: String, messageBody: String)
    case offlineNotecardDraft(title: String, description: String, bodyText: String)
    case deferredOutfitEquip(folderId: String, outfitTitle: String, replace: Bool)

    var peerUUID: UUID? {
        guard case .queuedImReply(let peerId, _, _) = self else { return nil }
        return UUID(uuidString: peerId.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var folderUUID: UUID? {
        guard case .deferredOutfitEquip(let folderId, _, _) = self else { return nil }
        return UUID(uuidString: folderId.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// One encrypted queued action scoped strictly to a single canonical account.
struct OfflineOutboxItem: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let accountScope: String
    let createdAtMs: Int64
    let updatedAtMs: Int64
    let status: OfflineOutboxItemStatus
    let lastError: String?
    let lastErrorCode: OfflineOutboxSyncFailureCode?
    let payload: OfflineOutboxPayload

    init(
        id: String,
        accountScope: String,
        createdAtMs: Int64,
        updatedAtMs: Int64,
        status: OfflineOutboxItemStatus = .pending,
        lastError: String? = nil,
        lastErrorCode: OfflineOutboxSyncFailureCode? = nil,
        payload: OfflineOutboxPayload
    ) {
        self.id = id
        self.accountScope = accountScope
        self.createdAtMs = createdAtMs
        self.updatedAtMs = updatedAtMs
        self.status = status
        self.lastError = lastError
        self.lastErrorCode = lastErrorCode
        self.payload = payload
    }

    /// True when the item has been queued for at least 24 hours.
    func isStale(nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        nowMs - createdAtMs >= OfflineOutboxStore.staleItemAgeMs
    }

    func updating(
        updatedAtMs: Int64,
        status: OfflineOutboxItemStatus? = nil,
        lastError: String?? = nil,
        lastErrorCode: OfflineOutboxSyncFailureCode?? = nil,
        payload: OfflineOutboxPayload? = nil
    ) -> OfflineOutboxItem {
        OfflineOutboxItem(
            id: id,
            accountScope: accountScope,
            createdAtMs: createdAtMs,
            updatedAtMs: updatedAtMs,
            status: status ?? self.status,
            lastError: lastError ?? self.lastError,
            lastErrorCode: lastErrorCode ?? self.lastErrorCode,
            payload: payload ?? self.payload
        )
    }
}

/// Cached 1-on-1 IM peer recorded during a live session so offline users can
/// select a valid target UUID when queueing a reply.
struct CachedImPeer: Identifiable, Codable, Equatable, Sendable {
    let channelKey: String
    let peerId: String
    let displayName: String
    let updatedAtMs: Int64

    var id: String { channelKey }

    var peerUUID: UUID? {
        UUID(uuidString: peerId.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// Validation and storage errors returned by `OfflineOutboxStore`.
enum OfflineOutboxError: Equatable, Sendable {
    case encryptionUnavailable
    case queueFull
    case emptyContent
    case notecardTooLarge
    case invalidTarget
    case itemNotFound
}

/// Typed operation result for `OfflineOutboxStore` mutations.
enum OfflineOutboxResult<Value: Equatable & Sendable>: Equatable, Sendable {
    case ok(Value)
    case error(OfflineOutboxError, detail: String? = nil)
}

/// Result of loading an account's encrypted outbox, distinguishing an empty
/// outbox from a Keychain/decryption failure.
enum OfflineOutboxLoadResult: Equatable, Sendable {
    case ok([OfflineOutboxItem])
    case encryptionUnavailable
}

/// Thread-safe, fail-closed encrypted per-account offline outbox and peer cache.
final class OfflineOutboxStore: @unchecked Sendable {
    static let defaultKeyAlias = "linkpoint_offline_outbox"
    static let maxItemsPerAccount = 50
    static let maxCachedPeersPerAccount = 200
    static let staleItemAgeMs: Int64 = 24 * 60 * 60 * 1000
    static let maxNotecardTitleChars = 63
    static let maxNotecardDescChars = 127
    static let maxNotecardBodyBytes = NotecardEditorRules.maxBodyBytes

    static let outboxFileName = "outbox.enc"
    static let peersFileName = "peers.enc"
    static let nonceByteCount = 12
    static let tagByteCount = 16

    static let shared: OfflineOutboxStore = {
        let root = defaultRootDirectory()
        return OfflineOutboxStore(rootDirectory: root)
    }()

    private static let allowedScopeScalars = CharacterSet.alphanumerics
        .union(CharacterSet(charactersIn: "-_."))

    private let rootDirectory: URL
    private let keychain: KeychainStore
    private let keyService: String
    private let keyAlias: String
    private let fileManager: FileManager
    private let clockMs: () -> Int64
    private let lock = NSLock()
    private var revisionValue: Int64 = 0
    private var peerCache: [String: [CachedImPeer]] = [:]

    /// Monotonically incremented on every persisted mutation so SwiftUI views can refresh.
    var revision: Int64 {
        lock.withLock { revisionValue }
    }

    init(
        rootDirectory: URL? = nil,
        keychain: KeychainStore = .shared,
        keyService: String = KeychainStore.offlineOutboxKeyService,
        keyAlias: String = OfflineOutboxStore.defaultKeyAlias,
        fileManager: FileManager = .default,
        clockMs: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }
    ) {
        self.rootDirectory = rootDirectory ?? Self.defaultRootDirectory(fileManager: fileManager)
        self.keychain = keychain
        self.keyService = keyService
        self.keyAlias = keyAlias
        self.fileManager = fileManager
        self.clockMs = clockMs
    }

    // MARK: - Canonical Account Scope & Storage Paths

    /// Default app-private directory: `Application Support/linkpoint/offline_outbox/`.
    static func defaultRootDirectory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("linkpoint", isDirectory: true)
            .appendingPathComponent("offline_outbox", isDirectory: true)
    }

    /// Canonical sanitized account scope `<sanitizedGrid>_<sanitizedLowercaseName>`.
    /// Returns an empty string if either `gridKey` or `accountName` is blank.
    static func canonicalAccountScope(gridKey: String, accountName: String) -> String {
        let trimmedGrid = gridKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = accountName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmedGrid.isEmpty, !trimmedName.isEmpty else { return "" }
        let safeGrid = sanitizeToken(trimmedGrid)
        let safeName = sanitizeToken(trimmedName)
        guard !safeGrid.isEmpty, !safeName.isEmpty else { return "" }
        return "\(safeGrid)_\(safeName)"
    }

    /// Sanitizes an already-composed account scope token, preventing directory traversal.
    static func sanitizeScope(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let cleaned = sanitizeToken(trimmed)
        if cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty {
            return ""
        }
        return cleaned
    }

    private static func sanitizeToken(_ raw: String) -> String {
        let mapped = String(raw.unicodeScalars.map { scalar in
            allowedScopeScalars.contains(scalar) ? Character(scalar) : "_"
        })
        if mapped.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty {
            return ""
        }
        return mapped
    }

    // MARK: - Reading Outbox

    func loadItemsResult(accountScope: String) -> OfflineOutboxLoadResult {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .ok([]) }
        return lock.withLock {
            readOutboxEnvelopeLocked(scope: scope)
        }
    }

    func loadItems(accountScope: String) -> [OfflineOutboxItem] {
        switch loadItemsResult(accountScope: accountScope) {
        case .ok(let items):
            return items
        case .encryptionUnavailable:
            return []
        }
    }

    func pendingCount(accountScope: String) -> Int {
        loadItems(accountScope: accountScope).count
    }

    func hasPendingItems(accountScope: String) -> Bool {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return false }
        return lock.withLock {
            let fileURL = outboxFileURL(scope: scope)
            guard fileManager.fileExists(atPath: fileURL.path) else { return false }
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                return !items.isEmpty
            case .encryptionUnavailable:
                return false
            }
        }
    }

    // MARK: - Enqueueing Items

    func enqueueImReply(
        accountScope: String,
        peerId: UUID,
        peerDisplayName: String,
        messageBody: String
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        let cleanBody = messageBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBody.isEmpty else { return .error(.emptyContent) }
        let trimmedName = peerDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = trimmedName.isEmpty ? peerId.uuidString.lowercased() : trimmedName
        let payload = OfflineOutboxPayload.queuedImReply(
            peerId: peerId.uuidString.lowercased(),
            peerDisplayName: cleanName,
            messageBody: cleanBody
        )
        return enqueueItem(scope: scope, payload: payload, replaceExistingReplaceOutfit: false)
    }

    func enqueueNotecardDraft(
        accountScope: String,
        title: String,
        description: String = "",
        bodyText: String
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNotecardTitleChars))
        let cleanDesc = String(description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNotecardDescChars))
        guard !cleanTitle.isEmpty else { return .error(.emptyContent) }
        let bodyBytes = bodyText.utf8.count
        if bodyBytes > Self.maxNotecardBodyBytes {
            return .error(
                .notecardTooLarge,
                detail: "Notecard body is \(bodyBytes) bytes (limit \(Self.maxNotecardBodyBytes) UTF-8 bytes)."
            )
        }
        let payload = OfflineOutboxPayload.offlineNotecardDraft(
            title: cleanTitle,
            description: cleanDesc,
            bodyText: bodyText
        )
        return enqueueItem(scope: scope, payload: payload, replaceExistingReplaceOutfit: false)
    }

    /// Queues a deferred outfit equip. When `replace` is `true`, any prior queued
    /// replace-outfit item for `accountScope` is replaced so only the latest selection remains.
    func enqueueOutfitEquip(
        accountScope: String,
        folderId: UUID,
        outfitTitle: String,
        replace: Bool = true
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        let trimmedTitle = outfitTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTitle = trimmedTitle.isEmpty ? "Saved Outfit" : trimmedTitle
        let payload = OfflineOutboxPayload.deferredOutfitEquip(
            folderId: folderId.uuidString.lowercased(),
            outfitTitle: cleanTitle,
            replace: replace
        )
        return enqueueItem(scope: scope, payload: payload, replaceExistingReplaceOutfit: replace)
    }

    // MARK: - Updating & Status Transitions

    func updateImReply(
        accountScope: String,
        itemId: String,
        newBody: String
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let cleanBody = newBody.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBody.isEmpty else { return .error(.emptyContent) }
        return updateItemPayload(accountScope: accountScope, itemId: itemId) { existing in
            guard case .queuedImReply(let peerId, let peerDisplayName, _) = existing.payload else {
                return .error(.invalidTarget)
            }
            return .ok(.queuedImReply(peerId: peerId, peerDisplayName: peerDisplayName, messageBody: cleanBody))
        }
    }

    func updateNotecardDraft(
        accountScope: String,
        itemId: String,
        title: String,
        description: String,
        bodyText: String
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNotecardTitleChars))
        let cleanDesc = String(description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxNotecardDescChars))
        guard !cleanTitle.isEmpty else { return .error(.emptyContent) }
        let bodyBytes = bodyText.utf8.count
        if bodyBytes > Self.maxNotecardBodyBytes {
            return .error(
                .notecardTooLarge,
                detail: "Notecard body is \(bodyBytes) bytes (limit \(Self.maxNotecardBodyBytes) UTF-8 bytes)."
            )
        }
        return updateItemPayload(accountScope: accountScope, itemId: itemId) { existing in
            guard case .offlineNotecardDraft = existing.payload else {
                return .error(.invalidTarget)
            }
            return .ok(.offlineNotecardDraft(title: cleanTitle, description: cleanDesc, bodyText: bodyText))
        }
    }

    func updateOutfitEquipMode(
        accountScope: String,
        itemId: String,
        replace: Bool
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .error(.encryptionUnavailable)
            }
            guard let existing = loaded.first(where: { $0.id == itemId }) else {
                return .error(.itemNotFound)
            }
            guard case .deferredOutfitEquip(let folderId, let outfitTitle, _) = existing.payload else {
                return .error(.invalidTarget)
            }
            let updatedItem = existing.updating(
                updatedAtMs: clockMs(),
                status: .pending,
                lastError: .some(nil),
                lastErrorCode: .some(nil),
                payload: .deferredOutfitEquip(folderId: folderId, outfitTitle: outfitTitle, replace: replace)
            )
            let updatedList: [OfflineOutboxItem] = loaded.compactMap { item in
                if item.id == itemId { return updatedItem }
                if replace, case .deferredOutfitEquip(_, _, let otherReplace) = item.payload, otherReplace {
                    return nil
                }
                return item
            }
            guard writeOutboxEnvelopeLocked(scope: scope, items: updatedList) else {
                return .error(.encryptionUnavailable)
            }
            revisionValue &+= 1
            return .ok(updatedItem)
        }
    }

    @discardableResult
    func markStatus(
        accountScope: String,
        itemId: String,
        status: OfflineOutboxItemStatus,
        lastError: String? = nil,
        lastErrorCode: OfflineOutboxSyncFailureCode? = nil
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .error(.encryptionUnavailable)
            }
            guard let index = loaded.firstIndex(where: { $0.id == itemId }) else {
                return .error(.itemNotFound)
            }
            let cleanedError = lastError?.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalError = (cleanedError?.isEmpty == false) ? cleanedError : nil
            let updatedItem = loaded[index].updating(
                updatedAtMs: clockMs(),
                status: status,
                lastError: .some(finalError),
                lastErrorCode: .some(lastErrorCode)
            )
            var updatedList = loaded
            updatedList[index] = updatedItem
            guard writeOutboxEnvelopeLocked(scope: scope, items: updatedList) else {
                return .error(.encryptionUnavailable)
            }
            revisionValue &+= 1
            return .ok(updatedItem)
        }
    }

    /// Resets any items left in `.syncing` after an unexpected app termination or
    /// disconnect back to `.pending` so the resident can explicitly review them on reconnect.
    @discardableResult
    func recoverInterruptedSyncingItems(accountScope: String) -> OfflineOutboxLoadResult {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .ok([]) }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .encryptionUnavailable
            }
            guard loaded.contains(where: { $0.status == .syncing }) else {
                return .ok(loaded)
            }
            let now = clockMs()
            let recovered = loaded.map { item in
                item.status == .syncing
                    ? item.updating(updatedAtMs: now, status: .pending)
                    : item
            }
            guard writeOutboxEnvelopeLocked(scope: scope, items: recovered) else {
                return .encryptionUnavailable
            }
            revisionValue &+= 1
            return .ok(recovered)
        }
    }

    @discardableResult
    func removeItem(accountScope: String, itemId: String) -> Bool {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return false }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return false
            }
            let remaining = loaded.filter { $0.id != itemId }
            guard remaining.count != loaded.count else { return false }
            if remaining.isEmpty {
                try? fileManager.removeItem(at: outboxFileURL(scope: scope))
                pruneEmptyAccountDirectoryLocked(scope: scope)
            } else {
                guard writeOutboxEnvelopeLocked(scope: scope, items: remaining) else {
                    return false
                }
            }
            revisionValue &+= 1
            return true
        }
    }

    /// Restores a previously discarded item into its original account scope while preserving
    /// fail-closed encryption and the 50-item cap.
    func restoreItem(
        accountScope: String,
        item: OfflineOutboxItem
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        let cleanId = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !scope.isEmpty,
              !cleanId.isEmpty,
              Self.sanitizeScope(item.accountScope) == scope else {
            return .error(.invalidTarget)
        }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .error(.encryptionUnavailable)
            }
            if let existing = loaded.first(where: { $0.id == cleanId }) {
                return .ok(existing)
            }
            if loaded.count >= Self.maxItemsPerAccount {
                return .error(
                    .queueFull,
                    detail: "Outbox limit of \(Self.maxItemsPerAccount) items reached for this account."
                )
            }
            let restored = OfflineOutboxItem(
                id: cleanId,
                accountScope: scope,
                createdAtMs: item.createdAtMs,
                updatedAtMs: item.updatedAtMs,
                status: item.status,
                lastError: item.lastError,
                lastErrorCode: item.lastErrorCode,
                payload: item.payload
            )
            var updated = loaded
            if let insertIdx = updated.firstIndex(where: { $0.createdAtMs > restored.createdAtMs }) {
                updated.insert(restored, at: insertIdx)
            } else {
                updated.append(restored)
            }
            guard writeOutboxEnvelopeLocked(scope: scope, items: updated) else {
                return .error(.encryptionUnavailable)
            }
            revisionValue &+= 1
            return .ok(restored)
        }
    }

    // MARK: - Encrypted 1-on-1 IM Peer Cache

    @discardableResult
    func recordImPeer(
        accountScope: String,
        channelKey: String,
        peerId: UUID,
        displayName: String
    ) -> Bool {
        let scope = Self.sanitizeScope(accountScope)
        let cleanChannel = channelKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let peerIdString = peerId.uuidString.lowercased()
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanName = trimmedName.isEmpty ? peerIdString : trimmedName
        guard !scope.isEmpty, !cleanChannel.isEmpty else { return false }

        return lock.withLock {
            guard let existing = loadPeersLocked(scope: scope) else {
                return false
            }
            if let current = existing.first(where: { $0.channelKey == cleanChannel }),
               current.peerId == peerIdString,
               current.displayName == cleanName {
                return true
            }
            let entry = CachedImPeer(
                channelKey: cleanChannel,
                peerId: peerIdString,
                displayName: cleanName,
                updatedAtMs: clockMs()
            )
            var updated: [CachedImPeer] = [entry]
            updated.reserveCapacity(min(existing.count + 1, Self.maxCachedPeersPerAccount))
            for peer in existing where peer.channelKey != cleanChannel {
                if updated.count >= Self.maxCachedPeersPerAccount { break }
                updated.append(peer)
            }
            guard writePeerEnvelopeLocked(scope: scope, peers: updated) else {
                return false
            }
            peerCache[scope] = updated
            return true
        }
    }

    func loadImPeers(accountScope: String) -> [CachedImPeer] {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return [] }
        return lock.withLock {
            loadPeersLocked(scope: scope) ?? []
        }
    }

    // MARK: - Account & Grid Purge

    /// Deletes all encrypted outbox and cached peer files for `accountScope`.
    @discardableResult
    func clearAccount(accountScope: String) -> Bool {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return false }
        return lock.withLock {
            let hadCachedPeers = peerCache.removeValue(forKey: scope) != nil
            let dirURL = accountDirectoryURL(scope: scope)
            let deletedFromDisk: Bool
            if AccountFileStore.isContained(dirURL, within: rootDirectory),
               fileManager.fileExists(atPath: dirURL.path) {
                do {
                    try fileManager.removeItem(at: dirURL)
                    deletedFromDisk = true
                } catch {
                    deletedFromDisk = false
                }
            } else {
                deletedFromDisk = false
            }
            let deleted = deletedFromDisk || hadCachedPeers
            if deleted {
                revisionValue &+= 1
            }
            return deleted
        }
    }

    @discardableResult
    func clearAccount(gridKey: String, accountName: String) -> Bool {
        clearAccount(accountScope: Self.canonicalAccountScope(gridKey: gridKey, accountName: accountName))
    }

    /// Deletes all encrypted outbox directories belonging to accounts on `gridKey`
    /// without affecting other grids.
    @discardableResult
    func clearGrid(gridKey: String) -> Int {
        let safeGrid = Self.sanitizeScope(gridKey)
        guard !safeGrid.isEmpty else { return 0 }
        let prefix = "\(safeGrid)_"
        return lock.withLock {
            var clearedScopes = Set<String>()
            for key in Array(peerCache.keys) where key == safeGrid || key.hasPrefix(prefix) {
                peerCache.removeValue(forKey: key)
                clearedScopes.insert(key)
            }
            if let children = try? fileManager.contentsOfDirectory(
                at: rootDirectory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) {
                for child in children {
                    let name = child.lastPathComponent
                    guard name == safeGrid || name.hasPrefix(prefix),
                          AccountFileStore.isContained(child, within: rootDirectory) else {
                        continue
                    }
                    if (try? fileManager.removeItem(at: child)) != nil {
                        clearedScopes.insert(name)
                    }
                }
            }
            if !clearedScopes.isEmpty {
                revisionValue &+= 1
            }
            return clearedScopes.count
        }
    }

    // MARK: - Private Helpers

    private func enqueueItem(
        scope: String,
        payload: OfflineOutboxPayload,
        replaceExistingReplaceOutfit: Bool
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .error(.encryptionUnavailable)
            }
            let baseList: [OfflineOutboxItem]
            if replaceExistingReplaceOutfit {
                baseList = loaded.filter { item in
                    if case .deferredOutfitEquip(_, _, let replace) = item.payload, replace {
                        return false
                    }
                    return true
                }
            } else {
                baseList = loaded
            }
            if baseList.count >= Self.maxItemsPerAccount {
                return .error(
                    .queueFull,
                    detail: "Outbox limit of \(Self.maxItemsPerAccount) items reached for this account."
                )
            }
            let now = clockMs()
            let newItem = OfflineOutboxItem(
                id: UUID().uuidString.lowercased(),
                accountScope: scope,
                createdAtMs: now,
                updatedAtMs: now,
                status: .pending,
                lastError: nil,
                lastErrorCode: nil,
                payload: payload
            )
            let updated = baseList + [newItem]
            guard writeOutboxEnvelopeLocked(scope: scope, items: updated) else {
                return .error(.encryptionUnavailable)
            }
            revisionValue &+= 1
            return .ok(newItem)
        }
    }

    private func updateItemPayload(
        accountScope: String,
        itemId: String,
        transform: (OfflineOutboxItem) -> OfflineOutboxResult<OfflineOutboxPayload>
    ) -> OfflineOutboxResult<OfflineOutboxItem> {
        let scope = Self.sanitizeScope(accountScope)
        guard !scope.isEmpty else { return .error(.invalidTarget) }
        return lock.withLock {
            let loaded: [OfflineOutboxItem]
            switch readOutboxEnvelopeLocked(scope: scope) {
            case .ok(let items):
                loaded = items
            case .encryptionUnavailable:
                return .error(.encryptionUnavailable)
            }
            guard let index = loaded.firstIndex(where: { $0.id == itemId }) else {
                return .error(.itemNotFound)
            }
            let existing = loaded[index]
            let nextPayload: OfflineOutboxPayload
            switch transform(existing) {
            case .ok(let payload):
                nextPayload = payload
            case .error(let code, let detail):
                return .error(code, detail: detail)
            }
            let updatedItem = existing.updating(
                updatedAtMs: clockMs(),
                status: .pending,
                lastError: .some(nil),
                lastErrorCode: .some(nil),
                payload: nextPayload
            )
            var updatedList = loaded
            updatedList[index] = updatedItem
            guard writeOutboxEnvelopeLocked(scope: scope, items: updatedList) else {
                return .error(.encryptionUnavailable)
            }
            revisionValue &+= 1
            return .ok(updatedItem)
        }
    }

    private func accountDirectoryURL(scope: String) -> URL {
        rootDirectory.appendingPathComponent(scope, isDirectory: true)
    }

    private func outboxFileURL(scope: String) -> URL {
        accountDirectoryURL(scope: scope).appendingPathComponent(Self.outboxFileName, isDirectory: false)
    }

    private func peersFileURL(scope: String) -> URL {
        accountDirectoryURL(scope: scope).appendingPathComponent(Self.peersFileName, isDirectory: false)
    }

    private func readOutboxEnvelopeLocked(scope: String) -> OfflineOutboxLoadResult {
        let fileURL = outboxFileURL(scope: scope)
        guard AccountFileStore.isContained(fileURL, within: rootDirectory) else {
            return .encryptionUnavailable
        }
        guard fileManager.fileExists(atPath: fileURL.path) else {
            return .ok([])
        }
        guard let ciphertext = try? Data(contentsOf: fileURL) else {
            return .encryptionUnavailable
        }
        if ciphertext.isEmpty {
            return .ok([])
        }
        guard let plaintext = decryptData(ciphertext) else {
            return .encryptionUnavailable
        }
        guard let decoded = try? JSONDecoder().decode([OfflineOutboxItem].self, from: plaintext) else {
            return .encryptionUnavailable
        }
        return .ok(decoded)
    }

    private func writeOutboxEnvelopeLocked(scope: String, items: [OfflineOutboxItem]) -> Bool {
        guard let plaintext = try? JSONEncoder().encode(items),
              let encrypted = encryptData(plaintext) else {
            return false
        }
        return writeEncryptedAtomically(targetURL: outboxFileURL(scope: scope), data: encrypted)
    }

    private func loadPeersLocked(scope: String) -> [CachedImPeer]? {
        if let cached = peerCache[scope] {
            return cached
        }
        let fileURL = peersFileURL(scope: scope)
        guard AccountFileStore.isContained(fileURL, within: rootDirectory) else {
            return nil
        }
        guard fileManager.fileExists(atPath: fileURL.path) else {
            peerCache[scope] = []
            return []
        }
        guard let ciphertext = try? Data(contentsOf: fileURL) else {
            return nil
        }
        if ciphertext.isEmpty {
            peerCache[scope] = []
            return []
        }
        guard let plaintext = decryptData(ciphertext),
              let decoded = try? JSONDecoder().decode([CachedImPeer].self, from: plaintext) else {
            return nil
        }
        peerCache[scope] = decoded
        return decoded
    }

    private func writePeerEnvelopeLocked(scope: String, peers: [CachedImPeer]) -> Bool {
        guard let plaintext = try? JSONEncoder().encode(peers),
              let encrypted = encryptData(plaintext) else {
            return false
        }
        return writeEncryptedAtomically(targetURL: peersFileURL(scope: scope), data: encrypted)
    }

    private func writeEncryptedAtomically(targetURL: URL, data: Data) -> Bool {
        guard AccountFileStore.isContained(targetURL, within: rootDirectory) else {
            return false
        }
        let parentURL = targetURL.deletingLastPathComponent()
        do {
            try fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            excludeFromBackup(rootDirectory)
            try fileManager.createDirectory(at: parentURL, withIntermediateDirectories: true)
            excludeFromBackup(parentURL)
            try data.write(to: targetURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            excludeFromBackup(targetURL)
            return true
        } catch {
            return false
        }
    }

    private func excludeFromBackup(_ url: URL) {
        var mutableURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableURL.setResourceValues(values)
    }

    private func pruneEmptyAccountDirectoryLocked(scope: String) {
        let dirURL = accountDirectoryURL(scope: scope)
        guard AccountFileStore.isContained(dirURL, within: rootDirectory),
              let contents = try? fileManager.contentsOfDirectory(atPath: dirURL.path),
              contents.isEmpty else {
            return
        }
        try? fileManager.removeItem(at: dirURL)
    }

    private func encryptData(_ plaintext: Data) -> Data? {
        #if canImport(CryptoKit)
            guard case .found(let key) = keychain.readOrCreateSymmetricKey(
                service: keyService,
                account: keyAlias
            ) else {
                return nil
            }
            do {
                let nonce = AES.GCM.Nonce()
                let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce)
                guard let combined = sealed.combined,
                      combined.count >= Self.nonceByteCount + Self.tagByteCount else {
                    return nil
                }
                return combined
            } catch {
                return nil
            }
        #else
            return nil
        #endif
    }

    private func decryptData(_ combined: Data) -> Data? {
        #if canImport(CryptoKit)
            guard combined.count >= Self.nonceByteCount + Self.tagByteCount else {
                return nil
            }
            guard case .found(let key) = keychain.readSymmetricKeyResult(
                service: keyService,
                account: keyAlias
            ) else {
                return nil
            }
            do {
                let sealedBox = try AES.GCM.SealedBox(combined: combined)
                return try AES.GCM.open(sealedBox, using: key)
            } catch {
                return nil
            }
        #else
            return nil
        #endif
    }
}
