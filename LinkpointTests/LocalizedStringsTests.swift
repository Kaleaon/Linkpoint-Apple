import Foundation
import SwiftUI
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class LocalizedStringsTests: XCTestCase {
    private static let supportedLocales = [
        "en", "es", "fr", "de", "it", "pt-BR", "ru", "ja", "ko", "zh-Hans", "ar",
    ]
    private static let samplePlaceholders: [String: String] = [
        "amount": "250",
        "destination": "Ahern",
        "name": "Resident One",
        "reason": "Region offline",
        "state": "enabled",
        "status": "connected",
        "target": "Parcel Alpha",
    ]

    private func loadCatalogStrings() throws -> [String: Any]? {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let catalogURL = repoRoot.appendingPathComponent("Linkpoint/Localizable.xcstrings")
        guard FileManager.default.fileExists(atPath: catalogURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: catalogURL)
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return root?["strings"] as? [String: Any]
    }

    private func catalogValue(
        strings: [String: Any],
        key: String,
        locale: String
    ) -> String? {
        guard
            let entry = strings[key] as? [String: Any],
            let localizations = entry["localizations"] as? [String: Any],
            let locEntry = localizations[locale] as? [String: Any]
        else {
            return nil
        }
        if let unit = locEntry["stringUnit"] as? [String: Any],
           let value = unit["value"] as? String {
            return value
        }
        // Plural entries carry variations instead of a plain
        // stringUnit (session 1640: upload_* plurals read as
        // missing in every locale). The `other` variant is
        // the parity representative; fall back to any variant
        // in sorted order so a locale without `other` still
        // proves presence.
        guard
            let variations = locEntry["variations"] as? [String: Any],
            let plural = variations["plural"] as? [String: Any]
        else {
            return nil
        }
        for quantity in ["other"] + plural.keys.sorted() {
            if let variant = plural[quantity] as? [String: Any],
               let unit = variant["stringUnit"] as? [String: Any],
               let value = unit["value"] as? String {
                return value
            }
        }
        return nil
    }

    private func extractPlaceholders(from text: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: #"\{([a-zA-Z_][a-zA-Z0-9_]*)\}"#) else {
            return []
        }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        var found: Set<String> = []
        for match in regex.matches(in: text, range: range) {
            if let r = Range(match.range(at: 1), in: text) {
                found.insert(String(text[r]))
            }
        }
        return found
    }

    func testKeywordCatalogKeys() {
        // Session 1516: remaining keyword labels joined
        // the catalog; typed keys stay unique and in
        // the Sound inventory (catalog parity for all
        // 11 locales is covered by the allKeys test).
        let keywordKeys: [L10nKey] = [
            L10n.Shell.Sound.keywordBadge,
            L10n.Shell.Sound.keywordBadgeAccessibility,
            L10n.Shell.Sound.keywordList,
            L10n.Shell.Sound.keywordListPrompt,
            L10n.Shell.Sound.keywordPreviewMessage,
            L10n.Shell.Sound.keywordPreviewPrompt,
            L10n.Shell.Sound.keywordStyleAmber,
            L10n.Shell.Sound.keywordStyleError,
            L10n.Shell.Sound.keywordStylePrimary,
            L10n.Shell.Sound.keywordStyleTertiary,
        ]
        XCTAssertEqual(
            Set(keywordKeys.map(\.rawValue)).count,
            keywordKeys.count
        )
        for key in keywordKeys {
            XCTAssertTrue(
                L10n.Shell.Sound.allKeys.contains(key),
                "Missing Sound inventory entry \(key.rawValue)"
            )
            XCTAssertTrue(
                key.rawValue.hasPrefix("shell.sound.keyword_")
            )
        }
    }

    func testOutfitVerbatimCatalogKeys() {
        // Session 1517: ternary/notice strings Stitch's
        // OutfitsView migration left verbatim joined the
        // catalog (11-locale parity is covered by the
        // allKeys catalog test).
        let outfitKeys: [L10nKey] = [
            L10n.Shell.Outfits.noMatchingWearables,
            L10n.Shell.Outfits.noPinnedOutfits,
            L10n.Shell.Outfits.noWearableItemsLoaded,
            L10n.Shell.Outfits.openWorldViewportForThumbnail,
            L10n.Shell.Outfits.pinToLookbookTop,
            L10n.Shell.Outfits.pinToTop,
            L10n.Shell.Outfits.replaceOutfitItemsDetail,
            L10n.Shell.Outfits.switchToListView,
            L10n.Shell.Outfits.switchToLookbookGridView,
            L10n.Shell.Outfits.unpin,
            L10n.Shell.Outfits.unpinFromLookbookTop,
            L10n.Shell.Outfits.updateActiveOutfitDetail,
        ]
        XCTAssertEqual(
            Set(outfitKeys.map(\.rawValue)).count,
            outfitKeys.count
        )
        for key in outfitKeys {
            XCTAssertTrue(
                L10n.Shell.Outfits.allKeys.contains(key),
                "Missing Outfits inventory entry \(key.rawValue)"
            )
            XCTAssertTrue(
                key.rawValue.hasPrefix("shell.outfits.")
            )
        }
    }

    func testTypedKeyInventoryCountsAndUniqueness() {
        XCTAssertEqual(LocalizedStrings.coreKeys.count, 496)
        XCTAssertFalse(LocalizedStrings.shellKeys.isEmpty)
        XCTAssertEqual(
            LocalizedStrings.allKeys.count,
            LocalizedStrings.coreKeys.count + LocalizedStrings.shellKeys.count
        )
        let uniqueRawValues = Set(LocalizedStrings.allKeys.map(\.rawValue))
        XCTAssertEqual(uniqueRawValues.count, LocalizedStrings.allKeys.count)
        XCTAssertEqual(LocalizedStrings.placeholderKeys.count, 18)
    }

    func testAllTypedKeysExistInCatalogWithEnFrJaParity() throws {
        guard let strings = try loadCatalogStrings() else {
            throw XCTSkip("Localizable.xcstrings not accessible via #filePath in this test environment")
        }

        for typedKey in LocalizedStrings.allKeys {
            let key = typedKey.rawValue
            XCTAssertNotNil(strings[key], "Typed key '\(key)' missing from Localizable.xcstrings")

            var placeholdersByLocale: [String: Set<String>] = [:]
            for loc in Self.supportedLocales {
                let value = catalogValue(strings: strings, key: key, locale: loc)
                XCTAssertNotNil(value, "Missing '\(loc)' localization for '\(key)'")
                if let value {
                    XCTAssertFalse(
                        value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        "Empty '\(loc)' localization for '\(key)'"
                    )
                    placeholdersByLocale[loc] = extractPlaceholders(from: value)
                }
            }
            if let enPH = placeholdersByLocale["en"] {
                for loc in Self.supportedLocales where loc != "en" {
                    XCTAssertEqual(
                        placeholdersByLocale[loc],
                        enPH,
                        "\(loc) placeholder mismatch for '\(key)'"
                    )
                }
            }
        }
    }

    func testPlaceholderSubstitutionCoversAll18CoreKeysAcrossLocales() throws {
        guard let strings = try loadCatalogStrings() else {
            throw XCTSkip("Localizable.xcstrings not accessible via #filePath in this test environment")
        }

        for typedKey in LocalizedStrings.placeholderKeys {
            let key = typedKey.rawValue
            for loc in Self.supportedLocales {
                let template = try XCTUnwrap(
                    catalogValue(strings: strings, key: key, locale: loc),
                    "Missing '\(loc)' template for placeholder key '\(key)'"
                )
                let expectedVars = extractPlaceholders(from: template)
                XCTAssertFalse(expectedVars.isEmpty, "Expected placeholders in '\(key)' (\(loc))")

                let rendered = template.substitutingPlaceholders(Self.samplePlaceholders)
                for variable in expectedVars {
                    XCTAssertFalse(
                        rendered.contains("{\(variable)}"),
                        "Unsubstituted '{\(variable)}' remaining in '\(key)' (\(loc)): \(rendered)"
                    )
                    if let expectedValue = Self.samplePlaceholders[variable] {
                        XCTAssertTrue(
                            rendered.contains(expectedValue),
                            "Substituted value '\(expectedValue)' missing in '\(key)' (\(loc)): \(rendered)"
                        )
                    }
                }
            }
        }
    }

    func testPlaceholderSubstitutionKeepsUnknownVariablesLiteralAndSinglePass() {
        let template = "Transfer {amount} to {target} ({unknown})"
        let rendered = template.substitutingPlaceholders(["amount": "L$50", "target": "Alice"])
        XCTAssertEqual(rendered, "Transfer L$50 to Alice ({unknown})")

        // Replacement values containing placeholder syntax must not be re-expanded.
        let nested = "{name} -> {target}"
        let singlePass = nested.substitutingPlaceholders(["name": "{target}", "target": "Bob"])
        XCTAssertEqual(singlePass, "{target} -> Bob")

        // Empty map leaves template untouched.
        XCTAssertEqual(template.substitutingPlaceholders([:]), template)

        // Legacy substitutingName(_:) delegates cleanly.
        XCTAssertEqual("Welcome, {name}".substitutingName("Aoi"), "Welcome, Aoi")
        XCTAssertEqual("Bienvenue, {name}".substitutingName("Aoi"), "Bienvenue, Aoi")
        XCTAssertEqual("ようこそ、{name}".substitutingName("Aoi"), "ようこそ、Aoi")
    }

    func testExplicitLocaleResolutionAndFormatting() {
        let en = Locale(identifier: "en")
        let fr = Locale(identifier: "fr")
        let ja = Locale(identifier: "ja")

        let enSystem = L10n.Shell.Language.systemDefault.localized(in: en)
        let frSystem = L10n.Shell.Language.systemDefault.localized(in: fr)
        let jaSystem = L10n.Shell.Language.systemDefault.localized(in: ja)

        XCTAssertFalse(enSystem.isEmpty)
        XCTAssertFalse(frSystem.isEmpty)
        XCTAssertFalse(jaSystem.isEmpty)

        #if !canImport(LinkpointCore) && canImport(UIKit)
            XCTAssertEqual(enSystem, "System language")
            XCTAssertEqual(frSystem, "Langue du système")
            XCTAssertEqual(jaSystem, "システム言語")

            XCTAssertEqual(L10n.Common.cancel.localized(in: en), "Cancel")
            // Session 1535: movement-pad labels. Mirror cycle 791
            // (Android 2a53c48f): forward/back use the movement-action
            // keys like turn/strafe, not navigation Common keys.
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveForward.localized(in: en), "Move Forward")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveBackward.localized(in: en), "Move Backward")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveForward.localized(in: fr), "Avancer")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveBackward.localized(in: fr), "Reculer")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveForward.localized(in: ja), "\u{524d}\u{9032}")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.moveBackward.localized(in: ja), "\u{5f8c}\u{9000}")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.turnLeft.localized(in: en), "Turn Left")
            XCTAssertEqual(L10n.Shell.Typed.WorldAction.strafeRight.localized(in: en), "Strafe Right")
            XCTAssertEqual(L10n.Shell.WorldControls.runOn.localized(in: en), "Run on")
            XCTAssertEqual(L10n.Shell.WorldControls.runOff.localized(in: en), "Run off")
            XCTAssertEqual(L10n.Shell.WorldControls.switchToDPad.localized(in: en), "Switch to D-Pad")
            XCTAssertEqual(
                L10n.Shell.WorldControls.switchToTouchJoystick.localized(in: en),
                "Switch to Touch Joystick"
            )
            XCTAssertEqual(
                L10n.Shell.WorldControls.padButtonHint.localized(in: en),
                "Double-tap to step, or touch and hold to move continuously."
            )
            // Mirror cycle 788: EEP slider + local-region entity labels (Android 5cea9ecc).
            XCTAssertEqual(L10n.Shell.Ui.eepSliderSunAzimuth.localized(in: en), "Sun Azimuth")
            XCTAssertEqual(L10n.Shell.Ui.eepSliderWaveSpeed.localized(in: en), "Wave Speed")
            XCTAssertEqual(
                L10n.Shell.Ui.eepSliderDayLengthHours.formatted(in: en, values: ["hours": "24"]),
                "24 hrs"
            )
            XCTAssertEqual(L10n.Shell.LocalRegion.entityLoginUrl.localized(in: en), "Login URL")
            XCTAssertEqual(L10n.Shell.LocalRegion.entityInviteCode.localized(in: en), "Invite code")
            // Mirror cycle 789: region-restart unnamed-landmark
            // fallback (Android 119df818), exact values.
            XCTAssertEqual(L10n.Shell.RegionRestart.landmarkFallbackName.localized(in: en), "Landmark")
            XCTAssertEqual(L10n.Shell.RegionRestart.landmarkFallbackName.localized(in: fr), "Repère")
            XCTAssertEqual(L10n.Shell.RegionRestart.landmarkFallbackName.localized(in: ja), "ランドマーク")
            // Mirror cycle 790: shape-editor category labels
            // (Android ffef99ec), exact values.
            XCTAssertEqual(L10n.Shell.ShapeStudio.categoryBody.localized(in: en), "Body")
            XCTAssertEqual(L10n.Shell.ShapeStudio.categoryTorso.localized(in: en), "Torso")
            XCTAssertEqual(L10n.Shell.ShapeStudio.categoryHead.localized(in: fr), "Tête")
            XCTAssertEqual(L10n.Shell.ShapeStudio.categoryEyes.localized(in: ja), "目")
            XCTAssertEqual(L10n.Shell.ShapeStudio.categoryLegs.localized(in: ja), "脚")
            // Mirror cycle 954: Shape XML menu a11y label
            // (was hardcoded English in the sheet).
            XCTAssertEqual(L10n.Shell.ShapeStudio.shapeXmlMenuA11y.localized(in: en), "Shape XML menu")
            XCTAssertEqual(L10n.Shell.ShapeStudio.shapeXmlMenuA11y.localized(in: fr), "Menu XML de silhouette")
            XCTAssertEqual(L10n.Shell.ShapeStudio.shapeXmlMenuA11y.localized(in: ja), "シェイプXMLメニュー")
            XCTAssertTrue(L10n.Shell.ShapeStudio.allKeys.contains(L10n.Shell.ShapeStudio.shapeXmlMenuA11y))
            // Mirror cycle 792: prim flag toggle labels
            // (Android c95240b4), exact values.
            XCTAssertEqual(L10n.Shell.BuildStudio.phantom.localized(in: Locale(identifier: "de")), "Phantom")
            XCTAssertEqual(L10n.Shell.BuildStudio.phantom.localized(in: Locale(identifier: "ru")), "Фантомный")
            XCTAssertEqual(L10n.Shell.BuildStudio.temporary.localized(in: Locale(identifier: "ru")), "Временный")
            XCTAssertEqual(L10n.Shell.BuildStudio.temporary.localized(in: en), "Temporary")
            // Mirror cycle 793: bug-report GitHub-opened
            // status notices (Android 175d781e), exact values.
            XCTAssertEqual(
                L10n.Shell.Diagnostics.openedGithubPrefilled.localized(in: en),
                "Opened pre-filled GitHub issue on Kaleaon/Linkpoint-Apple."
            )
            XCTAssertEqual(
                L10n.Shell.Diagnostics.openedGithubReportCopied.localized(in: fr),
                "Issue GitHub ouverte sur Kaleaon/Linkpoint-Apple (rapport complet copié dans le presse-papiers)."
            )
            XCTAssertEqual(
                L10n.Shell.Diagnostics.openedGithubFingerprintCopied
                    .formatted(in: en, values: ["v1": "abc123"]),
                "Opened GitHub issue for abc123 (full report copied to clipboard)."
            )
            XCTAssertEqual(
                L10n.Shell.Diagnostics.openedGithubFingerprintMarkdown
                    .formatted(in: ja, values: ["v1": "abc123"]),
                "abc123 の GitHub イシューを開きました（Markdown 全体をコピー）。"
            )
            // Mirror cycle 794: canonical layout badge
            // (Android 2b85f794), exact values.
            XCTAssertEqual(L10n.Shell.Appearance.canonicalBadge.localized(in: en), "Canonical")
            XCTAssertEqual(L10n.Shell.Appearance.canonicalBadge.localized(in: fr), "Canonique")
            XCTAssertEqual(L10n.Shell.Appearance.canonicalBadge.localized(in: ja), "標準")
            XCTAssertEqual(L10n.Common.cancel.localized(in: fr), "Annuler")
            XCTAssertEqual(L10n.Common.cancel.localized(in: ja), "キャンセル")

            let frTeleport = L10n.Session.teleportFailed.formatted(
                in: fr,
                values: ["reason": "Délai dépassé"]
            )
            XCTAssertTrue(frTeleport.contains("Délai dépassé"))
            XCTAssertFalse(frTeleport.contains("{reason}"))

            let jaTeleport = L10n.Session.teleportFailed.formatted(
                in: ja,
                values: ["reason": "タイムアウト"]
            )
            XCTAssertTrue(jaTeleport.contains("タイムアウト"))
            XCTAssertFalse(jaTeleport.contains("{reason}"))
        #endif
    }

    // Mirror cycle 785 (Android bb13eebb): MCP clipboard labels and
    // copied/rotated notices resolve in the environment locale.
    func testMcpClipboardNoticeLocalization() {
        let en = Locale(identifier: "en")
        let de = Locale(identifier: "de")
        #if !canImport(LinkpointCore) && canImport(UIKit)
            XCTAssertEqual(
                L10n.Shell.Mcp.clipboardLabelConnectionBlock.localized(in: en),
                "MCP connection block"
            )
            XCTAssertEqual(
                L10n.Shell.Mcp.copiedNotice.formatted(
                    in: en,
                    values: ["label": "MCP connection block"]
                ),
                "MCP connection block copied to clipboard"
            )
            XCTAssertEqual(
                L10n.Shell.Mcp.copiedNotice.formatted(
                    in: de,
                    values: ["label": L10n.Shell.Mcp.clipboardLabelClientJson.localized(in: de)]
                ),
                "MCP-Client-JSON in Zwischenablage kopiert"
            )
            XCTAssertEqual(
                L10n.Shell.Mcp.bearerTokenRotatedNotice.localized(in: en),
                "Bearer token rotated"
            )
        #endif
    }
}

