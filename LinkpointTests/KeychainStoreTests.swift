import Foundation
import Security
import XCTest
#if canImport(LinkpointCore)
@testable import LinkpointCore
#else
@testable import Linkpoint
#endif

final class KeychainStoreTests: XCTestCase {

    func testReadQueryContainsExpectedGenericPasswordAttributes() {
        let query = KeychainStore.readQuery(
            service: "linkpoint.local-region-invite-code",
            account: "invite"
        )

        XCTAssertEqual(query.count, 5)
        XCTAssertEqual(query[kSecClass as String] as? String, kSecClassGenericPassword as String)
        XCTAssertEqual(query[kSecAttrService as String] as? String, "linkpoint.local-region-invite-code")
        XCTAssertEqual(query[kSecAttrAccount as String] as? String, "invite")
        XCTAssertEqual(query[kSecReturnData as String] as? Bool, true)
        XCTAssertEqual(query[kSecMatchLimit as String] as? String, kSecMatchLimitOne as String)
    }

    func testBaseQueryContainsExpectedLookupAttributes() {
        let query = KeychainStore.baseQuery(
            service: "linkpoint.device-id",
            account: "device"
        )

        XCTAssertEqual(query.count, 3)
        XCTAssertEqual(query[kSecClass as String] as? String, kSecClassGenericPassword as String)
        XCTAssertEqual(query[kSecAttrService as String] as? String, "linkpoint.device-id")
        XCTAssertEqual(query[kSecAttrAccount as String] as? String, "device")
    }

    func testUpdateAttributesContainsOnlyValueData() {
        let payload = Data("12345678".utf8)
        let attributes = KeychainStore.updateAttributes(data: payload)

        XCTAssertEqual(attributes.count, 1)
        XCTAssertEqual(attributes[kSecValueData as String] as? Data, payload)
    }

    func testAddAttributesCombinesBaseQueryAndValueData() {
        let payload = Data("mfa-hash-value".utf8)
        let attributes = KeychainStore.addAttributes(
            service: "linkpoint.mfa-hash",
            account: "agni:Test Resident",
            data: payload
        )

        XCTAssertEqual(attributes.count, 4)
        XCTAssertEqual(attributes[kSecClass as String] as? String, kSecClassGenericPassword as String)
        XCTAssertEqual(attributes[kSecAttrService as String] as? String, "linkpoint.mfa-hash")
        XCTAssertEqual(attributes[kSecAttrAccount as String] as? String, "agni:Test Resident")
        XCTAssertEqual(attributes[kSecValueData as String] as? Data, payload)
    }
}
