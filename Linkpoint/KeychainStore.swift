import Foundation
import Security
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

/// Shared device-only Keychain store for Linkpoint secrets
/// (`linkpoint.device-id`, `linkpoint.mfa-hash`, and
/// `linkpoint.local-region-invite-code`).
///
/// Guarantees:
/// - Every `SecItemAdd` sets `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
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

    #if canImport(OSLog)
        private static let logger = Logger(subsystem: "app.linkpoint.viewer", category: "KeychainStore")
    #endif

    private let backend: KeychainBackend
    private let logError: (String) -> Void

    init(
        backend: KeychainBackend = SystemKeychainBackend(),
        logError: ((String) -> Void)? = nil
    ) {
        self.backend = backend
        self.logError = logError ?? Self.defaultLogError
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