/// Mirror cycle 820 (iOS): Traveller fallback name vectors,
/// mirroring Android ae0ffcbd semantics.
final class TravellerFallbackNameLabelsTests: XCTestCase {
    func testNonBlankNameTrimmedVerbatim() {
        let resolved = TravellerFallbackNameLabels.resolve(
            displayName: "  Kal  "
        ) { _ in "Voyageur" }
        XCTAssertEqual(resolved, "Kal")
    }

    func testBlankNameUsesLocalizedFallback() {
        for blank in [nil, "", "   ", "\n\t"] as [String?] {
            let resolved = TravellerFallbackNameLabels.resolve(
                displayName: blank
            ) { _ in "Voyageur" }
            XCTAssertEqual(resolved, "Voyageur")
        }
    }

    func testBlankCatalogDegradesToEnglish() {
        let resolved = TravellerFallbackNameLabels.resolve(
            displayName: ""
        ) { _ in "  " }
        XCTAssertEqual(resolved, "Traveller")
    }

    func testRawKeyCatalogDegradesToEnglish() {
        for raw in [
            "shell.world.traveller_fallback_name",
            "world_traveller_fallback_name",
        ] {
            let resolved = TravellerFallbackNameLabels.resolve(
                displayName: nil
            ) { _ in raw }
            XCTAssertEqual(resolved, "Traveller")
        }
    }

    func testLocalizedFallbackTrimmed() {
        let resolved = TravellerFallbackNameLabels.resolve(
            displayName: ""
        ) { _ in "  Reisender\n" }
        XCTAssertEqual(resolved, "Reisender")
    }
}

/// Mirror cycle 822 (iOS): planet viewport VoiceOver label
/// vectors, mirroring Android `c2bf41dc` semantics.
final class PlanetViewportDescriptionLabelsTests: XCTestCase {
    private typealias Labels = PlanetViewportDescriptionLabels

    private func resolve(
        _ name: String?,
        unnamed: String,
        named: String
    ) -> String {
        Labels.resolve(planetName: name) { key in
            key.rawValue == Labels.namedKey.rawValue ? named : unnamed
        }
    }

    func testNamedSubstitutesTrimmedName() {
        XCTAssertEqual(
            resolve("  Aurora  ", unnamed: "U", named: "Vue : %1$@"),
            "Vue : Aurora"
        )
    }

    func testBlankNameSelectsUnnamed() {
        XCTAssertEqual(resolve("   ", unnamed: "U", named: "N %1$@"), "U")
        XCTAssertEqual(resolve(nil, unnamed: "U", named: "N %1$@"), "U")
    }

    func testLegacyAndroidPlaceholderAccepted() {
        XCTAssertEqual(
            resolve("Aurora", unnamed: "U", named: "Vista: %1$s"),
            "Vista: Aurora"
        )
    }

    func testNamePercentIsLiteralNotSpecifier() {
        XCTAssertEqual(
            resolve("100%@ %1$@", unnamed: "U", named: "P: %1$@"),
            "P: 100%@ %1$@"
        )
    }

    func testTemplateWithoutPlaceholderDegradesKeepingName() {
        XCTAssertEqual(
            resolve("Aurora", unnamed: "U", named: "Planet view"),
            "3D planet viewport: Aurora"
        )
    }

    func testDoubleOrStraySpecifierDegrades() {
        XCTAssertEqual(
            resolve("Aurora", unnamed: "U", named: "%1$@ %1$@"),
            "3D planet viewport: Aurora"
        )
        XCTAssertEqual(
            resolve("Aurora", unnamed: "U", named: "100%% %1$@"),
            "3D planet viewport: Aurora"
        )
    }

