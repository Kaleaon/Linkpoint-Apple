// Linkpoint for iOS — Locale-aware localization helper and
// placeholder substitution (pure Swift, LinkpointCore-safe).
//
// Resolves catalog keys from `Localizable.xcstrings` using the
// active SwiftUI `@Environment(\.locale)` or `bridge.appLocale`
// instead of the OS process locale (`Locale.current`), so live
// language switching works across all core surfaces without
// restarting the app.
//
// Kept free of UIKit and `linkpoint_base` dependencies so
// `LinkpointCore` and `swift test` continue to build and pass
// on both Linux and macOS.

import Foundation

/// Shared locale-aware lookup and placeholder substitution for
/// `Localizable.xcstrings`.
enum AppLocalization {
    /// Shipped catalog locales verified for 100% parity on core
    /// and migrated keys.
    static let supportedLocales: [String] = ["en", "fr", "ja"]

    /// All placeholder token names present across the U-63
    /// catalog (`{name}`, `{reason}`, `{status}`, `{destination}`,
    /// `{state}`, `{amount}`, `{target}`).
    static let catalogPlaceholderNames: [String] = [
        "name",
        "reason",
        "status",
        "destination",
        "state",
        "amount",
        "target",
    ]

    /// Typed keys referenced by the migrated core surfaces
    /// (LanguageSettingsView, LoginView, ConnectedView,
    /// BalanceAndPaymentsView, and GroupChatView). Every case is
    /// verified by `AppLocalizationTests` to exist in
    /// `Linkpoint/Localizable.xcstrings` with non-empty `en`,
    /// `fr`, and `ja` translations.
    enum CoreKey: String, CaseIterable {
        // MARK: - Common

        case commonClose = "common.close"
        case commonDismiss = "common.dismiss"
        case commonDone = "common.done"
        case commonOff = "common.off"
        case commonOn = "common.on"
        case commonRemove = "common.remove"
        case commonSave = "common.save"

        // MARK: - Screens

        case screenCache = "screen.cache"
        case screenDiagnostics = "screen.diagnostics"
        case screenGroups = "screen.groups"
        case screenInventory = "screen.inventory"

        // MARK: - Language settings sheet

        case shellLanguageTitle = "shell.language.title"
        case shellLanguageSystemDefault = "shell.language.system_default"
        case shellLanguageShareWithScripts = "shell.language.share_with_scripts"
        case shellLanguageShareExplainer = "shell.language.share_explainer"
        case shellLanguageSavedChoiceExplainer = "shell.language.saved_choice_explainer"
        case shellLanguageApply = "shell.language.apply"
        case shellLanguageApplyA11y = "shell.language.apply_a11y"
        case shellLanguageUsingResolved = "shell.language.using_resolved"
        case shellLanguagePurgeCacheNotice = "shell.language.purge_cache_notice"
        case shellLanguageStatusSavedConnected = "shell.language.status.saved_connected"
        case shellLanguageStatusSavedOffline = "shell.language.status.saved_offline"
        case shellLanguageStatusSaveFailed = "shell.language.status.save_failed"
        case shellLanguageStatusRefused = "shell.language.status.refused"
        case shellLanguagePushPushed = "shell.language.push.pushed"
        case shellLanguagePushSending = "shell.language.push.sending"
        case shellLanguagePushNoCap = "shell.language.push.no_cap"
        case shellLanguagePushFailed = "shell.language.push.failed"
        case shellLanguagePushPendingBase = "shell.language.push.pending_base"
        case shellLanguagePushNoSession = "shell.language.push.no_session"

        // MARK: - Shared shell / appearance

        case shellAppearanceTitle = "shell.appearance.title"

        // MARK: - Login screen

