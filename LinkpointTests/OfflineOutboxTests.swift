import Foundation
import Security
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Deterministic unit tests for `OfflineOutboxStore`, `KeychainStore` 256-bit
/// symmetric key storage, and `OfflineOutboxSyncCoordinator`.
final class OfflineOutboxTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("linkpoint-offline-outbox-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
        tempDir = nil
        super.tearDown()
    }

    private func makeStore(
        backend: FakeOutboxKeychainBackend = FakeOutboxKeychainBackend(),
        clockMs: @escaping () -> Int64 = { 1_700_000_000_000 }
    ) -> (OfflineOutboxStore, KeychainStore, FakeOutboxKeychainBackend) {
        let keychain = KeychainStore(backend: backend, logError: { _ in })
        let store = OfflineOutboxStore(
            rootDirectory: tempDir,
            keychain: keychain,
            clockMs: clockMs
        )
        return (store, keychain, backend)
    }

    // MARK: - Encryption & Keychain Guarantees

    func testAesGcmRoundTripAndKeychainDeviceOnlyAttributes() throws {
        let (store, keychain, _) = makeStore()
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Ada Resident")
        let peerId = UUID()
        let folderId = UUID()

        guard case .ok(let imItem) = store.enqueueImReply(
            accountScope: scope,
            peerId: peerId,
            peerDisplayName: "Bob Resident",
            messageBody: "See you at the sandbox!"
        ) else {
            return XCTFail("Expected IM reply to enqueue")
        }

        guard case .ok(let noteItem) = store.enqueueNotecardDraft(
            accountScope: scope,
            title: "Build Checklist",
            description: "Mesh upload notes",
            bodyText: "Remember to bake AO maps before upload."
        ) else {
            return XCTFail("Expected notecard draft to enqueue")
        }

        guard case .ok(let outfitItem) = store.enqueueOutfitEquip(
            accountScope: scope,
            folderId: folderId,
            outfitTitle: "Cyberpunk Jacket",
            replace: true
        ) else {
            return XCTFail("Expected outfit equip to enqueue")
        }

        XCTAssertTrue(store.recordImPeer(
            accountScope: scope,
            channelKey: "im_\(peerId.uuidString.lowercased())",
            peerId: peerId,
            displayName: "Bob Resident"
        ))

        // Verify Keychain attributes: device-only, no iCloud sync, no access group.
        let attrs = keychain.attributes(
            service: KeychainStore.offlineOutboxKeyService,
            account: OfflineOutboxStore.defaultKeyAlias
        )
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        XCTAssertNil(attrs?[kSecAttrSynchronizable as String])
        XCTAssertNil(attrs?[kSecAttrAccessGroup as String])

        // Verify ciphertext on disk contains no plaintext secrets.
        let outboxFile = tempDir
            .appendingPathComponent(scope, isDirectory: true)
            .appendingPathComponent(OfflineOutboxStore.outboxFileName)
        let outboxCiphertext = try Data(contentsOf: outboxFile)
        XCTAssertGreaterThan(outboxCiphertext.count, OfflineOutboxStore.nonceByteCount + OfflineOutboxStore.tagByteCount)
        let outboxLossy = String(decoding: outboxCiphertext, as: UTF8.self)
        XCTAssertFalse(outboxLossy.contains("See you at the sandbox!"))
        XCTAssertFalse(outboxLossy.contains("Build Checklist"))
        XCTAssertFalse(outboxLossy.contains("Cyberpunk Jacket"))

        let peersFile = tempDir
            .appendingPathComponent(scope, isDirectory: true)
            .appendingPathComponent(OfflineOutboxStore.peersFileName)
        let peersCiphertext = try Data(contentsOf: peersFile)
        let peersLossy = String(decoding: peersCiphertext, as: UTF8.self)
        XCTAssertFalse(peersLossy.contains("Bob Resident"))

        // Verify round-trip load across store re-instantiation.
        let reloadedStore = OfflineOutboxStore(rootDirectory: tempDir, keychain: keychain)
        let loadedItems = reloadedStore.loadItems(accountScope: scope)
        XCTAssertEqual(loadedItems.count, 3)
        XCTAssertEqual(loadedItems[0].id, imItem.id)
        XCTAssertEqual(loadedItems[1].id, noteItem.id)
        XCTAssertEqual(loadedItems[2].id, outfitItem.id)

        let loadedPeers = reloadedStore.loadImPeers(accountScope: scope)
        XCTAssertEqual(loadedPeers.count, 1)
        XCTAssertEqual(loadedPeers[0].displayName, "Bob Resident")
        XCTAssertEqual(loadedPeers[0].peerUUID, peerId)
    }

    func testFailClosedOnKeychainInteractionNotAllowedWritesNothingToDisk() {
        let backend = FakeOutboxKeychainBackend()
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        let (store, _, _) = makeStore(backend: backend)
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Locked User")

        let result = store.enqueueImReply(
            accountScope: scope,
            peerId: UUID(),
            peerDisplayName: "Peer",
            messageBody: "Should never hit disk"
        )
        XCTAssertEqual(result, .error(.encryptionUnavailable))
        XCTAssertFalse(store.recordImPeer(
            accountScope: scope,
            channelKey: "im_locked",
            peerId: UUID(),
            displayName: "Peer"
        ))

        let accountDir = tempDir.appendingPathComponent(scope, isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: accountDir.path))
    }

    func testLoadReturnsEncryptionUnavailableWhenKeychainLocked() {
        let backend = FakeOutboxKeychainBackend()
        let (store, _, _) = makeStore(backend: backend)
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Ada Resident")

        guard case .ok = store.enqueueNotecardDraft(
            accountScope: scope,
            title: "Draft",
            bodyText: "Body"
        ) else {
            return XCTFail("Expected enqueue to succeed while unlocked")
        }

        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        XCTAssertEqual(store.loadItemsResult(accountScope: scope), .encryptionUnavailable)
        XCTAssertFalse(store.hasPendingItems(accountScope: scope))
    }

    // MARK: - Caps, Validation & Stale Detection

    func testEnforces50ItemQueueCapAnd200PeerCacheCap() {
        var now: Int64 = 1_700_000_000_000
        let (store, _, _) = makeStore(clockMs: {
            now += 1
            return now
        })
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Cap Tester")
        let peerId = UUID()

        for index in 0 ..< OfflineOutboxStore.maxItemsPerAccount {
            guard case .ok = store.enqueueImReply(
                accountScope: scope,
                peerId: peerId,
                peerDisplayName: "Partner",
                messageBody: "Message \(index)"
            ) else {
                return XCTFail("Expected item \(index) to enqueue")
            }
        }
        XCTAssertEqual(store.pendingCount(accountScope: scope), 50)

        let overflow = store.enqueueImReply(
            accountScope: scope,
            peerId: peerId,
            peerDisplayName: "Partner",
            messageBody: "Overflow"
        )
        if case .error(let code, _) = overflow {
            XCTAssertEqual(code, .queueFull)
        } else {
            XCTFail("Expected queueFull error at 51st item")
        }

        // 200-peer cache cap
        for index in 0 ..< 210 {
            let id = UUID()
            XCTAssertTrue(store.recordImPeer(
                accountScope: scope,
                channelKey: "im_\(index)",
                peerId: id,
                displayName: "Peer \(index)"
            ))
        }
        let peers = store.loadImPeers(accountScope: scope)
        XCTAssertEqual(peers.count, OfflineOutboxStore.maxCachedPeersPerAccount)
        XCTAssertEqual(peers.first?.displayName, "Peer 209")
    }

    func testNotecardBodyLimitAndReplaceOutfitDeduplication() {
        let (store, _, _) = makeStore()
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Editor User")

        let oversizedBody = String(repeating: "a", count: OfflineOutboxStore.maxNotecardBodyBytes + 1)
        let tooLarge = store.enqueueNotecardDraft(
            accountScope: scope,
            title: "Huge Note",
            bodyText: oversizedBody
        )
        if case .error(let code, _) = tooLarge {
            XCTAssertEqual(code, .notecardTooLarge)
        } else {
            XCTFail("Expected notecardTooLarge")
        }

        let firstFolder = UUID()
        let secondFolder = UUID()
        _ = store.enqueueOutfitEquip(accountScope: scope, folderId: firstFolder, outfitTitle: "Outfit A", replace: true)
        _ = store.enqueueOutfitEquip(accountScope: scope, folderId: secondFolder, outfitTitle: "Outfit B", replace: true)
        let items = store.loadItems(accountScope: scope)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0].payload.folderUUID, secondFolder)
    }

    func testStaleDetectionAt24HourBoundary() {
        let baseTime: Int64 = 1_700_000_000_000
        let (store, _, _) = makeStore(clockMs: { baseTime })
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Stale User")

        guard case .ok(let item) = store.enqueueNotecardDraft(
            accountScope: scope,
            title: "Reminder",
            bodyText: "Check build"
        ) else {
            return XCTFail("Expected enqueue")
        }

        XCTAssertFalse(item.isStale(nowMs: baseTime + OfflineOutboxStore.staleItemAgeMs - 1))
        XCTAssertTrue(item.isStale(nowMs: baseTime + OfflineOutboxStore.staleItemAgeMs))
    }

    // MARK: - Strict Account Scope Isolation & Purge

    func testStrictAccountIsolationAndAccountOrGridPurge() {
        let (store, _, _) = makeStore()
        let scopeA = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Alice Resident")
        let scopeB = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Bob Resident")
        let scopeCustom = OfflineOutboxStore.canonicalAccountScope(gridKey: "custom_osgrid", accountName: "Charlie Resident")

        _ = store.enqueueNotecardDraft(accountScope: scopeA, title: "Alice Note", bodyText: "A")
        _ = store.enqueueNotecardDraft(accountScope: scopeB, title: "Bob Note", bodyText: "B")
        _ = store.enqueueNotecardDraft(accountScope: scopeCustom, title: "Charlie Note", bodyText: "C")

        XCTAssertEqual(store.loadItems(accountScope: scopeA).count, 1)
        XCTAssertEqual(store.loadItems(accountScope: scopeB).count, 1)
        XCTAssertEqual(store.loadItems(accountScope: scopeCustom).count, 1)

        // Clearing account A leaves B and custom grid untouched.
        XCTAssertTrue(store.clearAccount(gridKey: "agni", accountName: "Alice Resident"))
        XCTAssertEqual(store.pendingCount(accountScope: scopeA), 0)
        XCTAssertEqual(store.pendingCount(accountScope: scopeB), 1)
        XCTAssertEqual(store.pendingCount(accountScope: scopeCustom), 1)

        // Clearing custom grid deletes custom_osgrid accounts without affecting agni.
        let clearedGridCount = store.clearGrid(gridKey: "custom_osgrid")
        XCTAssertEqual(clearedGridCount, 1)
        XCTAssertEqual(store.pendingCount(accountScope: scopeCustom), 0)
        XCTAssertEqual(store.pendingCount(accountScope: scopeB), 1)
    }

    // MARK: - OfflineOutboxSyncCoordinator Tests

    func testCoordinatorReplaysApprovedSequentiallyAndPreservesUnapproved() async {
        let (store, _, _) = makeStore()
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Sync User")
        let peerId = UUID()
        let folderId = UUID()

        guard case .ok(let imItem) = store.enqueueImReply(
                  accountScope: scope,
                  peerId: peerId,
                  peerDisplayName: "Partner",
                  messageBody: "Hello!"
              ),
              case .ok(let noteItem) = store.enqueueNotecardDraft(
                  accountScope: scope,
                  title: "Note",
                  bodyText: "Content"
              ),
              case .ok(let outfitItem) = store.enqueueOutfitEquip(
                  accountScope: scope,
                  folderId: folderId,
                  outfitTitle: "Casual",
                  replace: true
              ) else {
            return XCTFail("Expected all 3 items to enqueue")
        }

        let gateway = FakeOutboxSyncGateway(connected: true, accountScope: scope)
        let coordinator = OfflineOutboxSyncCoordinator(store: store, gateway: gateway)
        let observedStatuses = LockedStatusRecorder()

        let report = await coordinator.syncApproved(
            accountScope: scope,
            approvedIds: [imItem.id, outfitItem.id],
            onProgress: { items in
                observedStatuses.record(items.map(\.status))
            }
        )

        XCTAssertEqual(report.succeededCount, 2)
        XCTAssertEqual(report.failedCount, 0)
        XCTAssertEqual(report.skippedCount, 0)
        XCTAssertEqual(gateway.executedEvents, ["im:\(peerId.uuidString.lowercased())", "outfit:\(folderId.uuidString.lowercased())"])

        // Unapproved notecard remains pending; approved IM and outfit were removed.
        let remaining = store.loadItems(accountScope: scope)
        XCTAssertEqual(remaining.map(\.id), [noteItem.id])
        XCTAssertTrue(observedStatuses.snapshots.contains { $0.contains(.syncing) })
    }

    func testCoordinatorAbortsOnScopeMismatch() async {
        let (store, _, _) = makeStore()
        let scopeA = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Alice")
        let scopeB = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Bob")

        guard case .ok(let item) = store.enqueueNotecardDraft(
            accountScope: scopeA,
            title: "Alice Draft",
            bodyText: "Private"
        ) else {
            return XCTFail("Expected enqueue")
        }

        let gateway = FakeOutboxSyncGateway(connected: true, accountScope: scopeB)
        let coordinator = OfflineOutboxSyncCoordinator(store: store, gateway: gateway)
        let report = await coordinator.syncApproved(accountScope: scopeA, approvedIds: [item.id])

        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.skippedCount, 1)
        XCTAssertTrue(gateway.executedEvents.isEmpty)
        XCTAssertEqual(store.loadItems(accountScope: scopeA).count, 1)
    }

    func testCoordinatorPersistsFailureWithoutDuplicatingSentItemsAndRecoversSyncing() async {
        let (store, _, _) = makeStore()
        let scope = OfflineOutboxStore.canonicalAccountScope(gridKey: "agni", accountName: "Retry User")
        let peerId = UUID()
        let folderId = UUID()

        guard case .ok(let imItem) = store.enqueueImReply(
                  accountScope: scope,
                  peerId: peerId,
                  peerDisplayName: "Partner",
                  messageBody: "First"
              ),
              case .ok(let outfitItem) = store.enqueueOutfitEquip(
                  accountScope: scope,
                  folderId: folderId,
                  outfitTitle: "Blocked Outfit",
                  replace: true
              ) else {
            return XCTFail("Expected enqueue")
        }

        let gateway = FakeOutboxSyncGateway(connected: true, accountScope: scope)
        gateway.outfitResult = .blockedByRlva(reason: "RLVa locked")
        let coordinator = OfflineOutboxSyncCoordinator(store: store, gateway: gateway)

        let firstReport = await coordinator.syncApproved(
            accountScope: scope,
            approvedIds: [imItem.id, outfitItem.id]
        )
        XCTAssertEqual(firstReport.succeededCount, 1)
        XCTAssertEqual(firstReport.failedCount, 1)
        XCTAssertEqual(firstReport.failureCodes, [.outfitBlockedByRlva])

        // First item was removed on confirmation; only the failed outfit remains.
        let afterFirst = store.loadItems(accountScope: scope)
        XCTAssertEqual(afterFirst.count, 1)
        XCTAssertEqual(afterFirst[0].id, outfitItem.id)
        XCTAssertEqual(afterFirst[0].status, .failed)
        XCTAssertEqual(afterFirst[0].lastErrorCode, .outfitBlockedByRlva)

        // Simulate interrupted syncing item and verify recovery back to pending.
        _ = store.markStatus(accountScope: scope, itemId: outfitItem.id, status: .syncing)
        XCTAssertEqual(store.loadItems(accountScope: scope).first?.status, .syncing)
        guard case .ok(let recovered) = coordinator.recoverInterruptedSyncingItems(accountScope: scope) else {
            return XCTFail("Expected recovery to succeed")
        }
        XCTAssertEqual(recovered.first?.status, .pending)

        // Retrying replays only the remaining outfit without duplicating the already-sent IM.
        gateway.outfitResult = .success(itemCount: 1, detail: nil)
        let retryReport = await coordinator.syncApproved(accountScope: scope, approvedIds: [outfitItem.id])
        XCTAssertEqual(retryReport.succeededCount, 1)
        XCTAssertEqual(store.pendingCount(accountScope: scope), 0)
        XCTAssertEqual(gateway.imSendCount, 1)
    }
}

