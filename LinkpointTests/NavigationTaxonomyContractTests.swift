import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Contract tests verifying parity between the bundled `navigation-taxonomy.v1.json`
/// contract (mirrored from `linkpoint-design/docs/navigation-taxonomy.v1.json`) and
/// Apple's `DesignPackTab`, `AppContentDispatcher`, `MoreSection`, and `MoreScreen`.
final class NavigationTaxonomyContractTests: XCTestCase {
    private struct TaxonomyContract: Decodable {
        struct MoreHubDestination: Decodable {
            let id: String
            let label: String
            let category: String
            let platforms: [String]
        }

        let version: Int
        let wideRailIds: [String]
        let compactTabIds: [String]
        let moreCategories: [String]
        let moreHubDestinations: [MoreHubDestination]
    }

    private static let primaryIdToTab: [String: DesignPackTab] = [
        "Chat": .chat,
        "Friends": .people,
        "Radar": .radar,
        "Map": .map,
        "3D View": .world,
        "Inventory": .inventory,
        "Outfits": .outfits,
        "Objects": .objects,
        "Parcel": .parcel,
        "Transactions": .transactions,
        "Mute List": .muteList,
        "More": .more,
    ]

    private static let categoryToSection: [String: MoreSection] = [
        "World and Assets": .worldAndAssets,
        "Social and Grid": .socialAndGrid,
        "System and Account": .systemAndAccount,
    ]

    private static let taxonomyIdToMoreScreen: [String: MoreScreen] = [
        "Inventory": .inventory,
        "Outfits": .outfits,
        "Objects": .objects,
        "Parcel": .parcel,
        "Groups": .groups,
        "Mute List": .blocked,
        "Search": .gridSearch,
        "Settings": .settings,
        "Diagnostics": .diagnostics,
        "GESTURES": .gestures,
        "ASSET_UPLOAD": .assetUpload,
        "CONTROLS": .controls,
        "SOUND": .sound,
        "CALENDAR": .calendar,
        "DEVELOPER_SETTINGS": .developerSettings,
    ]

