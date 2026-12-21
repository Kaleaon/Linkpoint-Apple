// Linkpoint for iOS — sequential post-login offline outbox sync coordinator
// (parity with Android PR #1875 `OfflineOutboxSyncCoordinator.kt`).
//
// Guarantees:
// - Never replays queued actions automatically on login or during iOS background
//   grace time; `syncApproved` only executes items explicitly approved by the user.
// - Verifies live connection and exact canonical account scope before EVERY item.
// - Persists `pending -> syncing -> removed` on confirmed success, or `failed`
//   with a typed `OfflineOutboxSyncFailureCode` on error so retrying never
//   duplicates already-sent actions.
// - Recovers interrupted `syncing` items back to `pending` on reconnect.

import Foundation

/// Typed error thrown by `OfflineOutboxSyncGateway` implementations or
/// internal validation during sequential outbox replay.
struct OfflineOutboxSyncError: Error, Equatable, Sendable {
    let code: OfflineOutboxSyncFailureCode
    let message: String?

    init(_ code: OfflineOutboxSyncFailureCode, message: String? = nil) {
        self.code = code
        self.message = message
    }
}

/// Abstraction over live iOS session stores (`SocialChatStore`,
/// `CommerceInventoryStore`, `WearablesController`) for executing user-approved
/// offline outbox items sequentially.
protocol OfflineOutboxSyncGateway: Sendable {
    func isConnected() async -> Bool
    func currentAccountScope() async -> String
    func sendInstantMessage(peerId: UUID, messageBody: String, peerDisplayName: String) async throws
    func createNotecard(title: String, description: String, bodyText: String) async throws
    func wearOutfitFolder(folderId: UUID, replace: Bool) async throws -> OutfitActionResult
}

/// Summary of a completed `OfflineOutboxSyncCoordinator.syncApproved` run.
struct OfflineOutboxSyncReport: Equatable, Sendable {
    let succeededCount: Int
    let failedCount: Int
    let skippedCount: Int
    let errors: [String]
    let failureCodes: [OfflineOutboxSyncFailureCode]

    init(
        succeededCount: Int = 0,
        failedCount: Int = 0,
        skippedCount: Int = 0,
        errors: [String] = [],
        failureCodes: [OfflineOutboxSyncFailureCode] = []
    ) {
        self.succeededCount = succeededCount
        self.failedCount = failedCount
        self.skippedCount = skippedCount
        self.errors = errors
        self.failureCodes = failureCodes
    }
}

/// Executes user-approved `OfflineOutboxItem` entries sequentially against a live session.
final class OfflineOutboxSyncCoordinator: Sendable {
    private let store: OfflineOutboxStore
    private let gateway: OfflineOutboxSyncGateway

    init(store: OfflineOutboxStore, gateway: OfflineOutboxSyncGateway) {
        self.store = store
        self.gateway = gateway
    }

    /// Resets any items left in `.syncing` after an interrupted session back to `.pending`.
    @discardableResult
    func recoverInterruptedSyncingItems(accountScope: String) -> OfflineOutboxLoadResult {
        store.recoverInterruptedSyncingItems(accountScope: accountScope)
    }