// MARK: - Test Doubles

private final class LockedStatusRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [[OfflineOutboxItemStatus]] = []

    var snapshots: [[OfflineOutboxItemStatus]] {
        lock.withLock { storage }
    }

    func record(_ statuses: [OfflineOutboxItemStatus]) {
        lock.withLock { storage.append(statuses) }
    }
}

private final class FakeOutboxSyncGateway: OfflineOutboxSyncGateway, @unchecked Sendable {
    private let lock = NSLock()
    var connected: Bool
    var accountScope: String
    var outfitResult: OutfitActionResult = .success(itemCount: 1, detail: nil)
    private var eventsStorage: [String] = []
    private var imCountStorage = 0

    var executedEvents: [String] { lock.withLock { eventsStorage } }
    var imSendCount: Int { lock.withLock { imCountStorage } }

    init(connected: Bool, accountScope: String) {
        self.connected = connected
        self.accountScope = accountScope
    }

    func isConnected() async -> Bool {
        lock.withLock { connected }
    }

    func currentAccountScope() async -> String {
        lock.withLock { accountScope }
    }

    func sendInstantMessage(peerId: UUID, messageBody _: String, peerDisplayName _: String) async throws {
        lock.withLock {
            imCountStorage += 1
            eventsStorage.append("im:\(peerId.uuidString.lowercased())")
        }
    }

