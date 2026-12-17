#if canImport(LinkpointCore)
    @testable import LinkpointCore
    @testable import LinkpointTestContracts
#else
    @testable import Linkpoint
#endif
import XCTest

// Mirror cycle 603 (iOS): contract tests for the
// #776 source-scraping ratchet. These assert the
// ceiling contract as behaviour; they deliberately
// do not read production .swift source from disk --
// that is the exact pattern the ratchet forbids
// adding. Enforcement lives in
// tools/ci/check_source_scraping_tests.py.
// UNVERIFIED-ON-APPLE: no Xcode on this VM.

final class SourceScrapingRatchetPolicyTests: XCTestCase {
    private typealias Policy = SourceScrapingRatchetPolicy

    func testScanScopeIsRepoWideAppAndTests() {
        XCTAssertEqual(Policy.scanScope, "**/*.swift")
        XCTAssertEqual(
            Policy.allowlistPath,
            "tools/ci/source_scraping_test_allowlist.txt"
        )
        XCTAssertEqual(
            Policy.checkerPath,
            "tools/ci/check_source_scraping_tests.py"
        )
    }

    func testBaselinePinnedAtCycle603() {
        XCTAssertEqual(Policy.baselineScraperFiles, 28)
        XCTAssertEqual(Policy.baselineScrapingChecks, 767)
        XCTAssertEqual(Policy.baselineAppTargetScrapers, 0)
    }

    func testNoRegenerateOrSlackOrRebaseline() {
        XCTAssertEqual(Policy.forbiddenFlags,
                       ["--write-allowlist"])
        XCTAssertFalse(Policy.upwardRebaselineAllowed)
        XCTAssertFalse(Policy.ceilingSlackAllowed)
        XCTAssertFalse(Policy.duplicateEntriesAllowed)
    }

    func testExactCeilingPasses() {
        let verdict = Policy.verdict(
            actual: 17, ceiling: 17,
            previousCeiling: 17, hasPrevious: true
        )
        XCTAssertEqual(verdict, .exact)
        XCTAssertTrue(Policy.passes(verdict))
    }

    func testCleanUnlistedNonScraperPasses() {
        let verdict = Policy.verdict(
            actual: nil, ceiling: nil,
            previousCeiling: nil, hasPrevious: false
        )
        XCTAssertEqual(verdict, .clean)
        XCTAssertTrue(Policy.passes(verdict))
    }

    func testOverCeilingFails() {
        let verdict = Policy.verdict(
            actual: 18, ceiling: 17,
            previousCeiling: 17, hasPrevious: true
        )
        XCTAssertEqual(verdict, .overCeiling)
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testSlackMustAutoLower() {
        let verdict = Policy.verdict(
            actual: 12, ceiling: 17,
            previousCeiling: 17, hasPrevious: true
        )
        XCTAssertEqual(verdict, .slackMustLower(to: 12))
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testZeroOrGoneIsStale() {
        XCTAssertEqual(
            Policy.verdict(actual: 0, ceiling: 17,
                           previousCeiling: 17,
                           hasPrevious: true),
            .staleRemoveEntry
        )
        XCTAssertEqual(
            Policy.verdict(actual: nil, ceiling: 17,
                           previousCeiling: 17,
                           hasPrevious: true),
            .staleRemoveEntry
        )
    }

    func testUnlistedScraperFails() {
        let verdict = Policy.verdict(
            actual: 3, ceiling: nil,
            previousCeiling: nil, hasPrevious: false
        )
        XCTAssertEqual(verdict, .unlisted)
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testNewEntryIsUpwardRebaselineEvenIfExact() {
        // Actual matches the new ceiling exactly;
        // it still fails against the previous
        // allowlist. No regenerate-to-green.
        let verdict = Policy.verdict(
            actual: 5, ceiling: 5,
            previousCeiling: nil, hasPrevious: true
        )
        XCTAssertEqual(verdict, .newEntryForbidden)
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testRaisedCeilingFailsEvenIfExact() {
        let verdict = Policy.verdict(
            actual: 20, ceiling: 20,
            previousCeiling: 17, hasPrevious: true
        )
        XCTAssertEqual(verdict, .increaseForbidden)
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testLoweredCeilingWithMatchingActualPasses() {
        let verdict = Policy.verdict(
            actual: 12, ceiling: 12,
            previousCeiling: 17, hasPrevious: true
        )
        XCTAssertEqual(verdict, .exact)
        XCTAssertTrue(Policy.passes(verdict))
    }

    func testMissingCheckerFailsClosed() {
        // Even a clean file does not pass when the
        // checker/allowlist is absent: absence is
        // never a silent skip.
        let verdict = Policy.verdict(
            actual: nil, ceiling: nil,
            previousCeiling: nil, hasPrevious: false,
            checkerPresent: false
        )
        XCTAssertEqual(verdict, .checkerMissingFailClosed)
        XCTAssertFalse(Policy.passes(verdict))
    }

    func testDuplicateEntryIsErrorNotMerged() {
        let verdict = Policy.verdict(
            actual: 17, ceiling: 17,
            previousCeiling: 17, hasPrevious: true,
            entryCount: 2
        )
        XCTAssertEqual(verdict, .duplicateEntry)
        XCTAssertFalse(Policy.passes(verdict))
    }
}