    /// Replays only the items in `approvedIds` belonging to `accountScope`, one by one.
    func syncApproved(
        accountScope: String,
        approvedIds: Set<String>,
        onProgress: (@Sendable ([OfflineOutboxItem]) -> Void)? = nil
    ) async -> OfflineOutboxSyncReport {
        let cleanScope = OfflineOutboxStore.sanitizeScope(accountScope)
        guard !cleanScope.isEmpty, !approvedIds.isEmpty else {
            return OfflineOutboxSyncReport()
        }
        let items = store.loadItems(accountScope: cleanScope).filter { approvedIds.contains($0.id) }
        guard !items.isEmpty else {
            return OfflineOutboxSyncReport()
        }

        var succeeded = 0
        var failed = 0
        var skipped = 0
        var errors: [String] = []
        var failureCodes: [OfflineOutboxSyncFailureCode] = []

        for (index, item) in items.enumerated() {
            if Task.isCancelled {
                skipped += items.count - index
                break
            }

            let connected = await gateway.isConnected()
            let activeScope = await OfflineOutboxStore.sanitizeScope(gateway.currentAccountScope())
            if !connected || activeScope != cleanScope {
                skipped += items.count - index
                break
            }

            _ = store.markStatus(
                accountScope: cleanScope,
                itemId: item.id,
                status: .syncing,
                lastError: nil,
                lastErrorCode: nil
            )
            onProgress?(store.loadItems(accountScope: cleanScope))

            do {
                try await executePayload(item.payload)
                _ = store.removeItem(accountScope: cleanScope, itemId: item.id)
                succeeded += 1
            } catch is CancellationError {
                _ = store.markStatus(
                    accountScope: cleanScope,
                    itemId: item.id,
                    status: .pending,
                    lastError: nil,
                    lastErrorCode: nil
                )
                onProgress?(store.loadItems(accountScope: cleanScope))
                skipped += items.count - index
                break
            } catch {
                let failureCode = Self.classifyError(error)
                let errorDetail = Self.errorMessage(for: error, code: failureCode)
                _ = store.markStatus(
                    accountScope: cleanScope,
                    itemId: item.id,
                    status: .failed,
                    lastError: errorDetail,
                    lastErrorCode: failureCode
                )
                failed += 1
                failureCodes.append(failureCode)
                if let errorDetail {
                    errors.append(errorDetail)
                }
            }

            onProgress?(store.loadItems(accountScope: cleanScope))
        }

        return OfflineOutboxSyncReport(
            succeededCount: succeeded,
            failedCount: failed,
            skippedCount: skipped,
            errors: errors,
            failureCodes: failureCodes
        )
    }

    private func executePayload(_ payload: OfflineOutboxPayload) async throws {
        switch payload {
        case .queuedImReply(_, let peerDisplayName, let messageBody):
            guard let peerUUID = payload.peerUUID else {
                throw OfflineOutboxSyncError(.invalidRecipient)
            }
            try await gateway.sendInstantMessage(
                peerId: peerUUID,
                messageBody: messageBody,
                peerDisplayName: peerDisplayName
            )

        case .offlineNotecardDraft(let title, let description, let bodyText):
            try await gateway.createNotecard(
                title: title,
                description: description,
                bodyText: bodyText
            )

        case .deferredOutfitEquip(_, _, let replace):
            guard let folderUUID = payload.folderUUID else {
                throw OfflineOutboxSyncError(.invalidOutfitFolder)
            }
            let result = try await gateway.wearOutfitFolder(folderId: folderUUID, replace: replace)
            if !result.isSuccess {
                throw OfflineOutboxSyncError(Self.classifyOutfitFailure(result))
            }
        }
    }

    static func classifyOutfitFailure(_ result: OutfitActionResult) -> OfflineOutboxSyncFailureCode {
        switch result {
        case .notConnected:
            return .notConnected
        case .blockedByRlva:
            return .outfitBlockedByRlva
        case .mandatoryBodyPart:
            return .outfitMandatoryBodyPart
        case .unsupportedItem:
            return .outfitUnsupportedItem
        case .notWorn:
            return .outfitNotWorn
        case .failed:
            return .outfitEquipFailed
        case .success:
            return .syncFailed
        }
    }