        case loginAvatarName = "login.avatar_name"
        case loginPassword = "login.password"
        case loginSavedProfile = "login.saved_profile"
        case loginGrid = "login.grid"
        case loginSavedAccounts = "login.saved_accounts"
        case loginCustomProfile = "login.custom_profile"
        case loginAuthenticatorCode = "login.authenticator_code"
        case loginCreateAccount = "login.create_account"
        case loginForgotPassword = "login.forgot_password"
        case loginStartAt = "login.start_at"
        case loginStartLastLocation = "login.start.last_location"
        case loginStartHome = "login.start.home"
        case loginStartCustom = "login.start.custom"
        case loginStartCustomEllipsis = "login.start.custom_ellipsis"
        case loginStartCustomPlaceholder = "login.start.custom_placeholder"
        case loginStartRegion = "login.start.region"
        case loginStartDestination = "login.start.destination"
        case loginStartInvalid = "login.start.invalid"
        case loginRememberName = "login.remember_name"
        case loginTosReadLink = "login.tos.read_link"
        case loginTosReadWebsite = "login.tos.read_website"
        case loginTosAgree = "login.tos.agree"
        case loginLoggingIn = "login.logging_in"
        case loginLogIn = "login.log_in"
        case loginBugReportSend = "login.bug_report.send"
        case loginBugReportSendWithCount = "login.bug_report.send_with_count"
        case loginPasswordNotice = "login.password_notice"

        // MARK: - Connected shell actions

        case shellActionAutomation = "shell.action.automation"
        case shellActionTextMode = "shell.action.text_mode"
        case shellActionGestures = "shell.action.gestures"
        case shellActionMinimap = "shell.action.minimap"
        case shellActionCamera = "shell.action.camera"
        case shellActionQuickPrefs = "shell.action.quick_prefs"
        case shellActionDirector = "shell.action.director"
        case shellActionLod = "shell.action.lod"
        case shellActionVoiceModeration = "shell.action.voice_moderation"
        case shellActionPrivacy = "shell.action.privacy"
        case shellActionMotionSmoothing = "shell.action.motion_smoothing"
        case shellActionAccessibility = "shell.action.accessibility"
        case shellActionControls = "shell.action.controls"
        case shellActionAnimationOverrider = "shell.action.animation_overrider"
        case shellActionShadowDetail = "shell.action.shadow_detail"
        case shellActionGraphics = "shell.action.graphics"
        case shellActionGlowBloom = "shell.action.glow_bloom"
        case shellActionAssetStreaming = "shell.action.asset_streaming"
        case shellActionMessageRules = "shell.action.message_rules"
        case shellActionBugReports = "shell.action.bug_reports"
        case shellActionLocalRegion = "shell.action.local_region"
        case shellActionDockedLayout = "shell.action.docked_layout"
        case shellActionUpdates = "shell.action.updates"
        case shellActionSavedAccounts = "shell.action.saved_accounts"
        case shellActionChatLogs = "shell.action.chat_logs"
        case shellActionUpload = "shell.action.upload"
        case shellActionLogOut = "shell.action.log_out"
        case shellActionOpenGraphicsSettings = "shell.action.open_graphics_settings"
        case shellBalanceWithAmount = "shell.balance.with_amount"
        case shellBalanceUnknown = "shell.balance.unknown"

        // MARK: - Payments & Balance sheet

        case paymentBalanceTitle = "payment.balance.title"
        case paymentBalanceCurrent = "payment.balance.current"
        case paymentBalanceRefresh = "payment.balance.refresh"
        case paymentBalanceNoticesHeader = "payment.balance.notices_header"
        case paymentBalanceNoPayments = "payment.balance.no_payments"
        case paymentStatusSent = "payment.status.sent"
        case paymentStatusConfirmed = "payment.status.confirmed"
        case paymentStatusReceived = "payment.status.received"
        case paymentStatusFailed = "payment.status.failed"
        case paymentNoticeSummaryStatusOnly = "payment.notice.summary.status_only"
        case paymentNoticeSummaryStatusOwner = "payment.notice.summary.status_owner"
        case paymentNoticeSummaryStatusBalance = "payment.notice.summary.status_balance"
        case paymentNoticeSummaryStatusOwnerBalance = "payment.notice.summary.status_owner_balance"

        // MARK: - Group chat

