// Mirror cycle 418 iOS leg (STAGED) — XCTest mirror of the
// Android PR64 e46dd861 MFA hardening contract. Apple proof
// pending: no Xcode in this sandbox; these run at landing.
import XCTest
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
}
