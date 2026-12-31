#if canImport(CryptoKit)
    import CryptoKit
#endif
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Contract tests verifying parity and provenance between the bundled
/// `navigation-taxonomy.v1.json` contract (mirrored from
/// `linkpoint-design/docs/navigation-taxonomy.v1.json`) and Apple's
/// `DesignPackTab`, `PrimaryNavDestination`, `AppContentDispatcher`,
/// `MoreSection`, `MoreScreen`, and English `Localizable.xcstrings` entries.
final class NavigationTaxonomyContractTests: XCTestCase {
    private struct TaxonomyContract: Decodable {
        struct CompactPivotSection: Decodable, Equatable {
            let id: String
            let screen: String
        }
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
        let id: String
        let description: String
        let sourceCommit: String
        let contentHash: String
        let sourceContentHash: String
        let wideRailIds: [String]
        let compactTabIds: [String]
        let compactPivotSections: [CompactPivotSection]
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
        "EXPERIENCES": .experiences,
        "CALENDAR": .calendar,
        "DEVELOPER_SETTINGS": .developerSettings,
    ]

    /// Apple destinations shipped as dedicated sheets/views (`MuteAndBlacklistView.swift`,
    /// `McpControlCenterView.swift`, `HelpAndAboutView.swift`, `AbuseReportSheetView.swift`)
    /// rather than separate `MoreScreen` enum cases.
    private static let appleStandaloneSheetDestinations: Set<String> = [
        "ASSET_BLACKLIST",
        "MCP_AGENT",
        "HELP_GRID_STATUS",
        "REPORT_ABUSE",
    ]

    private static let provenanceKeys: Set<String> = [
        "sourceCommit",
        "contentHash",
        "sourceContentHash",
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

    private func escapeJsonString(_ raw: String) -> String {
        var result = "\""
        for scalar in raw.unicodeScalars {
            switch scalar.value {
            case 0x22: result += "\\\""
            case 0x5C: result += "\\\\"
            case 0x08: result += "\\b"
            case 0x0C: result += "\\f"
            case 0x0A: result += "\\n"
            case 0x0D: result += "\\r"
            case 0x09: result += "\\t"
            case 0x00 ..< 0x20:
                result += String(format: "\\u%04x", scalar.value)
            default:
                result.unicodeScalars.append(scalar)
            }
        }
        result += "\""
        return result
    }

    private func canonicalizeJson(_ value: Any) throws -> String {
        if value is NSNull {
            return "null"
        }
        if let stringValue = value as? String {
            return escapeJsonString(stringValue)
        }
        if let numberValue = value as? NSNumber {
            if CFGetTypeID(numberValue) == CFBooleanGetTypeID() {
                return numberValue.boolValue ? "true" : "false"
            }
            let doubleValue = numberValue.doubleValue
            if doubleValue == 0 {
                return "0"
            }
            if floor(doubleValue) == doubleValue {
                return "\(numberValue.int64Value)"
            }
            return numberValue.stringValue
        }
        if let arrayValue = value as? [Any] {
            let items = try arrayValue.map { try canonicalizeJson($0) }
            return "[" + items.joined(separator: ",") + "]"
        }
        if let dictValue = value as? [String: Any] {
            let sortedKeys = dictValue.keys.sorted()
            let pairs = try sortedKeys.map { key -> String in
                let encodedKey = escapeJsonString(key)
                let encodedValue = try canonicalizeJson(dictValue[key] ?? NSNull())
                return "\(encodedKey):\(encodedValue)"
            }
            return "{" + pairs.joined(separator: ",") + "}"
        }
        throw NSError(
            domain: "NavigationTaxonomyContractTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unsupported JSON value type: \(type(of: value))"]
        )
    }

