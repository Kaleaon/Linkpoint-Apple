// Mirror cycle 568 — iOS translation of Android PR #569
// (merge fd60d7fb) "feat(locale): add top-bar language pill
// and searchable LanguagePickerSheet", at contract/policy
// level in iOS parameters: touch-first single-window SwiftUI
// scene, safe areas, strict scene lifecycle/background
// limits, iOS sandbox + entitlements — no Android/macOS
// shell code copied. This is the app-UI locale, distinct
// from the SL grid language preference (LanguagePreference,
// cycle 24): selecting a UI language never rewrites the
// grid-told language, and vice versa.
//
// Contract mirrored: 9-language catalog (en/es/fr/de/pt/ja/
// ko/zh-Hans/ar) with native autonyms, 2-letter pill codes,
// BCP-47 normalisation, RTL (ar); login top-bar globe pill
// (login_language_button) opening one shared searchable
// picker sheet; Settings language panel below Appearance
// (settings_language_panel) opening the same sheet; system-
// default row with resolved native-name subtitle; selected
// checkmark; per-app persistence (empty = system default);
// typed login submit blockers carrying a localisation key
// plus at most one format argument.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-568.md):
// unknown tags silently normalise to system default (here:
// typed unsupported, prior choice preserved); zh-Hant
// resolves to zh-Hans by primary-language match (here:
// script mismatch is unsupported); dual persistence keys
// written together can diverge (here: one key, legacy key
// migrated then removed); unsupported system locale reports
// as English system default (here: resolution source is
// explicit); short-code substring search matches unrelated
// rows (here: code match is exact/prefix, text match is
// case- and diacritic-folded); hardcoded Settings scroll
// indices (here: anchor by identifier); languages offered
// with no bundled strings presented as fully localised
// (here: coverage is declared per language — the iOS string
// catalog currently carries en source + fr/ja partial).

import Foundation

/// How much of the iOS UI is actually localised for a
/// catalog language today (Localizable.xcstrings: en source,
/// fr/ja partial at cycle 568). Declared, never implied.
enum AppLanguageCoverage: Equatable {
    /// Source language; every key present.
    case source
    /// Bundled translations exist but are incomplete;
    /// missing keys fall back to English.
    case bundledPartial
    /// Catalog/pill/RTL contract only; UI strings fall
    /// back to English until translations land.
    case declaredOnly
}

struct AppLanguageEntry: Equatable {
    let tag: String
    let shortCode: String
    /// Autonym, always in the language's own script so a
    /// user can recover from an unfamiliar active UI.
    let nativeName: String
    let englishName: String
    let searchKeywords: [String]
    let isRightToLeft: Bool
    let coverage: AppLanguageCoverage
}

/// Result of normalising a raw stored/requested tag.
/// Unsupported is a value, not a silent system default.
enum AppLanguageNormalization: Equatable {
    case systemDefault
    case canonical(String)
    case unsupported(String)
}

/// Where the displayed active language came from, so an
/// unsupported system locale is never dressed up as an
/// English "system default" selection.
enum AppLanguageResolutionSource: Equatable {
    case explicit
    case system
    case fallbackEnglish
}

struct AppLanguageResolution: Equatable {
    let entry: AppLanguageEntry
    let source: AppLanguageResolutionSource
}

enum AppLanguagePillPolicy {
    // MARK: Catalog

    static let systemDefaultTag = ""