        case groupChatNameSnoozed = "group.chat.name_snoozed"
        case groupChatNoticeCount = "group.chat.notice_count"
        case groupChatNoticeCountA11y = "group.chat.notice_count_a11y"
        case groupChatLiveBadge = "group.chat.live_badge"
        case groupChatLiveBadgeA11y = "group.chat.live_badge_a11y"
        case groupChatSessionInvitations = "group.chat.session_invitations"
        case groupChatEmptyList = "group.chat.empty_list"
    }

    private static let missingSentinel = "\u{FFFF}__LP_MISSING_L10N_KEY__\u{FFFF}"

    /// Resolves the `.lproj` sub-bundle matching `locale` inside
    /// `bundle`, walking exact identifier -> hyphenated form ->
    /// primary language subtag -> `"en"` -> `bundle`.
    static func localizedBundle(for locale: Locale, in bundle: Bundle = .main) -> Bundle {
        for candidate in localizationCandidates(for: locale) {
            if let path = bundle.path(forResource: candidate, ofType: "lproj"),
               let subBundle = Bundle(path: path) {
                return subBundle
            }
        }
        return bundle
    }

    /// Candidate `.lproj` directory names in priority order for
    /// `locale`, always ending with `"en"` as the base fallback.
    static func localizationCandidates(for locale: Locale) -> [String] {
        let raw = locale.identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = raw.replacingOccurrences(of: "_", with: "-")
        var candidates: [String] = []
        func appendUnique(_ value: String) {
            guard !value.isEmpty, !candidates.contains(value) else { return }
            candidates.append(value)
        }
        appendUnique(raw)
        appendUnique(normalized)
        let parts = normalized.split(separator: "-").map(String.init)
        if parts.count > 1 {
            var prefix = parts
            while prefix.count > 1 {
                prefix.removeLast()
                appendUnique(prefix.joined(separator: "-"))
            }
        }
        if let first = parts.first {
            appendUnique(first.lowercased())
        }
        appendUnique("en")
        return candidates
    }

    /// Resolves a typed `CoreKey` using the supplied SwiftUI or
    /// bridge `Locale`, then applies `{placeholder}` substitutions.
    static func string(
        _ key: CoreKey,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        string(key.rawValue, locale: locale, bundle: bundle, placeholders: placeholders)
    }

    /// Resolves a catalog key string using `locale` (never the OS
    /// process locale), then applies `{placeholder}` substitutions.
    static func string(
        _ key: String,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        let resolved: String
        let lprojBundle = localizedBundle(for: locale, in: bundle)
        let fromLproj = lprojBundle.localizedString(
            forKey: key,
            value: missingSentinel,
            table: nil
        )
        if fromLproj != missingSentinel {
            resolved = fromLproj
        } else {
            #if canImport(Darwin)
                resolved = String(
                    localized: String.LocalizationValue(key),
                    table: nil,
                    bundle: bundle,
                    locale: locale
                )
            #else
                resolved = bundle.localizedString(forKey: key, value: key, table: nil)
            #endif
        }
        if placeholders.isEmpty {
            return resolved
        }
        return substitutePlaceholders(resolved, values: placeholders)
    }

    /// Resolves a String Catalog plural variation key for `count`
    /// using `locale` (never the OS process locale).
    static func plural(
        _ key: CoreKey,
        count: Int,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        plural(key.rawValue, count: count, locale: locale, bundle: bundle, placeholders: placeholders)
    }

    /// Resolves a String Catalog plural variation key string for
    /// `count` using `locale`, formatting `%lld` / `%1$lld` via
    /// the `.lproj` `.stringsdict` table compiled from
    /// `Localizable.xcstrings`.
    static func plural(
        _ key: String,
        count: Int,
        locale: Locale,
        bundle: Bundle = .main,
        placeholders: [String: String] = [:]
    ) -> String {
        let lprojBundle = localizedBundle(for: locale, in: bundle)
        let format = lprojBundle.localizedString(
            forKey: key,
            value: missingSentinel,
            table: nil
        )
        let template: String
        if format != missingSentinel {
            template = format
        } else {
            template = string(key, locale: locale, bundle: bundle)
        }
        let formatted = String(
            format: template,
            locale: locale,
            arguments: [Int64(count)]
        )
        if placeholders.isEmpty {
            return formatted
        }
        return substitutePlaceholders(formatted, values: placeholders)
    }

