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

    private static let requiredLanguages = [
        "en", "es", "fr", "de", "it", "pt-BR", "ru", "ja", "ko", "zh-Hans", "ar",
    ]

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
        "shell.login.failed_check_details",
        "shell.login.failed_could_not_connect",
        "shell.login.failed_tos_required",
        "shell.login.failed_unknown_error",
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
        "shell.login.failed_could_not_connect": ["%1$@"],
        "shell.login.failed_tos_required": ["%1$@"],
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

    private func loadLocalizedStringsSource() throws -> String {
        let url = repoRootURL()
            .appendingPathComponent("Linkpoint")
            .appendingPathComponent("LocalizedStrings.swift")
        return try String(contentsOf: url, encoding: .utf8)
    }

    private static func extractTypedKeyMap(from source: String) -> [String: String] {
        var map: [String: String] = [:]
        var stack: [String] = []
        var enumDepths: [Int] = []
        var depth = 0
        for rawLine in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let opens = line.filter { $0 == "{" }.count
            let closes = line.filter { $0 == "}" }.count
            if trimmed.hasPrefix("extension LocalizedStrings."),
               trimmed.contains("{") {
                // `extension LocalizedStrings.Shell {` — the shell
                // enums live in an extension, not nested in the
                // LocalizedStrings enum body; seed the stack with
                // the dotted path so Shell.* keys are recorded.
                let after = trimmed.dropFirst("extension ".count)
                let dotted = after.prefix {
                    $0.isLetter || $0.isNumber || $0 == "_" || $0 == "."
                }
                depth += opens - closes
                for part in dotted.split(separator: ".") {
                    stack.append(String(part))
                    enumDepths.append(depth)
                }
                continue
            }
            if let enumRange = trimmed.range(of: "enum "),
               trimmed.contains("{"),
               trimmed.hasPrefix("enum ") || trimmed.hasPrefix("public enum ") {
                let after = trimmed[enumRange.upperBound...]
                let name = String(after.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
                depth += opens - closes
                if !name.isEmpty {
                    stack.append(name)
                    enumDepths.append(depth)
                }
                continue
            }
            if let letRange = trimmed.range(of: "public static let "),
               let rawRange = trimmed.range(of: "L10nKey(rawValue: \""),
               stack.first == "LocalizedStrings" {
                let propAfter = trimmed[letRange.upperBound...]
                let propName = String(propAfter.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "`" })
                    .replacingOccurrences(of: "`", with: "")
                let valAfter = trimmed[rawRange.upperBound...]
                if let endQuote = valAfter.firstIndex(of: "\"") {
                    let rawKey = String(valAfter[..<endQuote])
                    if !propName.isEmpty && !rawKey.isEmpty {
                        let path = (stack.dropFirst() + [propName]).joined(separator: ".")
                        map[path] = rawKey
                    }
                }
            }
            depth += opens - closes
            while let top = enumDepths.last, depth < top {
                enumDepths.removeLast()
                stack.removeLast()
            }
        }
        return map
    }

    func testEveryCatalogKeyReferencedInLoginViewExistsWithEnFrJaTranslations() throws {
        let catalog = try loadCatalog()
        let source = try loadLoginViewSource()
        let typedKeyMap = Self.extractTypedKeyMap(from: try loadLocalizedStringsSource())

        var referencedKeys = Set<String>()

        // 1. Collect any raw string-literal catalog keys.
        let rawPattern = #""((?:login|shell\.login|shell\.language)\.[a-z0-9_]+|common\.save)""#
        let rawRegex = try NSRegularExpression(pattern: rawPattern)
        let fullRange = NSRange(source.startIndex ..< source.endIndex, in: source)
        for match in rawRegex.matches(in: source, range: fullRange) {
            if let keyRange = Range(match.range(at: 1), in: source) {
                referencedKeys.insert(String(source[keyRange]))
            }
        }

        // 2. Collect typed `L10n.<Path>` / `LocalizedStrings.<Path>` references.
        let typedPattern = #"\b(?:L10n|LocalizedStrings)\.([A-Z][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)+)"#
        let typedRegex = try NSRegularExpression(pattern: typedPattern)
        let helperMembers: Set<String> = ["key", "rawValue", "localized", "formatted"]
        for match in typedRegex.matches(in: source, range: fullRange) {
            guard let pathRange = Range(match.range(at: 1), in: source) else { continue }
            var parts = String(source[pathRange]).split(separator: ".").map(String.init)
            if let last = parts.last, helperMembers.contains(last) {
                parts.removeLast()
            }
            let path = parts.joined(separator: ".")
            if let rawKey = typedKeyMap[path] {
                referencedKeys.insert(rawKey)
            } else {
                XCTFail("LoginView.swift references unknown typed L10n path: \(path)")
            }
        }

        XCTAssertGreaterThanOrEqual(
            referencedKeys.count,
            25,
            "Expected LoginView.swift to reference login catalog keys"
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

        let usesTypedLocaleHelpers = source.contains(".localized(in: locale)")
            || source.contains(".formatted(in: locale")
        let pattern = #"String\(localized:[^)]*\)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let range = NSRange(source.startIndex ..< source.endIndex, in: source)
        let matches = regex.matches(in: source, range: range)

        XCTAssertTrue(
            usesTypedLocaleHelpers || !matches.isEmpty,
            "Expected locale-aware L10n helpers or String(localized:..., locale:) calls in LoginView.swift"
        )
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