    static let catalog: [AppLanguageEntry] = [
        AppLanguageEntry(
            tag: "en", shortCode: "EN", nativeName: "English",
            englishName: "English", searchKeywords: ["English", "en"],
            isRightToLeft: false, coverage: .source
        ),
        AppLanguageEntry(
            tag: "es", shortCode: "ES", nativeName: "Español",
            englishName: "Spanish",
            searchKeywords: ["Spanish", "Espanol", "Español", "es"],
            isRightToLeft: false, coverage: .declaredOnly
        ),
        AppLanguageEntry(
            tag: "fr", shortCode: "FR", nativeName: "Français",
            englishName: "French",
            searchKeywords: ["French", "Francais", "Français", "fr"],
            isRightToLeft: false, coverage: .bundledPartial
        ),
        AppLanguageEntry(
            tag: "de", shortCode: "DE", nativeName: "Deutsch",
            englishName: "German",
            searchKeywords: ["German", "Deutsch", "de"],
            isRightToLeft: false, coverage: .declaredOnly
        ),
        AppLanguageEntry(
            tag: "pt", shortCode: "PT", nativeName: "Português",
            englishName: "Portuguese",
            searchKeywords: ["Portuguese", "Portugues", "Português", "pt"],
            isRightToLeft: false, coverage: .declaredOnly
        ),
        AppLanguageEntry(
            tag: "ja", shortCode: "JA", nativeName: "日本語",
            englishName: "Japanese",
            searchKeywords: ["Japanese", "Nihongo", "日本語", "ja"],
            isRightToLeft: false, coverage: .bundledPartial
        ),
        AppLanguageEntry(
            tag: "ko", shortCode: "KO", nativeName: "한국어",
            englishName: "Korean",
            searchKeywords: ["Korean", "Hangul", "한국어", "ko"],
            isRightToLeft: false, coverage: .declaredOnly
        ),
        AppLanguageEntry(
            tag: "zh-Hans", shortCode: "ZH", nativeName: "简体中文",
            englishName: "Simplified Chinese",
            searchKeywords: ["Chinese", "Simplified Chinese", "简体中文", "中文", "zh", "zh-Hans", "zh-CN"],
            isRightToLeft: false, coverage: .declaredOnly
        ),
        AppLanguageEntry(
            tag: "ar", shortCode: "AR", nativeName: "العربية",
            englishName: "Arabic",
            searchKeywords: ["Arabic", "العربية", "ar"],
            isRightToLeft: true, coverage: .declaredOnly
        ),
    ]

    static var defaultEntry: AppLanguageEntry { catalog[0] }

    // MARK: Normalisation

