// Linkpoint for iOS — Language sheet (U-63, mirror cycle 24;
// LANGUAGE section spec, mirror cycle 27).
//
// The Settings LANGUAGE surface: the UI-language picker
// (System default / English / Français / 日本語) + the
// "share my language with scripts" toggle + the resolved
// language + the push state, in its own sheet — there is no
// unified Settings screen in the iOS shell yet (session 361
// F361.10), so this section lives as its own sheet, the same
// pattern as Camera / Text Mode / LOD / Voice moderation /
// Privacy / Motion smoothing. D-LANG-1's eighth category pill
// is that sheet, in iOS parameters.
//
// Behaviour (core U-63, remote main `b72d1104`):
// - STAGED Apply (D-LANG-3, cycle 27): the picker + toggle
//   edit staged values only; nothing is written or pushed
//   until the section's own APPLY button. The Apply is
//   write-then-update — the per-account file persists FIRST,
//   and a failed write stops before the session value
//   changes. The button is never piggybacked on any SAVE
//   CHANGES (there is no unified Settings screen to
//   piggyback on). The old immediate-apply setters are gone.
// - Live switch, no restart (D-LANG-4): on Apply the sheet
//   re-renders at once from the new resolved language — the
//   picker row stays on the STORED code, and the "System
//   language" row's parenthetical shows the newly resolved
//   native name. The app renders catalogue strings in the
//   resolved language (`.environment(\.locale)` at the root,
//   `SessionBridge.appLocale`); this sheet is the first
//   catalogue-rendered surface — its title, the System
//   default row, the toggle label and its explainer come
//   from the `shell.language.*` xcstrings keys. The rest of
//   the sheet's chrome is still English literals (they join
//   the catalogue as shell-owned keys with the unified
//   Settings screen).
// - Pre-login rule (D-LANG-5): before any account is chosen
//   the shell renders in the system language. The sheet is
//   reachable pre-login from the login screen's Language
//   button: with a remembered account the Apply persists to
//   that account's file and the next login picks it up; with
//   no remembered account the value is held as pending and
//   the next login applies it to the account that logs in.
//   No POST is attempted without a session.
// - The saved choice wins; "System language" (the default)
//   follows the OS; then English (the resolve ladder in
//   `LanguagePreference.swift`). The stored value is the
//   catalogue code, never a display name.
// - `language_is_public` is what scripts read via
//   `llGetAgentLanguage` — a privacy-visible choice, not just
//   a UI one. Default public (the core default). A
//   public-only flip re-POSTs through the Apply path
//   (D-U63-C4 — the core alone posts only on a
//   resolved-language change; the shell call covers the flip).
// - A change in the resolved language sets the purge flag
//   (EXT-8308): the inventory-name cache is purged on the next
//   startup so default item names retranslate. iOS has no
//   inventory-name cache yet (no inventory UI), so the purge
//   is a no-op that clears the flag at the next login — the
//   flag survives until then and the sheet shows the pending
//   line while it reads 1, instead of pretending a cache was
//   purged.
// - The picker offers only the shipped catalogues (en/fr/ja)
//   plus System default. German and the other community codes
//   join the picker when their catalogues ship (Aurora: adding
//   a file adds the language) — never before, so a row can
//   never resolve to English behind the user's back.
// - fr/ja are the core's hand-written first-pass (D63.5) —
//   consumed verbatim from the xcstrings catalogue, never
//   re-translated here; native-speaker review is owed.
// - No language row on the login screen itself (D-LANG-8):
//   the login screen carries only the Language navigation
//   button, never the picker, the toggle, or Apply.
// - `{name}` substitution is shell-side (D-LANG-9): this
//   section's own copy contains no `{name}` — its status line
//   is composed in Swift, not from a catalogue template.
//   The five catalogue keys that do carry one are substituted
//   at render time via `String.substitutingName(_:)`.
//
// iOS parameters honoured:
// - Touch input, single-window phone/tablet form factor:
//   SwiftUI Picker + Toggle + Apply button, no UIKit. Safe
//   areas / notch are the sheet's own (NavigationStack + Form).
// - No background execution: the picker only exists in the
//   foreground sheet, and the push is a foreground task.

