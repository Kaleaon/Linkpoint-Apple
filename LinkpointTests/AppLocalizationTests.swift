import Foundation
import SwiftUI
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

    /// Returns all `(value, state)` pairs for a localization entry
    /// (either `stringUnit` or plural variation `stringUnit`s).
    private func localizedUnits(
        in localization: [String: Any],
        locale: String,
        key: String
    ) -> [(value: String, state: String?)] {
        if let unit = localization["stringUnit"] as? [String: Any],
           let value = unit["value"] as? String {
            return [(value, unit["state"] as? String)]
        }
        if let variations = localization["variations"] as? [String: Any],
           let plural = variations["plural"] as? [String: Any] {
            var units: [(value: String, state: String?)] = []
            if let expectedQuantities = LocalePackCatalogPolicy.entry(forBundleLocalization: locale)?.pluralQuantities {
                for qty in expectedQuantities {
                    XCTAssertNotNil(
                        plural[qty],
                        "Plural entry \(key) [\(locale)] missing '\(qty)' variant"
                    )
                }
            } else {
                XCTAssertNotNil(
                    plural["other"],
                    "Plural entry \(key) [\(locale)] missing 'other' variant"
                )
            }
            for (_, variantObj) in plural {
                if let variant = variantObj as? [String: Any],
                   let unit = variant["stringUnit"] as? [String: Any],
                   let value = unit["value"] as? String {
                    units.append((value, unit["state"] as? String))
                }
            }
            return units
        }
        return []
    }

    /// Returns all non-empty string values for a localization entry
    /// (either `stringUnit.value` or plural variation `stringUnit.value`s).
    private func localizedStrings(
        in localization: [String: Any],
        locale: String,
        key: String
    ) -> [String] {
        localizedUnits(in: localization, locale: locale, key: key).map(\.value)
    }

    /// Loads all SwiftUI view source files under `Linkpoint/`
    /// (files importing `SwiftUI` and declaring `: View`).
    private func loadSwiftUIViewSources() throws -> [(name: String, text: String)] {
        let linkpointDir = repoRootURL().appendingPathComponent("Linkpoint")
        let urls = try FileManager.default
            .contentsOfDirectory(at: linkpointDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        var sources: [(name: String, text: String)] = []
        for url in urls {
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains("import SwiftUI"), text.contains(": View") {
                sources.append((name: url.lastPathComponent, text: text))
            }
        }
        return sources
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

        let dottedKeys = strings.keys.filter { $0.contains(".") }
        XCTAssertGreaterThanOrEqual(dottedKeys.count, 350)

        // Every key in Localizable.xcstrings (both dotted and snake_case)
        // must have 100% reviewed, non-empty en, fr, and ja translations
        // with zero needs_review states.
        for key in strings.keys.sorted() {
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
                let units = localizedUnits(in: loc, locale: lang, key: key)
                XCTAssertFalse(units.isEmpty, "Key '\(key)' [\(lang)] has no stringUnit or plural values")
                for unit in units {
                    XCTAssertEqual(
                        unit.state,
                        "translated",
                        "Key '\(key)' [\(lang)] must have state 'translated', found '\(unit.state ?? "nil")'"
                    )
                    XCTAssertFalse(
                        unit.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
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
            var positionalByLocale: [String: Set<Int>] = [:]
            for (lang, loc) in localizations {
                let values = localizedStrings(in: loc, locale: lang, key: key)
                var localeTokens: Set<String> = []
                var localePositional: Set<Int> = []
                for value in values {
                    let found = extractBalancedPlaceholders(
                        from: value,
                        context: "\(key) [\(lang)]"
                    )
                    localeTokens.formUnion(found)
                    localePositional.formUnion(LocalizationCatalogPolicy.positionalIndices(value))
                }
                tokensByLocale[lang] = localeTokens
                positionalByLocale[lang] = localePositional
            }
            if let enTokens = tokensByLocale["en"] {
                for lang in AppLocalization.supportedLocales where lang != "en" {
                    if let otherTokens = tokensByLocale[lang] {
                        XCTAssertEqual(
                            otherTokens,
                            enTokens,
                            "Placeholder mismatch for '\(key)' between en (\(enTokens)) and \(lang) (\(otherTokens))"
                        )
                    }
                }
            }
            if let enPos = positionalByLocale["en"] {
                for lang in AppLocalization.supportedLocales where lang != "en" {
                    if let otherPos = positionalByLocale[lang] {
                        XCTAssertEqual(
                            otherPos,
                            enPos,
                            "Positional format specifier mismatch for '\(key)' between en (\(enPos)) and \(lang) (\(otherPos))"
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

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "de"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "de"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "de"), "other")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "fr"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "fr"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "fr"), "other")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "ja"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ja"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 5, localeIdentifier: "ja"), "other")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ru"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "ru"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 5, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 11, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 21, localeIdentifier: "ru"), "one")

        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "ar"), "zero")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ar"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "ar"), "two")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 5, localeIdentifier: "ar"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 15, localeIdentifier: "ar"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 100, localeIdentifier: "ar"), "other")
    }

    func testPluralCategoryRulesForAllElevenCanonicalLocales() {
        // German (en/de: one/other)
        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "de"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "de"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "de"), "other")

        // Spanish & Italian (one/many/other)
        for loc in ["es", "it"] {
            XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: loc), "other")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: loc), "one")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: loc), "other")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 1_000_000, localeIdentifier: loc), "many")
        }

        // French & Brazilian Portuguese (0/1 -> one, 1_000_000 -> many, else other)
        for loc in ["fr", "pt-BR", "pt"] {
            XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: loc), "one")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: loc), "one")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: loc), "other")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 1_000_000, localeIdentifier: loc), "many")
        }

        // Russian (one/few/many/other)
        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ru"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "ru"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 4, localeIdentifier: "ru"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 5, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 11, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 12, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 14, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 21, localeIdentifier: "ru"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 22, localeIdentifier: "ru"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 25, localeIdentifier: "ru"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 111, localeIdentifier: "ru"), "many")

        // Korean & Simplified Chinese (other only)
        for loc in ["ko", "zh-CN", "zh-Hans"] {
            XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: loc), "other")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: loc), "other")
            XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: loc), "other")
        }

        // Arabic (zero/one/two/few/many/other)
        XCTAssertEqual(AppLocalization.pluralCategory(for: 0, localeIdentifier: "ar"), "zero")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 1, localeIdentifier: "ar"), "one")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 2, localeIdentifier: "ar"), "two")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 3, localeIdentifier: "ar"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 10, localeIdentifier: "ar"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 11, localeIdentifier: "ar"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 99, localeIdentifier: "ar"), "many")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 100, localeIdentifier: "ar"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 101, localeIdentifier: "ar"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 102, localeIdentifier: "ar"), "other")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 103, localeIdentifier: "ar"), "few")
        XCTAssertEqual(AppLocalization.pluralCategory(for: 111, localeIdentifier: "ar"), "many")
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
                let expectedQuantities = LocalePackCatalogPolicy.all
                    .first { $0.bundleLocalization == lang }?.pluralQuantities ?? ["other"]
                for quantity in expectedQuantities {
                    XCTAssertNotNil(plural[quantity], "Missing '\(quantity)' for \(key) [\(lang)]")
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
            .inventoryBulkMoveToTrashConfirm,
            .inventoryBulkShareTitle,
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
                let expectedQuantities = LocalePackCatalogPolicy.all
                    .first { $0.bundleLocalization == lang }?.pluralQuantities ?? ["other"]
                for quantity in expectedQuantities {
                    XCTAssertNotNil(plural[quantity], "Missing '\(quantity)' for \(key) [\(lang)]")
                }
                for (category, variantObj) in plural {
                    let variant = try XCTUnwrap(variantObj as? [String: Any])
                    let unit = try XCTUnwrap(variant["stringUnit"] as? [String: Any])
                    let value = try XCTUnwrap(unit["value"] as? String)
                    _ = extractBalancedPlaceholders(from: value, context: "\(key) [\(lang).\(category)]")
                    XCTAssertTrue(
                        hasNumericalPluralSpecifier(value),
                        "Plural variant \(key) [\(lang).\(category)] must contain %lld or %1$lld"
                    )
                }
            }
        }
    }

    private func hasNumericalPluralSpecifier(_ value: String) -> Bool {
        value.contains("%lld") || value.contains("%1$lld")
    }

    func testEveryPluralVariantCarriesNumericalSpecifier() throws {
        // Xcode cannot infer a format specifier for a plural
        // string group with no numerical specifier and fails
        // the catalog compile (Appetize 49635637348:
        // inventory.bulk.share_title and
        // inventory.bulk.move_to_trash_confirm used {count}).
        // Every plural variant must carry %lld (or
        // positional %1$lld when string arguments follow,
        // e.g. chat announcements), which
        // AppLocalization.plural formats; {placeholder}
        // substitution is for stringUnit templates only.
        let root = try loadCatalog()
        guard let strings = root["strings"] as? [String: [String: Any]] else {
            XCTFail("Missing strings dictionary")
            return
        }
        var checked = 0
        for (key, entry) in strings {
            guard let locs = entry["localizations"] as? [String: [String: Any]] else {
                continue
            }
            for (lang, loc) in locs {
                guard let variations = loc["variations"] as? [String: Any],
                      let plural = variations["plural"] as? [String: Any] else {
                    continue
                }
                for (category, variantObj) in plural {
                    guard let variant = variantObj as? [String: Any],
                          let unit = variant["stringUnit"] as? [String: Any],
                          let value = unit["value"] as? String else {
                        XCTFail("Malformed plural \(key) [\(lang).\(category)]")
                        continue
                    }
                    checked += 1
                    XCTAssertTrue(
                        hasNumericalPluralSpecifier(value),
                        "Plural variant \(key) [\(lang).\(category)] must contain %lld or %1$lld"
                    )
                }
            }
        }
        XCTAssertGreaterThan(checked, 0)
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
        XCTAssertTrue(
            Set(AppLocalization.localizationCandidates(for: Locale(identifier: "zh-CN"))).isSuperset(of: ["zh-Hans"])
        )
    }

    func testRenderingSettingsStoreLanguageMigrationAndLocaleMapping() {
        // Legacy tags rewrite to canonical tags.
        let ptMigrated = RenderingSettingsStore.migratedLanguageTag(storedTag: "pt")
        XCTAssertEqual(ptMigrated.tag, "pt-BR")
        XCTAssertTrue(ptMigrated.shouldPersistRewrite)

        let zhHansMigrated = RenderingSettingsStore.migratedLanguageTag(storedTag: "zh-Hans")
        XCTAssertEqual(zhHansMigrated.tag, "zh-CN")
        XCTAssertTrue(zhHansMigrated.shouldPersistRewrite)

        // Canonical tags and system default need no rewrite.
        let ptBRKept = RenderingSettingsStore.migratedLanguageTag(storedTag: "pt-BR")
        XCTAssertEqual(ptBRKept.tag, "pt-BR")
        XCTAssertFalse(ptBRKept.shouldPersistRewrite)

        let defaultKept = RenderingSettingsStore.migratedLanguageTag(storedTag: "default")
        XCTAssertEqual(defaultKept.tag, "default")
        XCTAssertFalse(defaultKept.shouldPersistRewrite)

        // Unsupported tags are preserved untouched.
        for unsupported in ["zh-Hant", "pt-PT", "xx"] {
            let preserved = RenderingSettingsStore.migratedLanguageTag(storedTag: unsupported)
            XCTAssertEqual(preserved.tag, unsupported)
            XCTAssertFalse(preserved.shouldPersistRewrite)
        }

        // Apple bundle Locale mapping (zh-CN -> zh-Hans).
        XCTAssertEqual(
            RenderingSettingsStore.resolvedAppLocale(forCanonicalTag: "zh-CN").identifier,
            "zh-Hans"
        )
        XCTAssertEqual(
            RenderingSettingsStore.resolvedAppLocale(forCanonicalTag: "pt-BR").identifier,
            "pt-BR"
        )
        XCTAssertEqual(
            RenderingSettingsStore.resolvedAppLocale(forCanonicalTag: "ar").identifier,
            "ar"
        )

        // RTL layout direction for Arabic, LTR for all others.
        XCTAssertEqual(RenderingSettingsStore.resolvedLayoutDirection(forCanonicalTag: "ar"), .rightToLeft)
        XCTAssertEqual(RenderingSettingsStore.resolvedLayoutDirection(forCanonicalTag: "ar-EG"), .rightToLeft)
        for ltrTag in ["en", "es", "fr", "de", "it", "pt-BR", "ru", "ja", "ko", "zh-CN"] {
            XCTAssertEqual(
                RenderingSettingsStore.resolvedLayoutDirection(forCanonicalTag: ltrTag),
                .leftToRight,
                "Expected LTR for \(ltrTag)"
            )
        }
    }

    func testSupportedLocalesAndChineseBundleCandidateDerivedFromPolicy() {
        XCTAssertEqual(
            AppLocalization.supportedLocales,
            LocalePackCatalogPolicy.bundledBundleLocalizations
        )
        let zhCandidates = AppLocalization.localizationCandidates(for: Locale(identifier: "zh-CN"))
        XCTAssertTrue(Set(zhCandidates).isSuperset(of: ["zh-Hans"]))
    }

    // MARK: - Guardrails on all SwiftUI views

    func testMigratedViewsDoNotCallUnscopedStringLocalized() throws {
        let viewSources = try loadSwiftUIViewSources()
        XCTAssertGreaterThanOrEqual(
            viewSources.count,
            LocalizationCatalogPolicy.minimumUiFiles,
            "Expected at least \(LocalizationCatalogPolicy.minimumUiFiles) SwiftUI view files under Linkpoint/"
        )
        for source in viewSources {
            for (idx, line) in source.text.components(separatedBy: "\n").enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                XCTAssertFalse(
                    line.contains("String(localized:") && !line.contains("locale:"),
                    "Linkpoint/\(source.name):\(idx + 1) calls unscoped String(localized:) without locale:, bypassing SwiftUI .environment(\\.locale)"
                )
            }
        }
    }

    func testSwiftUIViewLocalizationCoverageRatchet() throws {
        let viewSources = try loadSwiftUIViewSources()
        XCTAssertGreaterThanOrEqual(
            viewSources.count,
            LocalizationCatalogPolicy.minimumUiFiles,
            "Expected at least \(LocalizationCatalogPolicy.minimumUiFiles) SwiftUI view files under Linkpoint/"
        )

        let allUIResult = LocalizationCatalogPolicy.coverage(sources: viewSources)

        var hardcodedText = 0
        var textOffenders: [String] = []
        for source in viewSources {
            let uncommented = LocalizationCatalogPolicy.stripComments(in: source.text)
            for literal in LocalizationCatalogPolicy.textLiterals(in: uncommented)
                where LocalizationCatalogPolicy.isNonExemptLiteral(literal) {
                hardcodedText += 1
                if textOffenders.count < 15 {
                    textOffenders.append("\(source.name): \"\(literal)\"")
                }
            }
        }
        let textTotal = allUIResult.localized + hardcodedText
        let textCoverage = textTotal == 0 ? 1.0 : Double(allUIResult.localized) / Double(textTotal)
        let maxAllowedHardcodedTextLiterals = 0

        XCTAssertGreaterThanOrEqual(
            textCoverage,
            LocalizationCatalogPolicy.minimumCoverage,
            String(
                format: "SwiftUI Text localization coverage %.2f%% fell below %.0f%% floor (%d localized, %d hardcoded). Sample offenders: %@",
                textCoverage * 100,
                LocalizationCatalogPolicy.minimumCoverage * 100,
                allUIResult.localized,
                hardcodedText,
                textOffenders.joined(separator: "; ")
            )
        )
        XCTAssertLessThanOrEqual(
            hardcodedText,
            maxAllowedHardcodedTextLiterals,
            "Non-exempt hardcoded Text literal count regressed to \(hardcodedText) (ratchet max \(maxAllowedHardcodedTextLiterals)). Sample offenders: \(textOffenders.joined(separator: "; "))"
        )

        let minAllUICoverage = 0.75
        let maxAllowedAllUILiterals = 0
        XCTAssertGreaterThanOrEqual(
            allUIResult.coverage,
            minAllUICoverage,
            String(
                format: "SwiftUI 9-construct localization coverage %.2f%% fell below %.0f%% floor (%d localized, %d hardcoded). Sample offenders: %@",
                allUIResult.coverage * 100,
                minAllUICoverage * 100,
                allUIResult.localized,
                allUIResult.hardcoded,
                allUIResult.offenders.joined(separator: "; ")
            )
        )
        XCTAssertLessThanOrEqual(
            allUIResult.hardcoded,
            maxAllowedAllUILiterals,
            "Non-exempt hardcoded 9-construct UI literal count regressed to \(allUIResult.hardcoded) (ratchet max \(maxAllowedAllUILiterals)). Sample offenders: \(allUIResult.offenders.joined(separator: "; "))"
        )
    }

    func testPseudolocalizationPreservesPlaceholdersAndTabLabels() {
        let samples = [
            "Pay L$ {amount}",
            "%1$lld unread notices in {name}",
            "World",
            "Chat",
            "People",
            "Map",
            "More",
        ]
        for sample in samples {
            let pseudo = LocalizationCatalogPolicy.pseudoLocalize(sample)
            XCTAssertTrue(pseudo.hasPrefix("["), "Expected en-XA opening bracket for '\(sample)'")
            XCTAssertTrue(pseudo.hasSuffix("]"), "Expected en-XA closing bracket for '\(sample)'")
            XCTAssertGreaterThan(pseudo.count, sample.count)
        }

        let withNamed = LocalizationCatalogPolicy.pseudoLocalize("Teleport failed: {reason}")
        XCTAssertTrue(withNamed.contains("{reason}"), "Pseudolocalization must preserve {reason}: \(withNamed)")

        let withPositional = LocalizationCatalogPolicy.pseudoLocalize("Found %1$lld items for %2$@")
        XCTAssertTrue(withPositional.contains("%1$lld"), "Pseudolocalization must preserve %1$lld: \(withPositional)")
        XCTAssertTrue(withPositional.contains("%2$@"), "Pseudolocalization must preserve %2$@: \(withPositional)")
    }
}

