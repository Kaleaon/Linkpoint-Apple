// Mirror cycle 452 iOS STAGED tests — version-metadata
// integrity. UNVERIFIED-ON-APPLE (no Xcode here).
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class VersionMetadataIntegrityPolicyTests: XCTestCase {
    typealias P = VersionMetadataIntegrityPolicy

    func testCanonicalPins() {
        XCTAssertEqual(P.canonicalMarketingVersion, "2.0.0")
        XCTAssertEqual(P.canonicalBuildNumber, "1")
        XCTAssertEqual(P.shortVersionPlistValue,
                       "$(MARKETING_VERSION)")
        XCTAssertEqual(P.buildPlistValue,
                       "$(CURRENT_PROJECT_VERSION)")
    }

    func testAuditedStateIssues() {
        XCTAssertEqual(P.auditedIssues,
                       [.plistShortVersionNotReference,
                        .plistBuildNotReference,
                        .resolvedBuildMismatch])
    }

    func testPatchedStateClean() {
        XCTAssertEqual(P.patchedIssues, [])
    }

    func testMarketingVersionShape() {
        XCTAssertTrue(P.isWellFormedMarketingVersion("2.0.0"))
        XCTAssertTrue(P.isWellFormedMarketingVersion("2.0"))
        XCTAssertFalse(P.isWellFormedMarketingVersion("2"))
        XCTAssertFalse(P.isWellFormedMarketingVersion("2.0.beta"))
        XCTAssertFalse(P.isWellFormedMarketingVersion("2..0"))
        XCTAssertFalse(P.isWellFormedMarketingVersion(""))
    }

    func testBuildNumberShape() {
        XCTAssertTrue(P.isWellFormedBuildNumber("1"))
        XCTAssertTrue(P.isWellFormedBuildNumber("42"))
        XCTAssertFalse(P.isWellFormedBuildNumber("2.0.0"))
        XCTAssertFalse(P.isWellFormedBuildNumber("0"))
        XCTAssertFalse(P.isWellFormedBuildNumber(""))
    }

    func testDisagreementDetected() {
        let issues = P.validate(
            plistShort: P.shortVersionPlistValue,
            plistBuild: P.buildPlistValue,
            marketingVersions: ["2.0.0", "2.0.1"],
            buildNumbers: ["1", "2"]
        )
        XCTAssertEqual(issues,
                       [.marketingVersionDisagreement,
                        .buildNumberDisagreement])
    }
}
