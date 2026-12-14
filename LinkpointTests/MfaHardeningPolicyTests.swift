// Mirror cycle 418 iOS leg (STAGED) — XCTest mirror of the
// Android PR64 e46dd861 MFA hardening contract. Apple proof
// pending: no Xcode in this sandbox; these run at landing.
import Foundation
import XCTest
#if canImport(Security)
    import Security
#endif
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class MfaHardeningPolicyTests: XCTestCase {
    func testSanitizeStripsSpacesDashesAndCaps() {
        XCTAssertEqual(
            MfaHardeningPolicy.sanitizeMfaToken(" 12\u{00A0}34-56\u{2014}78 "),
            "12345678"
        )
        XCTAssertEqual(
            MfaHardeningPolicy.sanitizeMfaToken(String(repeating: "a", count: 40)).count,
            32
        )
    }

    func testFailureFallbackAndHash() {
        let f = MfaHardeningPolicy.LoginFailure(
            reason: " ", errorCode: " MFA_Failure ", mfaHash: "  "
        )
        XCTAssertEqual(f.normalizedReason, "")
        XCTAssertEqual(f.derivedCode, "mfa_failed")
        XCTAssertTrue(f.mfaRequired)
        XCTAssertNil(f.normalizedMfaHash)
        XCTAssertTrue(f.isRejectedCode(submittedToken: ""))
    }

    func testRejectedByReasonOrToken() {
        let byReason = MfaHardeningPolicy.LoginFailure(
            reason: "mfa_failure", errorCode: nil, mfaHash: nil
        )
        XCTAssertTrue(byReason.isRejectedCode(submittedToken: ""))
        let plain = MfaHardeningPolicy.LoginFailure(
            reason: "bad_password", errorCode: "auth_failed", mfaHash: nil
        )
        XCTAssertFalse(plain.isRejectedCode(submittedToken: " - "))
        XCTAssertTrue(plain.isRejectedCode(submittedToken: "123456"))
    }

    func testRememberFalseClearsHash() {
        XCTAssertNil(MfaHardeningPolicy.storedMfaHash(
            remember: false, candidate: "abc", existing: "old"
        ))
        XCTAssertEqual(
            MfaHardeningPolicy.storedMfaHash(
                remember: true, candidate: " abc ", existing: "old"
            ), "abc"
        )
        // No fresh candidate: existing hash is kept.
        XCTAssertEqual(
            MfaHardeningPolicy.storedMfaHash(
                remember: true, candidate: nil, existing: "old"
            ), "old"
        )
        // Whitespace-only candidate preserves existing hash.
        XCTAssertEqual(
            MfaHardeningPolicy.storedMfaHash(
                remember: true, candidate: "   ", existing: " old "
            ), "old"
        )
        // Nil candidate with blank existing hash clears storage.
        XCTAssertNil(MfaHardeningPolicy.storedMfaHash(
            remember: true, candidate: nil, existing: "   "
        ))
        XCTAssertEqual(MfaHardeningPolicy.mfaHashService, "linkpoint.mfa-hash")
        XCTAssertEqual(
            MfaHardeningPolicy.mfaHashAccount(gridKey: "agni", name: "Ada Resident"),
            "agni:Ada Resident"
        )
    }

    func testFieldVisibilityFilterAndSubmitGates() {
        XCTAssertTrue(MfaHardeningPolicy.showsMfaField(
            needsMfa: false, grid: "agni", input: ""
        ))
        // Exact key match only — labels/casing do not match.
        XCTAssertFalse(MfaHardeningPolicy.showsMfaField(
            needsMfa: false, grid: "Agni", input: ""
        ))
        XCTAssertFalse(MfaHardeningPolicy.showsMfaField(
            needsMfa: false, grid: "osgrid", input: ""
        ))
        XCTAssertEqual(MfaHardeningPolicy.filterMfaInput("12!3- 4"), "123- 4")
        XCTAssertFalse(MfaHardeningPolicy.canSubmit(
            isWorking: false, accountName: "Joe Resident", password: "pw",
            tosAccepted: true, start: .custom(destination: " "),
            needsMfa: false, mfaInput: ""
        ))
        XCTAssertTrue(MfaHardeningPolicy.canSubmit(
            isWorking: false, accountName: "Joe Resident", password: "pw",
            tosAccepted: true, start: .home,
            needsMfa: true, mfaInput: "123 456"
        ))
    }

    func testAccountChangeClearsAndLabel() {
        var s = MfaHardeningPolicy.LoginMfaState(
            mfaInput: "123456", needsMfaPrompt: true, rejectedCode: true
        )
        XCTAssertFalse(s.showsMfaError)
        s.accountChanged()
        XCTAssertEqual(s.mfaInput, "")
        XCTAssertFalse(s.needsMfaPrompt)
        XCTAssertEqual(
            MfaHardeningPolicy.submitLabel(needsMfa: true), "Verify & Log in"
        )
        XCTAssertEqual(
            MfaHardeningPolicy.submitLabel(needsMfa: false), "Log in"
        )
    }

    func testWireMfaHashSuppressesWhenTokenPresentAndCapsAt256() {
        // Fresh token suppresses stored hash on the wire.
        XCTAssertEqual(
            MfaHardeningPolicy.wireMfaHash(sanitizedToken: "123456", storedHash: "stored-hash"),
            ""
        )
        XCTAssertEqual(
            MfaHardeningPolicy.wireMfaHash(sanitizedToken: "AB12-CD34", storedHash: "stored-hash"),
            ""
        )

        // Empty or separator-only token sends trimmed stored hash.
        XCTAssertEqual(
            MfaHardeningPolicy.wireMfaHash(sanitizedToken: "", storedHash: "  stored-hash  "),
            "stored-hash"
        )
        XCTAssertEqual(
            MfaHardeningPolicy.wireMfaHash(sanitizedToken: " \u{00A0}-\u{2014} ", storedHash: "  stored-hash\n"),
            "stored-hash"
        )

        // Stored hash is capped at 256 characters.
        let longHash = String(repeating: "h", count: 300)
        let wireHash = MfaHardeningPolicy.wireMfaHash(sanitizedToken: "", storedHash: " \(longHash) ")
        XCTAssertEqual(wireHash.count, 256)
        XCTAssertEqual(wireHash, String(repeating: "h", count: 256))

        // Nil or blank stored hash produces an empty wire hash.
        XCTAssertEqual(MfaHardeningPolicy.wireMfaHash(sanitizedToken: "", storedHash: nil), "")
        XCTAssertEqual(MfaHardeningPolicy.wireMfaHash(sanitizedToken: "", storedHash: "   "), "")
    }

    #if canImport(Security)
        func testKeychainMfaHashDeletionOnFailureOrOptOut() {
            let backend = InMemoryMfaKeychainBackend()
            let store = KeychainStore(backend: backend, logError: { _ in })
            let service = "linkpoint.mfa-hash"
            let account = "agni:Ada Resident"

            XCTAssertEqual(store.write("existing-hash", service: service, account: account), errSecSuccess)
            XCTAssertEqual(store.read(service: service, account: account), "existing-hash")

            // remember=true with no new candidate retains existing hash.
            let retained = MfaHardeningPolicy.storedMfaHash(
                remember: true,
                candidate: nil,
                existing: store.read(service: service, account: account)
            )
            XCTAssertEqual(retained, "existing-hash")

            // remember=false resolves to nil and deletes the Keychain hash.
            let optOut = MfaHardeningPolicy.storedMfaHash(
                remember: false,
                candidate: "new-hash",
                existing: store.read(service: service, account: account)
            )
            XCTAssertNil(optOut)
            XCTAssertEqual(store.delete(service: service, account: account), errSecSuccess)
            XCTAssertNil(store.read(service: service, account: account))
            XCTAssertEqual(backend.deleteCalls, 1)

            // Deleting an already-absent MFA hash is treated as non-error.
            XCTAssertEqual(store.delete(service: service, account: account), errSecItemNotFound)
        }
    #endif
}

