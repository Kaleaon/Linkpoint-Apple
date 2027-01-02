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
/// `declutter-contracts.v1.json` contract (mirrored from
/// `Kaleaon/linkpoint-design/docs/declutter-contracts.v1.json`) and Apple's
/// `SidePaneOptInPolicy`, `MoreHubSectionCollapsePolicy`,
/// `SettingsHubSectionCollapsePolicy`, and `ReflowOverflowPolicy`.
final class DeclutterContractsParityTests: XCTestCase {
    private struct DeclutterContract: Decodable {
        struct SplitPane: Decodable {
            let defaultVisible: Bool
            let optInToggleControl: Bool
            let preserveKeyboardShortcutsWhenOpen: [String]
        }

        struct MoreHub: Decodable {
            let defaultExpandedCategories: [String]
            let defaultCollapsedCategories: [String]
            let allCategoriesToggleable: Bool
        }

        struct SettingsPanels: Decodable {
            let nonCollapsiblePanelIds: [String]
            let defaultExpandedPanelIds: [String]
            let defaultCollapsedOtherPanels: Bool
            let singleRowCategoryPills: Bool
            let autoExpandOnCategoryFilter: Bool
            let autoExpandOnSearchQuery: Bool
            let manualToggleOverridesFilterAutoExpand: Bool
        }

        struct ChatChrome: Decodable {
            let visibleTopBarControls: [String]
            let overflowMenuActions: [String]
            let assistStripCollapsedWhenIdle: Bool
            let assistStripShowTriggers: [String]
        }

        struct AppearanceEditors: Decodable {
            let bodyShapePrimaryHeaderActions: [String]
            let bodyShapeOverflowActions: [String]
            let outfitsInspectorPrimaryActions: [String]
            let outfitsInspectorOverflowActions: [String]
        }

        let schemaVersion: Int
        let id: String
        let description: String
        let sourceCommit: String
        let contentHash: String
        let sourceContentHash: String
        let splitPane: SplitPane
        let moreHub: MoreHub
        let settingsPanels: SettingsPanels
        let chatChrome: ChatChrome
        let appearanceEditors: AppearanceEditors
    }

    private static let categoryToSection: [String: MoreSection] = [
        "World and Assets": .worldAndAssets,
        "Social and Grid": .socialAndGrid,
        "System and Account": .systemAndAccount,
    ]

    private static let provenanceKeys: Set<String> = [
        "sourceCommit",
        "contentHash",
        "sourceContentHash",
    ]

