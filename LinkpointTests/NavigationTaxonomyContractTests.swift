import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Contract tests verifying parity between the bundled `navigation-taxonomy.v1.json`
/// contract (mirrored from `linkpoint-design/docs/navigation-taxonomy.v1.json`) and
/// Apple's `DesignPackTab`, `PrimaryNavDestination`, `AppContentDispatcher`,
/// `MoreSection`, `MoreScreen`, and English `Localizable.xcstrings` entries.
final class NavigationTaxonomyContractTests: XCTestCase {
    private struct TaxonomyContract: Decodable {
        struct MoreCategory: Decodable, Equatable {
            let id: String
            let defaultExpanded: Bool
        }

        struct MoreHubDestination: Decodable, Equatable {
            let id: String
            let label: String
            let category: String
            let platforms: [String]
            let requiresDeveloperMode: Bool
        }

        let schemaVersion: Int
        let wideRailIds: [String]
        let compactTabIds: [String]
        let moreCategories: [MoreCategory]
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

    private static let primaryIdToNavDestination: [String: PrimaryNavDestination] = [
        "Chat": .chat,
        "Friends": .friends,
        "Radar": .radar,
        "Groups": .groups,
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

    /// Apple-implemented taxonomy destinations hosted outside `MoreScreen`
    /// (e.g. HUD drawers, modal sheets, merged tabs, or standalone views).
    private static let appleStandaloneDestinations: Set<String> = [
        "Places",
        "Profile",
        "Notices",
        "Transactions",
        "Cache",
        "Offline Grid",
        "Grid Console",
        "ASSET_BLACKLIST",
        "MCP_AGENT",
        "HELP_GRID_STATUS",
        "REPORT_ABUSE",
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
        let englishLocale = Locale(identifier: "en")

        var mappedWideRail: [DesignPackTab] = []
        for id in contract.wideRailIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedWideRail.append(tab)
                if tab.label != id {
                    violations.append(
                        "DesignPackTab.\(tab.rawValue) label='\(tab.label)' drifts from canonical '\(id)'"
                    )
                }
                let localized = tab.localizedLabel(in: englishLocale)
                if localized != id {
                    violations.append(
                        "Localizable.xcstrings[\(tab.labelKey)] (en)='\(localized)' drifts from canonical '\(id)'"
                    )
                }
            } else {
                violations.append("Unmapped wideRailIds entry: '\(id)'")
            }
        }
        let wideIndices = mappedWideRail.compactMap { DesignPackTab.allCases.firstIndex(of: $0) }
        if wideIndices.count != mappedWideRail.count || wideIndices != wideIndices.sorted() {
            violations.append(
                "wideRailIds order mismatch against DesignPackTab.allCases: expected \(mappedWideRail)"
            )
        }

