import Foundation

// Mirror cycle 603 (iOS): land the owed Android PR
// #776 source-scraping ratchet (merge e8f0f2a6;
// macOS c602 0714be52, Windows c601) in iOS
// parameters. Projector-shadow motion already
// landed on iOS at c602 e0aa532b; not redone here.
//
// iOS parameters differ from macOS: this repo has a
// separate LinkpointTests XCTest target beside the
// Linkpoint app target (touch / safe-area /
// scene-lifecycle shell), so the scan scope is
// every .swift file repo-wide -- app and tests.
// A test-dir-only scan would leave the app hole,
// an app-only scan the test hole. Read APIs are
// the Foundation ones (String/Data contentsOf,
// FileHandle, FileManager contents(atPath:)).
// In-memory seam policies that receive source
// strings as parameters are not scrapers.
//
// Baseline at parent 14d840cc: 729 .swift files,
// 62 disk-read candidates analysed at that exact
// parent, 19 scrapers all in LinkpointTests
// (421 scraping checks), zero in the app target.
// Those 19 carry exact ceilings in the allowlist;
// the ratchet only tightens from there.
//
// Defects in the Android original NOT copied:
//  * --write-allowlist regenerate-to-green: no
//    regenerate mode exists in the checker.
//  * Upward re-baseline: against the previous
//    allowlist, new entries and raised ceilings
//    fail even when actual matches the ceiling.
//  * App-test / readText-only holes: scan is
//    repo-wide and covers all Foundation reads.
//  * Ceilings never auto-lower: slack fails and
//    must be lowered to actual in the same change;
//    zero means the entry is stale and removed.
//  * Duplicate entries silently merged: duplicates
//    are an error, drift is reported honestly.
//  * Checker absent = pass: missing checker or
//    allowlist fails closed, never skips.
// Enforced by tools/ci/check_source_scraping_tests.py
// + tools/ci/source_scraping_test_allowlist.txt.
// UNVERIFIED-ON-APPLE: no Xcode on this VM.

enum SourceScrapingRatchetPolicy {
    /// Repo-relative scan scope: every Swift file,
    /// app target and XCTest target alike.
    static let scanScope = "**/*.swift"
    static let allowlistPath =
        "tools/ci/source_scraping_test_allowlist.txt"
    static let checkerPath =
        "tools/ci/check_source_scraping_tests.py"

    /// Reconciled baseline pinned on main so drift
    /// in either direction is visible in review.
    static let baselineScraperFiles = 28
    static let baselineScrapingChecks = 767
    static let baselineAppTargetScrapers = 0

    /// Flags the checker must never grow: a
    /// regenerate mode turns new scrapers green.
    static let forbiddenFlags = ["--write-allowlist"]
    static let upwardRebaselineAllowed = false
    static let ceilingSlackAllowed = false
    static let duplicateEntriesAllowed = false

    enum Verdict: Equatable {
        /// Checker or allowlist missing: fail
        /// closed, never treat absence as a pass.
        case checkerMissingFailClosed
        /// Actual equals ceiling exactly.
        case exact
        /// Actual exceeds ceiling: new scraping.
        case overCeiling
        /// Actual below ceiling: lower the ceiling
        /// to actual in the same change.
        case slackMustLower(to: Int)
        /// No longer scrapes (or file gone):
        /// remove the allowlist entry.
        case staleRemoveEntry
        /// Scrapes with no allowlist entry.
        case unlisted
        /// Entry absent from previous allowlist:
        /// upward re-baseline, never allowlistable.
        case newEntryForbidden
        /// Ceiling raised vs previous allowlist.
        case increaseForbidden
        /// Duplicate allowlist entry: error,
        /// never silently merged.
        case duplicateEntry
        /// Does not scrape and is not listed.
        case clean
    }

    /// Judge one file. `actual` is its scraping
    /// check count (nil = does not scrape / gone),
    /// `ceiling` its allowlist entry (nil = none),
    /// `previousCeiling` its entry in the previous
    /// allowlist (nil = none; `hasPrevious`
    /// distinguishes no-previous-given).
    /// `checkerPresent` false fails closed before
    /// any per-file judgement. `entryCount` is how
    /// many allowlist lines name this file.
    static func verdict(
        actual: Int?,
        ceiling: Int?,
        previousCeiling: Int?,
        hasPrevious: Bool,
        checkerPresent: Bool = true,
        entryCount: Int = 1
    ) -> Verdict {
        guard checkerPresent else {
            return .checkerMissingFailClosed
        }
        if entryCount > 1 { return .duplicateEntry }
        // Re-baseline checks first: they fail even
        // when actual matches the raised ceiling.
        if hasPrevious, let ceiling {
            guard let previousCeiling else {
                return .newEntryForbidden
            }
            if ceiling > previousCeiling {
                return .increaseForbidden
            }
        }
        guard let ceiling else {
            return actual == nil ? .clean : .unlisted
        }
        guard let actual, actual > 0 else {
            return .staleRemoveEntry
        }
        if actual > ceiling { return .overCeiling }
        if actual < ceiling {
            return .slackMustLower(to: actual)
        }
        return .exact
    }

    /// Only exact and clean pass CI; every other
    /// verdict is a required edit, not a warning.
    static func passes(_ verdict: Verdict) -> Bool {
        verdict == .exact || verdict == .clean
    }
}
