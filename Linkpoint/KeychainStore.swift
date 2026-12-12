import Foundation
import Security

/// Shared Keychain generic-password helper used by `LocalRegionSettings`
/// and `SessionBridge` (default access group, no custom entitlements).
enum KeychainStore {
    static func read(service: String, account: String) -> String? {
        let query = readQuery(service: service, account: account)
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    static func write(_ value: String, service: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        let query = baseQuery(service: service, account: account)
        if SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(query as CFDictionary, updateAttributes(data: data) as CFDictionary)
        } else {
            let attributes = addAttributes(service: service, account: account, data: data)
            SecItemAdd(attributes as CFDictionary, nil)
        }
    }

    // MARK: - Query builders (internal for deterministic unit testing)

    static func baseQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    static func readQuery(service: String, account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
    }

    static func updateAttributes(data: Data) -> [String: Any] {
        [kSecValueData as String: data]
    }

    static func addAttributes(service: String, account: String, data: Data) -> [String: Any] {
        var attributes = baseQuery(service: service, account: account)
        attributes[kSecValueData as String] = data
        return attributes
    }
}
