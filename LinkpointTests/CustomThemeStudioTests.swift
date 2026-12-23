// LinkpointTests — Pure-Swift unit tests for Custom Theme Studio engine,
// v1 JSON validation, #RGB normalization, 500 KB payload cap, 27-pair WCAG AA
// contrast auditing, unpadded base64url share-link codec, theme override
// merging, and per-account `custom_theme_v1` persistence.

import Foundation
import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class CustomThemeStudioTests: XCTestCase {
    private let sampleColors: [String: String] = [
        "pri": "#6CFF9A",
        "sec": "#8AD0B0",
        "sec2": "#F2A65A",
        "bg": "#0A1112",
        "surf": "#101A1C",
        "surf2": "#1B2A2D",
        "ink": "#D7F5E6",
        "ink2": "#A7C8BC",
        "ok": "#6CFF9A",
        "warn": "#FFC98A",
        "err": "#FF8093",
        "onerr": "#0A1112",
        "onok": "#0A1112",
        "onwarn": "#0A1112",
        "muted": "#9BB8AD",
    ]

    // MARK: - Token & Pair Catalog

    func testCatalogMatchesUpstreamTokenAndPairCounts() {
        XCTAssertEqual(CustomThemeCodec.editableThemeTokens.count, 15)
        let required = CustomThemeCodec.editableThemeTokens.filter { !$0.optional }
        let optional = CustomThemeCodec.editableThemeTokens.filter(\.optional)
        XCTAssertEqual(required.count, 11)
        XCTAssertEqual(optional.count, 4)
        XCTAssertEqual(Set(optional.map(\.key)), CustomThemeCodec.optionalThemeTokens)
        XCTAssertEqual(CustomThemeCodec.customThemeContrastPairs.count, 27)
    }

    // MARK: - Hex Normalization & Parsing

    func testShortHexNormalizationAndValidation() {
        XCTAssertTrue(CustomThemeCodec.isValidHexColor("#abc"))
        XCTAssertTrue(CustomThemeCodec.isValidHexColor("#A1B2C3"))
        XCTAssertTrue(CustomThemeCodec.isValidHexColor("  #0f8  "))
        XCTAssertFalse(CustomThemeCodec.isValidHexColor("AABBCC"))
        XCTAssertFalse(CustomThemeCodec.isValidHexColor("#1234"))
        XCTAssertFalse(CustomThemeCodec.isValidHexColor("#12345G"))
        XCTAssertFalse(CustomThemeCodec.isValidHexColor(""))
        // Fullwidth Unicode hex digits must be rejected (ASCII-only hex validation).
        XCTAssertFalse(CustomThemeCodec.isValidHexColor("#\u{FF26}\u{FF26}\u{FF10}\u{FF10}\u{FF10}\u{FF10}"))
        XCTAssertFalse(CustomThemeCodec.isValidHexColor("#\u{FF10}\u{FF46}\u{FF18}"))
        XCTAssertNil(CustomThemeCodec.parseHexToARGB("#\u{FF10}\u{FF46}\u{FF18}"))
        XCTAssertEqual(
            CustomThemeCodec.normalizeHexColor("#\u{FF10}\u{FF46}\u{FF18}"),
            "#\u{FF10}\u{FF46}\u{FF18}".uppercased()
        )

        XCTAssertEqual(CustomThemeCodec.normalizeHexColor("#0f8"), "#00FF88")
        XCTAssertEqual(CustomThemeCodec.normalizeHexColor(" #a1b2c3 "), "#A1B2C3")
        XCTAssertEqual(CustomThemeCodec.parseHexToARGB("#0f8"), 0xFF00_FF88)
        XCTAssertEqual(CustomThemeCodec.argbToHex(0xFF00_FF88), "#00FF88")
        XCTAssertNil(CustomThemeCodec.parseHexToARGB("invalid"))

        let rgb = CustomThemeCodec.parseHexToRGB("#3366CC")
        XCTAssertNotNil(rgb)
        if let rgb {
            XCTAssertEqual(CustomThemeCodec.rgbToHex(rgb), "#3366CC")
        }
    }

    // MARK: - Schema Validation

    func testValidateThemeJsonAcceptsValidV1AndNormalizesShortHexAndName() {
        let longName = "   " + String(repeating: "A", count: 60) + "   "
        let json = """
        {
            "version": 1,
            "name": "\(longName)",
            "colors": {
                "pri": "#0f8",
                "sec": "#8ad0b0",
                "sec2": "#f2a65a",
                "bg": "#000",
                "surf": "#111",
                "surf2": "#222",
                "ink": "#fff",
                "ink2": "#ccc",
                "ok": "#0f0",
                "warn": "#ff0",
                "err": "#f00"
            }
        }
        """

        let result = CustomThemeCodec.validateThemeJson(json)
        XCTAssertTrue(result.valid, "Expected valid JSON, got errors: \(result.errors)")
        XCTAssertTrue(result.errors.isEmpty)
        XCTAssertEqual(result.theme?.version, 1)
        XCTAssertEqual(result.theme?.active, true)
        XCTAssertEqual(result.theme?.name.count, CustomThemeCodec.maxThemeNameLength)
        XCTAssertEqual(result.theme?.colors["pri"], "#00FF88")
        XCTAssertEqual(result.theme?.colors["bg"], "#000000")
        XCTAssertEqual(result.theme?.colors["ink"], "#FFFFFF")
        XCTAssertNil(result.theme?.colors["onerr"])
    }

    func testValidateThemeJsonDefaultsBlankName() {
        let theme = CustomTheme(name: "   ", colors: sampleColors)
        let json = CustomThemeCodec.toJsonString(theme, pretty: false)
        let result = CustomThemeCodec.validateThemeJson(json)
        XCTAssertTrue(result.valid)
        XCTAssertEqual(result.theme?.name, CustomThemeCodec.defaultThemeName)
    }

    func testValidateThemeJsonRejectsEmptyMalformedAndNonObjectPayloads() {
        let empty = CustomThemeCodec.validateThemeJson("")
        XCTAssertFalse(empty.valid)
        XCTAssertEqual(empty.validationErrors, [.emptyPayload])

        let malformed = CustomThemeCodec.validateThemeJson("{bad json")
        XCTAssertFalse(malformed.valid)
        XCTAssertNil(malformed.theme)

        let arrayRoot = CustomThemeCodec.validateThemeJson("[1, 2, 3]")
        XCTAssertFalse(arrayRoot.valid)
        XCTAssertEqual(arrayRoot.validationErrors, [.nonObjectRoot(got: "Array")])

        let nullRoot = CustomThemeCodec.validateThemeJson("null")
        XCTAssertFalse(nullRoot.valid)
        XCTAssertEqual(nullRoot.validationErrors, [.nonObjectRoot(got: "null")])
    }

    func testValidateThemeJsonRejectsUnsupportedVersionsIncludingBooleans() {
        for rawVersion in ["2", "0", "\"1\"", "true", "false", "null"] {
            let json = """
            {"version": \(rawVersion), "name": "Bad", "colors": {
                "pri": "#6CFF9A", "sec": "#8AD0B0", "sec2": "#F2A65A",
                "bg": "#0A1112", "surf": "#101A1C", "surf2": "#1B2A2D",
                "ink": "#D7F5E6", "ink2": "#A7C8BC", "ok": "#6CFF9A",
                "warn": "#FFC98A", "err": "#FF8093"
            }}
            """
            let result = CustomThemeCodec.validateThemeJson(json)
            XCTAssertFalse(result.valid, "Version \(rawVersion) must be rejected")
            XCTAssertNil(result.theme)
        }
    }

    func testValidateThemeJsonRejectsMissingOrInvalidTokens() {
        let missingPri = """
        {"version": 1, "name": "Missing", "colors": {
            "sec": "#8AD0B0", "sec2": "#F2A65A",
            "bg": "#0A1112", "surf": "#101A1C", "surf2": "#1B2A2D",
            "ink": "#D7F5E6", "ink2": "#A7C8BC", "ok": "#6CFF9A",
            "warn": "#FFC98A", "err": "#FF8093"
        }}
        """
        let missingResult = CustomThemeCodec.validateThemeJson(missingPri)
        XCTAssertFalse(missingResult.valid)
        XCTAssertTrue(missingResult.validationErrors.contains(.missingRequiredToken(key: "pri", label: "Primary")))

        let badHex = """
        {"version": 1, "name": "BadHex", "colors": {
            "pri": "#ZZZZZZ", "sec": "#8AD0B0", "sec2": "#F2A65A",
            "bg": "#0A1112", "surf": "#101A1C", "surf2": "#1B2A2D",
            "ink": "#D7F5E6", "ink2": "#A7C8BC", "ok": "#6CFF9A",
            "warn": "#FFC98A", "err": "#FF8093"
        }}
        """
        let badHexResult = CustomThemeCodec.validateThemeJson(badHex)
        XCTAssertFalse(badHexResult.valid)
        XCTAssertTrue(badHexResult.validationErrors.contains(.invalidHexColor(key: "pri", value: "#ZZZZZZ")))

        let nonString = """
        {"version": 1, "name": "NonString", "colors": {
            "pri": 123456, "sec": "#8AD0B0", "sec2": "#F2A65A",
            "bg": "#0A1112", "surf": "#101A1C", "surf2": "#1B2A2D",
            "ink": "#D7F5E6", "ink2": "#A7C8BC", "ok": "#6CFF9A",
            "warn": "#FFC98A", "err": "#FF8093"
        }}
        """
        let nonStringResult = CustomThemeCodec.validateThemeJson(nonString)
        XCTAssertFalse(nonStringResult.valid)
        XCTAssertTrue(nonStringResult.validationErrors.contains(.nonStringTokenValue(key: "pri")))
    }

    func testValidateThemeJsonEnforces500KBPayloadCap() {
        let oversizedPadding = String(repeating: " ", count: CustomThemeCodec.maxThemeFileSize + 16)
        let oversized = "{\"version\":1}" + oversizedPadding
        let result = CustomThemeCodec.validateThemeJson(oversized)
        XCTAssertFalse(result.valid)
        XCTAssertNil(result.theme)
        if case .payloadTooLarge = result.validationErrors.first {
            // Expected
        } else {
            XCTFail("Expected payloadTooLarge error, got \(result.validationErrors)")
        }
    }

    // MARK: - 27-Pair WCAG AA Contrast Auditor

    func testContrastAuditorPassesHighContrastThemeAndFlagsLowContrastPairs() {
        let passingWarnings = CustomThemeCodec.auditCustomThemeContrast(colors: sampleColors)
        XCTAssertTrue(passingWarnings.isEmpty, "Expected 0 warnings, got \(passingWarnings)")

        var lowContrast = sampleColors
        lowContrast["ink"] = "#121A1B" // Nearly invisible on bg/surf/surf2
        lowContrast["onerr"] = "#FF8093" // Same color as err (1.0:1)

        let warnings = CustomThemeCodec.auditCustomThemeContrast(colors: lowContrast)
        let ids = Set(warnings.map(\.id))
        XCTAssertTrue(ids.contains("ink_on_bg"))
        XCTAssertTrue(ids.contains("ink_on_surf"))
        XCTAssertTrue(ids.contains("ink_on_surf2"))
        XCTAssertTrue(ids.contains("onerr_on_err"))
        if let errWarning = warnings.first(where: { $0.id == "onerr_on_err" }) {
            XCTAssertEqual(errWarning.ratio, 1.0, accuracy: 0.01)
            XCTAssertEqual(errWarning.formattedRatio, "1.0:1")
        }
    }

    func testContrastAuditorCoversAll27PairsWhenAllIdentical() {
        var flatColors: [String: String] = [:]
        for token in CustomThemeCodec.editableThemeTokens {
            flatColors[token.key] = "#777777"
        }
        let warnings = CustomThemeCodec.auditCustomThemeContrast(colors: flatColors)
        XCTAssertEqual(warnings.count, 27)
    }

    func testContrastAuditorFlagsStatusColorsInvisibleOnSurfaces() {
        var colors = sampleColors
        colors["ok"] = colors["bg"]
        colors["warn"] = colors["surf"]
        colors["err"] = colors["surf2"]
        let ids = Set(CustomThemeCodec.auditCustomThemeContrast(colors: colors).map(\.id))
        XCTAssertTrue(ids.contains("ok_on_bg"))
        XCTAssertTrue(ids.contains("warn_on_surf"))
        XCTAssertTrue(ids.contains("err_on_surf2"))
    }

    func testInferLightPolarityUsesInkAgainstBothSurfaces() {
        func rgb(_ hex: String) -> LinkpointRGB {
            CustomThemeCodec.parseHexToRGB(hex)!
        }
        // Mid-tone surfaces with dark text: light, though bg luminance
        // alone is below the old fixed 0.45 threshold.
        XCTAssertTrue(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#B0B0B0"), surf: rgb("#C0C0C0"), ink: rgb("#111111"),
            fallbackLight: false
        ))
        // Dark surfaces with pale text: dark.
        XCTAssertFalse(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#101418"), surf: rgb("#1B2229"), ink: rgb("#EEEEEE"),
            fallbackLight: true
        ))
        // Ink between bg and surf luminance is ambiguous: fallback wins.
        XCTAssertTrue(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#FFFFFF"), surf: rgb("#000000"), ink: rgb("#777777"),
            fallbackLight: true
        ))
        XCTAssertFalse(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#FFFFFF"), surf: rgb("#000000"), ink: rgb("#777777"),
            fallbackLight: false
        ))
        // No ink and no fallback: surface luminance decides.
        XCTAssertTrue(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#FFFFFF"), surf: rgb("#FFFFFF"), ink: nil
        ))
        XCTAssertFalse(CustomThemeCodec.inferLightPolarity(
            bg: rgb("#000000"), surf: rgb("#000000"), ink: nil
        ))
    }

    // MARK: - Unpadded Base64url Share-Link Codec

    func testBase64UrlShareLinkRoundTrip() {
        let original = CustomTheme(
            version: 1,
            active: true,
            name: "Midnight Phosphor",
            colors: sampleColors
        )
        let encoded = CustomThemeCodec.encodeSharedTheme(original)
        XCTAssertFalse(encoded.contains("="), "Base64url payload must be unpadded")
        XCTAssertFalse(encoded.contains("+"), "Base64url payload must not contain '+'")
        XCTAssertFalse(encoded.contains("/"), "Base64url payload must not contain '/'")

        let link = CustomThemeCodec.encodeShareLink(original)
        XCTAssertTrue(link.hasPrefix(CustomThemeCodec.shareLinkPrefix))

        let decodedRaw = CustomThemeCodec.decodeSharedTheme(encoded)
        XCTAssertEqual(decodedRaw, original)

        let decodedLink = CustomThemeCodec.decodeSharedTheme(link)
        XCTAssertEqual(decodedLink, original)

        let decodedFragment = CustomThemeCodec.decodeSharedTheme("https://linkpoint.app/#theme=\(encoded)&foo=bar")
        XCTAssertEqual(decodedFragment, original)

        let decodedWithPrefixParam = CustomThemeCodec.decodeSharedTheme(
            "https://linkpoint.app/?mytheme=foo&theme=\(encoded)"
        )
        XCTAssertEqual(decodedWithPrefixParam, original)

        let decodedFragmentWithPrefixParam = CustomThemeCodec.decodeSharedTheme(
            "https://linkpoint.app/#mytheme=foo&theme=\(encoded)&bar=baz"
        )
        XCTAssertEqual(decodedFragmentWithPrefixParam, original)

        XCTAssertNil(CustomThemeCodec.decodeSharedTheme("https://linkpoint.app/?mytheme=\(encoded)"))
        XCTAssertNil(CustomThemeCodec.decodeSharedTheme("https://linkpoint.app/#mytheme=\(encoded)"))
        XCTAssertNil(CustomThemeCodec.decodeSharedTheme(nil))
        XCTAssertNil(CustomThemeCodec.decodeSharedTheme(""))
        XCTAssertNil(CustomThemeCodec.decodeSharedTheme("!!!not-base64url!!!"))
        XCTAssertNil(CustomThemeCodec.decodeSharedTheme("https://linkpoint.app/?theme=e30"))
    }

    // MARK: - Theme Merging, Safety Floors & Persistence

    func testMergeWithPaletteAndThemeResolutionRespectsOverridesAndSafetyFloors() {
        let base = Palettes.byKey("ink")
        let custom = CustomTheme(
            version: 1,
            active: true,
            name: "Daylight Studio",
            colors: [
                "pri": "#0055AA",
                "sec": "#226688",
                "sec2": "#774400",
                "bg": "#F8FAFC",
                "surf": "#FFFFFF",
                "surf2": "#EEF2F6",
                "ink": "#111827",
                "ink2": "#374151",
                "ok": "#166534",
                "warn": "#92400E",
                "err": "#991B1B",
                "onerr": "#FFFFFF",
                "onok": "#FFFFFF",
                "onwarn": "#FFFFFF",
                "muted": "#4B5563",
            ]
        )

        let merged = CustomThemeCodec.mergeWithPalette(base: base, customTheme: custom)
        XCTAssertEqual(merged.name, "Daylight Studio")
        XCTAssertTrue(merged.light, "Light bg override should switch polarity to light")
        XCTAssertEqual(merged.tokens["pri"], 0xFF00_55AA)
        XCTAssertEqual(merged.tokens["onerr"], 0xFFFF_FFFF)

        let resolved = LinkpointTheme.resolve(
            paletteKey: base.key,
            layoutKey: LayoutPacks.default.key,
            customTheme: custom
        )
        XCTAssertTrue(resolved.extra.isLight)
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(resolved.scheme.onError, resolved.scheme.error),
            ColorContrast.wcagAAText
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(resolved.extra.onOk, resolved.extra.ok),
            ColorContrast.wcagAAText
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(resolved.extra.onWarn, resolved.extra.warn),
            ColorContrast.wcagAAText
        )
        XCTAssertGreaterThanOrEqual(
            ColorContrast.contrastRatio(resolved.extra.mutedOnSurface, resolved.scheme.surface),
            ColorContrast.wcagAAText
        )
    }

    func testLinkpointThemeCacheInvalidatesOnCustomThemeChange() {
        var cache = LinkpointThemeCache(paletteKey: "ink", layoutKey: "polished")
        XCTAssertEqual(cache.resolveCount, 1)

        _ = cache.resolve(paletteKey: "ink", layoutKey: "polished", customTheme: nil)
        XCTAssertEqual(cache.resolveCount, 1)

        let custom = CustomTheme(name: "Custom", colors: sampleColors)
        _ = cache.resolve(paletteKey: "ink", layoutKey: "polished", customTheme: custom)
        XCTAssertEqual(cache.resolveCount, 2)

        _ = cache.resolve(paletteKey: "ink", layoutKey: "polished", customTheme: custom)
        XCTAssertEqual(cache.resolveCount, 2)

        _ = cache.resolve(paletteKey: "ink", layoutKey: "polished", customTheme: nil)
        XCTAssertEqual(cache.resolveCount, 3)
    }

    func testAppearanceValueCustomThemePersistenceRoundTrip() {
        let custom = CustomTheme(name: "Saved Studio", colors: sampleColors)
        let compactJson = CustomThemeCodec.toJsonString(custom, pretty: false)
        let value = AppearanceValue(
            layoutKey: "terminal",
            paletteKey: "ink",
            glassEffectsEnabled: false,
            customThemeJson: compactJson
        )
        let serialized = AppearanceValue.serialize(value)
        XCTAssertTrue(serialized.contains("\(AppearanceValue.customThemeStorageKey)="))

        let parsed = AppearanceValue.parse(serialized)
        XCTAssertEqual(parsed.layoutKey, "terminal")
        XCTAssertEqual(parsed.paletteKey, "ink")
        XCTAssertFalse(parsed.glassEffectsEnabled)
        XCTAssertEqual(CustomThemeCodec.parsePersistedOrNull(parsed.customThemeJson), custom)

        // Corrupt custom_theme_v1 fails closed to nil while preserving layout/palette.
        let corrupt = "# linkpoint-appearance v1\nlayout=terminal\npalette=ink\ncustom_theme_v1={broken\n"
        let parsedCorrupt = AppearanceValue.parse(corrupt)
        XCTAssertEqual(parsedCorrupt.layoutKey, "terminal")
        XCTAssertEqual(parsedCorrupt.paletteKey, "ink")
        XCTAssertNil(parsedCorrupt.customThemeJson)
    }

    func testExportFileNameSlug() {
        let theme = CustomTheme(name: "Midnight Phosphor v2!", colors: sampleColors)
        XCTAssertEqual(CustomThemeCodec.exportFileName(for: theme), "midnight-phosphor-v2.linkpoint-theme.json")

        let symbolsOnly = CustomTheme(name: "!!!", colors: sampleColors)
        XCTAssertEqual(CustomThemeCodec.exportFileName(for: symbolsOnly), "linkpoint-theme.linkpoint-theme.json")
    }

    func testMergedFallbackColorsUseDraftPolarityWhenOptionalTokensOmitted() {
        let darkBase = Palettes.byKey("ink")
        XCTAssertFalse(darkBase.light)

        // Valid v1 light theme omitting all 4 optional tokens (onerr, onok, onwarn, muted).
        let lightDraft = CustomTheme(
            version: 1,
            active: true,
            name: "Imported Daylight",
            colors: [
                "pri": "#0055AA",
                "sec": "#226688",
                "sec2": "#774400",
                "bg": "#F8FAFC",
                "surf": "#FFFFFF",
                "surf2": "#EEF2F6",
                "ink": "#111827",
                "ink2": "#374151",
                "ok": "#166534",
                "warn": "#92400E",
                "err": "#991B1B",
            ]
        )

        let mergedFallbacks = CustomThemeCodec.fallbackColors(for: darkBase, draftTheme: lightDraft)
        let warnings = CustomThemeCodec.auditCustomThemeContrast(
            colors: lightDraft.colors,
            fallbackColors: mergedFallbacks
        )
        XCTAssertTrue(
            warnings.isEmpty,
            "Expected 0 contrast warnings with merged light-polarity fallbacks, got \(warnings)"
        )

        // Verify optional tokens were derived for the light theme rather than dark base.
        if let onErrHex = mergedFallbacks["onerr"],
           let onErr = CustomThemeCodec.parseHexToRGB(onErrHex),
           let err = CustomThemeCodec.parseHexToRGB("#991B1B") {
            XCTAssertGreaterThanOrEqual(
                ColorContrast.contrastRatio(onErr, err),
                ColorContrast.wcagAAText
            )
        } else {
            XCTFail("Expected derived onerr fallback")
        }
    }

    @MainActor
    func testRenderingSettingsStoreKeepsTransientPreviewOutOfPersistence() {
        let store = RenderingSettingsStore()
        let gridKey = "test-grid-\(UUID().uuidString)"
        let accountName = "PreviewTester"
        store.onRememberedAccount = { (gridKey: gridKey, name: accountName) }
        defer {
            if let dir = AppearanceStore.settingsDirectory(gridKey: gridKey, name: accountName) {
                try? FileManager.default.removeItem(at: dir)
            }
        }

        let previewTheme = CustomTheme(
            version: 1,
            active: true,
            name: "Unsaved Preview",
            colors: sampleColors
        )

        // Setting a preview updates in-memory customTheme without mutating persistedCustomTheme.
        store.setCustomThemePreview(previewTheme)
        XCTAssertNil(store.persistedCustomTheme)
        XCTAssertEqual(store.previewCustomTheme, previewTheme)
        XCTAssertEqual(store.customTheme, previewTheme)

        // Switching layout and toggling glass must NOT persist the unsaved preview.
        store.setLayout("terminal")
        store.setGlassEffectsEnabled(false)
        XCTAssertEqual(store.customTheme, previewTheme)
        XCTAssertNil(store.persistedCustomTheme)

        let persistedDuringPreview = AppearanceValue.parse(
            AppearanceStore.load(gridKey: gridKey, name: accountName)
        )
        XCTAssertEqual(persistedDuringPreview.layoutKey, "terminal")
        XCTAssertFalse(persistedDuringPreview.glassEffectsEnabled)
        XCTAssertNil(persistedDuringPreview.customThemeJson)

        // Clearing preview reverts customTheme back to persistedCustomTheme (nil).
        store.clearCustomThemePreview()
        XCTAssertNil(store.previewCustomTheme)
        XCTAssertNil(store.customTheme)

        // Explicitly saving persists custom_theme_v1 and clears previewCustomTheme.
        let savedTheme = CustomTheme(
            version: 1,
            active: true,
            name: "Saved Studio",
            colors: sampleColors
        )
        store.saveCustomTheme(savedTheme)
        XCTAssertEqual(store.persistedCustomTheme, savedTheme)
        XCTAssertNil(store.previewCustomTheme)
        XCTAssertEqual(store.customTheme, savedTheme)

        let persistedAfterSave = AppearanceValue.parse(
            AppearanceStore.load(gridKey: gridKey, name: accountName)
        )
        XCTAssertEqual(
            CustomThemeCodec.parsePersistedOrNull(persistedAfterSave.customThemeJson),
            savedTheme
        )

        // Previewing new edits on top of a saved theme does not overwrite saved persistence.
        store.setCustomThemePreview(previewTheme)
        store.setLayout("polished")
        let persistedAfterLayoutChange = AppearanceValue.parse(
            AppearanceStore.load(gridKey: gridKey, name: accountName)
        )
        XCTAssertEqual(
            CustomThemeCodec.parsePersistedOrNull(persistedAfterLayoutChange.customThemeJson),
            savedTheme
        )

        // Clearing preview restores the saved theme.
        store.clearCustomThemePreview()
        XCTAssertEqual(store.customTheme, savedTheme)

        // Selecting a built-in palette clears both persisted and preview custom themes.
        store.setCustomThemePreview(previewTheme)
        store.setPalette("ink")
        XCTAssertNil(store.persistedCustomTheme)
        XCTAssertNil(store.previewCustomTheme)
        XCTAssertNil(store.customTheme)
    }

    // MARK: - Hoisted Draft & Dirty-State Tracking

    func testCustomThemeDraftStatePreservesUnsavedEditsAcrossTabSwitchesAndSupportsSaveDiscardReset() {
        let basePalette = Palettes.byKey("phosphor")
        var state = CustomThemeDraftState()

        // Initial sync seeds from base palette with clean state.
        state.syncFromStore(palette: basePalette, persistedCustomTheme: nil, force: true)
        XCTAssertEqual(state.initializedPaletteKey, basePalette.key)
        XCTAssertFalse(state.hasUnsavedEdits)
        let originalPrimary = state.draftTheme.colors["pri"]

        // Applying a color edit marks the draft dirty.
        var edited = state.draftTheme
        edited.active = true
        edited.colors["pri"] = "#FF3366"
        state.applyEdit(edited)
        XCTAssertTrue(state.hasUnsavedEdits)
        XCTAssertEqual(state.draftTheme.colors["pri"], "#FF3366")

        // Non-forced sync (e.g. switching tabs and returning to Customize) preserves unsaved edits.
        state.syncFromStore(palette: basePalette, persistedCustomTheme: nil, force: false)
        XCTAssertTrue(state.hasUnsavedEdits)
        XCTAssertEqual(state.draftTheme.colors["pri"], "#FF3366")

        // External persisted change reconciliation does not clobber active unsaved edits.
        state.reconcilePersistedChange(nil, palette: basePalette)
        XCTAssertTrue(state.hasUnsavedEdits)
        XCTAssertEqual(state.draftTheme.colors["pri"], "#FF3366")

        // Discarding reverts to baseline and clears dirty state.
        state.discardUnsavedEdits()
        XCTAssertFalse(state.hasUnsavedEdits)
        XCTAssertEqual(state.draftTheme.colors["pri"], originalPrimary)

        // Saving updates baseline and clears dirty state.
        state.applyEdit(edited)
        XCTAssertTrue(state.hasUnsavedEdits)
        state.markSaved(edited)
        XCTAssertFalse(state.hasUnsavedEdits)
        XCTAssertEqual(state.baselineTheme, edited)
        XCTAssertEqual(state.draftTheme, edited)

        // Resetting restores base palette and clears dirty state.
        state.markReset(palette: basePalette)
        XCTAssertFalse(state.hasUnsavedEdits)
        XCTAssertFalse(state.draftTheme.active)
        XCTAssertEqual(state.draftTheme.colors["pri"], originalPrimary)
    }
}

