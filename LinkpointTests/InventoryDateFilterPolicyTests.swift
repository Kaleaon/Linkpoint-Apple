// Mirror cycle 972 — inventory creation-date / Since Logoff filter
// tests. Android origin: e5500925 InventoryActionLogicTest date
// cases, translated to iOS, plus the no-anchor defect fix.
// UNVERIFIED-ON-APPLE: no Xcode/swift on the Linux VM.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class InventoryDateFilterPolicyTests: XCTestCase {
    private let now: Int64 = 1_800_000_000

    func testInactiveMatchesEverything() {
        let filter = InventoryDateFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertTrue(filter.matches(creationDateSec: 0, nowEpochSec: now,
                                     lastLogoffEpochSec: nil,
                                     loginEpochSec: nil))
    }

    func testNewerThanAgeWindow() {
        let filter = InventoryDateFilter(hoursAgo: 2)
        XCTAssertTrue(filter.isActive)
        XCTAssertEqual(filter.totalAgeSeconds, 7_200)
        XCTAssertTrue(filter.matches(
            creationDateSec: Int32(now - 7_200), nowEpochSec: now,
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
        XCTAssertFalse(filter.matches(
            creationDateSec: Int32(now - 7_201), nowEpochSec: now,
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
    }

    func testOlderThanDaysWindowAndNegativeSanitised() {
        let filter = InventoryDateFilter(direction: .olderThan,
                                         hoursAgo: -5, daysAgo: 1)
        XCTAssertEqual(filter.sanitizedHoursAgo, 0)
        XCTAssertEqual(filter.totalAgeSeconds, 86_400)
        XCTAssertTrue(filter.matches(
            creationDateSec: Int32(now - 86_400), nowEpochSec: now,
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
        XCTAssertFalse(filter.matches(
            creationDateSec: Int32(now - 86_399), nowEpochSec: now,
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
    }

    func testSinceLogoffAnchorPreferenceAndWinOverAge() {
        let filter = InventoryDateFilter(sinceLogoff: true, daysAgo: 30)
        XCTAssertEqual(
            InventoryDateFilter.sinceLogoffAnchor(
                lastLogoffEpochSec: now - 100, loginEpochSec: now - 50
            ),
            now - 100
        )
        XCTAssertEqual(
            InventoryDateFilter.sinceLogoffAnchor(
                lastLogoffEpochSec: nil, loginEpochSec: now - 50
            ),
            now - 50
        )
        XCTAssertTrue(filter.matches(
            creationDateSec: Int32(now - 100), nowEpochSec: now,
            lastLogoffEpochSec: now - 100, loginEpochSec: now - 50
        ))
        XCTAssertFalse(filter.matches(
            creationDateSec: Int32(now - 101), nowEpochSec: now,
            lastLogoffEpochSec: now - 100, loginEpochSec: now - 50
        ))
    }

    func testSinceLogoffWithoutAnchorMatchesNothing() {
        let filter = InventoryDateFilter(sinceLogoff: true)
        XCTAssertNil(InventoryDateFilter.sinceLogoffAnchor(
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
        XCTAssertFalse(filter.matches(
            creationDateSec: Int32(now), nowEpochSec: now,
            lastLogoffEpochSec: nil, loginEpochSec: nil
        ))
    }

    func testParseAgeInputClamps() {
        XCTAssertEqual(InventoryDateFilter.parseAgeInput(" 12 "), 12)
        XCTAssertEqual(InventoryDateFilter.parseAgeInput("-3"), 0)
        XCTAssertEqual(InventoryDateFilter.parseAgeInput("100000"), 99_999)
        XCTAssertEqual(InventoryDateFilter.parseAgeInput("abc"), 0)
        XCTAssertEqual(InventoryDateFilter.parseAgeInput(""), 0)
    }
}