final class BidiIsolationPolicyTests: XCTestCase {
    private let arabic = Locale(identifier: "ar")
    private let english = Locale(identifier: "en")

    func testRtlDetection() {
        XCTAssertTrue(BidiIsolationPolicy.isRtlLocale(arabic))
        XCTAssertFalse(BidiIsolationPolicy.isRtlLocale(english))
    }

    func testIsolateLtrWrapsOnlyInRtl() {
        XCTAssertEqual(
            BidiIsolationPolicy.isolateLtr("L$ 250", locale: arabic),
            "\u{2066}L$ 250\u{2069}"
        )
        XCTAssertEqual(
            BidiIsolationPolicy.isolateLtr("L$ 250", locale: english),
            "L$ 250"
        )
        XCTAssertEqual(
            BidiIsolationPolicy.isolateLtr("", locale: arabic), ""
        )
    }

    func testIsolateLtrDoesNotDoubleWrap() {
        let wrapped = "\u{2066}L$ 250\u{2069}"
        XCTAssertEqual(
            BidiIsolationPolicy.isolateLtr(wrapped, locale: arabic),
            wrapped
        )
    }

    func testIsolateBidiUsesFsiAndAcceptsAnyOuterIsolate() {
        XCTAssertEqual(
            BidiIsolationPolicy.isolateBidi("Kaleaon", locale: arabic),
            "\u{2068}Kaleaon\u{2069}"
        )
        for opener in ["\u{2066}", "\u{2067}", "\u{2068}"] {
            let wrapped = "\(opener)Kaleaon\u{2069}"
            XCTAssertEqual(
                BidiIsolationPolicy.isolateBidi(
                    wrapped, locale: arabic
                ),
                wrapped
            )
        }
        XCTAssertEqual(
            BidiIsolationPolicy.isolateBidi("Kaleaon", locale: english),
            "Kaleaon"
        )
    }

