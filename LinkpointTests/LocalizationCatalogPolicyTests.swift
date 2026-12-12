// Mirror cycle 457A (STAGED) — XCTest for
// LocalizationCatalogPolicy. No Xcode here: Apple proof
// pending, UNVERIFIED-ON-APPLE. Python mirror:
// LocalizationCatalogVectors.py.
import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalizationCatalogPolicyTests: XCTestCase {
    typealias P = LocalizationCatalogPolicy

    func testDomainCounts() {
        XCTAssertEqual(LocalizationDomain.headTotals.strings, 738)
        XCTAssertEqual(LocalizationDomain.headTotals.plurals, 8)
        XCTAssertEqual(LocalizationDomain.featureTotals.strings, 754)
        XCTAssertEqual(LocalizationDomain.shell.headCounts.strings, 223)
        XCTAssertEqual(LocalizationDomain.world.headCounts.plurals, 4)
        XCTAssertEqual(LocalizationDomain.social.headCounts.plurals, 3)
        XCTAssertEqual(LocalizationDomain.commerce.headCounts.plurals, 1)
        XCTAssertEqual(LocalizationDomain.settings.androidFileName,
                       "strings_settings.xml")
    }

    func testExemptSets() {
        XCTAssertEqual(P.exemptExactTokens.count, 79)
        XCTAssertEqual(P.exemptUnits.count, 16)
        XCTAssertTrue(P.exemptExactTokens.contains("RLVa"))
        XCTAssertFalse(P.isNonExemptLiteral("FPS"))
        XCTAssertFalse(P.isNonExemptLiteral("360°"))
        XCTAssertFalse(P.isNonExemptLiteral(""))
        XCTAssertFalse(P.isNonExemptLiteral("123"))
        XCTAssertTrue(P.isNonExemptLiteral("Log in"))
        XCTAssertFalse(P.isNonExemptLiteral("\\(dist) m"))
        XCTAssertTrue(P.isNonExemptLiteral("Distance \\(dist) m"))
    }

    func testFormat() {
        XCTAssertEqual(P.positionalIndices("%2$s of %1$s"), [2, 1])
        XCTAssertEqual(P.positionalIndices("100%%"), [])
        XCTAssertTrue(P.formatIsValid("%1$d.%2$d"))
        XCTAssertFalse(P.formatIsValid("%s"))
        XCTAssertFalse(P.formatIsValid("%2$s"))
        XCTAssertTrue(P.formatIsValid("90%, keeping", formatted: false))
        XCTAssertFalse(P.hasUnnumberedSpecifier("%1$s"))
        XCTAssertTrue(P.hasUnnumberedSpecifier("%s full"))
        XCTAssertFalse(P.hasUnnumberedSpecifier("90% full"))
    }

    func testCatalogValidation() {
        let good = (0 ..< 400).map {
            LocalizationEntry(domain: .shell, kind: .string,
                              key: "k\($0)", source: "V %1$s")
        } + (0 ..< 5).map {
            LocalizationEntry(domain: .world, kind: .plurals,
                              key: "p\($0)",
                              variants: ["one": "%1$d step",
                                         "other": "%1$d steps"])
        }
        XCTAssertEqual(P.validateCatalog(good), [])
        var dup = good
        dup.append(good[0])
        XCTAssertTrue(P.validateCatalog(dup).contains {
            $0.hasPrefix("duplicate string:k0")
        })
        let badPlural = [LocalizationEntry(
            domain: .social, kind: .plurals, key: "x",
            variants: ["other": "%1$d"]
        )]
        XCTAssertTrue(P.validateCatalog(badPlural).contains {
            $0.contains("missing one/other")
        })
        XCTAssertFalse(P.validateCatalog(good,
                                         requireHeadTotals: true)
                .isEmpty)
    }

    func testPluralsAndFallback() {
        XCTAssertEqual(P.englishCategory(count: 1), "one")
        XCTAssertEqual(P.englishCategory(count: 0), "other")
        XCTAssertEqual(P.englishCategory(count: 2), "other")
        let v = ["one": "%1$d step", "other": "%1$d steps"]
        XCTAssertEqual(P.pluralVariant(v, category: "few"),
                       "%1$d steps")
        XCTAssertNil(P.pluralVariant([:], category: "one"))
        XCTAssertEqual(P.resolve(key: "a", localized: ["a": "FR"],
                                 source: ["a": "EN"]), "FR")
        XCTAssertEqual(P.resolve(key: "a", localized: [:],
                                 source: ["a": "EN"]), "EN")
        XCTAssertEqual(P.resolve(key: "a", localized: ["a": ""],
                                 source: [:]), "a")
        XCTAssertEqual(P.localeCoverage(translatedKeys: ["a"],
                                        catalogKeys: ["a", "b"]),
                       0.5, accuracy: 1e-9)
    }

    func testCoverageGuardrail() {
        let src = [(name: "A.swift", text:
            "Text(\"Log in\") Text(\"FPS\") " +
                "String(localized: \"x\") LocalizedStringKey(\"y\")")]
        let r = P.coverage(sources: src)
        XCTAssertEqual(r.localized, 2)
        XCTAssertEqual(r.hardcoded, 1)
        XCTAssertEqual(r.offenders, ["A.swift: \"Log in\""])
        XCTAssertFalse(r.passes)
        let many = [(name: "B.swift", text:
            String(repeating: "String(localized: \"x\") ",
                   count: 19) + "Text(\"Hi there\")")]
        XCTAssertTrue(P.coverage(sources: many).passes)
        XCTAssertEqual(P.textLiterals(
            in: "MyText(\"no\") Text(\"yes\")"
        ), ["yes"])
    }

    func testPseudoAndRenderKeys() {
        XCTAssertEqual(P.pseudoLocalize("Save %1$s {name}"),
                       "[Sàvè %1$s {name}]")
        XCTAssertEqual(RenderFallbackReasonPolicy
            .glesVersionTooLow(major: 2, minor: 0).messageKey,
            "render_fallback_gles_too_low")
        XCTAssertEqual(RenderFallbackReasonPolicy
            .filamentInitFailed(detail: "x").messageKey,
            "render_fallback_filament_init_failed")
        XCTAssertEqual(P.androidPseudoLocale, "en-rXA")
        XCTAssertEqual(P.minimumCoverage, 0.95, accuracy: 1e-9)
    }

    func testLoginViewLocalizationCoverage() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let loginViewURL = repoRoot.appendingPathComponent("Linkpoint/LoginView.swift")
        let loginPackChromeURL = repoRoot.appendingPathComponent("Linkpoint/LoginPackChrome.swift")

        let loginViewSource = try String(contentsOf: loginViewURL, encoding: .utf8)
        let loginResult = P.coverage(sources: [(name: "LoginView.swift", text: loginViewSource)])
        XCTAssertEqual(loginResult.hardcoded, 0, "Unexpected hardcoded Text literals in LoginView.swift: \(loginResult.offenders)")
        XCTAssertTrue(loginResult.offenders.isEmpty, "Unexpected offenders in LoginView.swift: \(loginResult.offenders)")
        XCTAssertGreaterThan(loginResult.localized, 0)
        XCTAssertTrue(loginResult.passes)

        let packChromeSource = try String(contentsOf: loginPackChromeURL, encoding: .utf8)
        let packResult = P.coverage(sources: [(name: "LoginPackChrome.swift", text: packChromeSource)])
        XCTAssertEqual(packResult.hardcoded, 0, "Unexpected hardcoded Text literals in LoginPackChrome.swift: \(packResult.offenders)")
        XCTAssertTrue(packResult.offenders.isEmpty, "Unexpected offenders in LoginPackChrome.swift: \(packResult.offenders)")
        XCTAssertGreaterThanOrEqual(packResult.localized, 4)
        XCTAssertTrue(packResult.passes)
    }

    func testLoginViewCatalogKeysHaveEnFrJaTranslations() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let loginViewSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LoginView.swift"),
            encoding: .utf8
        )
        let packChromeSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LoginPackChrome.swift"),
            encoding: .utf8
        )

        let loginKeys = Self.extractLocalizationKeys(from: loginViewSource)
        let packKeys = Self.extractLocalizationKeys(from: packChromeSource)
        XCTAssertGreaterThanOrEqual(loginKeys.count, 25, "Expected LoginView.swift to reference login catalog keys")
        XCTAssertEqual(packKeys.count, 4, "Expected LoginPackChrome.swift to reference all 4 pack header keys")

        let catalogData = try Data(contentsOf: repoRoot.appendingPathComponent("Linkpoint/Localizable.xcstrings"))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])

        let requiredLocales = ["en", "fr", "ja"]
        for key in loginKeys.union(packKeys).sorted() {
            let entry = try XCTUnwrap(strings[key] as? [String: Any], "Missing key '\(key)' in Localizable.xcstrings")
            let localizations = try XCTUnwrap(entry["localizations"] as? [String: Any], "Missing localizations for '\(key)'")
            for locale in requiredLocales {
                let localeObj = try XCTUnwrap(localizations[locale] as? [String: Any], "Missing '\(locale)' localization for '\(key)'")
                let stringUnit = try XCTUnwrap(localeObj["stringUnit"] as? [String: Any], "Missing stringUnit for '\(key)' (\(locale))")
                let value = try XCTUnwrap(stringUnit["value"] as? String, "Missing value for '\(key)' (\(locale))")
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Empty '\(locale)' value for '\(key)' in Localizable.xcstrings"
                )
            }
        }
    }

    private static func extractLocalizationKeys(from source: String) -> Set<String> {
        var keys: Set<String> = []
        let patterns = ["LocalizedStringKey(\"", "String(localized: \""]
        let chars = Array(source)
        for pattern in patterns {
            let marker = Array(pattern)
            var i = 0
            while i + marker.count <= chars.count {
                if Array(chars[i ..< (i + marker.count)]) == marker {
                    var j = i + marker.count
                    var key = ""
                    while j < chars.count, chars[j] != "\"" {
                        if chars[j] == "\\", j + 1 < chars.count {
                            key.append(chars[j + 1])
                            j += 2
                        } else {
                            key.append(chars[j])
                            j += 1
                        }
                    }
                    if !key.isEmpty {
                        keys.insert(key)
                    }
                    i = j + 1
                } else {
                    i += 1
                }
            }
        }
        return keys
    }
}
