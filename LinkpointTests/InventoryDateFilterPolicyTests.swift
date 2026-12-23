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

    // Session 1837: filter-state wiring + persisted stamp.

    func testDateFilterCountsAndResetsAsOneRule() {
        var state = InventoryFilterState()
        XCTAssertFalse(state.hasActiveItemFilter)
        XCTAssertEqual(state.activeFilterCount, 0)
        state.dateFilter = InventoryDateFilter(sinceLogoff: true)
        XCTAssertTrue(state.hasActiveItemFilter)
        XCTAssertEqual(state.activeFilterCount, 1)
        let reset = state.resettingItemFilters()
        XCTAssertFalse(reset.dateFilter.isActive)
        XCTAssertEqual(reset.activeFilterCount, 0)
    }

    func testMatchesFiltersAppliesDateRuleWithAnchors() {
        let root = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let folder = InventoryFolderInfo(
            id: root, parentId: root, name: "My Inventory",
            typeDefault: 8, version: 1
        )
        let item = InventoryItemInfo(
            id: UUID(), parentId: root, name: "new", assetType: 6,
            description: "", assetId: nil,
            baseMask: InventoryPermissions.permAll,
            ownerMask: InventoryPermissions.permAll,
            creationDate: Int32(now - 10)
        )
        let snapshot = InventorySnapshot(
            rootId: root, folders: [root: folder],
            items: [root: [item]], loaded: [root]
        )
        var filter = InventoryFilterState()
        filter.dateFilter = InventoryDateFilter(sinceLogoff: true)
        XCTAssertTrue(InventoryTabsPolicy.matchesFilters(
            state: snapshot, item: item, query: "", filter: filter,
            nowEpochSec: now, lastLogoffEpochSec: now - 100,
            loginEpochSec: now - 5
        ))
        XCTAssertFalse(InventoryTabsPolicy.matchesFilters(
            state: snapshot, item: item, query: "", filter: filter,
            nowEpochSec: now, lastLogoffEpochSec: now - 5,
            loginEpochSec: nil
        ))
        // No anchor threaded: matches nothing, never everything.
        XCTAssertFalse(InventoryTabsPolicy.matchesFilters(
            state: snapshot, item: item, query: "", filter: filter,
            nowEpochSec: now
        ))
    }

    func testLastLogoffStoreRoundTripPerAccount() {
        let suite = "linkpoint.test.lastLogoff.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(InventoryLastLogoffStore.load(
            gridKey: "agni", name: "Tester", defaults: defaults
        ))
        XCTAssertFalse(InventoryLastLogoffStore.save(
            0, gridKey: "agni", name: "Tester", defaults: defaults
        ))
        XCTAssertTrue(InventoryLastLogoffStore.save(
            now - 100, gridKey: "agni", name: "Tester",
            defaults: defaults
        ))
        XCTAssertEqual(InventoryLastLogoffStore.load(
            gridKey: "agni", name: "Tester", defaults: defaults
        ),
        now - 100)
        XCTAssertNil(InventoryLastLogoffStore.load(
            gridKey: "agni", name: "Other", defaults: defaults
        ))
    }

    func testAgeComponentsDaysFirstAndSanitised() {
        var filter = InventoryDateFilter()
        XCTAssertTrue(filter.ageComponents.isEmpty)
        filter.hoursAgo = 2
        filter.daysAgo = 3
        XCTAssertEqual(filter.ageComponents.map(\.value), [3, 2])
        XCTAssertEqual(filter.ageComponents.map(\.isDays), [true, false])
        filter.hoursAgo = -5
        XCTAssertEqual(filter.ageComponents.map(\.value), [3])
    }
}