    private static func classifyError(_ error: Error) -> OfflineOutboxSyncFailureCode {
        if let syncError = error as? OfflineOutboxSyncError {
            return syncError.code
        }
        if let invError = error as? InventoryBridgeError {
            switch invError {
            case .noSession:
                return .notConnected
            case .noNewFileAgentInventoryCap:
                return .inventoryNotReady
            default:
                return .syncFailed
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            if nsError.code == NSURLErrorTimedOut {
                return .networkTimeout
            }
            return .networkError
        }
        return .syncFailed
    }

    private static func errorMessage(
        for error: Error,
        code: OfflineOutboxSyncFailureCode
    ) -> String? {
        if let syncError = error as? OfflineOutboxSyncError,
           let message = syncError.message,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return message
        }
        return code.rawValue
    }
}

/// Live `OfflineOutboxSyncGateway` bridging `SessionLifecycleStore`,
/// `SocialChatStore`, `CommerceInventoryStore`, and `WearablesController`.
final class LiveOfflineOutboxSyncGateway: OfflineOutboxSyncGateway, @unchecked Sendable {
    private let lifecycleStore: SessionLifecycleStore
    private let socialChatStore: SocialChatStore
    private let commerceInventoryStore: CommerceInventoryStore

    init(
        lifecycleStore: SessionLifecycleStore,
        socialChatStore: SocialChatStore,
        commerceInventoryStore: CommerceInventoryStore
    ) {
        self.lifecycleStore = lifecycleStore
        self.socialChatStore = socialChatStore
        self.commerceInventoryStore = commerceInventoryStore
    }

    @MainActor
    func isConnected() async -> Bool {
        if case .connected = lifecycleStore.state {
            return true
        }
        return false
    }

    @MainActor
    func currentAccountScope() async -> String {
        guard case .connected = lifecycleStore.state else { return "" }
        if let account = socialChatStore.chatLogAccount {
            return OfflineOutboxStore.canonicalAccountScope(
                gridKey: account.gridKey,
                accountName: account.name
            )
        }
        return OfflineOutboxStore.canonicalAccountScope(
            gridKey: lifecycleStore.lastGridKey,
            accountName: lifecycleStore.rememberedName
        )
    }

    @MainActor
    func sendInstantMessage(peerId: UUID, messageBody: String, peerDisplayName _: String) async throws {
        guard case .connected = lifecycleStore.state else {
            throw OfflineOutboxSyncError(.notConnected)
        }
        let sent = socialChatStore.sendInstantMessage(partnerId: peerId, text: messageBody)
        guard sent else {
            throw OfflineOutboxSyncError(.notConnected)
        }
    }

    @MainActor
    func createNotecard(title: String, description _: String, bodyText: String) async throws {
        guard case .connected = lifecycleStore.state else {
            throw OfflineOutboxSyncError(.notConnected)
        }
        let snapshot = commerceInventoryStore.inventorySnapshot
        // Second Life FT_NOTECARD = 7; fall back to inventory root if Notecards folder isn't loaded yet.
        let notecardsFolderId = snapshot.folders.values.first { $0.typeDefault == 7 }?.id
            ?? snapshot.rootId
        guard let targetFolderId = notecardsFolderId else {
            throw OfflineOutboxSyncError(.inventoryNotReady)
        }
        try await commerceInventoryStore.createNotecard(
            folderId: targetFolderId,
            name: title,
            body: bodyText
        )
    }

    @MainActor
    func wearOutfitFolder(folderId: UUID, replace: Bool) async throws -> OutfitActionResult {
        guard case .connected = lifecycleStore.state else {
            return .notConnected
        }
        let snapshot = commerceInventoryStore.inventorySnapshot
        guard let folder = snapshot.folders[folderId] else {
            if snapshot.folders.isEmpty {
                throw OfflineOutboxSyncError(.inventoryNotReady)
            }
            throw OfflineOutboxSyncError(.invalidOutfitFolder)
        }
        let ok = await commerceInventoryStore.wearablesController.wearOutfitFolder(folder, replace: replace)
        if let result = commerceInventoryStore.wearablesController.lastFolderResult {
            return result
        }
        return ok ? .success(itemCount: 1, detail: nil) : .failed(reason: "Could not wear outfit.")
    }
}
