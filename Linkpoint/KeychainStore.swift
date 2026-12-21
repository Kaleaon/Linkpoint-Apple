import Foundation
import Security
#if canImport(CryptoKit)
    import CryptoKit
#endif
#if canImport(LocalAuthentication)
    import LocalAuthentication
#endif
#if canImport(OSLog)
    import OSLog
#endif

/// Low-level Keychain operations backing `KeychainStore`.
/// Production code uses `SystemKeychainBackend`; tests inject an
/// in-memory fake to exercise every `OSStatus` and migration branch
/// deterministically without depending on simulator entitlements.
protocol KeychainBackend {
    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus
    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus
    func delete(_ query: CFDictionary) -> OSStatus
}

/// The sole production caller of `SecItem*` APIs in `Linkpoint`.
struct SystemKeychainBackend: KeychainBackend {
    func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemCopyMatching(query, result)
    }

    func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
        SecItemAdd(attributes, result)
    }

    func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
        SecItemUpdate(query, attributesToUpdate)
    }

    func delete(_ query: CFDictionary) -> OSStatus {
        SecItemDelete(query)
    }
}

/// Outcome of a Keychain string read, distinguishing a genuinely
/// absent item from a Keychain error (such as `errSecInteractionNotAllowed`
/// while the device is locked) so callers never overwrite locked secrets.
enum KeychainReadResult: Equatable {
    case found(String)
    case notFound
    case failure(OSStatus)
}

/// Outcome of a raw-bytes Keychain read.
enum KeychainDataReadResult: Equatable {
    case found(Data)
    case notFound
    case failure(OSStatus)
}

#if canImport(CryptoKit)
    /// Outcome of a 256-bit symmetric key read or read-or-create operation.
    /// Fails closed on any Keychain `OSStatus` error so encrypted stores never
    /// fall back to ephemeral keys or plaintext storage.
    enum KeychainSymmetricKeyResult {
        case found(SymmetricKey)
        case notFound
        case failure(OSStatus)
    }
#endif

/// Why a biometric unlock prompt failed, in iOS terms
/// (Android 3c2d6b85 maps its prompt error code to
/// lockout/timeout/hardware/generic categories and never
/// shows the vendor error text; session 1489). Hardware
/// absence stays `.unavailable` here, and LocalAuthentication
/// has no timeout code -- interruptions arrive as
/// `.systemCancel` and stay `.cancelled`.
enum BiometricUnlockFailureReason: Equatable {
    /// `LAError.biometryLockout`: too many failed attempts;
    /// retrying presents the device-passcode fallback.
    case lockout
    /// `LAError.authenticationFailed`: the presented
    /// biometric or passcode did not match.
    case mismatch
    /// Any other prompt or Keychain failure. The vendor
    /// error text is never carried into the UI.
    case generic
}

/// Outcome of a biometric-protected saved-password unlock attempt.
enum BiometricUnlockOutcome: Equatable {
    case unlocked(String)
    case notFound
    case cancelled
    case unavailable
    case failed(BiometricUnlockFailureReason)
}

/// Evaluates device owner authentication (Face ID, Touch ID, or device passcode)
/// and unlocks a saved password from `KeychainStore`.
protocol BiometricAuthEvaluating {
    func unlockSavedPassword(
        gridKey: String,
        avatarName: String,
        reason: String,
        keychain: KeychainStore
    ) async -> BiometricUnlockOutcome
}

/// Live `LocalAuthentication` implementation evaluating `.deviceOwnerAuthentication`
/// (biometrics with automatic device-passcode fallback) and passing the authenticated
/// `LAContext` to `KeychainStore` so the `.userPresence` ACL is satisfied in one prompt.
struct LocalAuthenticationBiometricEvaluator: BiometricAuthEvaluating {
    func unlockSavedPassword(
        gridKey: String,
        avatarName: String,
        reason: String,
        keychain: KeychainStore
    ) async -> BiometricUnlockOutcome {
        guard keychain.hasSavedPassword(gridKey: gridKey, avatarName: avatarName) else {
            return .notFound
        }
        #if canImport(LocalAuthentication)
            let context = LAContext()
            var canEvaluateError: NSError?
            guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &canEvaluateError) else {
                return .unavailable
            }
            do {
                let authenticated = try await context.evaluatePolicy(
                    .deviceOwnerAuthentication,
                    localizedReason: reason
                )
                guard authenticated else { return .cancelled }
            } catch let error as LAError {
                switch error.code {
                case .userCancel, .appCancel, .systemCancel, .userFallback:
                    return .cancelled
                case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
                    return .unavailable
                case .biometryLockout:
                    return .failed(.lockout)
                case .authenticationFailed:
                    return .failed(.mismatch)
                default:
                    return .failed(.generic)
                }
            } catch {
                return .failed(.generic)
            }

