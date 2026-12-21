import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

/// Mirror cycle 586: Android PR #649 locale catalog,
/// BCP-47 alignment and parity gate, iOS parameters.
final class LocalePackCatalogPolicyTests: XCTestCase {
    typealias P = LocalePackCatalogPolicy

    func testCatalogIsElevenLanguagesInOrder() {
        XCTAssertEqual(P.canonicalTags, [
            "en", "es", "fr", "de", "it", "pt-BR", "ru",
            "ja", "ko", "zh-CN", "ar",
        ])
        XCTAssertEqual(P.nonEnglishTags.count, 10)
        XCTAssertEqual(Set(P.canonicalTags).count, 11)
    }

    func testItalianAndRussianEntries() {
        let it = P.entry(forCanonicalTag: "it")
        XCTAssertEqual(it?.shortCode, "IT")
        XCTAssertEqual(it?.nativeName, "Italiano")
        XCTAssertEqual(it?.pluralQuantities,
                       ["one", "many", "other"])
        let ru = P.entry(forCanonicalTag: "ru")
        XCTAssertEqual(ru?.shortCode, "RU")
        XCTAssertEqual(ru?.nativeName, "Русский")
        XCTAssertEqual(ru?.pluralQuantities,
                       ["one", "few", "many", "other"])
    }

    func testBundleLocalizationDiffersForChinese() {
        // Canonical/persisted zh-CN, Apple bundle zh-Hans.
        XCTAssertEqual(
            P.entry(forCanonicalTag: "zh-CN")?.bundleLocalization,
            "zh-Hans"
        )
        XCTAssertEqual(
            P.entry(forCanonicalTag: "pt-BR")?.bundleLocalization,
            "pt-BR"
        )
    }

    func testLegacyTagsMigrate() {
        XCTAssertEqual(P.normalize("pt"), .canonical("pt-BR"))
        XCTAssertEqual(P.normalize("pt_BR"), .canonical("pt-BR"))
        XCTAssertEqual(P.normalize("pt-BR"), .canonical("pt-BR"))
        XCTAssertEqual(P.normalize("zh-Hans"), .canonical("zh-CN"))
        XCTAssertEqual(P.normalize("zh-Hans-CN"), .canonical("zh-CN"))
        XCTAssertEqual(P.normalize("zh"), .canonical("zh-CN"))
        XCTAssertEqual(P.migrationPlan(storedTag: "pt"),
                       .rewrite("pt-BR"))
        XCTAssertEqual(P.migrationPlan(storedTag: "zh-Hans"),
                       .rewrite("zh-CN"))
        XCTAssertEqual(P.migrationPlan(storedTag: "pt-BR"), .none)
        XCTAssertEqual(P.migrationPlan(storedTag: ""), .none)
        XCTAssertEqual(P.migrationPlan(storedTag: nil), .none)
    }

    func testScriptAndRegionMismatchesUnsupported() {
        // Never collapse zh-Hant or pt-PT by primary match.
        XCTAssertEqual(P.normalize("zh-Hant"),
                       .unsupported("zh-Hant"))
        XCTAssertEqual(P.normalize("zh-TW"), .unsupported("zh-TW"))
        XCTAssertEqual(P.normalize("pt-PT"),
                       .unsupported("pt-PT"))
        XCTAssertEqual(P.migrationPlan(storedTag: "zh-Hant"),
                       .preserveUnsupported("zh-Hant"))
    }

    func testRegionalVariantsAndUnknown() {
        XCTAssertEqual(P.normalize("es-MX"), .canonical("es"))
        XCTAssertEqual(P.normalize("ar-EG"), .canonical("ar"))
        XCTAssertEqual(P.normalize("ru-RU"), .canonical("ru"))
        XCTAssertEqual(P.normalize("it-IT"), .canonical("it"))
        XCTAssertEqual(P.normalize(""), .systemDefault)
        XCTAssertEqual(P.normalize("  "), .systemDefault)
        XCTAssertEqual(P.normalize("xx"), .unsupported("xx"))
        XCTAssertEqual(P.normalize("not a tag!"),
                       .unsupported("not a tag!"))
    }

    func testRtlAndPluralSets() {
        XCTAssertTrue(
            P.entry(forCanonicalTag: "ar")?.isRightToLeft ?? false
        )
        XCTAssertEqual(P.pluralQuantities(forCanonicalTag: "ar"),
                       ["zero", "one", "two", "few", "many", "other"])
        XCTAssertEqual(P.pluralQuantities(forCanonicalTag: "ja"),
                       ["other"])
        XCTAssertEqual(P.pluralQuantities(forCanonicalTag: "de"),
                       ["one", "other"])
    }

    func testBundledCoverageDeclaredHonestly() {
        XCTAssertEqual(
            P.bundledLocalizations,
            Set(P.all.map(\.bundleLocalization))
        )
        XCTAssertEqual(P.bundledLocalizations.count, 11)
        XCTAssertEqual(P.bundledCanonicalTags, P.canonicalTags)
        XCTAssertEqual(P.bundledBundleLocalizations, P.all.map(\.bundleLocalization))
    }

