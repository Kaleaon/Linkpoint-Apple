import Foundation
import Security
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class KeychainStoreTests: XCTestCase {
    // MARK: - Deterministic unit tests (mock backend)

    func testWriteNewItemSetsDeviceOnlyAccessibilityAndOmitsSharingOrSync() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let status = store.write("super-secret-hash", service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertTrue(logged.isEmpty)
        XCTAssertEqual(backend.addCalls, 1)
        XCTAssertEqual(backend.updateCalls, 0)

        let attrs = store.attributes(service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        XCTAssertNil(attrs?[kSecAttrAccessGroup as String])
        XCTAssertNil(attrs?[kSecAttrSynchronizable as String])
        XCTAssertEqual(
            store.read(service: "linkpoint.mfa-hash", account: "agni:Ada Resident"),
            "super-secret-hash"
        )
    }

    func testReadMissingItemReturnsNotFoundWithoutLogging() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        XCTAssertEqual(
            store.readResult(service: "linkpoint.device-id", account: "device"),
            .notFound
        )
        XCTAssertNil(store.read(service: "linkpoint.device-id", account: "device"))
        XCTAssertTrue(logged.isEmpty)
    }

    func testReadFailureLogsStatusWithoutSecretOrAccount() {
        let backend = MockKeychainBackend()
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let result = store.readResult(service: "linkpoint.mfa-hash", account: "agni:SecretUser")
        XCTAssertEqual(result, .failure(errSecInteractionNotAllowed))
        XCTAssertEqual(logged.count, 1)
        XCTAssertTrue(logged[0].contains("\(errSecInteractionNotAllowed)"))
        XCTAssertTrue(logged[0].contains("linkpoint.mfa-hash"))
        XCTAssertFalse(logged[0].contains("SecretUser"))
    }

    func testReadOrCreateDoesNotOverwriteExistingItemOnInteractionNotAllowed() {
        let backend = MockKeychainBackend()
        backend.seed(
            service: "linkpoint.device-id",
            account: "device",
            value: "original-device-id",
            accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let returned = store.readOrCreate(service: "linkpoint.device-id", account: "device") {
            "ephemeral-device-id"
        }
        XCTAssertEqual(returned, "ephemeral-device-id")
        XCTAssertEqual(backend.addCalls, 0)
        XCTAssertEqual(backend.updateCalls, 0)
        XCTAssertEqual(backend.deleteCalls, 0)
        XCTAssertEqual(logged.count, 1)

        // Once unlocked, the original item is still intact.
        backend.forcedCopyMatchingStatus = nil
        XCTAssertEqual(
            store.read(service: "linkpoint.device-id", account: "device"),
            "original-device-id"
        )
    }

    func testWriteDoesNotOverwriteWhenLookupFailsWithInteractionNotAllowed() {
        let backend = MockKeychainBackend()
        backend.seed(
            service: "linkpoint.mfa-hash",
            account: "agni:Ada Resident",
            value: "existing-hash",
            accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let status = store.write("new-secret-hash", service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(status, errSecInteractionNotAllowed)
        XCTAssertEqual(backend.addCalls, 0)
        XCTAssertEqual(backend.updateCalls, 0)
        XCTAssertEqual(backend.deleteCalls, 0)
        XCTAssertEqual(logged.count, 1)
        XCTAssertFalse(logged[0].contains("new-secret-hash"))

        backend.forcedCopyMatchingStatus = nil
        XCTAssertEqual(
            store.read(service: "linkpoint.mfa-hash", account: "agni:Ada Resident"),
            "existing-hash"
        )
    }

    func testUpdateMigratesLegacyItemViaSecItemUpdate() {
        let backend = MockKeychainBackend()
        backend.seed(
            service: "linkpoint.mfa-hash",
            account: "agni:Ada Resident",
            value: "old-hash",
            accessible: kSecAttrAccessibleAfterFirstUnlock as String
        )
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let status = store.write("new-hash", service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertTrue(logged.isEmpty)
        XCTAssertEqual(backend.updateCalls, 1)
        XCTAssertEqual(backend.deleteCalls, 0)
        XCTAssertEqual(
            store.read(service: "linkpoint.mfa-hash", account: "agni:Ada Resident"),
            "new-hash"
        )
        let attrs = store.attributes(service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
    }

    func testUpdateMigratesViaDeleteAndReAddWhenSecItemUpdateReturnsErrSecParam() {
        let backend = MockKeychainBackend()
        backend.seed(
            service: "linkpoint.mfa-hash",
            account: "agni:Ada Resident",
            value: "legacy-hash",
            accessible: kSecAttrAccessibleAfterFirstUnlock as String
        )
        backend.forcedUpdateStatus = errSecParam
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let status = store.write("migrated-hash", service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertTrue(logged.isEmpty)
        XCTAssertEqual(backend.updateCalls, 1)
        XCTAssertEqual(backend.deleteCalls, 1)
        XCTAssertEqual(backend.addCalls, 1)
        XCTAssertEqual(
            store.read(service: "linkpoint.mfa-hash", account: "agni:Ada Resident"),
            "migrated-hash"
        )
        let attrs = store.attributes(service: "linkpoint.mfa-hash", account: "agni:Ada Resident")
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
    }

    func testUpdateMigratesViaDeleteAndReAddWhenUpdateLeavesAccessibilityUnchanged() {
        let backend = MockKeychainBackend()
        backend.seed(
            service: "linkpoint.device-id",
            account: "device",
            value: "legacy-id",
            accessible: kSecAttrAccessibleAfterFirstUnlock as String
        )
        backend.ignoreAccessibilityOnUpdate = true
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let status = store.write("updated-id", service: "linkpoint.device-id", account: "device")
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertTrue(logged.isEmpty)
        XCTAssertEqual(backend.updateCalls, 1)
        XCTAssertEqual(backend.deleteCalls, 1)
        XCTAssertEqual(backend.addCalls, 1)
        XCTAssertEqual(
            store.read(service: "linkpoint.device-id", account: "device"),
            "updated-id"
        )
        let attrs = store.attributes(service: "linkpoint.device-id", account: "device")
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
    }

    func testAddAndUpdateFailuresLogStatusWithoutSecretValue() {
        let backend = MockKeychainBackend()
        backend.forcedAddStatus = errSecInternalError
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        let addStatus = store.write("top-secret-invite", service: "linkpoint.local-region-invite-code", account: "invite")
        XCTAssertEqual(addStatus, errSecInternalError)
        XCTAssertEqual(logged.count, 1)
        XCTAssertTrue(logged[0].contains("\(errSecInternalError)"))
        XCTAssertFalse(logged[0].contains("top-secret-invite"))

        backend.forcedAddStatus = nil
        backend.seed(
            service: "linkpoint.local-region-invite-code",
            account: "invite",
            value: "12345678",
            accessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )
        backend.forcedUpdateStatus = errSecInternalError
        let updateStatus = store.write("87654321", service: "linkpoint.local-region-invite-code", account: "invite")
        XCTAssertEqual(updateStatus, errSecInternalError)
        XCTAssertEqual(logged.count, 2)
        XCTAssertFalse(logged[1].contains("87654321"))
        XCTAssertEqual(backend.deleteCalls, 0)
    }

    func testDeleteRemovesItemAndIgnoresNotFound() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        XCTAssertEqual(store.delete(service: "linkpoint.device-id", account: "device"), errSecItemNotFound)
        XCTAssertTrue(logged.isEmpty)

        XCTAssertEqual(store.write("dev-1", service: "linkpoint.device-id", account: "device"), errSecSuccess)
        XCTAssertEqual(store.delete(service: "linkpoint.device-id", account: "device"), errSecSuccess)
        XCTAssertEqual(store.readResult(service: "linkpoint.device-id", account: "device"), .notFound)
        XCTAssertTrue(logged.isEmpty)
    }

    func testLocalRegionSettingsInviteCodeUsesKeychainStore() {
        let backend = MockKeychainBackend()
        let store = KeychainStore(backend: backend, logError: { _ in })
        let suiteName = "linkpoint.test.localRegion.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = LocalRegionSettings(defaults: defaults, keychain: store)
        let first = settings.inviteCode
        XCTAssertEqual(first.count, 8)
        XCTAssertTrue(first.allSatisfy(\.isNumber))
        XCTAssertEqual(settings.inviteCode, first)

        let attrs = store.attributes(service: "linkpoint.local-region-invite-code", account: "invite")
        XCTAssertEqual(
            attrs?[kSecAttrAccessible as String] as? String,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
        )

        // Locked Keychain must not overwrite the persisted invite code.
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        _ = settings.inviteCode
        backend.forcedCopyMatchingStatus = nil
        XCTAssertEqual(settings.inviteCode, first)
    }

    func testPersistMfaHashOptOutDeletesKeychainItemAndIgnoresMissing() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })
        let account = MfaHardeningPolicy.mfaHashAccount(gridKey: "agni", name: "Ada Resident")

        XCTAssertEqual(
            store.write("stored-trust-hash", service: MfaHardeningPolicy.mfaHashService, account: account),
            errSecSuccess
        )

        MfaHardeningPolicy.persistMfaHash(
            remember: false,
            candidate: "fresh-trust-hash",
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(store.readResult(service: MfaHardeningPolicy.mfaHashService, account: account), .notFound)
        XCTAssertEqual(backend.deleteCalls, 1)
        XCTAssertTrue(logged.isEmpty)

        // Repeating opt-out when no Keychain item exists treats errSecItemNotFound as a non-error.
        MfaHardeningPolicy.persistMfaHash(
            remember: false,
            candidate: nil,
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(store.readResult(service: MfaHardeningPolicy.mfaHashService, account: account), .notFound)
        XCTAssertEqual(backend.deleteCalls, 2)
        XCTAssertTrue(logged.isEmpty)
    }

    func testOutboundMfaHashSuppressesAndDeletesStaleHashWhenRememberDisabled() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })
        let account = MfaHardeningPolicy.mfaHashAccount(gridKey: "agni", name: "Ada Resident")

        XCTAssertEqual(
            store.write("stored-trust-hash", service: MfaHardeningPolicy.mfaHashService, account: account),
            errSecSuccess
        )

        XCTAssertEqual(
            MfaHardeningPolicy.outboundMfaHash(
                remember: true,
                gridKey: "agni",
                name: "Ada Resident",
                keychain: store
            ),
            "stored-trust-hash"
        )

        XCTAssertEqual(
            MfaHardeningPolicy.outboundMfaHash(
                remember: false,
                gridKey: "agni",
                name: "Ada Resident",
                keychain: store
            ),
            ""
        )
        XCTAssertEqual(store.readResult(service: MfaHardeningPolicy.mfaHashService, account: account), .notFound)
        XCTAssertEqual(
            MfaHardeningPolicy.outboundMfaHash(
                remember: true,
                gridKey: "agni",
                name: "Ada Resident",
                keychain: store
            ),
            ""
        )
        XCTAssertTrue(logged.isEmpty)
    }

    func testPersistMfaHashRememberTruePreservesExistingAndUpdatesFreshCandidate() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })
        let account = MfaHardeningPolicy.mfaHashAccount(gridKey: "agni", name: "Ada Resident")

        XCTAssertEqual(
            store.write("existing-hash", service: MfaHardeningPolicy.mfaHashService, account: account),
            errSecSuccess
        )

        // When result.mfaHash is nil or blank, keep the existing stored hash.
        MfaHardeningPolicy.persistMfaHash(
            remember: true,
            candidate: nil,
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(
            store.read(service: MfaHardeningPolicy.mfaHashService, account: account),
            "existing-hash"
        )

        MfaHardeningPolicy.persistMfaHash(
            remember: true,
            candidate: "   ",
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(
            store.read(service: MfaHardeningPolicy.mfaHashService, account: account),
            "existing-hash"
        )

        // A fresh non-empty candidate replaces the existing hash (trimmed).
        MfaHardeningPolicy.persistMfaHash(
            remember: true,
            candidate: " fresh-hash ",
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(
            store.read(service: MfaHardeningPolicy.mfaHashService, account: account),
            "fresh-hash"
        )
        XCTAssertTrue(logged.isEmpty)

        // A locked Keychain read failure with nil candidate must not delete the stored hash.
        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        MfaHardeningPolicy.persistMfaHash(
            remember: true,
            candidate: nil,
            gridKey: "agni",
            name: "Ada Resident",
            keychain: store
        )
        XCTAssertEqual(backend.deleteCalls, 0)
        backend.forcedCopyMatchingStatus = nil
        XCTAssertEqual(
            store.read(service: MfaHardeningPolicy.mfaHashService, account: account),
            "fresh-hash"
        )
    }

    @MainActor
    func testRemoveSavedAccountDeletesMfaHashFromKeychain() {
        let priorProfiles = LoginProfileStore.load()
        defer { LoginProfileStore.save(priorProfiles) }

        let backend = MockKeychainBackend()
        let store = KeychainStore(backend: backend, logError: { _ in })
        let suiteName = "linkpoint.test.removeSavedAccount.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let lifecycleStore = SessionLifecycleStore(defaults: defaults, keychain: store)
        let profile = LoginProfile.sanitized(name: "Ada Resident", gridKey: "agni", customUrl: "", start: "last")
        let account = MfaHardeningPolicy.mfaHashAccount(gridKey: profile.gridKey, name: profile.name)

        XCTAssertEqual(
            store.write("profile-trust-hash", service: MfaHardeningPolicy.mfaHashService, account: account),
            errSecSuccess
        )
        XCTAssertEqual(
            store.writeSavedPassword("profile-secret-pw", gridKey: profile.gridKey, avatarName: profile.name),
            errSecSuccess
        )
        XCTAssertTrue(store.hasSavedPassword(gridKey: profile.gridKey, avatarName: profile.name))
        lifecycleStore.removeSavedAccount(profile)
        XCTAssertEqual(store.readResult(service: MfaHardeningPolicy.mfaHashService, account: account), .notFound)
        XCTAssertFalse(store.hasSavedPassword(gridKey: profile.gridKey, avatarName: profile.name))
    }

    func testSavedPasswordAccountNormalizationExactGridAndLowercasedName() {
        XCTAssertEqual(
            KeychainStore.savedPasswordAccount(gridKey: "agni", avatarName: "  Ada Resident  "),
            "agni|ada resident"
        )
        XCTAssertNotEqual(
            KeychainStore.savedPasswordAccount(gridKey: "AGNI", avatarName: "Ada Resident"),
            KeychainStore.savedPasswordAccount(gridKey: "agni", avatarName: "Ada Resident")
        )
        XCTAssertEqual(KeychainStore.savedPasswordAccount(gridKey: "", avatarName: "Ada"), "")
        XCTAssertEqual(KeychainStore.savedPasswordAccount(gridKey: "agni", avatarName: "   "), "")
    }

    func testWriteSavedPasswordUsesDedicatedServiceDeviceOnlyAndUserPresenceACL() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        XCTAssertEqual(KeychainStore.savedPasswordService, "linkpoint.saved-password")
        XCTAssertEqual(KeychainStore.accessibleValue as String, kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String)
        XCTAssertEqual(KeychainStore.savedPasswordAccessControlFlags, .userPresence)

        let status = store.writeSavedPassword("Hunter2!", gridKey: "agni", avatarName: "Ada Resident")
        XCTAssertEqual(status, errSecSuccess)
        XCTAssertTrue(logged.isEmpty)

        let normalizedAccount = KeychainStore.savedPasswordAccount(gridKey: "agni", avatarName: "Ada Resident")
        let attrs = store.attributes(service: KeychainStore.savedPasswordService, account: normalizedAccount)
        XCTAssertNotNil(attrs?[kSecAttrAccessControl as String])
        XCTAssertNil(attrs?[kSecAttrSynchronizable as String])
        XCTAssertNil(attrs?[kSecAttrAccessGroup as String])
        XCTAssertTrue(store.hasSavedPassword(gridKey: "agni", avatarName: "ada resident"))
        XCTAssertEqual(
            store.readSavedPasswordResult(gridKey: "agni", avatarName: "ADA RESIDENT"),
            .found("Hunter2!")
        )

        // Updating overwrites cleanly and deleting removes the item.
        XCTAssertEqual(store.writeSavedPassword("UpdatedSecret!", gridKey: "agni", avatarName: "ada resident"), errSecSuccess)
        XCTAssertEqual(
            store.readSavedPasswordResult(gridKey: "agni", avatarName: "Ada Resident"),
            .found("UpdatedSecret!")
        )
        XCTAssertEqual(store.deleteSavedPassword(gridKey: "agni", avatarName: "Ada Resident"), errSecSuccess)
        XCTAssertFalse(store.hasSavedPassword(gridKey: "agni", avatarName: "Ada Resident"))
    }

    func testHasSavedPasswordTreatsInteractionNotAllowedAsPresentAndRedactsErrors() {
        let backend = MockKeychainBackend()
        var logged: [String] = []
        let store = KeychainStore(backend: backend, logError: { logged.append($0) })

        backend.forcedCopyMatchingStatus = errSecInteractionNotAllowed
        XCTAssertTrue(store.hasSavedPassword(gridKey: "agni", avatarName: "SecretAvatar"))
        XCTAssertTrue(logged.isEmpty)

        backend.forcedCopyMatchingStatus = nil
        backend.forcedAddStatus = errSecInternalError
        XCTAssertEqual(
            store.writeSavedPassword("SuperSecretPassword99", gridKey: "agni", avatarName: "SecretAvatar"),
            errSecInternalError
        )
        XCTAssertEqual(logged.count, 1)
        XCTAssertFalse(logged[0].contains("SuperSecretPassword99"))
        XCTAssertFalse(logged[0].contains("SecretAvatar"))
    }

    // MARK: - Live iOS Simulator Keychain integration tests

    #if os(iOS)
        func testSimulatorKeychainWriteReadUpdateAndMigrateDeviceOnlyAccessibility() throws {
            let service = "linkpoint.test.keychain.\(UUID().uuidString)"
            let account = "integration-account"
            let store = KeychainStore.shared
            defer { _ = store.delete(service: service, account: account) }

            let writeStatus = store.write("initial-secret", service: service, account: account)
            if writeStatus == errSecMissingEntitlement {
                throw XCTSkip("Live simulator Keychain unavailable without code signing (errSecMissingEntitlement)")
            }
            XCTAssertEqual(writeStatus, errSecSuccess)
            XCTAssertEqual(store.read(service: service, account: account), "initial-secret")

            let initialAttrs = store.attributes(service: service, account: account)
            XCTAssertEqual(
                initialAttrs?[kSecAttrAccessible as String] as? String,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
            )

            XCTAssertEqual(store.write("updated-secret", service: service, account: account), errSecSuccess)
            XCTAssertEqual(store.read(service: service, account: account), "updated-secret")

            let updatedAttrs = store.attributes(service: service, account: account)
            XCTAssertEqual(
                updatedAttrs?[kSecAttrAccessible as String] as? String,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
            )

            // Seed a legacy item with a non-device-only accessibility and verify migration on update.
            XCTAssertEqual(store.delete(service: service, account: account), errSecSuccess)
            let legacyAttributes: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
                kSecAttrAccount as String: account,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
                kSecValueData as String: Data("legacy-secret".utf8),
            ]
            XCTAssertEqual(SystemKeychainBackend().add(legacyAttributes as CFDictionary, nil), errSecSuccess)
            XCTAssertEqual(store.read(service: service, account: account), "legacy-secret")

            XCTAssertEqual(store.write("migrated-secret", service: service, account: account), errSecSuccess)
            XCTAssertEqual(store.read(service: service, account: account), "migrated-secret")

            let migratedAttrs = store.attributes(service: service, account: account)
            XCTAssertEqual(
                migratedAttrs?[kSecAttrAccessible as String] as? String,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String
            )

            XCTAssertEqual(store.delete(service: service, account: account), errSecSuccess)
            XCTAssertEqual(store.readResult(service: service, account: account), .notFound)
        }
    #endif
}