    private func loadBundledContractData() throws -> Data {
        #if SWIFT_PACKAGE
            let bundle = Bundle.module
        #else
            let bundle = Bundle(for: Self.self)
        #endif
        if let url = bundle.url(
            forResource: "declutter-contracts.v1",
            withExtension: "json",
            subdirectory: "Resources"
        ) ?? bundle.url(
            forResource: "declutter-contracts.v1",
            withExtension: "json"
        ) {
            return try Data(contentsOf: url)
        }
        let fallbackURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Resources")
            .appendingPathComponent("declutter-contracts.v1.json")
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
            domain: "DeclutterContractsParityTests",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Unsupported JSON value type: \(type(of: value))"]
        )
    }

    #if canImport(CryptoKit)
        private func computeCanonicalContentHash(from data: Data) throws -> String {
            guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw NSError(
                    domain: "DeclutterContractsParityTests",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "Declutter contract root must be a JSON object"]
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

    func testContractMetadataAndProvenanceHashesAreValid() throws {
        let data = try loadBundledContractData()
        let contract = try JSONDecoder().decode(DeclutterContract.self, from: data)

        XCTAssertEqual(contract.schemaVersion, 1)
        XCTAssertEqual(contract.id, "linkpoint-declutter-contracts-v1")
        XCTAssertFalse(contract.description.isEmpty)
        XCTAssertTrue(
            isHexString(contract.sourceCommit, length: 40),
            "sourceCommit must be a 40-char lowercase hex SHA, got '\(contract.sourceCommit)'"
        )
        XCTAssertTrue(
            contract.contentHash.hasPrefix("sha256:")
                && isHexString(String(contract.contentHash.dropFirst(7)), length: 64),
            "contentHash must match sha256:<64-hex>, got '\(contract.contentHash)'"
        )
        XCTAssertEqual(contract.sourceContentHash, contract.contentHash)

        #if canImport(CryptoKit)
            let computed = try computeCanonicalContentHash(from: data)
            XCTAssertEqual(
                contract.contentHash,
                computed,
                "Bundled declutter-contracts.v1.json contentHash drifts from canonical payload SHA-256"
            )
        #endif
    }

    func testSidePaneOptInPolicyMatchesSplitPaneContract() throws {
        let data = try loadBundledContractData()
        let contract = try JSONDecoder().decode(DeclutterContract.self, from: data)
        let splitPane = contract.splitPane

        XCTAssertEqual(SidePaneOptInPolicy.defaultVisible, splitPane.defaultVisible)
        XCTAssertEqual(SidePaneOptInPolicy.railShown(isRegularWidth: true), splitPane.optInToggleControl)
        XCTAssertFalse(SidePaneOptInPolicy.railShown(isRegularWidth: false))
        XCTAssertFalse(
            SidePaneOptInPolicy.paneShown(
                visible: SidePaneOptInPolicy.defaultVisible,
                isRegularWidth: true
            )
        )
        XCTAssertFalse(
            SidePaneOptInPolicy.paneCyclingAllowed(
                visible: SidePaneOptInPolicy.defaultVisible,
                isRegularWidth: true
            )
        )
        let toggledVisible = SidePaneOptInPolicy.toggled(SidePaneOptInPolicy.defaultVisible)
        XCTAssertTrue(SidePaneOptInPolicy.paneShown(visible: toggledVisible, isRegularWidth: true))
        XCTAssertTrue(SidePaneOptInPolicy.paneCyclingAllowed(visible: toggledVisible, isRegularWidth: true))
        XCTAssertTrue(splitPane.preserveKeyboardShortcutsWhenOpen.contains("Cmd+K"))
        XCTAssertTrue(splitPane.preserveKeyboardShortcutsWhenOpen.contains("Ctrl+K"))
        XCTAssertTrue(splitPane.preserveKeyboardShortcutsWhenOpen.contains("Ctrl+Shift+K"))
    }

    func testMoreHubSectionCollapsePolicyMatchesMoreHubContract() throws {
        let data = try loadBundledContractData()
        let contract = try JSONDecoder().decode(DeclutterContract.self, from: data)
        let moreHub = contract.moreHub

        let defaultCollapsed = MoreHubSectionCollapsePolicy.defaultCollapsedSections
        for category in moreHub.defaultExpandedCategories {
            let section = try XCTUnwrap(
                Self.categoryToSection[category],
                "Unmapped canonical moreHub expanded category: \(category)"
            )
            XCTAssertTrue(
                MoreHubSectionCollapsePolicy.isExpanded(
                    section,
                    collapsedSections: defaultCollapsed,
                    isSearching: false
                ),
                "Expected \(section) (\(category)) to default expanded per declutter-contracts.v1.json"
            )
            if moreHub.allCategoriesToggleable {
                let afterToggle = MoreHubSectionCollapsePolicy.toggled(section, in: defaultCollapsed)
                XCTAssertFalse(
                    MoreHubSectionCollapsePolicy.isExpanded(
                        section,
                        collapsedSections: afterToggle,
                        isSearching: false
                    )
                )
            }
        }

        for category in moreHub.defaultCollapsedCategories {
            let section = try XCTUnwrap(
                Self.categoryToSection[category],
                "Unmapped canonical moreHub collapsed category: \(category)"
            )
            XCTAssertFalse(
                MoreHubSectionCollapsePolicy.isExpanded(
                    section,
                    collapsedSections: defaultCollapsed,
                    isSearching: false
                ),
                "Expected \(section) (\(category)) to default collapsed per declutter-contracts.v1.json"
            )
            if moreHub.allCategoriesToggleable {
                let afterToggle = MoreHubSectionCollapsePolicy.toggled(section, in: defaultCollapsed)
                XCTAssertTrue(
                    MoreHubSectionCollapsePolicy.isExpanded(
                        section,
                        collapsedSections: afterToggle,
                        isSearching: false
                    )
                )
            }
        }
    }

    func testSettingsHubSectionCollapsePolicyMatchesSettingsPanelsContract() throws {
        let data = try loadBundledContractData()
        let contract = try JSONDecoder().decode(DeclutterContract.self, from: data)
        let settings = contract.settingsPanels

        XCTAssertTrue(settings.defaultExpandedPanelIds.contains("appearance"))
        XCTAssertTrue(
            SettingsHubSectionCollapsePolicy.isExpanded(
                SettingsHubSectionCollapsePolicy.defaultExpandedSectionId,
                collapsedSectionIds: SettingsHubSectionCollapsePolicy.defaultCollapsedSectionIds,
                isSearching: false
            )
        )
        XCTAssertFalse(SettingsHubSectionCollapsePolicy.defaultCollapsedSectionIds.isEmpty)

        for collapsedId in SettingsHubSectionCollapsePolicy.defaultCollapsedSectionIds {
            XCTAssertEqual(
                SettingsHubSectionCollapsePolicy.isExpanded(
                    collapsedId,
                    collapsedSectionIds: SettingsHubSectionCollapsePolicy.defaultCollapsedSectionIds,
                    isSearching: false
                ),
                !settings.defaultCollapsedOtherPanels
            )
            XCTAssertEqual(
                SettingsHubSectionCollapsePolicy.isExpanded(
                    collapsedId,
                    collapsedSectionIds: SettingsHubSectionCollapsePolicy.defaultCollapsedSectionIds,
                    isSearching: true
                ),
                settings.autoExpandOnSearchQuery
            )
        }
    }

    func testReflowOverflowPolicyAlignsWithOverflowContracts() throws {
        let data = try loadBundledContractData()
        let contract = try JSONDecoder().decode(DeclutterContract.self, from: data)

        XCTAssertTrue(
            ReflowOverflowPolicy.shouldCollapseHeaderActions(
                availableWidth: ReflowOverflowPolicy.collapseWidthThreshold - 1,
                textScale: 1.0
            )
        )
        XCTAssertFalse(
            ReflowOverflowPolicy.shouldCollapseHeaderActions(
                availableWidth: ReflowOverflowPolicy.collapseWidthThreshold,
                textScale: 1.0
            )
        )
        XCTAssertTrue(
            ReflowOverflowPolicy.shouldCollapseHeaderActions(
                availableWidth: ReflowOverflowPolicy.collapseWidthThreshold + 200,
                textScale: ReflowOverflowPolicy.collapseTextScaleThreshold + 0.1
            )
        )

        let chatActions: [ReflowOverflowAction] =
            contract.chatChrome.visibleTopBarControls
                .filter { $0 != "overflowMenu" }
                .map { ReflowOverflowAction(identifier: $0, titleKey: $0, placement: .primary) }
            + contract.chatChrome.overflowMenuActions
                .map { ReflowOverflowAction(identifier: $0, titleKey: $0, placement: .secondary) }

        let collapsedPartition = ReflowOverflowPolicy.partition(chatActions, collapsed: true)
        XCTAssertEqual(
            collapsedPartition.overflow.map(\.identifier),
            contract.chatChrome.overflowMenuActions
        )
        XCTAssertTrue(collapsedPartition.showsOverflowTrigger)
        XCTAssertTrue(
            Set(collapsedPartition.inline.map(\.identifier))
                .isDisjoint(with: Set(collapsedPartition.overflow.map(\.identifier)))
        )

        let bodyShapePrimary = Set(contract.appearanceEditors.bodyShapePrimaryHeaderActions)
        let bodyShapeOverflow = Set(contract.appearanceEditors.bodyShapeOverflowActions)
        XCTAssertTrue(bodyShapePrimary.isDisjoint(with: bodyShapeOverflow))
    }
}