    func testRawKeyAndBlankDegradeToEnglish() {
        XCTAssertEqual(
            resolve(
                "Aurora",
                unnamed: "U",
                named: "planet_viewport_content_description_named"
            ),
            "3D planet viewport: Aurora"
        )
        XCTAssertEqual(
            resolve("", unnamed: "  ", named: "N %1$@"),
            "3D planet viewport"
        )
        XCTAssertEqual(
            resolve(
                nil,
                unnamed: "shell.world.planet_viewport_content_description",
                named: "N %1$@"
            ),
            "3D planet viewport"
        )
    }

    func testUnnamedWithSpecifierDegrades() {
        XCTAssertEqual(
            resolve(nil, unnamed: "View %1$@", named: "N %1$@"),
            "3D planet viewport"
        )
    }
}

/// Session 1648 (iOS): expanded/collapsed VoiceOver state
/// vectors, mirroring Android `19487cf3` semantics.
final class ExpandableStateLabelsTests: XCTestCase {
    private typealias Labels = ExpandableStateLabels

    private func resolve(
        _ expanded: Bool,
        expandedValue: String,
        collapsedValue: String
    ) -> String {
        Labels.resolve(expanded: expanded) { key in
            key.rawValue == Labels.expandedKey.rawValue
                ? expandedValue : collapsedValue
        }
    }

    func testLocalizedPairSelectsByState() {
        XCTAssertEqual(
            resolve(true, expandedValue: "Déplié", collapsedValue: "Replié"),
            "Déplié"
        )
        XCTAssertEqual(
            resolve(false, expandedValue: "Déplié", collapsedValue: "Replié"),
            "Replié"
        )
    }

    func testValuesAreTrimmed() {
        XCTAssertEqual(
            resolve(true, expandedValue: "  Déplié  ", collapsedValue: "Replié"),
            "Déplié"
        )
    }

    func testBlankSideDegradesPairToEnglish() {
        XCTAssertEqual(
            resolve(true, expandedValue: "  ", collapsedValue: "Replié"),
            "Expanded"
        )
        XCTAssertEqual(
            resolve(false, expandedValue: "  ", collapsedValue: "Replié"),
            "Collapsed"
        )
    }

    func testRawKeysDegradePairToEnglish() {
        XCTAssertEqual(
            resolve(
                false,
                expandedValue: "a11y_state_expanded",
                collapsedValue: "shell.accessibility.state_collapsed"
            ),
            "Collapsed"
        )
    }

    func testIdenticalPairDegradesToDistinctEnglish() {
        XCTAssertEqual(
            resolve(true, expandedValue: "Open", collapsedValue: "Open"),
            "Expanded"
        )
        XCTAssertEqual(
            resolve(false, expandedValue: "Open", collapsedValue: "Open"),
            "Collapsed"
        )
    }

    func testSpecifierValueDegrades() {
        XCTAssertEqual(
            resolve(true, expandedValue: "%1$@", collapsedValue: "Replié"),
            "Expanded"
        )
    }
}

final class ChatSenderHeaderLabelsTests: XCTestCase {
    private func entry(
        fromName: String, outgoing: Bool, text: String = "hi"
    ) -> AccessibleChatEntry {
        AccessibleChatEntry(
            id: 1, kind: .local, fromName: fromName,
            fromId: nil, text: text, outgoing: outgoing, chatType: 1
        )
    }

    func testEnglishDefaultsPreserveHeadersAndRow() {
        XCTAssertEqual(
            AccessibleControlsDefaults.formatChatSenderHeader(
                entry: entry(fromName: "Alice", outgoing: false)
            ),
            "Incoming · Alice"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatChatSenderHeader(
                entry: entry(fromName: "You", outgoing: true)
            ),
            "You"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatChatRowAnnouncement(
                entry: entry(fromName: "Alice", outgoing: false),
                formattedTime: "12:00"
            ),
            "Incoming · Alice, 12:00: hi"
        )
    }

    func testLocalizedLabelsRenderLiterally() {
        var labels = ChatSenderHeaderLabels.english
        labels.youSender = "Du"
        labels.incomingSender = "Eingehend"
        labels.senderHeader = "%2$@ (%1$@)"
        labels.rowAnnouncement = "%2$@ | %1$@ | %3$@"
        // A placeholder-shaped name/body is never a specifier.
        let e = entry(
            fromName: "Alice %2$@", outgoing: false, text: "yo %1$@"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatChatSenderHeader(
                entry: e, labels: labels
            ),
            "Alice %2$@ (Eingehend)"
        )
        XCTAssertEqual(
            AccessibleControlsDefaults.formatChatRowAnnouncement(
                entry: e, formattedTime: "12:00", labels: labels
            ),
            "12:00 | Alice %2$@ (Eingehend) | yo %1$@"
        )
    }

    func testDegradationRawKeysIdenticalPairAndLegacy() {
        let raw = ChatSenderHeaderLabels.resolve { $0.rawValue }
        XCTAssertEqual(raw, .english)
        let identical = ChatSenderHeaderLabels.resolve { key in
            switch key {
            case L10n.Shell.Chat.announceYouSender,
                 L10n.Shell.Chat.announceIncomingSender:
                return "Same"
            case L10n.Shell.Chat.announceSenderHeader:
                return "%1$s · %2$s"
            default:
                return "no placeholders"
            }
        }
        XCTAssertEqual(identical.youSender, "You")
        XCTAssertEqual(identical.incomingSender, "Incoming")
        // Legacy Android %N$s spelling accepted and normalized.
        XCTAssertEqual(identical.senderHeader, "%1$@ · %2$@")
        // Placeholder-less row template degrades, keeping body.
        XCTAssertEqual(
            identical.rowAnnouncement, "%1$@, %2$@: %3$@"
        )
    }
}

// Mirror cycle 833 (iOS, landed s1662): announcement
// plural labels.
final class ChatAnnouncementPluralLabelsTests: XCTestCase {
    func testEnglishSingularAndPluralAllFive() {
        let labels = ChatAnnouncementPluralLabels.english
        XCTAssertEqual(
            labels.newMessagesLatest(
                count: 1, sender: "Ada", body: "hi"
            ),
            "1 new message. Latest from Ada: hi"
        )
        XCTAssertEqual(
            labels.newMessagesLatest(
                count: 3, sender: "Ada", body: "hi"
            ),
            "3 new messages. Latest from Ada: hi"
        )
        XCTAssertEqual(
            labels.newGroupMessagesLatest(
                count: 1, sender: "Ada", body: "hi"
            ),
            "1 new group message. Latest from Ada: hi"
        )
        XCTAssertEqual(
            labels.newGroupMessagesLatestIn(
                count: 2, group: "Builders",
                sender: "Ada", body: "hi"
            ),
            "2 new group messages. Latest in Builders "
                + "from Ada: hi"
        )
        XCTAssertEqual(
            labels.newConferenceMessagesLatest(
                count: 1, sender: "Ada", body: "hi"
            ),
            "1 new conference message. Latest from Ada: hi"
        )
        XCTAssertEqual(
            labels.newConferenceMessagesLatestIn(
                count: 4, conference: "Ops",
                sender: "Ada", body: "hi"
            ),
            "4 new conference messages. Latest in Ops "
                + "from Ada: hi"
        )
    }

    func testNegativeCountClampsToZeroPlural() {
        XCTAssertEqual(
            ChatAnnouncementPluralLabels.english
                .newMessagesLatest(
                    count: -2, sender: "Ada", body: "hi"
                ),
            "0 new messages. Latest from Ada: hi"
        )
    }

    func testLocalizedResolvesCatalogPlural() {
        // Raw-catalog resolution in the test runner
        // (AppLocalization.plural); de one/other differ.
        let labels = ChatAnnouncementPluralLabels
            .localized(in: Locale(identifier: "de"))
        let one = labels.newMessagesLatest(
            count: 1, sender: "Ada", body: "hi"
        )
        let many = labels.newMessagesLatest(
            count: 3, sender: "Ada", body: "hi"
        )
        XCTAssertTrue(one.contains("Ada"))
        XCTAssertTrue(one.contains("hi"))
        XCTAssertTrue(many.contains("3"))
        XCTAssertNotEqual(one, many)
        XCTAssertFalse(one.contains("%"))
        XCTAssertFalse(many.contains("%"))
    }

    func testPlaceholderShapedBodyDegradesToEnglish() {
        // A body carrying a positional specifier must stay
        // literal, never be rescanned as a format token.
        let labels = ChatAnnouncementPluralLabels
            .localized(in: Locale(identifier: "de"))
        XCTAssertEqual(
            labels.newMessagesLatest(
                count: 2, sender: "Ada", body: "%2$@"
            ),
            "2 new messages. Latest from Ada: %2$@"
        )
    }
}

final class GridConsoleSeverityLabelsTests: XCTestCase {
    func testEnglishVerbatimAndroid() {
        let e = GridConsoleSeverityLabels.english
        XCTAssertEqual(e.label(for: .info), "INFO")
        XCTAssertEqual(e.label(for: .warn), "WARN")
        XCTAssertEqual(e.label(for: .error), "ERROR")
    }

    func testResolveUsesLocalizedValues() {
        let labels = GridConsoleSeverityLabels.resolve {
            $0 == L10n.GridConsole.severityWarn
                ? "WARNUNG" : "x"
        }
        XCTAssertEqual(labels.warn, "WARNUNG")
        XCTAssertEqual(labels.info, "x")
    }

    func testResolveDegradesPerFieldToEnglish() {
        for bad in ["", "  ",
                    "gridconsole.severity_info",
                    "dest_grid_console_severity_info",
                    "INFO %1$@", "INFO {level}",
                    "INFO\u{0007}", "INFO\u{FFFD}"] {
            let labels = GridConsoleSeverityLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels,
                GridConsoleSeverityLabels.english
            )
        }
    }
}

final class ParcelFallbackLabelsTests: XCTestCase {
    func testEnglishFallbacksAndroid() {
        let e = ParcelFallbackLabels.english
        XCTAssertEqual(e.title(parcelName: ""), "Parcel")
        XCTAssertEqual(
            e.title(parcelName: "  \n "), "Parcel"
        )
        XCTAssertEqual(
            e.title(parcelName: "Ahern"), "Ahern"
        )
        XCTAssertEqual(
            e.name(parcelName: "", localId: 42),
            "Parcel #42"
        )
        XCTAssertEqual(
            e.name(parcelName: " ", localId: 7),
            "Parcel #7"
        )
        XCTAssertEqual(
            e.name(parcelName: "Ahern", localId: 42),
            "Ahern"
        )
    }