    func testHasOuterIsolateRejectsEarlyCloseAndUnbalanced() {
        XCTAssertFalse(BidiIsolationPolicy.hasOuterIsolate(
            "\u{2066}a\u{2069}b\u{2069}", opening: nil
        ))
        XCTAssertFalse(BidiIsolationPolicy.hasOuterIsolate(
            "\u{2066}a", opening: nil
        ))
        XCTAssertFalse(BidiIsolationPolicy.hasOuterIsolate(
            "a\u{2069}", opening: nil
        ))
        XCTAssertTrue(BidiIsolationPolicy.hasOuterIsolate(
            "\u{2066}a\u{2068}b\u{2069}c\u{2069}",
            opening: BidiIsolationPolicy.lri
        ))
    }

    func testCommerceLabelsIsolateOnlyInRtl() {
        XCTAssertEqual(
            ObjectBuySheetLogic.priceFormatted(
                price: 250, locale: arabic
            ),
            "\u{2066}L$250\u{2069}"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.priceFormatted(
                price: 250, locale: english
            ),
            "L$250"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.balanceFormatted(
                balance: nil, locale: arabic
            ),
            "—"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.remainingFormatted(
                balance: 0, price: 250, locale: arabic
            ),
            "\u{2066}-L$250\u{2069}"
        )
        XCTAssertEqual(
            ObjectBuySheetLogic.formatLinden(Int.min),
            "-9,223,372,036,854,775,808"
        )
    }
}


