// Mirror cycle 568 — XCTest mirror of Android PR #569
// (merge fd60d7fb) language pill/picker contract,
// translated to the iOS policy. Not executed here: no
// Xcode on this VM — UNVERIFIED-ON-APPLE, Appetize owed
// (G-568-2).

import XCTest
#if canImport(LinkpointCore)
    @testable import LinkpointCore
#else
    @testable import Linkpoint
#endif

final class AppLanguagePillPolicyTests: XCTestCase {
    private typealias Policy = AppLanguagePillPolicy

    func testCatalogAutonymsCodesAndCoverage() {
        let expected: [(String, String, String)] = [
            ("en", "EN", "English"), ("es", "ES", "Español"),
            ("fr", "FR", "Français"), ("de", "DE", "Deutsch"),
            ("pt", "PT", "Português"), ("ja", "JA", "日本語"),
            ("ko", "KO", "한국어"), ("zh-Hans", "ZH", "简体中文"),
            ("ar", "AR", "العربية"),
        ]
        XCTAssertEqual(Policy.catalog.count, expected.count)
        for (tag, code, native) in expected {
            let entry = Policy.byTag(tag)
            XCTAssertEqual(entry?.shortCode, code)
            XCTAssertEqual(entry?.nativeName, native)
            XCTAssertEqual(Policy.pillCode(selectedTag: tag, systemTag: "en"), code)
        }
        XCTAssertEqual(Policy.byTag("en")?.coverage, .source)
        XCTAssertEqual(Policy.byTag("fr")?.coverage, .bundledPartial)
        XCTAssertEqual(Policy.byTag("ja")?.coverage, .bundledPartial)
        XCTAssertEqual(Policy.byTag("ar")?.coverage, .declaredOnly)
    }

    func testNormalizeCanonicalRegionalAndUnsupported() {
        XCTAssertEqual(Policy.normalize(nil), .systemDefault)
        XCTAssertEqual(Policy.normalize(""), .systemDefault)
        XCTAssertEqual(Policy.normalize("   "), .systemDefault)
        XCTAssertEqual(Policy.normalize("en-US"), .canonical("en"))
        XCTAssertEqual(Policy.normalize("es-MX"), .canonical("es"))
        XCTAssertEqual(Policy.normalize("pt_BR"), .canonical("pt"))
        XCTAssertEqual(Policy.normalize("zh-CN"), .canonical("zh-Hans"))
        XCTAssertEqual(Policy.normalize("zh-Hans-CN"), .canonical("zh-Hans"))
        XCTAssertEqual(Policy.normalize("zh"), .canonical("zh-Hans"))
        XCTAssertEqual(Policy.normalize("ar-SA"), .canonical("ar"))
        XCTAssertEqual(Policy.normalize("ZH-hans"), .canonical("zh-Hans"))
        // Defects not copied: unsupported is typed, and a
        // Traditional-Chinese script never becomes Simplified.
        XCTAssertEqual(Policy.normalize("xx-UNKNOWN"), .unsupported("xx-UNKNOWN"))
        XCTAssertEqual(Policy.normalize("zh-Hant"), .unsupported("zh-Hant"))
        XCTAssertEqual(Policy.normalize("zh-TW"), .unsupported("zh-TW"))
        XCTAssertEqual(Policy.normalize("it"), .unsupported("it"))
    }

    func testResolutionSourcesAndRtl() {
        XCTAssertEqual(
            Policy.resolveActive(selectedTag: "ja", systemTag: "fr").source, .explicit
        )
        let system = Policy.resolveActive(selectedTag: "", systemTag: "fr-FR")
        XCTAssertEqual(system.entry.tag, "fr")
        XCTAssertEqual(system.source, .system)
        let fallback = Policy.resolveActive(selectedTag: "", systemTag: "it-IT")
        XCTAssertEqual(fallback.entry.tag, "en")
        XCTAssertEqual(fallback.source, .fallbackEnglish)
        XCTAssertEqual(Policy.pillCode(selectedTag: "", systemTag: "fr"), "FR")
        XCTAssertTrue(Policy.isRightToLeft(selectedTag: "ar", systemTag: "en"))
        XCTAssertFalse(Policy.isRightToLeft(selectedTag: "en", systemTag: "ar"))
        XCTAssertTrue(Policy.isRightToLeft(selectedTag: "", systemTag: "he-IL"))
        XCTAssertFalse(Policy.isRightToLeft(selectedTag: "ja", systemTag: "en"))
    }