            switch keychain.readSavedPasswordResult(
                gridKey: gridKey,
                avatarName: avatarName,
                authenticationContext: context
            ) {
            case .found(let password):
                return .unlocked(password)
            case .notFound:
                return .notFound
            case .failure(let status) where status == errSecUserCanceled || status == errSecAuthFailed:
                return .cancelled
            case .failure:
                return .failed(.generic)
            }
        #else
            return .unavailable
        #endif
    }
}

/// Shared device-only Keychain store for Linkpoint secrets
/// (`linkpoint.device-id`, `linkpoint.mfa-hash`,
/// `linkpoint.local-region-invite-code`, and `linkpoint.saved-password`).
///
/// Guarantees:
/// - Every `SecItemAdd` sets `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
///   (directly or via `SecAccessControlCreateWithFlags` `.userPresence` ACL)
///   so device-bound secrets never migrate through backups.
/// - Every `SecItemUpdate` includes `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
///   to migrate pre-existing items, falling back to delete + re-add if
///   `SecItemUpdate` returns `errSecParam` or leaves accessibility unchanged.
/// - Every `SecItem*` call inspects `OSStatus` and logs unexpected errors
///   (excluding `errSecItemNotFound` on reads/deletes) without logging any
///   secret values or account names.
/// - Uses the default Keychain access group (no sharing group, no iCloud
///   Keychain sync via `kSecAttrSynchronizable`).
struct KeychainStore {
    static let shared = KeychainStore()
    static let accessibleValue: CFString = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    static let savedPasswordService = "linkpoint.saved-password"
    static let offlineOutboxKeyService = "linkpoint.offline-outbox-key"
    static let savedPasswordAccessControlFlags: SecAccessControlCreateFlags = .userPresence

    #if canImport(OSLog)
        private static let logger = Logger(subsystem: "app.linkpoint.viewer", category: "KeychainStore")
    #endif

    private let backend: KeychainBackend
    private let logError: (String) -> Void
    private let accessControlFactory: () -> SecAccessControl?

    init(
        backend: KeychainBackend = SystemKeychainBackend(),
        logError: ((String) -> Void)? = nil,
        accessControlFactory: (() -> SecAccessControl?)? = nil
    ) {
        self.backend = backend
        self.logError = logError ?? Self.defaultLogError
        self.accessControlFactory = accessControlFactory ?? Self.makeUserPresenceAccessControl
    }

    /// Normalizes a per-account Keychain key for `linkpoint.saved-password`
    /// using the exact `gridKey` and trimmed, lowercased `avatarName`.
    static func savedPasswordAccount(gridKey: String, avatarName: String) -> String {
        let trimmedName = avatarName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !gridKey.isEmpty, !trimmedName.isEmpty else { return "" }
        return "\(gridKey)|\(trimmedName)"
    }

    /// Creates a device-only `SecAccessControl` bound to
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `.userPresence`.
    static func makeUserPresenceAccessControl() -> SecAccessControl? {
        var error: Unmanaged<CFError>?
        return SecAccessControlCreateWithFlags(
            kCFAllocatorDefault,
            accessibleValue,
            savedPasswordAccessControlFlags,
            &error
        )
    }