import SwiftUI

/// The Language sheet: the U-63 picker + public toggle +
/// resolved language + push state, behind its own Apply
/// button. Reached from the connected view's Language button
/// (post-login) and from the login screen's Language button
/// (pre-login — the per-account file needs the remembered
/// account, or the value is held pending for the next login).
struct LanguageSettingsView: View {
    private enum ApplyStatusState: Equatable {
        case saved(resolvedCode: String, hasLiveSession: Bool)
        case saveFailed
        case refused
    }

    var embeddedInNavigationStack: Bool = false
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    /// The staged picker code — what Apply will save. Seeded
    /// from the bridge on appear and whenever the saved
    /// preference changes; edits here touch nothing until Apply.
    @State private var stagedCode: String = LanguagePreferenceValue.defaultCode
    /// The staged share-with-scripts flag — same staging rule.
    @State private var stagedIsPublic = true
    /// The transient Apply status state (spec §3), or nil before
    /// the first Apply. Stored structurally so the rendered text
    /// immediately follows the newly applied SwiftUI locale.
    @State private var applyStatus: ApplyStatusState?

    /// True when the staged values differ from the saved
    /// preference — the only state in which Apply does work.
    /// Disabled otherwise: an unchanged Apply would re-POST
    /// the same value for nothing.
    private var hasStagedChange: Bool {
        stagedCode != renderingSettingsStore.languagePreference.language
            || stagedIsPublic != renderingSettingsStore.languagePreference.languageIsPublic
    }

    /// The resolved code for the "System language" row's
    /// parenthetical: the system language resolved through the
    /// ladder — never the stored code of any other row.
    private var systemResolvedCode: String {
        LanguageResolverValue.resolve(
            LanguagePreferenceValue.defaultCode,
            systemLanguage: LanguageResolverValue.systemLanguageCode()
        )
    }

    private var statusLine: String? {
        guard let applyStatus else { return nil }
        switch applyStatus {
        case .saved(let resolved, let hasLiveSession):
            let key: AppLocalization.CoreKey = hasLiveSession
                ? .shellLanguageStatusSavedConnected
                : .shellLanguageStatusSavedOffline
            return AppLocalization.string(
                key,
                locale: locale,
                placeholders: [
                    "name": LanguageResolverValue.nativeName(resolved),
                    "code": resolved,
                ]
            )
        case .saveFailed:
            return AppLocalization.string(.shellLanguageStatusSaveFailed, locale: locale)
        case .refused:
            return AppLocalization.string(.shellLanguageStatusRefused, locale: locale)
        }
    }

    var body: some View {
        if embeddedInNavigationStack {
            content
        } else {
            NavigationStack {
                content
            }
        }
    }