final class CustomThemeLocalizedDefaultNameTests: XCTestCase {
    private let colors: [String: String] = [
        "pri": "#6CFF9A", "sec": "#8AD0B0", "sec2": "#F2A65A",
        "bg": "#0A1112", "surf": "#101A1C", "surf2": "#1B2A2D",
        "ink": "#D7F5E6", "ink2": "#A7C8BC", "ok": "#6CFF9A",
        "warn": "#FFC98A", "err": "#FF8093",
    ]

    func testBlankNameFallsBackToLocalizedDefault() {
        let localized = "Mein Linkpoint-Theme"
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(
                nil, localizedDefaultName: localized
            ),
            localized
        )
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(
                "   ", localizedDefaultName: localized
            ),
            localized
        )
    }

    func testNonBlankNameWinsAndBlankLocalizedFallsToEnglish() {
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(
                "  Neon  ", localizedDefaultName: "Mein"
            ),
            "Neon"
        )
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(
                nil, localizedDefaultName: "   "
            ),
            CustomThemeCodec.defaultThemeName
        )
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(nil),
            CustomThemeCodec.defaultThemeName
        )
    }

    func testLocalizedDefaultIsTrimmedAndCapped() {
        let long = "  " + String(repeating: "x", count: 60)
        XCTAssertEqual(
            CustomThemeCodec.normalizeThemeName(
                nil, localizedDefaultName: long
            ),
            String(repeating: "x",
                   count: CustomThemeCodec.maxThemeNameLength)
        )
    }

    func testCodecRoundTripKeepsLocalizedBlankName() {
        let localized = "Mon theme Linkpoint"
        let theme = CustomTheme(name: "  ", colors: colors)
        let json = CustomThemeCodec.toJsonString(
            theme, pretty: false, localizedDefaultName: localized
        )
        XCTAssertTrue(json.contains(localized))
        let parsed = CustomThemeCodec.parsePersistedOrNull(
            json, localizedDefaultName: localized
        )
        XCTAssertEqual(parsed?.name, localized)
        let encoded = CustomThemeCodec.encodeSharedTheme(
            theme, localizedDefaultName: localized
        )
        let decoded = CustomThemeCodec.decodeSharedTheme(
            encoded, localizedDefaultName: localized
        )
        XCTAssertEqual(decoded?.name, localized)
    }
}