    func testResolveUsesLocalizedTemplate() {
        let labels = ParcelFallbackLabels.resolve {
            $0 == L10n.Parcel.parcelFallbackWithId
                ? "Parzelle #%1$lld" : "Parzelle"
        }
        XCTAssertEqual(labels.fallback, "Parzelle")
        XCTAssertEqual(
            labels.name(parcelName: "", localId: 3),
            "Parzelle #3"
        )
    }

    func testResolveDegradesBadTemplateToEnglish() {
        for bad in ["", "parcel.fallback_with_id",
                    "settings_parcel_admin_parcel"
                        + "_fallback_with_id",
                    "Parcel", "Parcel %1$@",
                    "Parcel %1$lld %1$lld",
                    "Parcel #%1$lld\u{FFFD}"] {
            let labels = ParcelFallbackLabels
                .resolve { _ in bad }
            XCTAssertEqual(
                labels.fallbackWithId, "Parcel #%1$lld"
            )
        }
    }
}

final class TextureRefreshLabelsTests: XCTestCase {
    func testEnglishDefaultsMatchAndroid() {
        let labels = TextureRefreshLabels.english
        XCTAssertEqual(labels.action, "Texture Refresh")
        XCTAssertEqual(
            labels.noTextures, "No textures to refresh"
        )
        XCTAssertEqual(labels.avatarTitle, "Refresh Textures")
        XCTAssertEqual(
            labels.avatarSubtitle,
            "Reload your avatar and worn attachment textures"
        )
    }

    func testStatusZeroAndNegativeReadNoTextures() {
        let labels = TextureRefreshLabels.english
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            labels.status(count: 0, locale: en),
            "No textures to refresh"
        )
        XCTAssertEqual(
            labels.status(count: -3, locale: en),
            "No textures to refresh"
        )
    }

    func testStatusPluralEnglish() {
        let labels = TextureRefreshLabels.english
        let en = Locale(identifier: "en")
        XCTAssertEqual(
            labels.status(count: 1, locale: en),
            "Refreshed 1 texture"
        )
        XCTAssertEqual(
            labels.status(count: 3, locale: en),
            "Refreshed 3 textures"
        )
    }

    func testResolveUsesLocalizedValues() {
        let values: [String: String] = [
            "world_action_texture_refresh":
                "Texturen aktualisieren",
            "world_action_status_no_textures_to_refresh":
                "Keine Texturen zum Aktualisieren",
            "shell.avatar_health.refresh_textures":
                "Texturen aktualisieren",
            "shell.avatar_health.refresh_textures_subtitle":
                "Avatar-Texturen neu laden",
        ]
        let labels = TextureRefreshLabels.resolve {
            values[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(labels.action, "Texturen aktualisieren")
        XCTAssertEqual(
            labels.noTextures,
            "Keine Texturen zum Aktualisieren"
        )
        XCTAssertEqual(
            labels.avatarTitle, "Texturen aktualisieren"
        )
        XCTAssertEqual(
            labels.avatarSubtitle, "Avatar-Texturen neu laden"
        )
    }

    func testResolveDegradesBadValuesToEnglish() {
        for bad in ["", "  ", "world_action_texture_refresh",
                    "Texture %1$@",
                    "Texture\u{FFFD}"] {
            let labels = TextureRefreshLabels.resolve { _ in bad }
            XCTAssertEqual(labels, TextureRefreshLabels.english)
        }
    }

    func testTypedKeys() {
        XCTAssertEqual(
            L10n.World.actionTextureRefresh.rawValue,
            "world_action_texture_refresh"
        )
        XCTAssertEqual(
            L10n.World.actionStatusTexturesRefreshed.rawValue,
            "world_action_status_textures_refreshed"
        )
        XCTAssertEqual(
            L10n.Shell.AvatarHealth.refreshTextures.rawValue,
            "shell.avatar_health.refresh_textures"
        )
        XCTAssertTrue(
            L10n.World.allKeys.contains(
                L10n.World.actionTextureRefresh
            )
        )
        XCTAssertTrue(
            L10n.Shell.AvatarHealth.allKeys.contains(
                L10n.Shell.AvatarHealth.refreshTextures
            )
        )
    }
}

// Mirror cycle 900: typed DirectDelivery error labels
// (Android 8a6b2179) -- banner text never raw exception
// prose, HTTP detail trimmed and capped at 200 chars.
final class DirectDeliveryErrorLabelsTests: XCTestCase {
    func testEnglishMessages() {
        let labels = DirectDeliveryErrorLabels.english
        XCTAssertEqual(
            labels.message(for: .unsupportedGrid),
            "Direct Delivery Marketplace is not supported on this grid."
        )
        XCTAssertEqual(
            labels.message(for: .missingCapability),
            "Direct Delivery is not available on this region."
        )
        XCTAssertEqual(
            labels.message(
                for: .httpFailure(statusCode: 503, serverDetail: nil)
            ),
            "Marketplace request failed (HTTP 503)."
        )
        XCTAssertEqual(
            labels.message(for: .invalidResponse),
            "Received an invalid response from Marketplace."
        )
        XCTAssertEqual(
            labels.message(for: .loadFailed),
            "Failed to load Marketplace listings."
        )
        XCTAssertEqual(labels.fallbackTitle(listingId: 42),
                       "Listing #42")
    }

    func testHttpDetailTrimmedCappedAndBlankFallsBack() {
        let labels = DirectDeliveryErrorLabels.english
        XCTAssertEqual(
            labels.message(for: .httpFailure(
                statusCode: 422,
                serverDetail: "  Version folder is empty  "
            )),
            "Marketplace request failed (HTTP 422): "
                + "Version folder is empty"
        )
        let long = String(repeating: "A", count: 250)
        let capped = labels.message(for: .httpFailure(
            statusCode: 500, serverDetail: long
        ))
        XCTAssertTrue(capped.contains(
            String(repeating: "A", count: 200)
        ))
        XCTAssertFalse(capped.contains(
            String(repeating: "A", count: 201)
        ))
        XCTAssertEqual(
            labels.message(for: .httpFailure(
                statusCode: 500, serverDetail: "   "
            )),
            "Marketplace request failed (HTTP 500)."
        )
    }

    func testResolveDegradesBadFieldsToEnglish() {
        let values = [
            "shell.marketplace_listings.error_http":
                "HTTP kaputt",
            "shell.marketplace_listings.error_http_detail":
                "HTTP %1$lld: %2$@ %2$@",
            "shell.marketplace_listings.error_load_failed":
                "shell.marketplace_listings.error_load_failed",
            "shell.marketplace_listings.error_unsupported_grid":
                "Grid nicht unterstuetzt",
        ]
        let labels = DirectDeliveryErrorLabels.resolve {
            values[$0.rawValue] ?? $0.rawValue
        }
        XCTAssertEqual(
            labels.message(
                for: .httpFailure(statusCode: 503, serverDetail: nil)
            ),
            "Marketplace request failed (HTTP 503)."
        )
        XCTAssertEqual(
            labels.message(for: .httpFailure(
                statusCode: 422, serverDetail: "leer"
            )),
            "Marketplace request failed (HTTP 422): leer"
        )
        XCTAssertEqual(labels.message(for: .loadFailed),
                       "Failed to load Marketplace listings.")
        XCTAssertEqual(labels.message(for: .unsupportedGrid),
                       "Grid nicht unterstuetzt")
    }
}

final class TerrainRawXferErrorLabelsTests: XCTestCase {
    func testEnglishMessagesForEveryFailure() {
        let labels = TerrainRawXferErrorLabels.english
        XCTAssertEqual(
            labels.message(for: .downloadInitiateTimeout),
            "Timed out waiting for the simulator to start "
                + "the RAW terrain download."
        )
        XCTAssertEqual(
            labels.message(for: .uploadTimeout),
            "Timed out uploading the RAW terrain file "
                + "to the simulator."
        )
        XCTAssertEqual(
            labels.message(for: .invalidFileSize(
                actualBytes: 12, expectedBytes: 100
            )),
            "RAW terrain file must be exactly 100 bytes "
                + "(got 12 bytes)."
        )
        XCTAssertEqual(
            labels.message(for: .simulatorAbortedDownload(
                abortCode: 7
            )),
            "Simulator aborted the RAW terrain download "
                + "(code 7)."
        )
        XCTAssertEqual(
            labels.message(for: .uploadPacketStalled(
                packetNumber: 42
            )),
            "RAW terrain upload stalled waiting for "
                + "confirmation of packet 42."
        )
        XCTAssertEqual(
            labels.message(for: .sessionDisconnected),
            "Session disconnected during the RAW terrain "
                + "transfer."
        )
    }

    func testSizeExceededShowsBytesOnlyWhenDeclared() {
        let labels = TerrainRawXferErrorLabels.english
        XCTAssertEqual(
            labels.message(for: .downloadSizeExceeded(
                declaredBytes: 999, maxBytes: 100
            )),
            "RAW terrain download exceeded the maximum "
                + "allowed size (999 bytes)."
        )
        XCTAssertEqual(
            labels.message(for: .downloadSizeExceeded(
                declaredBytes: nil, maxBytes: 100
            )),
            "RAW terrain download exceeded the maximum "
                + "allowed size."
        )
    }

    func testTypedKeysCoverCatalogVocabulary() {
        let typed: [L10nKey] = [
            L10n.Settings.estateTerrainErrorReadSelectedFile,
            L10n.Settings.estateTerrainErrorWriteSelectedFile,
            L10n.Settings.estateTerrainXferDownloadInitTimeout,
            L10n.Settings.estateTerrainXferDownloadPacketTimeout,
            L10n.Settings.estateTerrainXferDownloadSizeExceeded,
            L10n.Settings.estateTerrainXferDownloadSizeExceededBytes,
            L10n.Settings.estateTerrainXferInvalidFileSize,
            L10n.Settings.estateTerrainXferSessionDisconnected,
            L10n.Settings.estateTerrainXferSimulatorAbortedDownload,
            L10n.Settings.estateTerrainXferSimulatorAbortedUpload,
            L10n.Settings.estateTerrainXferTruncatedHeaderPacket,
            L10n.Settings.estateTerrainXferUploadPacketStalled,
            L10n.Settings.estateTerrainXferUploadTimeout,
        ]
        XCTAssertEqual(typed.count, 13)
        XCTAssertEqual(Set(typed.map(\.rawValue)).count, 13)
        for key in typed {
            XCTAssertTrue(
                key.rawValue.hasPrefix(
                    "settings_estate_admin_terrain_"
                ),
                key.rawValue
            )
            XCTAssertTrue(
                L10n.Settings.allKeys.contains(key),
                key.rawValue
            )
        }
    }

    func testResolveDegradesPerFieldAndGuardsTemplates() {
        let labels = TerrainRawXferErrorLabels.resolve {
            key in
            switch key {
            case L10n.Settings.estateTerrainXferUploadTimeout:
                return "Upload-Zeitueberschreitung."
            case L10n.Settings.estateTerrainXferInvalidFileSize:
                // Missing %2$lld: must degrade to English.
                return "Genau %1$lld Bytes."
            case L10n.Settings.estateTerrainXferSessionDisconnected:
                return key.rawValue
            default:
                return ""
            }
        }
        XCTAssertEqual(
            labels.message(for: .uploadTimeout),
            "Upload-Zeitueberschreitung."
        )
        XCTAssertEqual(
            labels.message(for: .invalidFileSize(
                actualBytes: 1, expectedBytes: 2
            )),
            "RAW terrain file must be exactly 2 bytes "
                + "(got 1 bytes)."
        )
        XCTAssertEqual(
            labels.message(for: .sessionDisconnected),
            TerrainRawXferErrorLabels.english
                .sessionDisconnected
        )
        XCTAssertEqual(
            labels.errorReadSelectedFile,
            "Unable to read the selected file."
        )
    }
}

final class StudioPlanFailureLabelsTests: XCTestCase {
    func testEnglishParseMessages() {
        let labels = StudioPlanFailureLabels.english
        XCTAssertEqual(
            labels.message(for: StudioPlanParseFailure.emptyFile),
            "Studio plan file is empty."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanParseFailure
                    .unsupportedSchemaVersion(
                        version: 3, expectedVersion: 2
                    )
            ),
            "Unsupported .pfs schema version 3 (expected 2)."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanParseFailure
                    .rootIndexOutOfRange(
                        rootIndex: 5, primCount: 1
                    )
            ),
            "Root prim index 5 is out of range for 1 prim."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanParseFailure
                    .rootIndexOutOfRange(
                        rootIndex: 5, primCount: 4
                    )
            ),
            "Root prim index 5 is out of range for 4 prims."
        )
    }

    func testEnglishInterruptionMessages() {
        let labels = StudioPlanFailureLabels.english
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezInterruption
                    .disconnectedAfterRezzingPrims(
                        rezzedCount: 2, totalPrims: 4
                    )
            ),
            "Disconnected after rezzing 2 of 4 prims."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezInterruption
                    .disconnectedBeforeLinking(rezzedCount: 1)
            ),
            "Disconnected before linking 1 rezzed prim."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezInterruption.connectionLost
            ),
            "Connection lost during rez."
        )
    }

    func testEnglishFailureMessages() {
        let labels = StudioPlanFailureLabels.english
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezFailure
                    .rezBlockedBySession(primName: "Box")
            ),
            "Rezzing prim \"Box\" was blocked by "
                + "the viewer session."
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezFailure.unexpectedError
            ),
            "Failed to rez the studio plan."
        )
    }

    func testResolveDegradesPerField() {
        let labels = StudioPlanFailureLabels.resolve {
            _ in ""
        }
        XCTAssertEqual(labels, StudioPlanFailureLabels.english)
    }
}