/// Mirror cycle 873: preset-count badge plurals
/// (Android eadcda59). Forms verbatim from Android
/// `settings_settings_theme_style_preset_count_badge`.
final class PresetCountPluralTests: XCTestCase {
    private func badge(_ count: Int, _ locale: String) -> String {
        AppLocalization.plural(
            "appearance.preset_count",
            count: count,
            locale: Locale(identifier: locale)
        )
    }

    func testEnglishOneVsOther() {
        XCTAssertEqual(badge(1, "en"), "1 preset")
        XCTAssertEqual(badge(2, "en"), "2 presets")
        XCTAssertEqual(badge(0, "en"), "0 presets")
    }

    func testGermanAndFrenchQuantities() {
        XCTAssertEqual(badge(1, "de"), "1 Preset")
        XCTAssertEqual(badge(3, "de"), "3 Presets")
        XCTAssertEqual(badge(0, "fr"), "0 préréglage")
        XCTAssertEqual(badge(2, "fr"), "2 préréglages")
    }

    func testRussianFewAndMany() {
        XCTAssertEqual(badge(1, "ru"), "1 пресет")
        XCTAssertEqual(badge(2, "ru"), "2 пресета")
        XCTAssertEqual(badge(5, "ru"), "Пресетов: 5")
    }

