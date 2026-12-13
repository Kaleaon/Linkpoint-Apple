import Foundation
import XCTest

/// Verifies that every localization key used by `Linkpoint/LoginView.swift`
/// exists in `Linkpoint/Localizable.xcstrings` with non-empty English, French,
/// and Japanese translations, and that `LoginView.swift` resolves dynamic
/// strings against `@Environment(\.locale)`.
final class LoginLocalizationTests: XCTestCase {
    private struct StringCatalog: Decodable {
        let sourceLanguage: String
        let strings: [String: StringEntry]
    }

    private struct StringEntry: Decodable {
        let localizations: [String: Localization]?
    }

    private struct Localization: Decodable {
        let stringUnit: StringUnit?
    }

    private struct StringUnit: Decodable {
        let state: String?
        let value: String?
    }

    private static let requiredLanguages = ["en", "fr", "ja"]

    private static let expectedLoginKeys: [String] = [
        "common.save",
        "login.add_custom_grid",
        "login.avatar_name",
        "login.avatar_name_example",
        "login.cancel_adding_grid",
        "login.grid_name",
        "login.grid_name_placeholder",
        "login.login_uri",
        "login.login_uri_placeholder",
        "login.open_settings",
        "login.password",
        "login.remove_profile",
        "login.save_custom_grid",
        "login.save_profile",
        "login.saved_profile",
        "login.select_saved_profile",
        "login.toggle_logo_animation",
        "shell.language.title",
        "shell.login.appearance",
        "shell.login.authenticator_code",
        "shell.login.create_account",
        "shell.login.custom_profile",
        "shell.login.custom_start_destination",
        "shell.login.custom_start_error",
        "shell.login.custom_start_hint",
        "shell.login.custom_start_placeholder",
        "shell.login.forgot_password",
        "shell.login.grid",
        "shell.login.log_in",
        "shell.login.logging_in",
        "shell.login.password_notice",
        "shell.login.remember_name",
        "shell.login.saved_accounts",
        "shell.login.send_bug_report",
        "shell.login.send_bug_report_count",
        "shell.login.start_at",
        "shell.login.start_custom",
        "shell.login.start_custom_ellipsis",
        "shell.login.start_home",
        "shell.login.start_last_location",
        "shell.login.start_region",
        "shell.login.toggle_off",
        "shell.login.toggle_on",
        "shell.login.tos_agree",
        "shell.login.tos_read",
        "shell.login.tos_website_notice",
        "shell.login.viewer_version",
    ]

    private static let parameterizedKeys: [String: [String]] = [
        "shell.login.custom_start_destination": ["%1$@"],
        "shell.login.send_bug_report_count": ["%1$lld"],
        "shell.login.start_region": ["%1$@"],
        "shell.login.tos_read": ["%1$@"],
        "shell.login.tos_website_notice": ["%1$@"],
    ]

    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func loadCatalog() throws -> StringCatalog {
        let url = repoRootURL()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(StringCatalog.self, from: data)
    }

    private func loadLoginViewSource() throws -> String {
        let url = repoRootURL()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("LoginView.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testAllExpectedLoginKeysHaveEnFrJaTranslations() throws {
        let catalog = try loadCatalog()
        XCTAssertEqual(catalog.sourceLanguage, "en")

        for key in Self.expectedLoginKeys {
            guard let entry = catalog.strings[key] else {
                XCTFail("Missing catalog key: \(key)")
                continue
            }
            for lang in Self.requiredLanguages {
                let unit = entry.localizations?[lang]?.stringUnit
                XCTAssertEqual(
                    unit?.state,
                    "translated",
                    "Expected translated state for \(key) [\(lang)]"
                )
                let value = unit?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                XCTAssertFalse(
                    value.isEmpty,
                    "Expected non-empty translation for \(key) [\(lang)]"
                )
            }
        }
    }

    func testEveryCatalogKeyReferencedInLoginViewExistsWithEnFrJaTranslations() throws {
        let catalog = try loadCatalog()
        let source = try loadLoginViewSource()
        let pattern = #""((?:login|shell\.login|shell\.language)\.[a-z0-9_]+|common\.save)""#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(source.startIndex ..< source.endIndex, in: source)
        let matches = regex.matches(in: source, range: range)

        var referencedKeys = Set<String>()
        for match in matches {
            if let keyRange = Range(match.range(at: 1), in: source) {
                referencedKeys.insert(String(source[keyRange]))
            }
        }

        XCTAssertFalse(referencedKeys.isEmpty, "Expected LoginView.swift to reference catalog keys")
        XCTAssertEqual(
            referencedKeys.sorted(),
            Self.expectedLoginKeys.sorted(),
            "LoginView.swift referenced keys diverged from expectedLoginKeys"
        )

        for key in referencedKeys.sorted() {
            guard let entry = catalog.strings[key] else {
                XCTFail("LoginView.swift references missing catalog key: \(key)")
                continue
            }
            for lang in Self.requiredLanguages {
                let value = entry.localizations?[lang]?.stringUnit?.value?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                XCTAssertFalse(
                    value.isEmpty,
                    "LoginView.swift key \(key) is missing non-empty [\(lang)] translation"
                )
            }
        }
    }

    func testParameterizedLoginKeysPreserveFormatSpecifiersAcrossLocales() throws {
        let catalog = try loadCatalog()

        for (key, expectedSpecifiers) in Self.parameterizedKeys {
            guard let entry = catalog.strings[key] else {
                XCTFail("Missing parameterized catalog key: \(key)")
                continue
            }
            for lang in Self.requiredLanguages {
                let value = entry.localizations?[lang]?.stringUnit?.value ?? ""
                for specifier in expectedSpecifiers {
                    XCTAssertTrue(
                        value.contains(specifier),
                        "Expected \(key) [\(lang)] to contain format specifier \(specifier), got: \(value)"
                    )
                }
            }
        }
    }

    func testLoginViewReadsEnvironmentLocaleAndAvoidsBareStringLocalized() throws {
        let source = try loadLoginViewSource()
        XCTAssertTrue(
            source.contains("@Environment(\\.locale)"),
            "LoginView.swift must read @Environment(\\.locale) for live pre-login language switching"
        )

        let pattern = #"String\(localized:[^)]*\)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(source.startIndex ..< source.endIndex, in: source)
        let matches = regex.matches(in: source, range: range)

        XCTAssertFalse(matches.isEmpty, "Expected locale-aware String(localized:..., locale:) calls in LoginView.swift")
        for match in matches {
            guard let matchRange = Range(match.range, in: source) else { continue }
            let call = String(source[matchRange])
            XCTAssertTrue(
                call.contains("locale:"),
                "Found bare String(localized:) call without locale in LoginView.swift: \(call)"
            )
        }
    }
}
