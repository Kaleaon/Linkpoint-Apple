#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

// Mirror cycle 451 (iOS, STAGED) — canonical redaction tests.
// REALIGNED 2026-12-11: Android ffc5db73 house form
// password=[REDACTED] supersedes staged "***" canonical and
// the <redacted> form staged in 449; both are legacy-only.
// No Xcode here — Apple proof pending, UNVERIFIED-ON-APPLE.
import XCTest

final class PasswordRedactionCanonicalPolicyTests: XCTestCase {
    typealias P = PasswordRedactionCanonicalPolicy

    func testCanonicalValueIsHouseRedactedForm() {
        XCTAssertEqual(P.canonicalValue, "[REDACTED]")
        XCTAssertNotEqual(P.canonicalValue, P.legacyTestValue)
        XCTAssertNotEqual(P.canonicalValue, P.supersededAsteriskValue)
    }

    func testPasswordPairIsCanonicalAndLeaksNothing() {
        let s = P.summarize([
            (key: "action", renderedValue: "\"login_credentials\""),
            (key: "password", renderedValue: "\"SuperSecretPassword123\""),
        ])
        XCTAssertTrue(s.contains("password=[REDACTED]"))
        XCTAssertFalse(s.contains("SuperSecretPassword123"))
        XCTAssertFalse(s.contains("password=<redacted>"))
        XCTAssertFalse(s.contains("password=***"))
        XCTAssertTrue(P.isCanonical(s))
    }

    func testTokenAndCaseInsensitiveKeys() {
        XCTAssertEqual(P.pair(key: "authToken", renderedValue: "x"),
                       "authToken=[REDACTED]")
        XCTAssertEqual(P.pair(key: "PASSWORD", renderedValue: "x"),
                       "PASSWORD=[REDACTED]")
        XCTAssertEqual(P.pair(key: "grid", renderedValue: "agni"),
                       "grid=agni")
    }

    func testEmptyAndTruncationMatchAndroid() {
        XCTAssertEqual(P.summarize([]), "(no arguments)")
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(P.pair(key: "note", renderedValue: long).count,
                       "note=".count + 48)
        let many = (0 ..< 20).map { (key: "k\($0)", renderedValue: long) }
        XCTAssertEqual(P.summarize(many).count, 160)
    }

    func testLegacyTestFormDetectedAndNormalised() {
        let legacy = "action=\"login_credentials\", password=<redacted>"
        XCTAssertTrue(P.containsLegacyTestForm(legacy))
        XCTAssertFalse(P.isCanonical(legacy))
        let (fixed, changed) = P.normalizeLegacy(legacy)
        XCTAssertTrue(changed)
        XCTAssertEqual(fixed, "action=\"login_credentials\", password=[REDACTED]")
        XCTAssertTrue(P.isCanonical(fixed))
        let (asteriskFixed, asteriskChanged) =
            P.normalizeLegacy("password=***, token=***")
        XCTAssertTrue(asteriskChanged)
        XCTAssertEqual(asteriskFixed,
                       "password=[REDACTED], token=[REDACTED]")
        let (same, unchanged) = P.normalizeLegacy(fixed)
        XCTAssertFalse(unchanged)
        XCTAssertEqual(same, fixed)
    }
}