#if canImport(Security)
    private final class InMemoryMfaKeychainBackend: KeychainBackend {
        private struct Key: Hashable {
            let service: String
            let account: String
        }

        private var items: [Key: Data] = [:]
        private(set) var deleteCalls = 0

        func copyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
            guard let key = key(from: query) else { return errSecParam }
            guard let data = items[key] else { return errSecItemNotFound }
            if let dict = query as? [String: Any], (dict[kSecReturnData as String] as? Bool) == true {
                result?.pointee = data as CFData
            }
            return errSecSuccess
        }

        func add(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus {
            guard let key = key(from: attributes),
                  let dict = attributes as? [String: Any],
                  let data = dict[kSecValueData as String] as? Data else {
                return errSecParam
            }
            if items[key] != nil {
                return errSecDuplicateItem
            }
            items[key] = data
            return errSecSuccess
        }

        func update(_ query: CFDictionary, _ attributesToUpdate: CFDictionary) -> OSStatus {
            guard let key = key(from: query),
                  let dict = attributesToUpdate as? [String: Any],
                  let data = dict[kSecValueData as String] as? Data else {
                return errSecParam
            }
            guard items[key] != nil else { return errSecItemNotFound }
            items[key] = data
            return errSecSuccess
        }

        func delete(_ query: CFDictionary) -> OSStatus {
            deleteCalls += 1
            guard let key = key(from: query) else { return errSecParam }
            guard items.removeValue(forKey: key) != nil else { return errSecItemNotFound }
            return errSecSuccess
        }

        private func key(from dict: CFDictionary) -> Key? {
            guard let raw = dict as? [String: Any],
                  let service = raw[kSecAttrService as String] as? String,
                  let account = raw[kSecAttrAccount as String] as? String else {
                return nil
            }
            return Key(service: service, account: account)
        }
    }
#endif