    func createNotecard(title: String, description _: String, bodyText _: String) async throws {
        lock.withLock {
            eventsStorage.append("notecard:\(title)")
        }
    }

    func wearOutfitFolder(folderId: UUID, replace _: Bool) async throws -> OutfitActionResult {
        lock.withLock {
            eventsStorage.append("outfit:\(folderId.uuidString.lowercased())")
            return outfitResult
        }
    }
}

private final class FakeOutboxKeychainBackend: KeychainBackend {
    private struct Key: Hashable {
        let service: String
        let account: String
    }

    private struct StoredEntry {
        var data: Data
        var attributes: [String: Any]
    }

    private var entries: [Key: StoredEntry] = [:]
    var forcedCopyMatchingStatus: OSStatus?

    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        if let forced = forcedCopyMatchingStatus {
            return forced
        }
        guard let dict = query as? [String: Any],
              let key = key(from: dict) else {
            return errSecParam
        }
        guard let entry = entries[key] else {
            return errSecItemNotFound
        }
        if dict[kSecReturnData as String] as? Bool == true {
            result?.pointee = entry.data as CFTypeRef
        } else if dict[kSecReturnAttributes as String] as? Bool == true {
            result?.pointee = entry.attributes as CFDictionary
        }
        return errSecSuccess
    }

    func add(_ attributes: CFDictionary, _ _: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        guard let dict = attributes as? [String: Any],
              let key = key(from: dict),
              let data = dict[kSecValueData as String] as? Data else {
            return errSecParam
        }
        if entries[key] != nil {
            return errSecDuplicateItem
        }
        entries[key] = StoredEntry(data: data, attributes: dict)
        return errSecSuccess
    }

    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        guard let qDict = query as? [String: Any],
              let uDict = attributesToUpdate as? [String: Any],
              let key = key(from: qDict),
              var existing = entries[key] else {
            return errSecItemNotFound
        }
        if let data = uDict[kSecValueData as String] as? Data {
            existing.data = data
        }
        for (attrKey, attrVal) in uDict {
            existing.attributes[attrKey] = attrVal
        }
        entries[key] = existing
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        guard let dict = query as? [String: Any],
              let key = key(from: dict) else {
            return errSecParam
        }
        return entries.removeValue(forKey: key) != nil ? errSecSuccess : errSecItemNotFound
    }

    private func key(from dict: [String: Any]) -> Key? {
        guard let service = dict[kSecAttrService as String] as? String,
              let account = dict[kSecAttrAccount as String] as? String else {
            return nil
        }
        return Key(service: service, account: account)
    }
}