    private func loadBundledTaxonomyData() throws -> Data {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: Self.self)
        #endif
        if let url = bundle.url(
            forResource: "navigation-taxonomy.v1",
            withExtension: "json",
            subdirectory: "Resources"
        ) ?? bundle.url(
            forResource: "navigation-taxonomy.v1",
            withExtension: "json"
        ) {
            return try Data(contentsOf: url)
        }
        let fallbackURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("navigation-taxonomy.v1.json")
        return try Data(contentsOf: fallbackURL)
    }

    private func validateParity(_ contract: TaxonomyContract) -> [String] {
        var violations: [String] = []

        var mappedWideRail: [DesignPackTab] = []
        for id in contract.wideRailIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedWideRail.append(tab)
            } else {
                violations.append("Unmapped wideRailIds entry: '\(id)'")
            }
        }
        if mappedWideRail != DesignPackTab.allCases {
            violations.append(
                "wideRailIds parity mismatch: expected \(mappedWideRail), actual \(DesignPackTab.allCases)"
            )
        }

        var mappedCompactTabs: [DesignPackTab] = []
        for id in contract.compactTabIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedCompactTabs.append(tab)
            } else {
                violations.append("Unmapped compactTabIds entry: '\(id)'")
            }
        }
        if mappedCompactTabs != DesignPackTab.compactTabs {
            violations.append(
                "compactTabIds parity mismatch: expected \(mappedCompactTabs), actual \(DesignPackTab.compactTabs)"
            )
        }

        var mappedSections: [MoreSection] = []
        for category in contract.moreCategories {
            if let section = Self.categoryToSection[category] {
                mappedSections.append(section)
            } else {
                violations.append("Unmapped canonical category: '\(category)'")
            }
        }
        if mappedSections != MoreSection.allCases {
            violations.append(
                "MoreSection order mismatch: expected \(mappedSections), actual \(MoreSection.allCases)"
            )
        }

        for entry in contract.moreHubDestinations {
            let isApple = entry.platforms.contains("apple")
            if !isApple {
                if Self.taxonomyIdToMoreScreen[entry.id] != nil {
                    violations.append("Non-Apple taxonomy entry '\(entry.id)' must not be mapped to MoreScreen")
                }
                continue
            }

            guard let expectedSection = Self.categoryToSection[entry.category] else {
                violations.append("Apple destination '\(entry.id)' references unknown category '\(entry.category)'")
                continue
            }

            guard let screen = Self.taxonomyIdToMoreScreen[entry.id] else {
                violations.append("Apple destination '\(entry.id)' is unmapped in taxonomyIdToMoreScreen")
                continue
            }

            if screen.canonicalSection != expectedSection {
                violations.append(
                    "Destination '\(entry.id)' (\(screen.rawValue)) canonicalSection=\(screen.canonicalSection), expected \(expectedSection)"
                )
            }
            if !screen.isQuickTile && screen != .developerSettings && screen.section != expectedSection {
                violations.append(
                    "Destination '\(entry.id)' (\(screen.rawValue)) section=\(String(describing: screen.section)), expected \(expectedSection)"
                )
            }
        }

        return violations
    }

    func testBundledTaxonomyMatchesDesignPackTabsAndMoreHub() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)
        XCTAssertEqual(contract.version, 1)

        let violations = validateParity(contract)
        XCTAssertTrue(
            violations.isEmpty,
            "Navigation taxonomy contract violations:\n\(violations.joined(separator: "\n"))"
        )

        XCTAssertEqual(
            MoreSection.allCases.map(\.title),
            contract.moreCategories
        )

        let englishLocale = Locale(identifier: "en")
        XCTAssertEqual(
            MoreSection.allCases.map { $0.localizedTitle(in: englishLocale) },
            contract.moreCategories
        )
        for tab in DesignPackTab.allCases {
            XCTAssertEqual(tab.localizedLabel(in: englishLocale), tab.label)
        }
    }

    func testWideRailOnlyTabsProjectToMoreInCompactDockAndRouteDistinctly() {
        let wideOnly: [DesignPackTab] = [
            .inventory, .outfits, .objects, .parcel, .transactions, .muteList,
        ]
        for tab in wideOnly {
            XCTAssertFalse(tab.isCompactPrimary)
            XCTAssertEqual(tab.compactSelection, .more)
        }
        for tab in DesignPackTab.compactTabs {
            XCTAssertTrue(tab.isCompactPrimary)
            XCTAssertEqual(tab.compactSelection, tab)
        }
        let kinds = DesignPackTab.allCases.map { AppContentDispatcher.screenKind(for: $0) }
        XCTAssertEqual(Set(kinds).count, 12)
    }

    func testDesignOnlyLoginEntryIsExcludedFromAppleMoreHub() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)
        let loginEntry = contract.moreHubDestinations.first { $0.id == "Login" }
        XCTAssertNotNil(loginEntry)
        XCTAssertEqual(loginEntry?.platforms, ["design"])
        XCTAssertNil(Self.taxonomyIdToMoreScreen["Login"])
        XCTAssertFalse(MoreScreen.allCases.contains { $0.rawValue.lowercased() == "login" })
    }

    func testValidatorDetectsDriftedCategoriesAndCompactTabs() throws {
        let data = try loadBundledTaxonomyData()
        let baseline = try JSONDecoder().decode(TaxonomyContract.self, from: data)

        let driftedCategories = TaxonomyContract(
            version: baseline.version,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds,
            moreCategories: ["Avatar & Creation", "Social and Grid", "System and Account"],
            moreHubDestinations: baseline.moreHubDestinations
        )
        XCTAssertTrue(validateParity(driftedCategories).contains { $0.contains("Avatar & Creation") })

        let driftedCompact = TaxonomyContract(
            version: baseline.version,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds.map { $0 == "Radar" ? "Inventory" : $0 },
            moreCategories: baseline.moreCategories,
            moreHubDestinations: baseline.moreHubDestinations
        )
        XCTAssertTrue(validateParity(driftedCompact).contains { $0.contains("compactTabIds parity mismatch") })
    }
}