    /// CLDR cardinal plural category for the shipped locales
    /// (`en`, `fr`, `ja`). Used by tests and fallback formatters:
    /// - `ja`: always `"other"`
    /// - `fr`: `0` and `1` -> `"one"`, otherwise `"other"`
    /// - `en` (and default): `1` -> `"one"`, otherwise `"other"`
    static func pluralCategory(for count: Int, localeIdentifier: String) -> String {
        let primary = localeIdentifier
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .first?
            .lowercased() ?? "en"
        switch primary {
        case "ja":
            return "other"
        case "fr":
            return (count == 0 || count == 1) ? "one" : "other"
        default:
            return count == 1 ? "one" : "other"
        }
    }

    /// Formats the System default picker row with balanced
    /// parentheses: `"<System language> (<Native name> (<code>))"`.
    static func systemDefaultRowLabel(
        systemDefaultText: String,
        nativeName: String,
        code: String
    ) -> String {
        "\(systemDefaultText) (\(nativeName) (\(code)))"
    }

    /// Single-pass `{token}` placeholder substitution.
    ///
    /// Replaces `{key}` with `values[key]` whenever `key` is
    /// present in `values`. Unknown placeholders stay literal
    /// (never blank, never dropped), and replacement values are
    /// never re-scanned so a user string containing `{status}` or
    /// `{name}` cannot trigger recursive substitution.
    static func substitutePlaceholders(
        _ template: String,
        values: [String: String]
    ) -> String {
        guard !values.isEmpty, template.contains("{") else {
            return template
        }
        var result = ""
        result.reserveCapacity(template.count)
        var index = template.startIndex
        while index < template.endIndex {
            let ch = template[index]
            if ch == "{" {
                let nameStart = template.index(after: index)
                if let closeIndex = template[nameStart...].firstIndex(of: "}") {
                    let tokenName = String(template[nameStart ..< closeIndex])
                    if !tokenName.isEmpty,
                       !tokenName.contains("{"),
                       let replacement = values[tokenName] {
                        result.append(replacement)
                        index = template.index(after: closeIndex)
                        continue
                    }
                }
            }
            result.append(ch)
            index = template.index(after: index)
        }
        return result
    }
}

/// Render-time placeholder substitution helpers for all catalog
/// tokens (`{name}`, `{reason}`, `{status}`, `{destination}`,
/// `{state}`, `{amount}`, `{target}`).
extension String {
    /// Substitutes any provided `{key}` placeholders in a single
    /// pass. Unknown tokens stay literal.
    func substitutingPlaceholders(_ values: [String: String]) -> String {
        AppLocalization.substitutePlaceholders(self, values: values)
    }

    /// Typed convenience for substituting one or more standard
    /// catalog placeholders safely at render time.
    func substituting(
        name: String? = nil,
        reason: String? = nil,
        status: String? = nil,
        destination: String? = nil,
        state: String? = nil,
        amount: String? = nil,
        target: String? = nil
    ) -> String {
        var values: [String: String] = [:]
        if let name { values["name"] = name }
        if let reason { values["reason"] = reason }
        if let status { values["status"] = status }
        if let destination { values["destination"] = destination }
        if let state { values["state"] = state }
        if let amount { values["amount"] = amount }
        if let target { values["target"] = target }
        return substitutingPlaceholders(values)
    }

    func substitutingName(_ name: String) -> String {
        substitutingPlaceholders(["name": name])
    }

    func substitutingReason(_ reason: String) -> String {
        substitutingPlaceholders(["reason": reason])
    }

    func substitutingStatus(_ status: String) -> String {
        substitutingPlaceholders(["status": status])
    }

    func substitutingDestination(_ destination: String) -> String {
        substitutingPlaceholders(["destination": destination])
    }

    func substitutingState(_ state: String) -> String {
        substitutingPlaceholders(["state": state])
    }

    func substitutingAmount(_ amount: String) -> String {
        substitutingPlaceholders(["amount": amount])
    }

    func substitutingTarget(_ target: String) -> String {
        substitutingPlaceholders(["target": target])
    }
}