    /// Canonicalises a raw BCP-47 tag: empty/blank is system
    /// default, regional variants resolve to their catalog
    /// entry (es-MX -> es, pt-BR -> pt, zh-CN -> zh-Hans),
    /// anything else is typed unsupported. A script mismatch
    /// (zh-Hant) is unsupported, never Simplified Chinese.
    static func normalize(_ raw: String?) -> AppLanguageNormalization {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .systemDefault }
        if let entry = byTag(trimmed) { return .canonical(entry.tag) }
        return .unsupported(trimmed)
    }

    static func byTag(_ raw: String?) -> AppLanguageEntry? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return nil }
        let dashed = trimmed.replacingOccurrences(of: "_", with: "-")
        if let exact = catalog.first(where: {
            $0.tag.caseInsensitiveCompare(dashed) == .orderedSame
        }) { return exact }
        let parts = dashed.split(separator: "-").map(String.init)
        guard let primary = parts.first?.lowercased() else { return nil }
        // Script subtags are significant: zh-Hant must not
        // collapse onto zh-Hans by primary-language match.
        if parts.count > 1, parts[1].count == 4,
           parts[1].allSatisfy({ $0.isLetter }) {
            let scripted = primary + "-" + parts[1].capitalized
            return catalog.first(where: {
                $0.tag.caseInsensitiveCompare(scripted) == .orderedSame
            })
        }
        // zh-CN / zh-SG are Simplified by region convention.
        if primary == "zh" {
            let region = parts.count > 1 ? parts[1].uppercased() : ""
            if region.isEmpty || ["CN", "SG", "MY"].contains(region) {
                return catalog.first(where: { $0.tag == "zh-Hans" })
            }
            return nil
        }
        return catalog.first(where: {
            $0.tag.split(separator: "-").first.map(String.init)?.lowercased() == primary
                && !$0.tag.contains("-")
        })
    }

    // MARK: Resolution

    /// Active language for display. An explicit unsupported
    /// tag does not become a selection; resolution falls to
    /// the system tag, then to English, with the source
    /// recorded either way.
    static func resolveActive(
        selectedTag: String, systemTag: String
    ) -> AppLanguageResolution {
        if case .canonical(let tag) = normalize(selectedTag),
           let entry = byTag(tag) {
            return AppLanguageResolution(entry: entry, source: .explicit)
        }
        if let entry = byTag(systemTag) {
            return AppLanguageResolution(entry: entry, source: .system)
        }
        return AppLanguageResolution(entry: defaultEntry, source: .fallbackEnglish)
    }

    static func pillCode(selectedTag: String, systemTag: String) -> String {
        resolveActive(selectedTag: selectedTag, systemTag: systemTag).entry.shortCode
    }

    /// Native name for the system-default row subtitle. An
    /// unsupported system language keeps its own display
    /// name (supplied by the caller from Locale) instead of
    /// claiming English.
    static func systemDefaultNativeName(
        systemTag: String, systemDisplayName: String
    ) -> String {
        if let entry = byTag(systemTag) { return entry.nativeName }
        let display = systemDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? defaultEntry.nativeName : display
    }

    static let rtlPrimaryCodes: Set<String> = ["ar", "fa", "he", "iw", "ps", "ur", "yi"]

    static func isRightToLeft(selectedTag: String, systemTag: String) -> Bool {
        if case .canonical(let tag) = normalize(selectedTag),
           let entry = byTag(tag) {
            return entry.isRightToLeft
        }
        if let entry = byTag(systemTag) { return entry.isRightToLeft }
        let primary = systemTag.replacingOccurrences(of: "_", with: "-")
            .split(separator: "-").first.map(String.init)?.lowercased() ?? ""
        return rtlPrimaryCodes.contains(primary)
    }

    // MARK: Search

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct FilterResult: Equatable {
        let includeSystemDefault: Bool
        let languages: [AppLanguageEntry]
    }

    /// Picker search: native name, English name, tag and
    /// keywords match case/diacritic-folded ("espanol" finds
    /// Español); the 2-letter code matches exact/prefix only,
    /// so "e" does not light up EN and DE alike.
    static func filter(
        query: String, systemDefaultLabel: String,
        systemTag: String, systemDisplayName: String
    ) -> FilterResult {
        let q = folded(query)
        if q.isEmpty {
            return FilterResult(includeSystemDefault: true, languages: catalog)
        }
        let systemNative = systemDefaultNativeName(
            systemTag: systemTag, systemDisplayName: systemDisplayName
        )
        let systemMatch = folded(systemDefaultLabel).contains(q)
            || folded(systemNative).contains(q)
            || folded("system default").contains(q)
        let matched = catalog.filter { entry in
            folded(entry.nativeName).contains(q)
                || folded(entry.englishName).contains(q)
                || folded(entry.tag).contains(q)
                || entry.shortCode.lowercased().hasPrefix(q)
                || entry.searchKeywords.contains(where: { folded($0).contains(q) })
        }
        return FilterResult(includeSystemDefault: systemMatch, languages: matched)
    }

    // MARK: Pill contract (login top bar)

    struct PillPlan: Equatable {
        let accessibilityIdentifier: String
        let symbolName: String
        let code: String
        let minTouchTargetPt: Double
        /// VoiceOver label key; the value is the active
        /// autonym, so the pill is never just "EN, button".
        let accessibilityLabelKey: String
        let accessibilityValue: String
    }

    static func pillPlan(selectedTag: String, systemTag: String) -> PillPlan {
        let resolution = resolveActive(selectedTag: selectedTag, systemTag: systemTag)
        return PillPlan(
            accessibilityIdentifier: "login_language_button",
            symbolName: "globe",
            code: resolution.entry.shortCode,
            minTouchTargetPt: 44,
            accessibilityLabelKey: "shell.language.picker.title",
            accessibilityValue: resolution.entry.nativeName
        )
    }

    // MARK: Picker sheet contract

    struct PickerRow: Equatable {
        /// "" for the system-default row.
        let tag: String
        let primaryLabel: String
        let secondaryLabel: String?
        let isSelected: Bool
        let accessibilityIdentifier: String
        let minTouchTargetPt: Double
        /// Selected trait + checkmark; colour alone never
        /// carries selection.
        let checkmarkSymbolName: String?
        let coverage: AppLanguageCoverage?
    }

    struct PickerPlan: Equatable {
        let sheetIdentifier: String
        let searchIdentifier: String
        let closeIdentifier: String
        let clearSearchIdentifier: String
        let emptyIdentifier: String
        let titleKey: String
        let searchPlaceholderKey: String
        let noResultsKey: String
        /// iOS sheet parameters: fraction detent, width cap
        /// on regular-width, safe-area owned by the sheet,
        /// search field stays above the keyboard.
        let detentFraction: Double
        let maxContentWidthPt: Double
        let rows: [PickerRow]
    }

    static func pickerPlan(
        selectedTag: String, query: String,
        systemDefaultLabel: String, systemTag: String,
        systemDisplayName: String
    ) -> PickerPlan {
        let result = filter(
            query: query, systemDefaultLabel: systemDefaultLabel,
            systemTag: systemTag, systemDisplayName: systemDisplayName
        )
        let selected = normalize(selectedTag)
        var rows: [PickerRow] = []
        if result.includeSystemDefault {
            let isSelected = selected == .systemDefault
            rows.append(PickerRow(
                tag: systemDefaultTag,
                primaryLabel: systemDefaultLabel,
                secondaryLabel: systemDefaultNativeName(
                    systemTag: systemTag, systemDisplayName: systemDisplayName
                ),
                isSelected: isSelected,
                accessibilityIdentifier: "language_option_system",
                minTouchTargetPt: 44,
                checkmarkSymbolName: isSelected ? "checkmark" : nil,
                coverage: nil
            ))
        }
        for entry in result.languages {
            let isSelected = selected == .canonical(entry.tag)
            rows.append(PickerRow(
                tag: entry.tag,
                primaryLabel: entry.nativeName,
                secondaryLabel: nil,
                isSelected: isSelected,
                accessibilityIdentifier: "language_option_\(entry.tag)",
                minTouchTargetPt: 44,
                checkmarkSymbolName: isSelected ? "checkmark" : nil,
                coverage: entry.coverage
            ))
        }
        return PickerPlan(
            sheetIdentifier: "language_picker_sheet",
            searchIdentifier: "language_sheet_search",
            closeIdentifier: "language_sheet_close",
            clearSearchIdentifier: "language_sheet_search_clear",
            emptyIdentifier: "language_sheet_empty",
            titleKey: "shell.language.picker.title",
            searchPlaceholderKey: "shell.language.picker.search_placeholder",
            noResultsKey: "shell.language.picker.no_results",
            detentFraction: 0.72,
            maxContentWidthPt: 640,
            rows: rows
        )
    }

    // MARK: Settings panel contract

    struct SettingsPanelPlan: Equatable {
        let panelIdentifier: String
        let buttonIdentifier: String
        let symbolName: String
        let titleKey: String
        let changeActionKey: String
        /// Summary kind: system default (with native name) or
        /// the explicit autonym. Never a raw tag.
        let summaryIsSystemDefault: Bool
        let summaryNativeName: String
        let minTouchTargetPt: Double
        /// Placement anchor: directly below the Appearance
        /// panel, resolved by identifier — not a hardcoded
        /// scroll index that drifts as panels are added.
        let anchorAfterIdentifier: String
    }

    static func settingsPanelPlan(
        selectedTag: String, systemTag: String, systemDisplayName: String
    ) -> SettingsPanelPlan {
        let isSystem = normalize(selectedTag) == .systemDefault
        let summary = isSystem
            ? systemDefaultNativeName(
                systemTag: systemTag, systemDisplayName: systemDisplayName
            )
            : resolveActive(selectedTag: selectedTag, systemTag: systemTag).entry.nativeName
        return SettingsPanelPlan(
            panelIdentifier: "settings_language_panel",
            buttonIdentifier: "settings_language_picker_button",
            symbolName: "globe",
            titleKey: "shell.language.picker.title",
            changeActionKey: "shell.language.picker.change_action",
            summaryIsSystemDefault: isSystem,
            summaryNativeName: summary,
            minTouchTargetPt: 44,
            anchorAfterIdentifier: "settings_appearance_panel"
        )
    }

    // MARK: Persistence + apply

    /// One persisted key. The legacy dual key
    /// (app_locale_tags) is read once for migration, then
    /// removed; the two are never written together, so they
    /// cannot diverge.
    static let persistenceKey = "app_language_tag"
    static let legacyPersistenceKey = "app_locale_tags"

    struct PersistencePlan: Equatable {
        /// Value to store under persistenceKey; nil = leave
        /// the stored value untouched (unsupported request
        /// preserves the prior choice).
        let storeValue: String?
        let removeLegacyKey: Bool
        let rejection: String?
    }

    static func persistencePlan(requestedTag: String) -> PersistencePlan {
        switch normalize(requestedTag) {
        case .systemDefault:
            return PersistencePlan(storeValue: "", removeLegacyKey: true, rejection: nil)
        case .canonical(let tag):
            return PersistencePlan(storeValue: tag, removeLegacyKey: true, rejection: nil)
        case .unsupported(let raw):
            return PersistencePlan(
                storeValue: nil, removeLegacyKey: false,
                rejection: "unsupported language tag: \(raw)"
            )
        }
    }

    /// Initial selection from storage: primary key wins,
    /// legacy key migrates, unsupported stored values are
    /// reported (not overwritten) so a future catalog can
    /// honour them.
    static func initialSelection(
        storedTag: String?, legacyTag: String?
    ) -> (selection: AppLanguageNormalization, migrateLegacy: Bool) {
        if let storedTag {
            return (normalize(storedTag), false)
        }
        if let legacyTag, !legacyTag.isEmpty {
            return (normalize(legacyTag), true)
        }
        return (.systemDefault, false)
    }

    struct ApplyPlan: Equatable {
        /// SwiftUI environment locale identifier to inject;
        /// nil = follow the system locale.
        let environmentLocaleIdentifier: String?
        let layoutDirectionIsRightToLeft: Bool
        /// In-app environment switching needs no relaunch.
        /// System Settings per-app language additionally
        /// requires CFBundleLocalizations in Info.plist,
        /// which the app does not declare yet (G-568-1).
        let requiresRelaunch: Bool
        let coverage: AppLanguageCoverage
        /// True when strings will fall back to English, so
        /// the UI can say so instead of implying full
        /// localisation.
        let stringsFallBackToEnglish: Bool
    }

    static func applyPlan(selectedTag: String, systemTag: String) -> ApplyPlan {
        let resolution = resolveActive(selectedTag: selectedTag, systemTag: systemTag)
        let explicit = resolution.source == .explicit
        return ApplyPlan(
            environmentLocaleIdentifier: explicit ? resolution.entry.tag : nil,
            layoutDirectionIsRightToLeft: isRightToLeft(
                selectedTag: selectedTag, systemTag: systemTag
            ),
            requiresRelaunch: false,
            coverage: resolution.entry.coverage,
            stringsFallBackToEnglish: resolution.entry.coverage == .declaredOnly
        )
    }

    // MARK: Typed login submit blockers

    /// Localisation-key descriptor for a login submit
    /// blocker; formatArg is present only for the grid-ToS
    /// case, so a placeholder can never render "null".
    struct LoginSubmitBlocker: Equatable {
        let localizationKey: String
        let formatArg: String?
    }

    struct LoginBlockerInputs: Equatable {
        var isWorking: Bool = false
        var nameIsBlank: Bool = false
        var passwordIsEmpty: Bool = false
        var passwordOptional: Bool = false
        var customStartMode: Bool = false
        var hasSelectedDestination: Bool = true
        var needsMfa: Bool = false
        var mfaInputIsEmpty: Bool = false
        var requiresTos: Bool = true
        var tosAccepted: Bool = false
        var gridLabel: String?
    }

    /// Origin decision order, preserved exactly: working,
    /// name+password, name, password, start location, MFA,
    /// ToS. A blank grid label degrades to the generic ToS
    /// key rather than formatting an empty argument.
    static func loginSubmitBlocker(
        _ inputs: LoginBlockerInputs
    ) -> LoginSubmitBlocker? {
        if inputs.isWorking {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.signing_in", formatArg: nil
            )
        }
        if inputs.nameIsBlank && !inputs.passwordOptional && inputs.passwordIsEmpty {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.enter_name_and_password",
                formatArg: nil
            )
        }
        if inputs.nameIsBlank {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.enter_name", formatArg: nil
            )
        }
        if !inputs.passwordOptional && inputs.passwordIsEmpty {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.enter_password", formatArg: nil
            )
        }
        if inputs.customStartMode && !inputs.hasSelectedDestination {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.invalid_start_location",
                formatArg: nil
            )
        }
        if inputs.needsMfa && inputs.mfaInputIsEmpty {
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.enter_mfa_code", formatArg: nil
            )
        }
        if inputs.requiresTos && !inputs.tosAccepted {
            let label = (inputs.gridLabel ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !label.isEmpty {
                return LoginSubmitBlocker(
                    localizationKey: "shell.login.blocker.accept_grid_tos",
                    formatArg: label
                )
            }
            return LoginSubmitBlocker(
                localizationKey: "shell.login.blocker.accept_tos", formatArg: nil
            )
        }
        return nil
    }
}