    func testPolicySingleSourceOfTruthHelpers() {
        XCTAssertEqual(P.bundleLocalization(forCanonicalTag: "zh-CN"), "zh-Hans")
        XCTAssertEqual(P.bundleLocalization(forCanonicalTag: "pt-BR"), "pt-BR")
        XCTAssertEqual(P.bundleLocalization(forCanonicalTag: "ar"), "ar")
        XCTAssertEqual(P.entry(forBundleLocalization: "zh-Hans")?.tag, "zh-CN")
        XCTAssertTrue(P.isRightToLeft(canonicalTag: "ar"))
        XCTAssertFalse(P.isRightToLeft(canonicalTag: "en"))
        XCTAssertFalse(P.isRightToLeft(canonicalTag: "fr"))
        XCTAssertEqual(P.nativeName(forCanonicalTag: "ar"), "العربية")
        XCTAssertEqual(P.nativeName(forCanonicalTag: "zh-CN"), "简体中文")
        XCTAssertEqual(P.migrationPlan(storedTag: "pt_BR"), .rewrite("pt-BR"))
        XCTAssertEqual(P.migrationPlan(storedTag: "zh-Hans-CN"), .rewrite("zh-CN"))
        XCTAssertEqual(P.migrationPlan(storedTag: "pt-PT"), .preserveUnsupported("pt-PT"))
    }

    func testSpeechLanguageTagResolutionAcrossAllElevenLocales() {
        for entry in P.all {
            XCTAssertEqual(P.speechLanguageTag(for: entry.tag), entry.tag)
            XCTAssertEqual(P.speechLanguageTag(for: entry.bundleLocalization), entry.tag)
            XCTAssertEqual(
                P.speechLanguageTag(for: Locale(identifier: entry.bundleLocalization)),
                entry.tag
            )
        }
        // Legacy and regional variants normalize to canonical BCP-47 speech tags.
        XCTAssertEqual(P.speechLanguageTag(for: "zh-Hans"), "zh-CN")
        XCTAssertEqual(P.speechLanguageTag(for: "zh-Hans-CN"), "zh-CN")
        XCTAssertEqual(P.speechLanguageTag(for: "pt"), "pt-BR")
        XCTAssertEqual(P.speechLanguageTag(for: "pt_BR"), "pt-BR")
        XCTAssertEqual(P.speechLanguageTag(for: "es_MX"), "es")
        XCTAssertEqual(P.speechLanguageTag(for: "ar_SA@numbers=latn"), "ar")
        XCTAssertEqual(P.speechLanguageTag(for: "ja_JP@calendar=japanese"), "ja")

        // Valid unsupported BCP-47 tags are preserved hyphenated; blank/malformed return nil.
        XCTAssertEqual(P.speechLanguageTag(for: "nl_NL"), "nl-NL")
        XCTAssertEqual(P.speechLanguageTag(for: "zh-Hant"), "zh-Hant")
        XCTAssertEqual(P.speechLanguageTag(for: "pt-PT"), "pt-PT")
        XCTAssertNil(P.speechLanguageTag(for: nil))
        XCTAssertNil(P.speechLanguageTag(for: ""))
        XCTAssertNil(P.speechLanguageTag(for: "   "))
        XCTAssertNil(P.speechLanguageTag(for: "not a tag!"))
    }

    func testPlaceholderSignature() {
        XCTAssertEqual(P.placeholderSignature("Hi %1$@, %2$d%%"),
                       ["%1$@", "%2$d"])
        XCTAssertEqual(P.placeholderSignature("plain"), [])
    }

    func testParityGateCleanAndViolations() {
        let source = ["hello": "Hello %1$@", "brand": "Linkpoint"]
        var packs: [String: [String: String]] = [:]
        for tag in P.nonEnglishTags {
            packs[tag] = ["hello": "Bonjour %1$@",
                          "brand": "Linkpoint"]
        }
        XCTAssertEqual(
            P.parityViolations(
                source: source, packs: packs,
                globalAllowlist: ["brand"]
            ),
            []
        )
        // Passthrough, missing key, placeholder drift,
        // missing pack, unknown pack, plural gap.
        packs["it"] = ["hello": "Hello %1$@", "brand": "Linkpoint"]
        packs["ru"] = ["hello": "Privet"]
        packs["de"] = ["hello": "Hallo", "brand": "Linkpoint"]
        packs.removeValue(forKey: "ko")
        packs["xx"] = [:]
        let violations = P.parityViolations(
            source: source, packs: packs,
            pluralForms: ["ru": ["items": ["one": "a",
                                           "other": "b"]]],
            globalAllowlist: ["brand"]
        )
        XCTAssertTrue(violations.contains(
            "it: english passthrough hello"
        ))
        XCTAssertTrue(violations.contains("ru: missing key brand"))
        XCTAssertTrue(violations.contains(
            "de: placeholder mismatch hello"
        ))
        XCTAssertTrue(violations.contains("ko: missing pack"))
        XCTAssertTrue(violations.contains("xx: unknown pack"))
        XCTAssertTrue(violations.contains(
            "ru: plural items missing few"
        ))
        XCTAssertTrue(violations.contains(
            "ru: plural items missing many"
        ))
        // Per-locale cognate allowlist suppresses passthrough.
        let allowed = P.parityViolations(
            source: source, packs: packs,
            globalAllowlist: ["brand"],
            perLocaleAllowlist: ["it": ["hello"]]
        )
        XCTAssertFalse(allowed.contains(
            "it: english passthrough hello"
        ))
    }
}