        var mappedCompactTabs: [DesignPackTab] = []
        for id in contract.compactTabIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedCompactTabs.append(tab)
                if !DesignPackTab.compactTabs.contains(tab) {
                    violations.append(
                        "compactTabIds entry '\(id)' (\(tab.rawValue)) is missing from DesignPackTab.compactTabs"
                    )
                }
            } else {
                violations.append("Unmapped compactTabIds entry: '\(id)'")
            }
        }
        let compactIndices = mappedCompactTabs.compactMap { DesignPackTab.compactTabs.firstIndex(of: $0) }
        if compactIndices.count != mappedCompactTabs.count || compactIndices != compactIndices.sorted() {
            violations.append(
                "compactTabIds parity mismatch: expected relative order \(mappedCompactTabs) within \(DesignPackTab.compactTabs)"
            )
        }

        var mappedSections: [MoreSection] = []
        for category in contract.moreCategories {
            if let section = Self.categoryToSection[category.id] {
                mappedSections.append(section)
            } else {
                violations.append("Unmapped canonical category: '\(category.id)'")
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
                if Self.taxonomyIdToMoreScreen[entry.id] != nil || Self.appleStandaloneDestinations.contains(entry.id) {
                    violations.append("Non-Apple taxonomy entry '\(entry.id)' must not be mapped on Apple")
                }
                continue
            }

            guard let expectedSection = Self.categoryToSection[entry.category] else {
                violations.append("Apple destination '\(entry.id)' references unknown category '\(entry.category)'")
                continue
            }

            if let screen = Self.taxonomyIdToMoreScreen[entry.id] {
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
            } else if !Self.appleStandaloneDestinations.contains(entry.id) {
                violations.append(
                    "Apple destination '\(entry.id)' is unmapped in taxonomyIdToMoreScreen and appleStandaloneDestinations"
                )
            }
        }

        return violations
    }

    func testBundledTaxonomyMatchesDesignPackTabsAndMoreHub() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)
        XCTAssertEqual(contract.schemaVersion, 1)

        let violations = validateParity(contract)
        XCTAssertTrue(
            violations.isEmpty,
            "Navigation taxonomy contract violations:\n\(violations.joined(separator: "\n"))"
        )

        let categoryIds = contract.moreCategories.map(\.id)
        XCTAssertEqual(MoreSection.allCases.map(\.title), categoryIds)

        let englishLocale = Locale(identifier: "en")
        XCTAssertEqual(
            MoreSection.allCases.map { $0.localizedTitle(in: englishLocale) },
            categoryIds
        )

        XCTAssertEqual(DesignPackTab.people.label, "Friends")
        XCTAssertEqual(DesignPackTab.people.localizedLabel(in: englishLocale), "Friends")
        XCTAssertEqual(DesignPackTab.world.label, "3D View")
        XCTAssertEqual(DesignPackTab.world.localizedLabel(in: englishLocale), "3D View")
        XCTAssertEqual(MoreScreen.controls.canonicalSection, .worldAndAssets)
        XCTAssertEqual(MoreScreen.sound.canonicalSection, .worldAndAssets)

        for tab in DesignPackTab.allCases {
            XCTAssertEqual(tab.localizedLabel(in: englishLocale), tab.label)
        }
    }

    func testPrimaryNavDestinationMatchesCanonicalTaxonomyAndCompactProjection() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)

        XCTAssertEqual(PrimaryNavDestination.allCases.count, 13)
        XCTAssertEqual(GroupsPrimaryNavigationPolicy.allItems, PrimaryNavDestination.allCases)
        XCTAssertEqual(
            GroupsPrimaryNavigationPolicy.compactItems,
            [.chat, .friends, .map, .world, .inventory, .more]
        )

        for canonicalId in contract.compactTabIds {
            let dest = try XCTUnwrap(
                Self.primaryIdToNavDestination[canonicalId],
                "Unmapped compactTabIds entry '\(canonicalId)' in PrimaryNavDestination"
            )
            XCTAssertEqual(dest.label, canonicalId)
            XCTAssertTrue(
                GroupsPrimaryNavigationPolicy.compactItems.contains(dest),
                "Canonical compact destination '\(canonicalId)' must appear in compactItems"
            )
        }

        // Verify wide-only destinations project cleanly onto compactItems
        XCTAssertEqual(PrimaryNavDestination.groups.compactSelection(), .more)
        XCTAssertEqual(PrimaryNavDestination.radar.compactSelection(), .friends)
        let pinnedGroups = GroupsPrimaryNavigationPolicy.resolveCompactItems(groupsReplacedSlot: .map)
        XCTAssertEqual(pinnedGroups.count, 6)
        XCTAssertTrue(pinnedGroups.contains(.groups))
        XCTAssertFalse(pinnedGroups.contains(.map))
        XCTAssertEqual(PrimaryNavDestination.groups.compactSelection(in: pinnedGroups), .groups)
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
            schemaVersion: baseline.schemaVersion,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds,
            moreCategories: [
                .init(id: "Avatar & Creation", defaultExpanded: true),
                .init(id: "Social and Grid", defaultExpanded: true),
                .init(id: "System and Account", defaultExpanded: false),
            ],
            moreHubDestinations: baseline.moreHubDestinations
        )
        XCTAssertTrue(validateParity(driftedCategories).contains { $0.contains("Avatar & Creation") })

        let driftedCompact = TaxonomyContract(
            schemaVersion: baseline.schemaVersion,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds.map { $0 == "Map" ? "Inventory" : $0 },
            moreCategories: baseline.moreCategories,
            moreHubDestinations: baseline.moreHubDestinations
        )
        XCTAssertTrue(validateParity(driftedCompact).contains { $0.contains("missing from DesignPackTab.compactTabs") })
    }
}