    func testSystemDefaultNativeNameKeepsUnsupportedDisplay() {
        XCTAssertEqual(
            Policy.systemDefaultNativeName(systemTag: "es-MX", systemDisplayName: "x"),
            "Español"
        )
        XCTAssertEqual(
            Policy.systemDefaultNativeName(systemTag: "it-IT", systemDisplayName: "Italiano"),
            "Italiano"
        )
        XCTAssertEqual(
            Policy.systemDefaultNativeName(systemTag: "it-IT", systemDisplayName: "  "),
            "English"
        )
    }

    func testFilterFoldedSearchAndCodePrefix() {
        let all = Policy.filter(
            query: "", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertTrue(all.includeSystemDefault)
        XCTAssertEqual(all.languages.count, Policy.catalog.count)

        let ja = Policy.filter(
            query: "日本語", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertFalse(ja.includeSystemDefault)
        XCTAssertEqual(ja.languages.map(\.tag), ["ja"])

        // Diacritic-folded: no accent needed to find Español.
        let es = Policy.filter(
            query: "espanol", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertEqual(es.languages.map(\.tag), ["es"])

        let ar = Policy.filter(
            query: "العربية", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertEqual(ar.languages.map(\.tag), ["ar"])

        let system = Policy.filter(
            query: "system", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertTrue(system.includeSystemDefault)

        let none = Policy.filter(
            query: "klingon", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertFalse(none.includeSystemDefault)
        XCTAssertTrue(none.languages.isEmpty)

        // Code match is exact/prefix, not substring.
        let de = Policy.filter(
            query: "de", systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertEqual(de.languages.map(\.tag), ["de"])
    }

    func testPillAndPickerPlans() {
        let pill = Policy.pillPlan(selectedTag: "ar", systemTag: "en")
        XCTAssertEqual(pill.accessibilityIdentifier, "login_language_button")
        XCTAssertEqual(pill.symbolName, "globe")
        XCTAssertEqual(pill.code, "AR")
        XCTAssertEqual(pill.minTouchTargetPt, 44)
        XCTAssertEqual(pill.accessibilityValue, "العربية")

        let plan = Policy.pickerPlan(
            selectedTag: "ja", query: "",
            systemDefaultLabel: "System default",
            systemTag: "fr", systemDisplayName: "Français"
        )
        XCTAssertEqual(plan.sheetIdentifier, "language_picker_sheet")
        XCTAssertEqual(plan.searchIdentifier, "language_sheet_search")
        XCTAssertEqual(plan.closeIdentifier, "language_sheet_close")
        XCTAssertEqual(plan.clearSearchIdentifier, "language_sheet_search_clear")
        XCTAssertEqual(plan.emptyIdentifier, "language_sheet_empty")
        XCTAssertEqual(plan.detentFraction, 0.72, accuracy: 0.001)
        XCTAssertEqual(plan.maxContentWidthPt, 640)
        XCTAssertEqual(plan.rows.count, Policy.catalog.count + 1)
        XCTAssertEqual(plan.rows[0].accessibilityIdentifier, "language_option_system")
        XCTAssertEqual(plan.rows[0].secondaryLabel, "Français")
        XCTAssertFalse(plan.rows[0].isSelected)
        let jaRow = plan.rows.first(where: { $0.tag == "ja" })
        XCTAssertEqual(jaRow?.accessibilityIdentifier, "language_option_ja")
        XCTAssertEqual(jaRow?.isSelected, true)
        XCTAssertEqual(jaRow?.checkmarkSymbolName, "checkmark")
        XCTAssertEqual(jaRow?.minTouchTargetPt, 44)
        XCTAssertEqual(
            plan.rows.filter(\.isSelected).count, 1
        )

        let systemPlan = Policy.pickerPlan(
            selectedTag: "", query: "klingon",
            systemDefaultLabel: "System default",
            systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertTrue(systemPlan.rows.isEmpty)
    }

    func testSettingsPanelPlan() {
        let explicit = Policy.settingsPanelPlan(
            selectedTag: "de", systemTag: "en", systemDisplayName: "English"
        )
        XCTAssertEqual(explicit.panelIdentifier, "settings_language_panel")
        XCTAssertEqual(explicit.buttonIdentifier, "settings_language_picker_button")
        XCTAssertFalse(explicit.summaryIsSystemDefault)
        XCTAssertEqual(explicit.summaryNativeName, "Deutsch")
        XCTAssertEqual(explicit.anchorAfterIdentifier, "settings_appearance_panel")
        XCTAssertEqual(explicit.minTouchTargetPt, 44)

        let system = Policy.settingsPanelPlan(
            selectedTag: "", systemTag: "ko-KR", systemDisplayName: "한국어"
        )
        XCTAssertTrue(system.summaryIsSystemDefault)
        XCTAssertEqual(system.summaryNativeName, "한국어")
    }

    func testPersistenceSingleKeyAndLegacyMigration() {
        XCTAssertEqual(Policy.persistenceKey, "app_language_tag")
        XCTAssertEqual(Policy.legacyPersistenceKey, "app_locale_tags")
        XCTAssertEqual(Policy.persistencePlan(requestedTag: "ja").storeValue, "ja")
        XCTAssertTrue(Policy.persistencePlan(requestedTag: "ja").removeLegacyKey)
        XCTAssertEqual(Policy.persistencePlan(requestedTag: "").storeValue, "")
        let rejected = Policy.persistencePlan(requestedTag: "it")
        XCTAssertNil(rejected.storeValue)
        XCTAssertNotNil(rejected.rejection)

        let primary = Policy.initialSelection(storedTag: "fr", legacyTag: "ja")
        XCTAssertEqual(primary.selection, .canonical("fr"))
        XCTAssertFalse(primary.migrateLegacy)
        let legacy = Policy.initialSelection(storedTag: nil, legacyTag: "ja")
        XCTAssertEqual(legacy.selection, .canonical("ja"))
        XCTAssertTrue(legacy.migrateLegacy)
        let none = Policy.initialSelection(storedTag: nil, legacyTag: nil)
        XCTAssertEqual(none.selection, .systemDefault)
        let storedUnsupported = Policy.initialSelection(storedTag: "it", legacyTag: nil)
        XCTAssertEqual(storedUnsupported.selection, .unsupported("it"))
    }

    func testApplyPlan() {
        let ar = Policy.applyPlan(selectedTag: "ar", systemTag: "en")
        XCTAssertEqual(ar.environmentLocaleIdentifier, "ar")
        XCTAssertTrue(ar.layoutDirectionIsRightToLeft)
        XCTAssertFalse(ar.requiresRelaunch)
        XCTAssertTrue(ar.stringsFallBackToEnglish)

        let fr = Policy.applyPlan(selectedTag: "fr", systemTag: "en")
        XCTAssertFalse(fr.layoutDirectionIsRightToLeft)
        XCTAssertFalse(fr.stringsFallBackToEnglish)

        let system = Policy.applyPlan(selectedTag: "", systemTag: "ja")
        XCTAssertNil(system.environmentLocaleIdentifier)
        XCTAssertEqual(system.coverage, .bundledPartial)
    }

    func testLoginSubmitBlockerOrderAndKeys() {
        typealias Inputs = AppLanguagePillPolicy.LoginBlockerInputs
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(isWorking: true))?.localizationKey,
            "shell.login.blocker.signing_in"
        )
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(
                nameIsBlank: true, passwordIsEmpty: true
            ))?.localizationKey,
            "shell.login.blocker.enter_name_and_password"
        )
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(nameIsBlank: true))?.localizationKey,
            "shell.login.blocker.enter_name"
        )
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(passwordIsEmpty: true))?.localizationKey,
            "shell.login.blocker.enter_password"
        )
        XCTAssertNil(Policy.loginSubmitBlocker(Inputs(
            passwordIsEmpty: true, passwordOptional: true, tosAccepted: true
        )))
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(
                customStartMode: true, hasSelectedDestination: false
            ))?.localizationKey,
            "shell.login.blocker.invalid_start_location"
        )
        XCTAssertEqual(
            Policy.loginSubmitBlocker(Inputs(
                needsMfa: true, mfaInputIsEmpty: true
            ))?.localizationKey,
            "shell.login.blocker.enter_mfa_code"
        )
        let grid = Policy.loginSubmitBlocker(Inputs(gridLabel: "Agni"))
        XCTAssertEqual(grid?.localizationKey, "shell.login.blocker.accept_grid_tos")
        XCTAssertEqual(grid?.formatArg, "Agni")
        // Blank grid label degrades to the generic key, no
        // empty format argument.
        let generic = Policy.loginSubmitBlocker(Inputs(gridLabel: "   "))
        XCTAssertEqual(generic?.localizationKey, "shell.login.blocker.accept_tos")
        XCTAssertNil(generic?.formatArg)
        XCTAssertNil(Policy.loginSubmitBlocker(Inputs(tosAccepted: true)))
    }
}
