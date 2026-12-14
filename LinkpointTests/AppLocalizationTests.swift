import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Pure-Swift verification of `Linkpoint/Localizable.xcstrings`,
/// `AppLocalization` placeholder substitution, plural category
/// rules, System default row formatting, and migrated view
/// guardrails. Runs under both `swift test` (LinkpointCore) and
/// Xcode simulator `xcodebuild test`.
final class AppLocalizationTests: XCTestCase {
    // MARK: - Catalog loading

    private func repoRootURL(filePath: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent() // LinkpointTests
            .deletingLastPathComponent() // repo root
    }

    private func loadCatalog() throws -> [String: Any] {
        let catalogURL = repoRootURL()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: catalogURL)
        let json = try JSONSerialization.jsonObject(with: data)
        guard let root = json as? [String: Any] else {
            XCTFail("Localizable.xcstrings root is not a JSON object")
            return [:]
        }
        return root
    }

    /// Extracts all `{token}` placeholder names from `text` and
    /// verifies every `{` and `}` is balanced with no nesting.
    private func extractBalancedPlaceholders(
        from text: String,
        context: String
    ) -> Set<String> {
        var tokens: Set<String> = []
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            if ch == "{" {
                let start = text.index(after: index)
                guard let close = text[start...].firstIndex(of: "}") else {
                    XCTFail("Unclosed '{' in \(context): \(text)")
                    return tokens
                }
                let inner = String(text[start ..< close])
                XCTAssertFalse(
                    inner.isEmpty,
                    "Empty placeholder '{}' in \(context): \(text)"
                )
                XCTAssertFalse(
                    inner.contains("{"),
                    "Nested '{' inside placeholder in \(context): \(text)"
                )
                tokens.insert(inner)
                index = text.index(after: close)
            } else if ch == "}" {
                XCTFail("Unmatched '}' in \(context): \(text)")
                index = text.index(after: index)
            } else {
                index = text.index(after: index)
            }
        }
        return tokens
    }

    /// Returns all non-empty string values for a localization entry
    /// (either `stringUnit.value` or plural variation `stringUnit.value`s).
    private func localizedStrings(
        in localization: [String: Any],
        locale: String,
        key: String
    ) -> [String] {
        if let unit = localization["stringUnit"] as? [String: Any],
           let value = unit["value"] as? String {
            return [value]
        }
        if let variations = localization["variations"] as? [String: Any],
           let plural = variations["plural"] as? [String: Any] {
            var values: [String] = []
            XCTAssertNotNil(
                plural["other"],
                "Plural entry \(key) [\(locale)] missing 'other' variant"
            )
            if locale == "en" || locale == "fr" {
                XCTAssertNotNil(
                    plural["one"],
                    "Plural entry \(key) [\(locale)] missing 'one' variant"
                )
            }
            for (_, variantObj) in plural {
                if let variant = variantObj as? [String: Any],
                   let unit = variant["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String {
                    values.append(value)
                }
            }
            return values
        }
        return []
    }

    // MARK: - Catalog structure & en/fr/ja parity

    func testCatalogJsonStructureAndCoreEnFrJaParity() throws {
        let root = try loadCatalog()
        XCTAssertEqual(root["sourceLanguage"] as? String, "en")
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Localizable.xcstrings missing 'strings' dictionary")
            return
        }
        XCTAssertGreaterThanOrEqual(strings.count, 350)

        // Every dotted key (U-63 core catalog + migrated core-surface keys)
        // must have 100% en, fr, and ja parity with non-empty values.
        let dottedKeys = strings.keys.filter { $0.contains(".") }.sorted()
        XCTAssertGreaterThanOrEqual(dottedKeys.count, 350)

        for key in dottedKeys {
            guard let entry = strings[key],
                  let localizations = entry["localizations"] as? [String: [String: Any]] else {
                XCTFail("Key '\(key)' missing localizations dictionary")
                continue
            }
            for lang in AppLocalization.supportedLocales {
                guard let loc = localizations[lang] else {
                    XCTFail("Key '\(key)' missing '\(lang)' localization")
                    continue
                }
                let values = localizedStrings(in: loc, locale: lang, key: key)
                XCTAssertFalse(values.isEmpty, "Key '\(key)' [\(lang)] has no stringUnit or plural values")
                for value in values {
                    XCTAssertFalse(
                        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "Key '\(key)' [\(lang)] has empty translation"
                    )
                }
            }
        }
    }

    func testEveryCoreKeyExistsWithEnFrJaTranslations() throws {
        let root = try loadCatalog()
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Localizable.xcstrings missing 'strings' dictionary")
            return
        }

        for coreKey in AppLocalization.CoreKey.allCases {
            let key = coreKey.rawValue
            guard let entry = strings[key],
                  let localizations = entry["localizations"] as? [String: [String: Any]] else {
                XCTFail("Migrated CoreKey '\(key)' missing from Localizable.xcstrings")
                continue
            }
            for lang in AppLocalization.supportedLocales {
                guard let loc = localizations[lang] else {
                    XCTFail("Migrated CoreKey '\(key)' missing '\(lang)' localization")
                    continue
                }
                let values = localizedStrings(in: loc, locale: lang, key: key)
                XCTAssertFalse(values.isEmpty, "Migrated CoreKey '\(key)' [\(lang)] has no values")
                for value in values {
                    XCTAssertFalse(
                        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "Migrated CoreKey '\(key)' [\(lang)] is empty"
                    )
                }
            }
        }
    }

    func testBalancedPlaceholdersAndCrossLocaleTokenParity() throws {
        let root = try loadCatalog()
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Localizable.xcstrings missing 'strings' dictionary")
            return
        }

        for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
            guard let localizations = entry["localizations"] as? [String: [String: Any]] else {
                continue
            }
            var tokensByLocale: [String: Set<String>] = [:]
            for (lang, loc) in localizations {
                let values = localizedStrings(in: loc, locale: lang, key: key)
                var localeTokens: Set<String> = []
                for value in values {
                    let found = extractBalancedPlaceholders(
                        from: value,
                        context: "\(key) [\(lang)]"
                    )
                    localeTokens.formUnion(found)
                }
                tokensByLocale[lang] = localeTokens
            }
            if let enTokens = tokensByLocale["en"] {
                for lang in ["fr", "ja"] {
                    if let otherTokens = tokensByLocale[lang] {
                        XCTAssertEqual(
                            otherTokens,
                            enTokens,
                            "Placeholder mismatch for '\(key)' between en (\(enTokens)) and \(lang) (\(otherTokens))"
                        )
                    }
                }
            }
        }
    }

    // MARK: - Placeholder substitution

    func testPlaceholderSubstitutionCoversAllCatalogTokens() {
        XCTAssertEqual(
            "No camera preset named \"{name}\"".substitutingName("Orbit"),
            "No camera preset named \"Orbit\""
        )
        XCTAssertEqual(
            "Teleport failed: {reason}".substitutingReason("Region full"),
            "Teleport failed: Region full"
        )
        XCTAssertEqual(
            "The chat invitation answer was refused (HTTP {status})".substitutingStatus("403"),
            "The chat invitation answer was refused (HTTP 403)"
        )
        XCTAssertEqual(
            "Resolving {destination}...".substitutingDestination("Ahern/128/128/30"),
            "Resolving Ahern/128/128/30..."
        )
        XCTAssertEqual(
            "Autoresponse is {state}".substitutingState("ON"),
            "Autoresponse is ON"
        )
        XCTAssertEqual(
            "Pay L$ {amount}".substitutingAmount("250"),
            "Pay L$ 250"
        )
        XCTAssertEqual(
            "Tap or Right-Click for Pie Menu: {target}".substitutingTarget("Chair"),
            "Tap or Right-Click for Pie Menu: Chair"
        )

        let combined = "{status} · Owner: {name} · Bal: L$ {amount}"
            .substituting(name: "Ruth Resident", status: "Confirmed", amount: "1200")
        XCTAssertEqual(combined, "Confirmed · Owner: Ruth Resident · Bal: L$ 1200")
    }

    func testPlaceholderSubstitutionPreservesUnknownAndAvoidsRecursiveExpansion() {
        // Unknown placeholder stays literal, never blank or dropped.
        XCTAssertEqual(
            "Hello {name}, unknown {other}".substitutingName("Ada"),
            "Hello Ada, unknown {other}"
        )
        // Single-pass substitution prevents user input containing {status}
        // from being expanded when {status} is also in the map.
        let rendered = "{name}: {status}".substitutingPlaceholders([
            "name": "{status}",
            "status": "Confirmed",
        ])
        XCTAssertEqual(rendered, "{status}: Confirmed")
    }

    // MARK: - Plural variations & locale resolution

    func testPluralCategoryRulesForEnFrJa() {
        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "en"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "en"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "en"), "other")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "fr"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "fr"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "fr"), "other")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "ja"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ja"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 5, localeIdentifier: "ja"), "other")
    }

    func testGroupChatNoticePluralVariationsPresentInCatalog() throws {
        let root = try loadCatalog()
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Missing strings dictionary")
            return
        }
        for key in [AppLocalization.CoreKey.groupChatNoticeCount.rawValue,
                    AppLocalization.CoreKey.groupChatNoticeCountA11y.rawValue] {
            let entry = try XCTUnwrap(strings[key], "Missing plural key \(key)")
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])
            for lang in AppLocalization.supportedLocales {
                let loc = try XCTUnwrap(locs[lang], "Missing \(lang) for \(key)")
                let variations = try XCTUnwrap(loc["variations"] as? [String: Any], "Missing variations for \(key) [\(lang)]")
                let plural = try XCTUnwrap(variations["plural"] as? [String: Any], "Missing plural for \(key) [\(lang)]")
                XCTAssertNotNil(plural["other"], "Missing 'other' for \(key) [\(lang)]")
                if lang == "en" || lang == "fr" {
                    XCTAssertNotNil(plural["one"], "Missing 'one' for \(key) [\(lang)]")
                }
            }
        }
    }

    func testDailyDriverPluralVariationsPresentInCatalog() throws {
        let root = try loadCatalog()
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Missing strings dictionary")
            return
        }
        let dailyDriverPluralKeys: [AppLocalization.CoreKey] = [
            .inventoryBulkDeleteConfirm,
            .inventorySearchUnloadedFoldersA11y,
            .inventoryBulkSelectedCount,
            .inventoryRecentUnloadedFoldersNotice,
            .searchGroupMembersCount,
        ]
        for coreKey in dailyDriverPluralKeys {
            let key = coreKey.rawValue
            let entry = try XCTUnwrap(strings[key], "Missing plural key \(key)")
            let locs = try XCTUnwrap(entry["localizations"] as? [String: [String: Any]])
            for lang in AppLocalization.supportedLocales {
                let loc = try XCTUnwrap(locs[lang], "Missing \(lang) for \(key)")
                let variations = try XCTUnwrap(loc["variations"] as? [String: Any], "Missing variations for \(key) [\(lang)]")
                let plural = try XCTUnwrap(variations["plural"] as? [String: Any], "Missing plural for \(key) [\(lang)]")
                XCTAssertNotNil(plural["other"], "Missing 'other' for \(key) [\(lang)]")
                if lang == "en" || lang == "fr" {
                    XCTAssertNotNil(plural["one"], "Missing 'one' for \(key) [\(lang)]")
                }
                for (category, variantObj) in plural {
                    let variant = try XCTUnwrap(variantObj as? [String: Any])
                    let unit = try XCTUnwrap(variant["stringUnit"] as? [String: Any])
                    let value = try XCTUnwrap(unit["value"] as? String)
                    _ = extractBalancedPlaceholders(from: value, context: "\(key) [\(lang).\(category)]")
                    XCTAssertTrue(
                        value.contains("%lld"),
                        "Plural variant \(key) [\(lang).\(category)] must contain %lld"
                    )
                }
            }
        }
    }

    func testSystemDefaultRowLabelHasBalancedParentheses() {
        let cases: [(String, String, String, String)] = [
            ("System language", "English (US)", "en", "System language (English (US) (en))"),
            ("Langue du système", "Français", "fr", "Langue du système (Français (fr))"),
            ("システム言語", "日本語", "ja", "システム言語 (日本語 (ja))"),
        ]
        for (label, native, code, expected) in cases {
            let rendered = AppLocalization.systemDefaultRowLabel(
                systemDefaultText: label,
                nativeName: native,
                code: code
            )
            XCTAssertEqual(rendered, expected)
            XCTAssertEqual(
                rendered.filter { $0 == "(" }.count,
                rendered.filter { $0 == ")" }.count,
                "Unbalanced parentheses in: \(rendered)"
            )
        }
    }

    func testLocalizationCandidatesOrder() {
        XCTAssertEqual(
            AppLocalization.localizationCandidates(for: Locale(identifier: "fr_CA")),
            ["fr_CA", "fr-CA", "fr", "en"]
        )
        XCTAssertEqual(
            AppLocalization.localizationCandidates(for: Locale(identifier: "ja")),
            ["ja", "en"]
        )
    }

    // MARK: - Guardrail on migrated SwiftUI views

    func testMigratedViewsDoNotCallUnscopedStringLocalized() throws {
        let migratedFiles = [
            "Linkpoint/LanguageSettingsView.swift",
            "Linkpoint/LoginView.swift",
            "Linkpoint/LinkpointApp.swift",
            "Linkpoint/LindenPaymentModal.swift",
            "Linkpoint/GroupChatView.swift",
            "Linkpoint/ViewerNoticeBannerView.swift",
            "Linkpoint/LoginPackChrome.swift",
            "Linkpoint/LocalChatView.swift",
            "Linkpoint/MessagesView.swift",
            "Linkpoint/FriendsView.swift",
            "Linkpoint/InventoryView.swift",
            "Linkpoint/OutfitsView.swift",
            "Linkpoint/VoiceMixerView.swift",
            "Linkpoint/MinimapView.swift",
            "Linkpoint/WorldMapView.swift",
            "Linkpoint/GridSearchView.swift",
            "Linkpoint/DesignPackShells.swift",
            "Linkpoint/DockedSessionWindow.swift",
        ]
        let root = repoRootURL()
        for relativePath in migratedFiles {
            let url = root.appendingPathComponent(relativePath)
            let contents = try String(contentsOf: url, encoding: .utf8)
            for (idx, line) in contents.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                XCTAssertFalse(
                    line.contains("String(localized:") && !line.contains("locale:"),
                    "\(relativePath):\(idx + 1) calls unscoped String(localized:) without locale:, bypassing SwiftUI .environment(\\.locale)"
                )
            }
        }
    }
}