final class StudioPlanPluralLocaleTests: XCTestCase {
    func testRootIndexPluralSelectsByPrimCount() {
        let labels = StudioPlanFailureLabels.english
        let one = labels.message(
            for: .rootIndexOutOfRange(
                rootIndex: 5, primCount: 1
            ),
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(
            one,
            "Root prim index 5 is out of range "
                + "for 1 prim."
        )
        let other = labels.message(
            for: .rootIndexOutOfRange(
                rootIndex: 5, primCount: 2
            ),
            locale: Locale(identifier: "en")
        )
        XCTAssertEqual(
            other,
            "Root prim index 5 is out of range "
                + "for 2 prims."
        )
    }

    func testAfterPrimsAndBeforeLinkingPlurals() {
        let labels = StudioPlanFailureLabels.english
        XCTAssertEqual(
            labels.message(
                for: .disconnectedAfterRezzingPrims(
                    rezzedCount: 1, totalPrims: 1
                ),
                locale: Locale(identifier: "en")
            ),
            "Disconnected after rezzing 1 of 1 prim."
        )
        XCTAssertEqual(
            labels.message(
                for: .disconnectedBeforeLinking(
                    rezzedCount: 1
                ),
                locale: Locale(identifier: "en")
            ),
            "Disconnected before linking 1 rezzed prim."
        )
        XCTAssertEqual(
            labels.message(
                for: .disconnectedBeforeLinking(
                    rezzedCount: 3
                ),
                locale: Locale(identifier: "en")
            ),
            "Disconnected before linking 3 rezzed prims."
        )
    }

    func testRussianFewManyCategoriesKeepArgOrder() {
        let labels = StudioPlanFailureLabels.english
        let few = labels.message(
            for: .rootIndexOutOfRange(
                rootIndex: 7, primCount: 2
            ),
            locale: Locale(identifier: "ru")
        )
        let many = labels.message(
            for: .rootIndexOutOfRange(
                rootIndex: 7, primCount: 5
            ),
            locale: Locale(identifier: "ru")
        )
        XCTAssertNotEqual(few, many)
        XCTAssertTrue(few.contains("7"))
        XCTAssertTrue(few.contains("2"))
        XCTAssertTrue(many.contains("7"))
        XCTAssertTrue(many.contains("5"))
        XCTAssertFalse(few.contains("%"))
        XCTAssertFalse(many.contains("%"))
    }

    func testNonPluralCasesDelegateToMessage() {
        let labels = StudioPlanFailureLabels.english
        XCTAssertEqual(
            labels.message(
                for: StudioPlanParseFailure.emptyFile,
                locale: Locale(identifier: "ru")
            ),
            labels.message(
                for: StudioPlanParseFailure.emptyFile
            )
        )
        XCTAssertEqual(
            labels.message(
                for: StudioPlanRezInterruption
                    .connectionLost,
                locale: Locale(identifier: "ru")
            ),
            labels.message(
                for: StudioPlanRezInterruption
                    .connectionLost
            )
        )
    }

    // MARK: - Studio plan preflight (mirror cycle 922)

    private func preflightParcel(
        localId: Int = 7, name: String = "Home",
        ownerId: UUID? = nil, groupId: UUID? = nil,
        isGroupOwned: Bool = false, parcelFlags: Int64 = 0,
        maxPrims: Int? = 100, totalPrims: Int? = 10
    ) -> StudioPlanPreflightParcel {
        StudioPlanPreflightParcel(
            localId: localId, name: name, ownerId: ownerId,
            groupId: groupId, isGroupOwned: isGroupOwned,
            parcelFlags: parcelFlags, maxPrims: maxPrims,
            totalPrims: totalPrims
        )
    }

    func testStudioPlanPreflightBlockerOrderAndEarlyReturn() {
        let result = StudioPlanPreflightPolicy.evaluate(
            isConnected: false, parcel: nil, selfId: nil,
            activeGroupId: nil, groups: [],
            rlvaAllowsRez: false, requiredPrims: 0
        )
        XCTAssertEqual(result.blockers, [
            .notConnected, .rlvaRezRestricted, .emptyPlan,
            .parcelUnavailable,
        ])
        XCTAssertFalse(result.canRez)
        XCTAssertNil(result.parcelName)
        XCTAssertNil(result.remainingPrims)
        XCTAssertFalse(result.canCreateObjects)
        // Negative local id is unavailable too, and the early
        // return fabricates no create/capacity blockers.
        let negative = StudioPlanPreflightPolicy.evaluate(
            isConnected: true,
            parcel: preflightParcel(localId: -1),
            selfId: nil, activeGroupId: nil, groups: [],
            rlvaAllowsRez: true, requiredPrims: 5
        )
        XCTAssertEqual(negative.blockers, [.parcelUnavailable])
    }

    func testStudioPlanPreflightCreatePaths() {
        let me = UUID()
        let group = UUID()
        let nullUuid = UUID(
            uuidString: "00000000-0000-0000-0000-000000000000"
        )!
        func canCreate(
            _ parcel: StudioPlanPreflightParcel,
            selfId: UUID? = nil, active: UUID? = nil,
            groups: [StudioPlanPreflightGroup] = [],
            godlike: Bool = false
        ) -> Bool {
            StudioPlanPreflightPolicy.canCreateObjects(
                parcel: parcel, selfId: selfId,
                activeGroupId: active, groups: groups,
                isGodlike: godlike
            )
        }
        // Owner, but never via a null self id or group-owned.
        XCTAssertTrue(canCreate(
            preflightParcel(ownerId: me), selfId: me
        ))
        XCTAssertFalse(canCreate(
            preflightParcel(ownerId: nullUuid),
            selfId: nullUuid
        ))
        XCTAssertFalse(canCreate(
            preflightParcel(ownerId: me, isGroupOwned: true),
            selfId: me
        ))
        // Public create flag; group flag needs membership or
        // the active group, via groupId or group owner.
        XCTAssertTrue(canCreate(preflightParcel(
            parcelFlags: StudioPlanPreflightPolicy
                .createObjectsFlag
        )))
        let groupFlag = StudioPlanPreflightPolicy
            .createGroupObjectsFlag
        XCTAssertFalse(canCreate(preflightParcel(
            groupId: group, parcelFlags: groupFlag
        )))
        XCTAssertTrue(canCreate(
            preflightParcel(
                groupId: group, parcelFlags: groupFlag
            ),
            active: group
        ))
        XCTAssertTrue(canCreate(
            preflightParcel(
                ownerId: group, isGroupOwned: true,
                parcelFlags: groupFlag
            ),
            groups: [StudioPlanPreflightGroup(
                id: group, powers: 0
            )]
        ))
        // Owning-group LAND_ALLOW_CREATE power, and godlike.
        XCTAssertTrue(canCreate(
            preflightParcel(ownerId: group, isGroupOwned: true),
            groups: [StudioPlanPreflightGroup(
                id: group,
                powers: StudioPlanPreflightPolicy
                    .landAllowCreatePower
            )]
        ))
        XCTAssertFalse(canCreate(
            preflightParcel(ownerId: group, isGroupOwned: true),
            groups: [StudioPlanPreflightGroup(
                id: group, powers: 0
            )]
        ))
        XCTAssertTrue(canCreate(
            preflightParcel(), godlike: true
        ))
    }

    func testStudioPlanPreflightCapacityAndName() {
        let me = UUID()
        func evaluate(
            _ parcel: StudioPlanPreflightParcel,
            required: Int
        ) -> StudioPlanPreflightResult {
            StudioPlanPreflightPolicy.evaluate(
                isConnected: true, parcel: parcel, selfId: me,
                activeGroupId: nil, groups: [],
                rlvaAllowsRez: true, requiredPrims: required
            )
        }
        let ok = evaluate(
            preflightParcel(ownerId: me), required: 90
        )
        XCTAssertTrue(ok.canRez)
        XCTAssertEqual(ok.remainingPrims, 90)
        XCTAssertEqual(ok.parcelName, "Home")
        let over = evaluate(
            preflightParcel(ownerId: me), required: 91
        )
        XCTAssertEqual(over.blockers, [
            .insufficientPrimCapacity(
                required: 91, available: 90
            ),
        ])
        // Over-full parcel clamps remaining at zero; unknown
        // capacity (either count nil) never blocks.
        let full = evaluate(
            preflightParcel(
                ownerId: me, maxPrims: 10, totalPrims: 25
            ),
            required: 1
        )
        XCTAssertEqual(full.remainingPrims, 0)
        XCTAssertEqual(full.blockers, [
            .insufficientPrimCapacity(required: 1, available: 0),
        ])
        XCTAssertTrue(evaluate(
            preflightParcel(ownerId: me, maxPrims: nil),
            required: 10_000
        ).canRez)
        XCTAssertTrue(evaluate(
            preflightParcel(ownerId: me, totalPrims: nil),
            required: 10_000
        ).canRez)
        // Blank name is nil; padded name kept verbatim.
        XCTAssertNil(evaluate(
            preflightParcel(name: "  ", ownerId: me),
            required: 1
        ).parcelName)
        XCTAssertEqual(evaluate(
            preflightParcel(name: " Home ", ownerId: me),
            required: 1
        ).parcelName, " Home ")
    }

    func testStudioPlanEnvelopeDefaults() {
        // Empty plan: name/root defaults, no textures.
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse("{}"),
            .success(StudioPlanEnvelope(
                name: "Studio Plan", primCount: 0,
                rootIndex: 0, localTextures: []
            ))
        )
        // Blank name defaults; padded name trims; an
        // empty plan's claimed root is forced to 0.
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"name":"  ","rootIndex":7,"prims":[]}"#
            ),
            .success(StudioPlanEnvelope(
                name: "Studio Plan", primCount: 0,
                rootIndex: 0, localTextures: []
            ))
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"name":"  Cottage ","prims":[{},{}],"#
                    + #""rootIndex":1}"#
            ),
            .success(StudioPlanEnvelope(
                name: "Cottage", primCount: 2,
                rootIndex: 1, localTextures: []
            ))
        )
    }

    func testStudioPlanEnvelopeFailuresInAndroidOrder() {
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse("  \n "),
            .failure(.emptyFile)
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse("{nope"),
            .failure(.invalidJson)
        )
        // Root must be an object, prims an array.
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse("[1,2]"),
            .failure(.invalidJson)
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(#"{"prims":{}}"#),
            .failure(.invalidJson)
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(#"{"version":2}"#),
            .failure(.unsupportedSchemaVersion(
                version: 2, expectedVersion: 1
            ))
        )
        // Non-integer versions default to current
        // (Android intOrNull), never fail.
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"version":"2"}"#
            ),
            .success(StudioPlanEnvelope(
                name: "Studio Plan", primCount: 0,
                rootIndex: 0, localTextures: []
            ))
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"prims":[{}],"rootIndex":1}"#
            ),
            .failure(.rootIndexOutOfRange(
                rootIndex: 1, primCount: 1
            ))
        )
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"prims":[{}],"rootIndex":-1}"#
            ),
            .failure(.rootIndexOutOfRange(
                rootIndex: -1, primCount: 1
            ))
        )
        // Root beats a bad local texture (Android order).
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"prims":[{}],"rootIndex":9,"#
                    + #""localTextures":[{"localTextureId":"x"}]}"#
            ),
            .failure(.rootIndexOutOfRange(
                rootIndex: 9, primCount: 1
            ))
        )
    }

    func testStudioPlanEnvelopeLocalTextures() {
        let id = "11111111-2222-3333-4444-555555555555"
        let parsed = StudioPlanEnvelopeCodec.parse(
            #"{"prims":[{}],"localTextures":[{"#
                + #""localTextureId":" \#(id) ","#
                + #""name":"  Sign ","#
                + #""imageBytesBase64":"aGk="},{"#
                + #""localTextureId":"\#(id)"}]}"#
        )
        XCTAssertEqual(parsed, .success(StudioPlanEnvelope(
            name: "Studio Plan", primCount: 1, rootIndex: 0,
            localTextures: [
                StudioPlanLocalTexture(
                    localTextureId: UUID(uuidString: id)!,
                    name: "Sign",
                    imageBytes: Data("hi".utf8)
                ),
                StudioPlanLocalTexture(
                    localTextureId: UUID(uuidString: id)!,
                    name: "Studio Texture",
                    imageBytes: Data()
                ),
            ]
        )))
        // Missing/blank/malformed ids are the typed
        // failure, not a crash or a guessed UUID.
        for bad in [#"{}"#, #"{"localTextureId":" "}"#,
                    #"{"localTextureId":"nope"}"#] {
            XCTAssertEqual(
                StudioPlanEnvelopeCodec.parse(
                    #"{"localTextures":[\#(bad)]}"#
                ),
                .failure(.invalidLocalTextureId)
            )
        }
        // Malformed base64 fails closed typed (Android
        // throws uncaught; flagged tightening).
        XCTAssertEqual(
            StudioPlanEnvelopeCodec.parse(
                #"{"localTextures":[{"localTextureId":"\#(id)","#
                    + #""imageBytesBase64":"!!"}]}"#
            ),
            .failure(.invalidJson)
        )
    }

    func testStudioPlanPrimBodyDefaults() {
        guard case .success(let bodies) =
            StudioPlanPrimBodyCodec.parse(
                #"{"prims":[{}]}"#
            ),
            bodies.count == 1
        else { return XCTFail("expected one prim body") }
        let body = bodies[0]
        XCTAssertEqual(body.name, "Prim 1")
        XCTAssertEqual(body.description, "")
        XCTAssertEqual(body.preset, .box)
        XCTAssertEqual(body.params, StudioPlanPrimParams())
        XCTAssertEqual(body.params.pathCurve, 0x10)
        XCTAssertEqual(body.params.profileCurve, 1)
        XCTAssertEqual(body.positionOffset, .zero)
        XCTAssertEqual(body.rotation, .identity)
        XCTAssertEqual(
            body.scale,
            StudioPlanVec3(x: 0.5, y: 0.5, z: 0.5)
        )
        XCTAssertEqual(body.flags, StudioPlanPrimFlags())
        XCTAssertNil(body.light)
        XCTAssertNil(body.lightImage)
        XCTAssertNil(body.flexible)
        XCTAssertNil(body.textures)
        // No prims key is an empty body list, not a failure.
        XCTAssertEqual(
            StudioPlanPrimBodyCodec.parse("{}"),
            .success([])
        )
    }

    func testStudioPlanPrimBodyFieldsAndPreset() {
        let json = #"{"prims":[{"name":"  Wall  ","#
            + #""description":"d","preset":"tOrUs","#
            + #""params":{"pathCurve":32,"profileCurve":0,"#
            + #""twist":0.25,"pathEnd":"0.5"},"#
            + #""positionOffset":[1,2],"#
            + #""rotation":[0,0,0,2],"scale":[1],"#
            + #""flags":{"usePhysics":true,"#
            + #""isPhantom":"yes","castShadows":1},"#
            + #""textures":{},"light":{}},{"name":"   ","#
            + #""preset":"nope","params":{"pathCurve":32,"#
            + #""profileCurve":33},"rotation":[2,0,0,0]}]}"#
        guard case .success(let bodies) =
            StudioPlanPrimBodyCodec.parse(json),
            bodies.count == 2
        else { return XCTFail("expected two prim bodies") }
        // Name is not trimmed; string/number flags and
        // a string float fall back to defaults.
        XCTAssertEqual(bodies[0].name, "  Wall  ")
        XCTAssertEqual(bodies[0].preset, .torus)
        XCTAssertEqual(bodies[0].params.twist, 0.25)
        XCTAssertEqual(bodies[0].params.pathEnd, 1)
        XCTAssertEqual(
            bodies[0].positionOffset,
            StudioPlanVec3(x: 1, y: 2, z: 0)
        )
        XCTAssertEqual(bodies[0].rotation, .identity)
        XCTAssertEqual(
            bodies[0].scale,
            StudioPlanVec3(x: 1, y: 0, z: 0)
        )
        XCTAssertTrue(bodies[0].flags.usePhysics)
        XCTAssertFalse(bodies[0].flags.isPhantom)
        XCTAssertFalse(bodies[0].flags.castShadows)
        // Present-but-empty sections decode to the
        // Android per-field defaults.
        XCTAssertEqual(bodies[0].light, StudioPlanLight())
        XCTAssertEqual(
            bodies[0].textures, StudioPlanTextureEntry()
        )
        XCTAssertNil(bodies[0].lightImage)
        XCTAssertNil(bodies[0].flexible)
        // Blank name falls back; unknown preset infers
        // from params with the hole nibble masked
        // (33 & 0x0F == 1, path 32 -> tube).
        XCTAssertEqual(bodies[1].name, "Prim 2")
        XCTAssertEqual(bodies[1].preset, .tube)
        XCTAssertEqual(
            bodies[1].rotation,
            StudioPlanQuat(x: 1, y: 0, z: 0, w: 0)
        )
    }

    func testStudioPlanPrimBodyFailures() {
        XCTAssertEqual(
            StudioPlanPrimBodyCodec.parse("  "),
            .failure(.emptyFile)
        )
        XCTAssertEqual(
            StudioPlanPrimBodyCodec.parse("{nope"),
            .failure(.invalidJson)
        )
        XCTAssertEqual(
            StudioPlanPrimBodyCodec.parse(
                #"{"version":2,"prims":[]}"#
            ),
            .failure(.unsupportedSchemaVersion(
                version: 2, expectedVersion: 1
            ))
        )
        // Android throws uncaught on these shapes; iOS
        // fails closed typed.
        for bad in [
            #"{"prims":{}}"#,
            #"{"prims":[1]}"#,
            #"{"prims":[{"params":1}]}"#,
            #"{"prims":[{"flags":[]}]}"#,
            #"{"prims":[{"positionOffset":1}]}"#,
            #"{"prims":[{"rotation":"x"}]}"#,
            #"{"prims":[{"light":1}]}"#,
            #"{"prims":[{"textures":null}]}"#,
        ] {
            XCTAssertEqual(
                StudioPlanPrimBodyCodec.parse(bad),
                .failure(.invalidJson), bad
            )
        }
        // A zero quaternion normalizes to identity,
        // never NaN components.
        guard case .success(let bodies) =
            StudioPlanPrimBodyCodec.parse(
                #"{"prims":[{"rotation":[0,0,0,0]}]}"#
            ),
            bodies.count == 1
        else { return XCTFail("expected one prim body") }
        XCTAssertEqual(bodies[0].rotation, .identity)
    }

    func testStudioPlanPrimBodyAppearanceSections() {
        let json = #"{"prims":[{"#
            + #""light":{"colorR":0.5,"radius":"9","#
            + #""falloff":0.25},"#
            + #""lightImage":{"texture":"nope","#
            + #""focus":0.5},"#
            + #""flexible":{"softness":3,"gravity":0.1,"#
            + #""force":[1,2]},"#
            + #""textures":{"default":{"#
            + #""textureId":"5748decc-f629-461c-9a36-"#
            + #""a35a221fe21f","color":[1,0.5,0],"#
            + #""repeatU":2,"fullbright":true,"#
            + #""texGen":2},"faces":{"1":{"#
            + #""color":[0,0,0,0.5],"glow":0.25},"#
            + #""-1":{},"x":{}}}}]}"#
        guard case .success(let bodies) =
            StudioPlanPrimBodyCodec.parse(json),
            bodies.count == 1
        else { return XCTFail("expected one prim body") }
        let body = bodies[0]
        XCTAssertEqual(body.light?.colorR, 0.5)
        XCTAssertEqual(body.light?.colorG, 1)
        // A string radius falls back to 10.
        XCTAssertEqual(body.light?.radius, 10)
        XCTAssertEqual(body.light?.falloff, 0.25)
        // Invalid spotlight texture = nil UUID =
        // not a spotlight; FOV defaults to pi/2.
        XCTAssertNil(body.lightImage?.texture)
        XCTAssertEqual(body.lightImage?.isSpotlight, false)
        XCTAssertEqual(
            body.lightImage?.fov ?? 0, Float.pi / 2,
            accuracy: 0.0001
        )
        XCTAssertEqual(body.lightImage?.focus, 0.5)
        XCTAssertEqual(body.flexible?.softness, 3)
        XCTAssertEqual(body.flexible?.gravity, 0.1)
        XCTAssertEqual(body.flexible?.drag, 2)
        XCTAssertEqual(
            body.flexible?.force,
            StudioPlanVec3(x: 1, y: 2, z: 0)
        )
        // A 3-component colour is white, not partial.
        XCTAssertEqual(
            body.textures?.defaultFace.color, [1, 1, 1, 1]
        )
        XCTAssertEqual(
            body.textures?.defaultFace.textureId,
            StudioPlanFaceAppearance.blankTextureId
        )
        XCTAssertEqual(body.textures?.defaultFace.repeatU, 2)
        XCTAssertEqual(
            body.textures?.defaultFace.fullbright, true
        )
        XCTAssertEqual(body.textures?.defaultFace.texGen, 2)
        XCTAssertNil(body.textures?.defaultFace.materialId)
        // Negative/non-integer face keys are skipped.
        XCTAssertEqual(body.textures?.faces.count, 1)
        XCTAssertEqual(
            body.textures?.faces[1]?.color, [0, 0, 0, 0.5]
        )
        XCTAssertEqual(body.textures?.faces[1]?.glow, 0.25)
        // Non-object section shapes fail closed.
        for bad in [
            #"{"prims":[{"flexible":{"force":1}}]}"#,
            #"{"prims":[{"textures":{"faces":{"1":2}}}]}"#,
            #"{"prims":[{"textures":{"default":{"#
                + #""color":"red"}}}]}"#,
        ] {
            XCTAssertEqual(
                StudioPlanPrimBodyCodec.parse(bad),
                .failure(.invalidJson), bad
            )
        }
    }

    func testStudioPlanFullDecodeAndReferencedTextures() {
        // Synthetic local ids (4c504c54-4c54-4xxx-8xxx-…)
        // referenced default/face/spotlight, with dupes
        // and one server texture that must not appear.
        let a = "4c504c54-4c54-4000-8000-00000000000a"
        let b = "4c504c54-4c54-4000-8000-00000000000b"
        let c = "4c504c54-4c54-4000-8000-00000000000c"
        let json = """
        {"version":1,"name":"Forge","rootIndex":1,
         "prims":[
          {"name":"Root","textures":{
            "default":{"textureId":"\(a)"},
            "faces":{"2":{"textureId":"\(b)"},
                     "0":{"textureId":"\(a)"}}},
           "lightImage":{"texture":"\(c)"}},
          {"name":"Child","textures":{
            "default":{"textureId":
              "5748decc-f629-461c-9a36-a35a221fe21f"}},
           "lightImage":{"texture":"\(a)"}}],
         "localTextures":[
          {"localTextureId":"\(a)","name":"A",
           "imageBytesBase64":"aGk="}]}
        """
        guard case .success(let plan) =
            StudioPlanCodec.parse(json) else {
            XCTFail("full decode failed")
            return
        }
        XCTAssertEqual(plan.name, "Forge")
        XCTAssertEqual(plan.rootIndex, 1)
        XCTAssertEqual(plan.prims.map(\.name),
                       ["Root", "Child"])
        XCTAssertEqual(plan.localTextures.count, 1)
        XCTAssertEqual(
            plan.referencedLocalTextureIds().map(
                \.uuidString.lowercased
            ),
            [a, b, c]
        )
    }

    func testStudioPlanFullDecodeFailureOrder() {
        // Prim-body failure beats root range (Android
        // parses prims first, kt:161-173).
        XCTAssertEqual(
            StudioPlanCodec.parse(
                #"{"rootIndex":9,"prims":[{"params":1}]}"#
            ),
            .failure(.invalidJson)
        )
        XCTAssertEqual(
            StudioPlanCodec.parse(
                #"{"rootIndex":9,"prims":[{}]}"#
            ),
            .failure(.rootIndexOutOfRange(
                rootIndex: 9, primCount: 1
            ))
        )
        XCTAssertEqual(
            StudioPlanCodec.parse(
                #"{"prims":[{}],"localTextures":"#
                    + #"[{"localTextureId":"nope"}]}"#
            ),
            .failure(.invalidLocalTextureId)
        )
        // Codec failures render through the c916 labels:
        // one shared failure type, not two.
        XCTAssertFalse(
            StudioPlanFailureLabels.english
                .message(for: .emptyFile).isEmpty
        )
    }

    func testStudioPlanWizardGating() {
        var state = StudioPlanWizardState()
        // No plan: rez hidden-gate fails, picker shows,
        // sheet dismissible, no section.
        XCTAssertTrue(
            StudioPlanWizardPolicy.canDismiss(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.showsCancelButton(state)
        )
        XCTAssertTrue(
            StudioPlanWizardPolicy.showsRezButton(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.rezEnabled(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.canStartRez(state)
        )
        XCTAssertEqual(
            StudioPlanWizardPolicy.section(state), .none
        )
        // Plan + clean preflight enables rez; quoting
        // disables the button but not the start guard.
        state.hasPlan = true
        state.preflight = StudioPlanPreflightResult(
            parcelName: "P", canCreateObjects: true,
            remainingPrims: 10, requiredPrims: 2,
            blockers: []
        )
        state.referencedLocalTextureCount = 1
        XCTAssertTrue(
            StudioPlanWizardPolicy.rezEnabled(state)
        )
        XCTAssertEqual(
            StudioPlanWizardPolicy.section(state),
            .preflight
        )
        XCTAssertTrue(
            StudioPlanWizardPolicy.texturesVisible(state)
        )
        state.isQuoting = true
        XCTAssertFalse(
            StudioPlanWizardPolicy.rezEnabled(state)
        )
        XCTAssertTrue(
            StudioPlanWizardPolicy.canStartRez(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.canQuote(state)
        )
        state.isQuoting = false
        state.isConnected = true
        XCTAssertTrue(
            StudioPlanWizardPolicy.canQuote(state)
        )
        // Blocked preflight never enables rez.
        state.preflight = StudioPlanPreflightResult(
            parcelName: nil, canCreateObjects: false,
            remainingPrims: nil, requiredPrims: 2,
            blockers: [.parcelUnavailable]
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.rezEnabled(state)
        )
        // Running: no dismiss/picker/rez button, cancel
        // shows, progress section beats outcome.
        state.isRunning = true
        state.hasProgress = true
        state.hasOutcome = true
        XCTAssertFalse(
            StudioPlanWizardPolicy.canDismiss(state)
        )
        XCTAssertTrue(
            StudioPlanWizardPolicy.showsCancelButton(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.showsRezButton(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.pickerVisible(state)
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.canStartRez(state)
        )
        XCTAssertEqual(
            StudioPlanWizardPolicy.section(state),
            .progress
        )
        // Outcome without running hides the rez button.
        state.isRunning = false
        state.hasProgress = false
        XCTAssertFalse(
            StudioPlanWizardPolicy.showsRezButton(state)
        )
        XCTAssertEqual(
            StudioPlanWizardPolicy.section(state),
            .outcome
        )
        XCTAssertFalse(
            StudioPlanWizardPolicy.texturesVisible(state)
        )
    }

    func testStudioPlanWizardProgressMath() {
        let initial = StudioPlanWizardPolicy
            .initialProgress(planName: "Forge", primCount: 0)
        XCTAssertEqual(initial.phase, .preflight)
        XCTAssertEqual(initial.currentStep, 0)
        XCTAssertEqual(initial.totalSteps, 1)
        XCTAssertEqual(initial.totalPrimsCount, 0)
        XCTAssertEqual(initial.activeLabel, "Forge")
        XCTAssertEqual(
            StudioPlanWizardPolicy
                .progressFraction(initial), 0
        )
        let step = StudioPlanWizardPolicy
            .displayStep(initial)
        XCTAssertEqual(step.current, 1)
        XCTAssertEqual(step.total, 1)
        XCTAssertNil(
            StudioPlanWizardPolicy.phaseCounts(initial)
        )
        // Fraction clamps both ends; zero total is 0.
        let over = StudioPlanRezProgress(
            phase: .rezzingPrims, currentStep: 9,
            totalSteps: 4, rezzedPrimsCount: 4,
            totalPrimsCount: 4, activeLabel: "Root"
        )
        XCTAssertEqual(
            StudioPlanWizardPolicy.progressFraction(over), 1
        )
        let counts = StudioPlanWizardPolicy
            .phaseCounts(over)
        XCTAssertEqual(counts?.current, 4)
        XCTAssertEqual(counts?.total, 4)
        let uploading = StudioPlanRezProgress(
            phase: .uploadingTextures, currentStep: 1,
            totalSteps: 3, rezzedPrimsCount: 0,
            totalPrimsCount: 2, uploadedTexturesCount: 0,
            totalTexturesCount: 0, activeLabel: "Tex"
        )
        let uploadCounts = StudioPlanWizardPolicy
            .phaseCounts(uploading)
        XCTAssertEqual(uploadCounts?.current, 1)
        XCTAssertEqual(uploadCounts?.total, 1)
        let linking = StudioPlanRezProgress(
            phase: .linking, currentStep: 3, totalSteps: 3,
            rezzedPrimsCount: 2, totalPrimsCount: 2,
            activeLabel: "Forge"
        )
        XCTAssertNil(
            StudioPlanWizardPolicy.phaseCounts(linking)
        )
    }

    func testStudioPlanPickerEffectsAndOutcome() {
        XCTAssertEqual(
            StudioPlanPickerPolicy.effects(for: .cancelled),
            StudioPlanPickerEffects()
        )
        XCTAssertEqual(
            StudioPlanPickerPolicy.effects(
                for: .loadStarted
            ),
            StudioPlanPickerEffects(
                clearsLoadError: true, clearsOutcome: true
            )
        )
        XCTAssertEqual(
            StudioPlanPickerPolicy.effects(for: .loaded),
            StudioPlanPickerEffects(resetsQuote: true)
        )
        XCTAssertEqual(
            StudioPlanPickerPolicy.effects(
                for: .loadFailed
            ),
            StudioPlanPickerEffects(
                clearsPlan: true, resetsQuote: true
            )
        )
        XCTAssertEqual(
            StudioPlanRezOutcome.completed(
                rezzedCount: 2, linked: true,
                uploadedTexturesCount: 1,
                localIds: [7, 8]
            ).rezzedCount, 2
        )
        XCTAssertNil(
            StudioPlanRezOutcome.blocked(
                preflight: StudioPlanPreflightResult(
                    parcelName: nil,
                    canCreateObjects: false,
                    remainingPrims: nil, requiredPrims: 1,
                    blockers: [.notConnected]
                )
            )
            .rezzedCount
        )
    }

    func testStudioPlanQuoteSummaryAndMissing() async throws {
        let a = "4c504c54-4c54-4000-8000-00000000000a"
        let b = "4c504c54-4c54-4000-8000-00000000000b"
        let c = "4c504c54-4c54-4000-8000-00000000000c"
        let json = """
        {"version":1,"name":"Forge","rootIndex":0,
         "prims":[{"name":"Root","textures":{
           "default":{"textureId":"\(a)"},
           "faces":{"2":{"textureId":"\(b)"}}},
          "lightImage":{"texture":"\(c)"}}],
         "localTextures":[
          {"localTextureId":"\(a)","name":"A",
           "imageBytesBase64":"aGk="}]}
        """
        guard case .success(let plan) =
            StudioPlanCodec.parse(json) else {
            XCTFail("full decode failed")
            return
        }
        final class CallBox { var calls: [String] = [] }
        let box = CallBox()
        let bId = try XCTUnwrap(UUID(uuidString: b))
        let summary = try await StudioPlanQuotePolicy
            .quoteLocalTextureUploads(
                plan: plan,
                sessionEntries: [bId: StudioPlanSessionTextureEntry(
                    displayName: "  ", pngBytes: Data([1])
                )]
            ) { name, description in
                box.calls.append(name + "|" + description)
                return NewFileAgentInventoryQuote(
                    uploaderURL: URL(
                        string: "https://example.invalid/up"
                    )!,
                    uploadPrice: name == "A" ? 10 : 7,
                    targetFolderId: UUID(),
                    assetType: "texture",
                    inventoryType: "texture",
                    expectedUploadCost: name == "A" ? 10 : 7
                )
            }
        // Embedded A first, session B renamed, C missing.
        XCTAssertEqual(box.calls, [
            "A|Uploaded from Forge",
            "Studio Texture|Uploaded from Forge",
        ])
        XCTAssertEqual(summary.totalUploadPrice, 17)
        XCTAssertEqual(summary.quotesByLocalId.count, 2)
        XCTAssertEqual(
            summary.missingPayloadIds.map(
                \.uuidString.lowercased
            ), [c]
        )
    }

    func testStudioPlanQuoteEmptyAndPayloadFallback() async throws {
        guard case .success(let plan) = StudioPlanCodec.parse(
            #"{"prims":[{}]}"#
        ) else {
            XCTFail("decode failed")
            return
        }
        let summary = try await StudioPlanQuotePolicy
            .quoteLocalTextureUploads(plan: plan) { _, _ in
                XCTFail("no quote expected")
                throw CancellationError()
            }
        XCTAssertEqual(summary, StudioPlanTextureQuoteSummary(
            quotesByLocalId: [:], totalUploadPrice: 0,
            missingPayloadIds: []
        ))
        // Empty embedded bytes fall through to the
        // session entry; empty session bytes are missing.
        let id = UUID()
        let embedded = [id: StudioPlanLocalTexture(
            localTextureId: id, name: "Empty",
            imageBytes: Data()
        )]
        XCTAssertEqual(
            StudioPlanQuotePolicy.resolvePayload(
                localTextureId: id, embeddedById: embedded,
                sessionEntries: [id: StudioPlanSessionTextureEntry(
                    displayName: "Kept", pngBytes: Data([2])
                )]
            )?.name,
            "Kept"
        )
        XCTAssertNil(StudioPlanQuotePolicy.resolvePayload(
            localTextureId: id, embeddedById: embedded,
            sessionEntries: [id: StudioPlanSessionTextureEntry(
                displayName: "Kept", pngBytes: Data()
            )]
        ))
        XCTAssertNil(StudioPlanQuotePolicy.resolvePayload(
            localTextureId: id, embeddedById: [:],
            sessionEntries: [:]
        ))
    }

    func testStudioPlanQuoteFailureAborts() async throws {
        let a = "4c504c54-4c54-4000-8000-00000000000a"
        let b = "4c504c54-4c54-4000-8000-00000000000b"
        let json = """
        {"name":"Forge","prims":[{"textures":{
          "default":{"textureId":"\(a)"},
          "faces":{"1":{"textureId":"\(b)"}}}}],
         "localTextures":[
          {"localTextureId":"\(a)","name":"A",
           "imageBytesBase64":"aGk="},
          {"localTextureId":"\(b)","name":"B",
           "imageBytesBase64":"aGk="}]}
        """
        guard case .success(let plan) =
            StudioPlanCodec.parse(json) else {
            XCTFail("full decode failed")
            return
        }
        struct QuoteBoom: Error {}
        final class CallBox { var names: [String] = [] }
        let box = CallBox()
        do {
            _ = try await StudioPlanQuotePolicy
                .quoteLocalTextureUploads(plan: plan) { name, _ in
                    box.names.append(name)
                    if name == "B" { throw QuoteBoom() }
                    return NewFileAgentInventoryQuote(
                        uploaderURL: URL(
                            string: "https://example.invalid/up"
                        )!,
                        uploadPrice: 10, targetFolderId: UUID(),
                        assetType: "texture",
                        inventoryType: "texture",
                        expectedUploadCost: 10
                    )
                }
            XCTFail("quote failure must propagate")
        } catch is QuoteBoom {
            XCTAssertEqual(box.names, ["A", "B"])
        }
    }
}

// Session 1776: shell_desktop labels seam.
final class DesktopChromeLabelsTests: XCTestCase {
    func testEnglishVerbatimAndroid() {
        let labels = DesktopChromeLabels.english
        XCTAssertEqual(labels.camHud, "CAM HUD")
        XCTAssertEqual(labels.floaterOpen, "Open")
        XCTAssertEqual(
            labels.nearbyChatPlaceholder, "Nearby Chat\u{2026}"
        )
        XCTAssertEqual(labels.sayButton, "SAY")
        XCTAssertEqual(labels.themeStudio, "Theme Studio")
    }

    func testDesktopKeysInAllKeys() {
        for key in L10n.Shell.Desktop.allKeys {
            XCTAssertTrue(
                LocalizedStrings.allKeys.contains(key),
                key.rawValue
            )
        }
        XCTAssertEqual(L10n.Shell.Desktop.allKeys.count, 5)
    }

    func testResolveDegradesPerField() {
        let labels = DesktopChromeLabels.resolve { key in
            switch key {
            case L10n.Shell.Desktop.camHud:
                return "  KAM-HUD  "
            case L10n.Shell.Desktop.floaterOpen:
                return key.rawValue
            case L10n.Shell.Desktop.nearbyChatPlaceholder:
                return "Chat {name}"
            case L10n.Shell.Desktop.sayButton:
                return ""
            default:
                return "shell_desktop_theme_studio"
            }
        }
        XCTAssertEqual(labels.camHud, "KAM-HUD")
        XCTAssertEqual(labels.floaterOpen, "Open")
        XCTAssertEqual(
            labels.nearbyChatPlaceholder, "Nearby Chat\u{2026}"
        )
        XCTAssertEqual(labels.sayButton, "SAY")
        XCTAssertEqual(labels.themeStudio, "Theme Studio")
    }
}

/// Session 1802: c943 wizard coordinator closures
/// pass-through. Empty-prim plan is a real StudioPlan
/// value; no rez session is invented.
final class WizardClosures1802Tests: XCTestCase {
    func testClosuresPassThroughToRootView() async throws {
        let plan = StudioPlan(
            name: "Closures", prims: [], rootIndex: 0,
            localTextures: []
        )
        var preflightNames: [String] = []
        var quoteNames: [String] = []
        var rezLinks: [Bool] = []
        var cancelCount = 0
        let closures = RezStudioPlanWizardClosures(
            preflightForPlan: { plan in
                preflightNames.append(plan.name)
                return StudioPlanPreflightResult(
                    parcelName: nil, canCreateObjects: true,
                    remainingPrims: 10, requiredPrims: 0,
                    blockers: []
                )
            },
            onQuote: { plan in
                quoteNames.append(plan.name)
                return StudioPlanTextureQuoteSummary(
                    quotesByLocalId: [:],
                    totalUploadPrice: 0,
                    missingPayloadIds: []
                )
            },
            onRez: { _, link, _, _ in
                rezLinks.append(link)
                return .completed(
                    rezzedCount: 0, linked: link,
                    uploadedTexturesCount: 0, localIds: []
                )
            },
            onCancelRez: { cancelCount += 1 }
        )
        let view = closures.rootView(
            isConnected: true, isBuildSurfaceActive: false
        )
        XCTAssertTrue(view.isConnected)
        XCTAssertFalse(view.isBuildSurfaceActive)
        XCTAssertEqual(
            view.preflightForPlan(plan)?.canRez, true
        )
        let quote = try await view.onQuote(plan)
        XCTAssertEqual(quote.totalUploadPrice, 0)
        let outcome = await view.onRez(
            plan, true, quote
        ) { _ in }
        XCTAssertEqual(
            outcome,
            .completed(
                rezzedCount: 0, linked: true,
                uploadedTexturesCount: 0, localIds: []
            )
        )
        view.onCancelRez()
        XCTAssertEqual(preflightNames, ["Closures"])
        XCTAssertEqual(quoteNames, ["Closures"])
        XCTAssertEqual(rezLinks, [true])
        XCTAssertEqual(cancelCount, 1)
    }

    func testCancelDefaultsToNoOp() {
        let closures = RezStudioPlanWizardClosures(
            preflightForPlan: { _ in nil },
            onQuote: { _ in
                StudioPlanTextureQuoteSummary(
                    quotesByLocalId: [:],
                    totalUploadPrice: 0,
                    missingPayloadIds: []
                )
            },
            onRez: { _, _, _, _ in
                .cancelled(rezzedCount: 0, localIds: [])
            }
        )
        closures.onCancelRez()
        let view = closures.rootView(
            isConnected: false, isBuildSurfaceActive: true
        )
        XCTAssertFalse(view.isConnected)
        XCTAssertTrue(view.isBuildSurfaceActive)
    }
}