    /// Reads a UTF-8 string from the Keychain, preserving the distinction
    /// between `.notFound` and `.failure(OSStatus)`.
    func readResult(service: String, account: String) -> KeychainReadResult {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = backend.copyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data,
                  let value = String(data: data, encoding: .utf8) else {
                recordFailure(operation: "read", service: service, status: errSecDecode)
                return .failure(errSecDecode)
            }
            return .found(value)
        case errSecItemNotFound:
            return .notFound
        default:
            recordFailure(operation: "read", service: service, status: status)
            return .failure(status)
        }
    }

    /// Reads a UTF-8 string from the Keychain, returning `nil` when absent
    /// or when an error occurs (errors other than `errSecItemNotFound` are logged).
    func read(service: String, account: String) -> String? {
        if case .found(let value) = readResult(service: service, account: account) {
            return value
        }
        return nil
    }

    /// Reads an existing value or generates and persists a new one when absent.
    /// When the read fails with an `OSStatus` error (such as
    /// `errSecInteractionNotAllowed` on a locked device), returns an ephemeral
    /// generated value without overwriting the existing Keychain item.
    func readOrCreate(
        service: String,
        account: String,
        acceptExisting: (String) -> Bool = { !$0.isEmpty },
        create: () -> String
    ) -> String {
        switch readResult(service: service, account: account) {
        case .found(let existing) where acceptExisting(existing):
            return existing
        case .found, .notFound:
            let fresh = create()
            _ = write(fresh, service: service, account: account)
            return fresh
        case .failure:
            // Do not overwrite an existing item whose read failed (e.g.
            // errSecInteractionNotAllowed while the device is locked).
            return create()
        }
    }

    /// Writes a UTF-8 string to the Keychain with
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, migrating existing items
    /// on update and avoiding overwrites when the item cannot be queried.
    @discardableResult
    func write(_ value: String, service: String, account: String) -> OSStatus {
        guard let data = value.data(using: .utf8) else {
            recordFailure(operation: "encode", service: service, status: errSecParam)
            return errSecParam
        }

        let query = baseQuery(service: service, account: account)
        let lookupStatus = backend.copyMatching(query as CFDictionary, nil)

        switch lookupStatus {
        case errSecSuccess:
            return updateItem(baseQuery: query, data: data, service: service, account: account)
        case errSecItemNotFound:
            let addStatus = addItem(baseQuery: query, data: data, service: service)
            if addStatus == errSecDuplicateItem {
                return updateItem(baseQuery: query, data: data, service: service, account: account)
            }
            return addStatus
        default:
            // Avoid overwriting or deleting an existing item when lookup fails
            // (for example, errSecInteractionNotAllowed while locked).
            recordFailure(operation: "lookup", service: service, status: lookupStatus)
            return lookupStatus
        }
    }

    /// Deletes a generic password item from the Keychain.
    /// Treats `errSecItemNotFound` as a non-error.
    @discardableResult
    func delete(service: String, account: String) -> OSStatus {
        let query = baseQuery(service: service, account: account)
        let status = backend.delete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            recordFailure(operation: "delete", service: service, status: status)
        }
        return status
    }

    // MARK: - Raw Data & 256-bit SymmetricKey (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`)

    /// Reads raw bytes from the Keychain, preserving `.notFound` vs `.failure(OSStatus)`.
    func readDataResult(service: String, account: String) -> KeychainDataReadResult {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = backend.copyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else {
                recordFailure(operation: "read-data", service: service, status: errSecDecode)
                return .failure(errSecDecode)
            }
            return .found(data)
        case errSecItemNotFound:
            return .notFound
        default:
            recordFailure(operation: "read-data", service: service, status: status)
            return .failure(status)
        }
    }

    /// Writes raw bytes to the Keychain with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
    /// and without iCloud Keychain sync (`kSecAttrSynchronizable` is never set).
    @discardableResult
    func writeData(_ data: Data, service: String, account: String) -> OSStatus {
        let query = baseQuery(service: service, account: account)
        let lookupStatus = backend.copyMatching(query as CFDictionary, nil)

        switch lookupStatus {
        case errSecSuccess:
            return updateItem(baseQuery: query, data: data, service: service, account: account)
        case errSecItemNotFound:
            let addStatus = addItem(baseQuery: query, data: data, service: service)
            if addStatus == errSecDuplicateItem {
                return updateItem(baseQuery: query, data: data, service: service, account: account)
            }
            return addStatus
        default:
            recordFailure(operation: "lookup-data", service: service, status: lookupStatus)
            return lookupStatus
        }
    }

    #if canImport(CryptoKit)
        /// Reads an existing 256-bit `CryptoKit.SymmetricKey` from the Keychain.
        /// Fails closed if the stored item is missing, malformed, or inaccessible.
        func readSymmetricKeyResult(
            service: String = KeychainStore.offlineOutboxKeyService,
            account: String
        ) -> KeychainSymmetricKeyResult {
            switch readDataResult(service: service, account: account) {
            case .found(let data):
                guard data.count == 32 else {
                    recordFailure(operation: "read-symmetric-key", service: service, status: errSecDecode)
                    return .failure(errSecDecode)
                }
                return .found(SymmetricKey(data: data))
            case .notFound:
                return .notFound
            case .failure(let status):
                return .failure(status)
            }
        }

        /// Reads an existing 256-bit `CryptoKit.SymmetricKey` or generates and persists a new
        /// device-only key when absent.
        ///
        /// Fails closed on any Keychain read or write error (including
        /// `errSecInteractionNotAllowed` while locked): never overwrites an existing key
        /// and never returns an ephemeral fallback key.
        func readOrCreateSymmetricKey(
            service: String = KeychainStore.offlineOutboxKeyService,
            account: String
        ) -> KeychainSymmetricKeyResult {
            switch readSymmetricKeyResult(service: service, account: account) {
            case .found(let key):
                return .found(key)
            case .failure(let status):
                return .failure(status)
            case .notFound:
                let freshKey = SymmetricKey(size: .bits256)
                let keyData = freshKey.withUnsafeBytes { Data($0) }
                let writeStatus = writeData(keyData, service: service, account: account)
                guard writeStatus == errSecSuccess else {
                    return .failure(writeStatus)
                }
                return .found(freshKey)
            }
        }
    #endif

    // MARK: - Biometric-protected saved passwords (`linkpoint.saved-password`)

    /// Stores a grid password under `linkpoint.saved-password` protected by
    /// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `.userPresence` ACL.
    /// Never sets `kSecAttrSynchronizable` or `kSecAttrAccessGroup`.
    @discardableResult
    func writeSavedPassword(_ password: String, gridKey: String, avatarName: String) -> OSStatus {
        let account = Self.savedPasswordAccount(gridKey: gridKey, avatarName: avatarName)
        guard !account.isEmpty, !password.isEmpty, let data = password.data(using: .utf8) else {
            recordFailure(operation: "write-saved-password", service: Self.savedPasswordService, status: errSecParam)
            return errSecParam
        }

        let query = baseQuery(service: Self.savedPasswordService, account: account)
        let deleteStatus = backend.delete(query as CFDictionary)
        if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
            recordFailure(operation: "replace-saved-password-delete", service: Self.savedPasswordService, status: deleteStatus)
            return deleteStatus
        }

        var attributes = query
        attributes[kSecValueData as String] = data
        if let accessControl = accessControlFactory() {
            // SecAccessControl embeds kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            // plus .userPresence; Apple Security rejects setting both kSecAttrAccessControl
            // and kSecAttrAccessible on the same SecItemAdd dictionary.
            attributes[kSecAttrAccessControl as String] = accessControl
        } else {
            attributes[kSecAttrAccessible as String] = Self.accessibleValue
        }

        let addStatus = backend.add(attributes as CFDictionary, nil)
        if addStatus != errSecSuccess {
            recordFailure(operation: "write-saved-password", service: Self.savedPasswordService, status: addStatus)
        }
        return addStatus
    }

    /// Non-interactively checks whether a saved password item exists for
    /// `(gridKey, avatarName)` without triggering a biometric prompt.
    func hasSavedPassword(gridKey: String, avatarName: String) -> Bool {
        let account = Self.savedPasswordAccount(gridKey: gridKey, avatarName: avatarName)
        guard !account.isEmpty else { return false }

        var query = baseQuery(service: Self.savedPasswordService, account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        #if canImport(LocalAuthentication)
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        #endif

        var item: CFTypeRef?
        let status = backend.copyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess, errSecInteractionNotAllowed:
            return true
        case errSecItemNotFound:
            return false
        default:
            recordFailure(operation: "has-saved-password", service: Self.savedPasswordService, status: status)
            return false
        }
    }

    /// Reads a saved password from `linkpoint.saved-password`, optionally using an
    /// already-authenticated `LAContext` to satisfy the `.userPresence` ACL.
    func readSavedPasswordResult(
        gridKey: String,
        avatarName: String,
        authenticationContext: AnyObject? = nil
    ) -> KeychainReadResult {
        let account = Self.savedPasswordAccount(gridKey: gridKey, avatarName: avatarName)
        guard !account.isEmpty else { return .notFound }

        var query = baseQuery(service: Self.savedPasswordService, account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        if let authenticationContext {
            query[kSecUseAuthenticationContext as String] = authenticationContext
        }

        var item: CFTypeRef?
        let status = backend.copyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data,
                  let value = String(data: data, encoding: .utf8) else {
                recordFailure(operation: "read-saved-password", service: Self.savedPasswordService, status: errSecDecode)
                return .failure(errSecDecode)
            }
            return .found(value)
        case errSecItemNotFound:
            return .notFound
        case errSecUserCanceled:
            return .failure(errSecUserCanceled)
        default:
            recordFailure(operation: "read-saved-password", service: Self.savedPasswordService, status: status)
            return .failure(status)
        }
    }

    /// Deletes a saved password item from `linkpoint.saved-password`.
    @discardableResult
    func deleteSavedPassword(gridKey: String, avatarName: String) -> OSStatus {
        let account = Self.savedPasswordAccount(gridKey: gridKey, avatarName: avatarName)
        guard !account.isEmpty else { return errSecItemNotFound }
        return delete(service: Self.savedPasswordService, account: account)
    }

    /// Reads the Keychain attributes dictionary for an item (`kSecReturnAttributes`).
    /// Used internally to verify accessibility migration and in unit tests.
    func attributes(service: String, account: String) -> [String: Any]? {
        var query = baseQuery(service: service, account: account)
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = backend.copyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            return item as? [String: Any]
        case errSecItemNotFound:
            return nil
        default:
            recordFailure(operation: "attributes", service: service, status: status)
            return nil
        }
    }

    // MARK: - Private helpers

    private func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func addItem(baseQuery: [String: Any], data: Data, service: String) -> OSStatus {
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = Self.accessibleValue

        let status = backend.add(attributes as CFDictionary, nil)
        if status != errSecSuccess && status != errSecDuplicateItem {
            recordFailure(operation: "add", service: service, status: status)
        }
        return status
    }

    private func updateItem(
        baseQuery: [String: Any],
        data: Data,
        service: String,
        account: String
    ) -> OSStatus {
        let updates: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: Self.accessibleValue,
        ]

        let status = backend.update(baseQuery as CFDictionary, updates as CFDictionary)
        if status == errSecParam {
            return deleteAndReAdd(baseQuery: baseQuery, data: data, service: service)
        }

        if status == errSecSuccess {
            if let attrs = attributes(service: service, account: account),
               let currentAccessible = attrs[kSecAttrAccessible as String] as? String,
               currentAccessible != (Self.accessibleValue as String) {
                return deleteAndReAdd(baseQuery: baseQuery, data: data, service: service)
            }
            return errSecSuccess
        }

        recordFailure(operation: "update", service: service, status: status)
        return status
    }

    private func deleteAndReAdd(baseQuery: [String: Any], data: Data, service: String) -> OSStatus {
        let deleteStatus = backend.delete(baseQuery as CFDictionary)
        if deleteStatus != errSecSuccess && deleteStatus != errSecItemNotFound {
            recordFailure(operation: "migrate-delete", service: service, status: deleteStatus)
            return deleteStatus
        }
        return addItem(baseQuery: baseQuery, data: data, service: service)
    }

    private func recordFailure(operation: String, service: String, status: OSStatus) {
        // Never include secret values or account names in diagnostic logs.
        logError("Keychain \(operation) failed for service '\(service)' (OSStatus \(status))")
    }

    private static func defaultLogError(_ message: String) {
        DiagnosticsLog.e(tag: "KeychainStore", message: message)
        #if canImport(OSLog)
            logger.error("\(message, privacy: .public)")
        #endif
    }
}
