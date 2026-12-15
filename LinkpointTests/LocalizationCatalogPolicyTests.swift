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

        // AppLocalization.string / .plural count as localized calls and all 9 UI constructs are scanned.
        let extended = [(name: "C.swift", text: """
        // Text("Ignored comment")
        /* Button("Ignored block") */
        let a = AppLocalization.string(.chatTitle, locale: locale)
        let b = AppLocalization.plural(.searchGroupMembersCount, count: 2, locale: locale)
        Text("One")
        Button("Two") {}
        Section("Three") {}
        TextField("Four", text: $x)
        Picker("Five", selection: $y) {}
        Label("Six", systemImage: "star")
        view.navigationTitle("Seven")
        view.accessibilityLabel("Eight")
        view.accessibilityHint("Nine")
        """)]
        let extReport = P.coverage(sources: extended)
        XCTAssertEqual(extReport.localized, 2)
        XCTAssertEqual(extReport.hardcoded, 9)
        XCTAssertEqual(extReport.offenders.count, 9)
        XCTAssertFalse(extReport.passes)
    }

    func testPseudoAndRenderKeys() {
        XCTAssertEqual(P.pseudoLocalize("Save %1$s {name}"),
                       "[Sàvè %1$s {name}]")
        XCTAssertEqual(RenderFallbackReasonPolicy
            .filamentInitFailed(detail: "x").messageKey,
            "render_fallback_filament_init_failed")
        XCTAssertEqual(RenderFallbackReasonPolicy.runningKey,
                       "render_fallback_running_reduced_metal")
        XCTAssertEqual(RenderFallbackReasonPolicy.engineNameKeys,
                       ["render_engine_filament_name"])
        XCTAssertEqual(RenderFallbackReasonPolicy.engineSubtitleKeys,
                       ["render_engine_filament_subtitle"])
        XCTAssertEqual(P.androidPseudoLocale, "en-rXA")
        XCTAssertEqual(P.minimumCoverage, 0.95, accuracy: 1e-9)
    }

    // MARK: - Scoped iOS Shell Localization Checks (U-63)

    private func linkpointSourceDirectory() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Linkpoint")
    }

    private func loadCatalogStrings() throws -> [String: [String: String]] {
        let url = linkpointSourceDirectory().appendingPathComponent("Localizable.xcstrings")
        let data = try Data(contentsOf: url)
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any],
            "Localizable.xcstrings must decode as a JSON dictionary"
        )
        let strings = try XCTUnwrap(
            root["strings"] as? [String: [String: Any]],
            "Localizable.xcstrings must contain a strings dictionary"
        )
        var result: [String: [String: String]] = [:]
        for (key, entry) in strings {
            var perLocale: [String: String] = [:]
            if let localizations = entry["localizations"] as? [String: [String: Any]] {
                for (lang, locEntry) in localizations {
                    if let stringUnit = locEntry["stringUnit"] as? [String: Any],
                       let value = stringUnit["value"] as? String {
                        perLocale[lang] = value
                    } else if let variations = locEntry["variations"] as? [String: Any],
                              let plural = variations["plural"] as? [String: [String: Any]],
                              let other = plural["other"],
                              let stringUnit = other["stringUnit"] as? [String: Any],
                              let value = stringUnit["value"] as? String {
                        perLocale[lang] = value
                    }
                }
            }
            result[key] = perLocale
        }
        return result
    }

    func testMigratedPrimaryViewsPassCoverageGuardrail() throws {
        let dir = linkpointSourceDirectory()
        let migratedFiles = [
            "LoginView.swift",
            "LanguageSettingsView.swift",
            "LinkpointApp.swift",
            "ViewerNoticeBannerView.swift",
            "LoginPackChrome.swift",
            "MessagesView.swift",
            "InventoryView.swift",
            "OutfitsView.swift",
            "VoiceMixerView.swift",
            "MinimapView.swift",
            "WorldMapView.swift",
            "GridSearchView.swift",
            "DesignPackShells.swift",
            "DockedSessionWindow.swift",
        ]
        XCTAssertEqual(migratedFiles.count, 14)

        let sources: [(name: String, text: String)] = try migratedFiles.map { name in
            let text = try String(
                contentsOf: dir.appendingPathComponent(name),
                encoding: .utf8
            )
            return (name: name, text: text)
        }
        let report = P.coverage(sources: sources)
        XCTAssertGreaterThan(report.localized, 0)
        XCTAssertEqual(
            report.hardcoded,
            0,
            "Unexpected hardcoded UI literals in migrated views: \(report.offenders)"
        )
        XCTAssertTrue(report.offenders.isEmpty)
        XCTAssertTrue(report.passes)

        // Verify 100% en/fr/ja catalog parity for every localization key referenced by all 16 guarded views.
        let catalog = try loadCatalogStrings()
        let localizedStringsSource = try String(
            contentsOf: dir.appendingPathComponent("LocalizedStrings.swift"),
            encoding: .utf8
        )
        let appLocalizationSource = try String(
            contentsOf: dir.appendingPathComponent("AppLocalization.swift"),
            encoding: .utf8
        )
        let typedKeyMap = Self.extractTypedKeyMap(from: localizedStringsSource)
        let coreKeyMap = Self.extractCoreKeyMap(from: appLocalizationSource)

        var allReferencedKeys: Set<String> = []
        for source in sources {
            let fileReport = P.coverage(sources: [source])
            XCTAssertGreaterThan(
                fileReport.localized,
                0,
                "Expected \(source.name) to contain localized string lookups"
            )
            XCTAssertEqual(
                fileReport.hardcoded,
                0,
                "Unexpected hardcoded UI literals in \(source.name): \(fileReport.offenders)"
            )
            let keys = Self.extractLocalizationKeys(
                from: source.text,
                typedKeyMap: typedKeyMap,
                coreKeyMap: coreKeyMap
            )
            allReferencedKeys.formUnion(keys)
        }

        XCTAssertGreaterThan(allReferencedKeys.count, 100)
        for key in allReferencedKeys.sorted() {
            let entry = try XCTUnwrap(
                catalog[key],
                "Guarded view references key '\(key)' missing from Localizable.xcstrings"
            )
            for lang in ["en", "fr", "ja"] {
                let value = try XCTUnwrap(
                    entry[lang],
                    "Guarded view key '\(key)' missing '\(lang)' translation in Localizable.xcstrings"
                )
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Guarded view key '\(key)' has empty '\(lang)' translation"
                )
            }
        }
    }

    func testCatalogNamespacesReportedSeparately() throws {
        let catalog = try loadCatalogStrings()
        let dottedKeys = Set(catalog.keys.filter { $0.contains(".") })
        let snakeCaseKeys = Set(catalog.keys.filter { !$0.contains(".") })

        XCTAssertGreaterThanOrEqual(dottedKeys.count, 350)
        XCTAssertFalse(snakeCaseKeys.isEmpty)

        for lang in ["en", "fr", "ja"] {
            let translatedDotted = Set(dottedKeys.filter { key in
                guard let value = catalog[key]?[lang] else { return false }
                return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
            XCTAssertEqual(
                P.localeCoverage(translatedKeys: translatedDotted, catalogKeys: dottedKeys),
                1.0,
                accuracy: 1e-9,
                "All dotted keys must have non-empty \(lang) translations"
            )

            let translatedSnake = Set(snakeCaseKeys.filter { key in
                guard let value = catalog[key]?[lang] else { return false }
                return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
            XCTAssertEqual(
                P.localeCoverage(translatedKeys: translatedSnake, catalogKeys: snakeCaseKeys),
                1.0,
                accuracy: 1e-9,
                "All remaining snake_case keys must have non-empty \(lang) translations"
            )
        }
    }

    func testLoginViewConsumesAllSixteenLoginKeys() throws {
        let catalog = try loadCatalogStrings()
        let coreLoginKeys = [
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
        ]
        XCTAssertEqual(coreLoginKeys.count, 16)

        let loginSource = try String(
            contentsOf: linkpointSourceDirectory().appendingPathComponent("LoginView.swift"),
            encoding: .utf8
        )
        let localAutoStartPolicySource = try String(
            contentsOf: linkpointSourceDirectory().appendingPathComponent("LocalSimulatorAutoStartPolicy.swift"),
            encoding: .utf8
        )
        let localizedStringsSource = try String(
            contentsOf: linkpointSourceDirectory().appendingPathComponent("LocalizedStrings.swift"),
            encoding: .utf8
        )
        let typedKeyMap = Self.extractTypedKeyMap(from: localizedStringsSource)
        let combinedLoginSource = loginSource + "\n" + localAutoStartPolicySource
        let consumedKeys = Self.extractLocalizationKeys(from: combinedLoginSource, typedKeyMap: typedKeyMap)
        for key in coreLoginKeys {
            XCTAssertNotNil(
                catalog[key],
                "Localizable.xcstrings must contain core login key \(key)"
            )
            XCTAssertTrue(
                consumedKeys.contains(key) || combinedLoginSource.contains("\"\(key)\""),
                "LoginView.swift must consume catalog key \(key)"
            )
        }
    }

    func testTeleportSessionLocalStatesLocalizedInFrenchAndJapanese() throws {
        let catalog = try loadCatalogStrings()
        let resolver: (String, String, Locale) -> String = { key, fallback, locale in
            let lang = locale.identifier.split(separator: "-").first.map(String.init) ?? "en"
            return catalog[key]?[lang] ?? fallback
        }

        for lang in ["fr", "ja"] {
            let store = TeleportSessionStore()
            store.localeProvider = { Locale(identifier: lang) }
            store.stringResolver = resolver

            let expectedResolving = try XCTUnwrap(catalog["session.teleport.resolving"]?[lang])
                .replacingOccurrences(of: "{destination}", with: "Sandbox")
            let started = store.startTeleportSession(destination: "Sandbox")
            XCTAssertEqual(started.statusText, expectedResolving)
            XCTAssertFalse(started.statusText.contains("Resolving "))

            let expectedFailed = try XCTUnwrap(catalog["session.teleport.failed"]?[lang])
                .replacingOccurrences(of: "{reason}", with: "Timeout")
            store.failTeleportSession(reason: "Timeout", attemptId: started.attemptId)
            XCTAssertEqual(store.session?.statusText, expectedFailed)
            XCTAssertFalse((store.session?.statusText ?? "").contains("Teleport failed:"))

            let expectedArrived = try XCTUnwrap(catalog["session.teleport.arrived"]?[lang])
            store.completeTeleportSession(regionName: "Sandbox")
            XCTAssertEqual(store.session?.statusText, expectedArrived)
            XCTAssertFalse((store.session?.statusText ?? "").contains("Arrived at destination"))

            store.clearSession()
            let expectedDestination = try XCTUnwrap(catalog["session.teleport.destination"]?[lang])
            store.updateTeleportProgress(phase: .contacting, stepPercent: 40, statusText: "...")
            XCTAssertEqual(store.session?.destination, expectedDestination)
        }
    }

    func testAllTwentyViewerNoticeKeysResolveAndRoute() throws {
        let catalog = try loadCatalogStrings()
        XCTAssertEqual(ViewerNoticeKey.allCases.count, 20)

        let resolver: (String, Locale) -> String? = { key, locale in
            let lang = locale.identifier.split(separator: "-").first.map(String.init) ?? "en"
            return catalog[key]?[lang]
        }

        let substitutions = [
            "name": "Orbital",
            "reason": "timeout",
            "status": "503",
        ]

        let queue = ViewerNoticeQueue()
        for key in ViewerNoticeKey.allCases {
            for lang in ["en", "fr", "ja"] {
                let rawTemplate = try XCTUnwrap(
                    catalog[key.rawValue]?[lang],
                    "Missing \(lang) translation for ViewerNoticeKey \(key.rawValue)"
                )
                XCTAssertFalse(rawTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                let resolved = key.localizedMessage(
                    locale: Locale(identifier: lang),
                    substitutions: substitutions,
                    resolver: resolver
                )
                XCTAssertFalse(resolved.isEmpty)
                XCTAssertFalse(resolved.contains("{name}"), "Unreplaced {name} in \(key.rawValue) (\(lang))")
                XCTAssertFalse(resolved.contains("{reason}"), "Unreplaced {reason} in \(key.rawValue) (\(lang))")
                XCTAssertFalse(resolved.contains("{status}"), "Unreplaced {status} in \(key.rawValue) (\(lang))")
            }

            let enMessage = key.localizedMessage(
                locale: Locale(identifier: "en"),
                substitutions: substitutions,
                resolver: resolver
            )
            queue.enqueue(
                ViewerNoticeItem(
                    key: key.rawValue,
                    category: key.category,
                    message: enMessage,
                    isDisconnect: key.isDisconnect
                )
            )
        }

        XCTAssertEqual(queue.items.count, 20)
        XCTAssertNotNil(queue.latest(in: .camera))
        XCTAssertNotNil(queue.latest(in: .textMode))
        XCTAssertNotNil(queue.latest(in: .session))
        XCTAssertNotNil(queue.latest(in: .chat))
        XCTAssertNotNil(queue.latest(in: .group))

        queue.dismiss(category: .camera)
        XCTAssertNil(queue.latest(in: .camera))
        XCTAssertEqual(queue.items.count, 17)

        queue.clear()
        XCTAssertTrue(queue.items.isEmpty)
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

        let localizedStringsSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Linkpoint/LocalizedStrings.swift"),
            encoding: .utf8
        )
        let typedKeyMap = Self.extractTypedKeyMap(from: localizedStringsSource)

        let loginKeys = Self.extractLocalizationKeys(from: loginViewSource, typedKeyMap: typedKeyMap)
        let packKeys = Self.extractLocalizationKeys(from: packChromeSource, typedKeyMap: typedKeyMap)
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
                let propName = String(propAfter.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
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

    private static func extractCoreKeyMap(from source: String) -> [String: String] {
        var map: [String: String] = [:]
        for rawLine in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("case "),
                  let eqRange = trimmed.range(of: " = \""),
                  let endQuote = trimmed[eqRange.upperBound...].firstIndex(of: "\"")
            else {
                continue
            }
            let caseName = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 5) ..< eqRange.lowerBound]
                .trimmingCharacters(in: .whitespaces)
            let rawValue = String(trimmed[eqRange.upperBound ..< endQuote])
            if !caseName.isEmpty && !rawValue.isEmpty {
                map[caseName] = rawValue
            }
        }
        return map
    }

    private static func extractLocalizationKeys(
        from source: String,
        typedKeyMap: [String: String] = [:],
        coreKeyMap: [String: String] = [:]
    ) -> Set<String> {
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
        for prefix in ["AppLocalization.string(", "AppLocalization.plural("] {
            let marker = Array(prefix)
            var i = 0
            while i + marker.count <= chars.count {
                if Array(chars[i ..< (i + marker.count)]) == marker {
                    var j = i + marker.count
                    while j < chars.count, chars[j].isWhitespace {
                        j += 1
                    }
                    if j < chars.count, chars[j] == "." {
                        j += 1
                        var caseName = ""
                        while j < chars.count,
                              chars[j].isLetter || chars[j].isNumber || chars[j] == "_" {
                            caseName.append(chars[j])
                            j += 1
                        }
                        if let rawKey = coreKeyMap[caseName] {
                            keys.insert(rawKey)
                        }
                    }
                    i = j
                } else {
                    i += 1
                }
            }
        }
        for prefix in ["L10n.", "LocalizedStrings."] {
            let marker = Array(prefix)
            var i = 0
            while i + marker.count <= chars.count {
                if Array(chars[i ..< (i + marker.count)]) == marker {
                    var j = i + marker.count
                    var path = ""
                    while j < chars.count,
                          chars[j].isLetter || chars[j].isNumber || chars[j] == "_" || chars[j] == "." {
                        path.append(chars[j])
                        j += 1
                    }
                    let segments = path.split(separator: ".").map(String.init)
                    if segments.count >= 2 {
                        for count in stride(from: segments.count, through: 2, by: -1) {
                            let candidate = segments.prefix(count).joined(separator: ".")
                            if let rawKey = typedKeyMap[candidate] {
                                keys.insert(rawKey)
                                break
                            }
                        }
                    }
                    i = j
                } else {
                    i += 1
                }
            }
        }
        return keys
    }
}