// MARK: - Mock Keychain backend

final class MockKeychainBackend: KeychainBackend {
    private struct Key: Hashable {
        let service: String
        let account: String
    }

    private struct Record {
        var data: Data
        var accessible: String?
        var accessControl: Any?
        var accessGroup: String?
        var synchronizable: Any?
    }

    private var storage: [Key: Record] = [:]

    var forcedCopyMatchingStatus: OSStatus?
    var forcedAddStatus: OSStatus?
    var forcedUpdateStatus: OSStatus?
    var forcedDeleteStatus: OSStatus?
    var ignoreAccessibilityOnUpdate = false

    private(set) var copyMatchingCalls = 0
    private(set) var addCalls = 0
    private(set) var updateCalls = 0
    private(set) var deleteCalls = 0

    func seed(service: String, account: String, value: String, accessible: String?) {
        storage[Key(service: service, account: account)] = Record(
            data: Data(value.utf8),
            accessible: accessible,
            accessControl: nil,
            accessGroup: nil,
            synchronizable: nil
        )
    }

    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        copyMatchingCalls += 1
        if let forcedCopyMatchingStatus {
            return forcedCopyMatchingStatus
        }
        guard let dict = query as? [String: Any],
              let key = extractKey(from: dict) else {
            return errSecParam
        }
        guard let record = storage[key] else {
            return errSecItemNotFound
        }