    private var content: some View {
            Form {
                Section(AppLocalization.string(.shellLanguageTitle, locale: locale)) {
                    Picker(
                        AppLocalization.string(.shellLanguageTitle, locale: locale),
                        selection: $stagedCode
                    ) {
                        ForEach(LanguageResolverValue.pickerCodes, id: \.self) { code in
                            Text(pickerRowLabel(code)).tag(code)
                        }
                    }
                    .accessibilityLabel(AppLocalization.string(.shellLanguageTitle, locale: locale))
                    Text(AppLocalization.string(.shellLanguageSavedChoiceExplainer, locale: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(
                        AppLocalization.string(.shellLanguageShareWithScripts, locale: locale),
                        isOn: $stagedIsPublic
                    )
                    .accessibilityLabel(AppLocalization.string(.shellLanguageShareWithScripts, locale: locale))
                    Text(AppLocalization.string(.shellLanguageShareExplainer, locale: locale))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    // APPLY (D-LANG-3): the section's own button,
                    // never piggybacked on any SAVE CHANGES. The
                    // picker + toggle above are staged until here.
                    Button(AppLocalization.string(.shellLanguageApply, locale: locale)) {
                        applyStaged()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .disabled(!hasStagedChange)
                    .accessibilityLabel(AppLocalization.string(.shellLanguageApplyA11y, locale: locale))
                }

                Section {
                    Text(
                        AppLocalization.string(
                            .shellLanguageUsingResolved,
                            locale: locale,
                            placeholders: [
                                "name": LanguageResolverValue.nativeName(renderingSettingsStore.resolvedLanguageLabel),
                                "code": renderingSettingsStore.resolvedLanguageLabel,
                            ]
                        )
                    )
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if renderingSettingsStore.languagePreference.purgeCacheOnNextStartup {
                        Text(AppLocalization.string(.shellLanguagePurgeCacheNotice, locale: locale))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Text(pushStateText)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if let statusLine {
                        Text(statusLine)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(AppLocalization.string(.shellLanguageTitle, locale: locale))
            .toolbar {
                if !embeddedInNavigationStack {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(AppLocalization.string(.commonDone, locale: locale)) { dismiss() }
                    }
                }
            }
            .onAppear {
                seedStaged()
            }
            .onChange(of: renderingSettingsStore.languagePreference) { _, _ in
                seedStaged()
            }
    }

    /// Seed the staged values from the saved preference — on
    /// appear, and whenever the saved preference changes (an
    /// Apply, a login load). Staging never overwrites the
    /// saved value; it only follows it.
    private func seedStaged() {
        stagedCode = renderingSettingsStore.languagePreference.language
        stagedIsPublic = renderingSettingsStore.languagePreference.languageIsPublic
    }

    /// Apply the staged values (D-LANG-3): write-then-update
    /// through the bridge. The status line reports the spec
    /// wording on success, the save failure on a failed write
    /// (the session value is unchanged then). The staged
    /// values already match the saved preference after a
    /// successful Apply, so the button disables itself.
    private func applyStaged() {
        switch renderingSettingsStore.applyLanguageSettings(code: stagedCode, isPublic: stagedIsPublic) {
        case .saved:
            applyStatus = .saved(
                resolvedCode: renderingSettingsStore.resolvedLanguageLabel,
                hasLiveSession: lifecycleStore.hasLiveSession
            )
        case .saveFailed:
            applyStatus = .saveFailed
        case .refused:
            applyStatus = .refused
        }
    }

    /// One picker row: the native name + the catalogue code
    /// (Aurora's convention — `日本語 (ja)`). The System
    /// default row reads "System language (<resolved native
    /// name> (<resolved code>))" — the parenthetical is the
    /// SYSTEM-resolved language, never a stored value.
    private func pickerRowLabel(_ code: String) -> String {
        if code == LanguagePreferenceValue.defaultCode {
            let resolved = systemResolvedCode
            return AppLocalization.systemDefaultRowLabel(
                systemDefaultText: AppLocalization.string(.shellLanguageSystemDefault, locale: locale),
                nativeName: LanguageResolverValue.nativeName(resolved),
                code: resolved
            )
        }
        return "\(LanguageResolverValue.nativeName(code)) (\(code))"
    }

    /// The push-state line: what happened to the stored value.
    /// Honest about the seam — the core call exists in base
    /// (U-63 landed), and the line reports the POST result
    /// instead of assuming it.
    private var pushStateText: String {
        switch renderingSettingsStore.languagePush {
        case .pushed:
            return AppLocalization.string(
                .shellLanguagePushPushed,
                locale: locale,
                placeholders: ["code": renderingSettingsStore.languageGridCode]
            )
        case .sending:
            return AppLocalization.string(.shellLanguagePushSending, locale: locale)
        case .noCap:
            return AppLocalization.string(.shellLanguagePushNoCap, locale: locale)
        case .failed:
            return AppLocalization.string(.shellLanguagePushFailed, locale: locale)
        case .pendingBase:
            return AppLocalization.string(.shellLanguagePushPendingBase, locale: locale)
        case .noSession:
            return AppLocalization.string(.shellLanguagePushNoSession, locale: locale)
        }
    }
}