    func testArabicAllQuantities() {
        XCTAssertTrue(badge(0, "ar").hasPrefix("0 "))
        XCTAssertTrue(badge(1, "ar").hasSuffix("(1)"))
        XCTAssertTrue(badge(2, "ar").hasSuffix("(2)"))
        XCTAssertTrue(badge(5, "ar").hasPrefix("5 "))
        XCTAssertTrue(badge(15, "ar").hasPrefix("15 "))
        XCTAssertTrue(badge(100, "ar").hasPrefix("100 "))
    }

    func testJapaneseOtherOnly() {
        XCTAssertEqual(
            badge(1, "ja"),
            "プリセット 1 件"
        )
    }
}


final class PassthroughGermanTranslationTests: XCTestCase {
    private func catalogValue(
        _ key: String, _ locale: String
    ) throws -> String? {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings"))
        let json = try JSONSerialization.jsonObject(with: data)
        let strings = (json as? [String: Any])?["strings"]
            as? [String: Any]
        let entry = strings?[key] as? [String: Any]
        let localizations = entry?["localizations"]
            as? [String: Any]
        let unit = (localizations?[locale] as? [String: Any])?[
            "stringUnit"] as? [String: Any]
        return unit?["value"] as? String
    }

    func testGermanStrafeShortLabelsAreTranslated() throws {
        XCTAssertEqual(
            try catalogValue(
                "settings_controller_action_short_strafe_left",
                "de"),
            "Seitw. L")
        XCTAssertEqual(
            try catalogValue(
                "settings_controller_action_short_strafe_right",
                "de"),
            "Seitw. R")
        XCTAssertEqual(
            try catalogValue(
                "settings_controller_action_short_strafe_left",
                "en"),
            "Strafe L")
    }

    func testGermanRegionFlagVoiceIsTranslated() throws {
        XCTAssertEqual(
            try catalogValue("world_map_sim_flag_voice", "de"),
            "Sprache")
        XCTAssertEqual(
            try catalogValue("world_map_sim_flag_voice", "en"),
            "Voice")
    }
}