        if let result {
            if (dict[kSecReturnAttributes as String] as? Bool) == true {
                var attrs: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: key.service,
                    kSecAttrAccount as String: key.account,
                ]
                if let accessible = record.accessible {
                    attrs[kSecAttrAccessible as String] = accessible
                }
                if let accessControl = record.accessControl {
                    attrs[kSecAttrAccessControl as String] = accessControl
                }
                if let accessGroup = record.accessGroup {
                    attrs[kSecAttrAccessGroup as String] = accessGroup
                }
                if let synchronizable = record.synchronizable {
                    attrs[kSecAttrSynchronizable as String] = synchronizable
                }
                result.pointee = attrs as CFDictionary
            } else if (dict[kSecReturnData as String] as? Bool) == true {
                result.pointee = record.data as CFData
            }
        }
        return errSecSuccess
    }

    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        addCalls += 1
        if let forcedAddStatus {
            return forcedAddStatus
        }
        guard let dict = attributes as? [String: Any],
              let key = extractKey(from: dict),
              let data = dict[kSecValueData as String] as? Data else {
            return errSecParam
        }
        if storage[key] != nil {
            return errSecDuplicateItem
        }
        storage[key] = Record(
            data: data,
            accessible: dict[kSecAttrAccessible as String] as? String,
            accessControl: dict[kSecAttrAccessControl as String],
            accessGroup: dict[kSecAttrAccessGroup as String] as? String,
            synchronizable: dict[kSecAttrSynchronizable as String]
        )
        return errSecSuccess
    }

    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        updateCalls += 1
        if let forcedUpdateStatus {
            return forcedUpdateStatus
        }
        guard let queryDict = query as? [String: Any],
              let updateDict = attributesToUpdate as? [String: Any],
              let key = extractKey(from: queryDict) else {
            return errSecParam
        }
        guard var record = storage[key] else {
            return errSecItemNotFound
        }
        if let data = updateDict[kSecValueData as String] as? Data {
            record.data = data
        }
        if !ignoreAccessibilityOnUpdate,
           let accessible = updateDict[kSecAttrAccessible as String] as? String {
            record.accessible = accessible
        }
        storage[key] = record
        return errSecSuccess
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        deleteCalls += 1
        if let forcedDeleteStatus {
            return forcedDeleteStatus
        }
        guard let dict = query as? [String: Any],
              let key = extractKey(from: dict) else {
            return errSecParam
        }
        guard storage.removeValue(forKey: key) != nil else {
            return errSecItemNotFound
        }
        return errSecSuccess
    }

    private func extractKey(from dict: [String: Any]) -> Key? {
        guard let service = dict[kSecAttrService as String] as? String,
              let account = dict[kSecAttrAccount as String] as? String else {
            return nil
        }
        return Key(service: service, account: account)
    }
}