    #if canImport(CryptoKit)
        private func computeCanonicalContentHash(from data: Data) throws -> String {
            guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(
                    domain: "NavigationTaxonomyContractTests",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Taxonomy root must be a JSON object"]
                )
            }
            for key in Self.provenanceKeys {
                root.removeValue(forKey: key)
            }
            let canonical = try canonicalizeJson(root)
            let digest = SHA256.hash(data: Data(canonical.utf8))
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            return "sha256:\(hex)"
        }
    #endif

    private func isHexString(_ value: String, length: Int) -> Bool {
        guard value.count == length else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x61 && scalar.value <= 0x66)
        }
    }

    private func validateParity(_ contract: TaxonomyContract) -> [String] {
        var violations: [String] = []
        let englishLocale = Locale(identifier: "en")

        var mappedWideTabs: [DesignPackTab] = []
        var mappedWideNav: [PrimaryNavDestination] = []
        for id in contract.wideRailIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedWideTabs.append(tab)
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
                violations.append("Unmapped wideRailIds DesignPackTab entry: '\(id)'")
            }
            if let nav = Self.primaryIdToNavDestination[id] {
                mappedWideNav.append(nav)
            } else {
                violations.append("Unmapped wideRailIds PrimaryNavDestination entry: '\(id)'")
            }
        }
        if mappedWideTabs != DesignPackTab.wideRailTabs {
            violations.append(
                "wideRailIds DesignPackTab mismatch: expected \(mappedWideTabs), actual \(DesignPackTab.wideRailTabs)"
            )
        }
        if mappedWideNav != GroupsPrimaryNavigationPolicy.wideRailItems {
            violations.append(
                "wideRailIds PrimaryNavDestination mismatch: expected \(mappedWideNav), "
                    + "actual \(GroupsPrimaryNavigationPolicy.wideRailItems)"
            )
        }

        var mappedCompactTabs: [DesignPackTab] = []
        var mappedCompactNav: [PrimaryNavDestination] = []
        for id in contract.compactTabIds {
            if let tab = Self.primaryIdToTab[id] {
                mappedCompactTabs.append(tab)
                if !DesignPackTab.compactTabs.contains(tab) {
                    violations.append(
                        "compactTabIds entry '\(id)' (\(tab.rawValue)) is missing from DesignPackTab.compactTabs"
                    )
                }
            } else {
                violations.append("Unmapped compactTabIds DesignPackTab entry: '\(id)'")
            }
            if let nav = Self.primaryIdToNavDestination[id] {
                mappedCompactNav.append(nav)
            } else {
                violations.append("Unmapped compactTabIds PrimaryNavDestination entry: '\(id)'")
            }
        }
        let compactIndices = mappedCompactTabs.compactMap { DesignPackTab.compactTabs.firstIndex(of: $0) }
        if compactIndices.count != mappedCompactTabs.count || compactIndices != compactIndices.sorted() {
            violations.append(
                "compactTabIds parity mismatch: expected relative order \(mappedCompactTabs) within \(DesignPackTab.compactTabs)"
            )
        }
        if mappedCompactNav != GroupsPrimaryNavigationPolicy.compactItems {
            violations.append(
                "compactTabIds PrimaryNavDestination mismatch: expected \(mappedCompactNav), "
                    + "actual \(GroupsPrimaryNavigationPolicy.compactItems)"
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
                if Self.taxonomyIdToMoreScreen[entry.id] != nil
                    || Self.appleStandaloneSheetDestinations.contains(entry.id)
                {
                    violations.append("Non-Apple taxonomy entry '\(entry.id)' must not be mapped on Apple")
                }
                continue
            }

            guard let expectedSection = Self.categoryToSection[entry.category] else {
                violations.append("Apple destination '\(entry.id)' references unknown category '\(entry.category)'")
                continue
            }

            if Self.appleStandaloneSheetDestinations.contains(entry.id) {
                continue
            }

            guard let screen = Self.taxonomyIdToMoreScreen[entry.id] else {
                violations.append("Apple destination '\(entry.id)' is unmapped in taxonomyIdToMoreScreen")
                continue
            }

            if screen.canonicalSection != expectedSection {
                violations.append(
                    "Destination '\(entry.id)' (\(screen.rawValue)) canonicalSection=\(screen.canonicalSection), "
                        + "expected \(expectedSection)"
                )
            }
            if !screen.isQuickTile && screen != .developerSettings && screen.section != expectedSection {
                violations.append(
                    "Destination '\(entry.id)' (\(screen.rawValue)) section=\(String(describing: screen.section)), "
                        + "expected \(expectedSection)"
                )
            }
        }

        return violations
    }

    func testBundledTaxonomyMatchesDesignPackTabsPrimaryNavAndMoreHub() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)
        XCTAssertEqual(contract.schemaVersion, 1)
        XCTAssertEqual(contract.id, "linkpoint-navigation-taxonomy-v1")
        XCTAssertFalse(contract.description.isEmpty)

        // Provenance metadata and canonical SHA-256 hash checks.
        XCTAssertTrue(
            isHexString(contract.sourceCommit, length: 40),
            "sourceCommit must be a 40-character lowercase hex Git SHA: '\(contract.sourceCommit)'"
        )
        XCTAssertTrue(
            contract.contentHash.hasPrefix("sha256:")
                && isHexString(String(contract.contentHash.dropFirst(7)), length: 64),
            "contentHash must match 'sha256:<64 hex chars>': '\(contract.contentHash)'"
        )
        XCTAssertEqual(contract.sourceContentHash, contract.contentHash)
        #if canImport(CryptoKit)
            let computedHash = try computeCanonicalContentHash(from: data)
            XCTAssertEqual(contract.contentHash, computedHash)
            XCTAssertEqual(contract.sourceContentHash, computedHash)
        #endif

        let violations = validateParity(contract)
        XCTAssertTrue(
            violations.isEmpty,
            "Navigation taxonomy contract violations:\n\(violations.joined(separator: "\n"))"
        )

        let categoryTitles = contract.moreCategories.map(\.id)
        XCTAssertEqual(MoreSection.allCases.map(\.title), categoryTitles)

        let englishLocale = Locale(identifier: "en")
        XCTAssertEqual(
            MoreSection.allCases.map { $0.localizedTitle(in: englishLocale) },
            categoryTitles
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

    func testPrimaryNavDestinationAndDesignPackTabExposeIdenticalProjections() {
        let designPackWideKeys = DesignPackTab.wideRailTabs.map(\.rawValue)
        let primaryNavWideKeys = GroupsPrimaryNavigationPolicy.wideRailItems.map(\.testTagKey)
        XCTAssertEqual(designPackWideKeys, primaryNavWideKeys)

        let designPackCompactKeys = DesignPackTab.compactTabs.map(\.rawValue)
        let primaryNavCompactKeys = GroupsPrimaryNavigationPolicy.compactItems.map(\.testTagKey)
        XCTAssertEqual(designPackCompactKeys, primaryNavCompactKeys)
        XCTAssertEqual(designPackCompactKeys, ["chat", "people", "map", "world", "more"])
    }

    func testCanonicalMoreSectionsForControlsSoundAndExperiences() {
        XCTAssertEqual(MoreScreen.controls.canonicalSection, .worldAndAssets)
        XCTAssertEqual(MoreScreen.sound.canonicalSection, .worldAndAssets)
        XCTAssertEqual(MoreScreen.experiences.canonicalSection, .socialAndGrid)
    }

    func testPrimaryNavDestinationMatchesCanonicalTaxonomyAndCompactProjection() throws {
        let data = try loadBundledTaxonomyData()
        let contract = try JSONDecoder().decode(TaxonomyContract.self, from: data)

        XCTAssertEqual(PrimaryNavDestination.allCases.count, 13)
        XCTAssertEqual(GroupsPrimaryNavigationPolicy.allItems, PrimaryNavDestination.allCases)
        XCTAssertEqual(
            GroupsPrimaryNavigationPolicy.compactItems,
            [.chat, .friends, .map, .world, .more]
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
        XCTAssertEqual(pinnedGroups.count, 5)
        XCTAssertTrue(pinnedGroups.contains(.groups))
        XCTAssertFalse(pinnedGroups.contains(.map))
        XCTAssertEqual(PrimaryNavDestination.groups.compactSelection(in: pinnedGroups), .groups)
    }

    func testWideRailOnlyTabsProjectToMoreInCompactDockAndRouteDistinctly() {
        let nonCompact: [DesignPackTab] = [
            .radar, .inventory, .outfits, .objects, .parcel, .transactions, .muteList,
        ]
        for tab in nonCompact {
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
            id: baseline.id,
            description: baseline.description,
            sourceCommit: baseline.sourceCommit,
            contentHash: baseline.contentHash,
            sourceContentHash: baseline.sourceContentHash,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds,
            compactPivotSections: baseline.compactPivotSections,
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
            id: baseline.id,
            description: baseline.description,
            sourceCommit: baseline.sourceCommit,
            contentHash: baseline.contentHash,
            sourceContentHash: baseline.sourceContentHash,
            wideRailIds: baseline.wideRailIds,
            compactTabIds: baseline.compactTabIds.map { $0 == "Map" ? "Radar" : $0 },
            compactPivotSections: baseline.compactPivotSections,
            moreCategories: baseline.moreCategories,
            moreHubDestinations: baseline.moreHubDestinations
        )
        XCTAssertTrue(validateParity(driftedCompact).contains { $0.contains("missing from DesignPackTab.compactTabs") })
    }
}
