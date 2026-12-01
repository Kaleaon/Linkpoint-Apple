// Linkpoint for iOS — Language sheet (U-63, mirror cycle 24).
//
// The Settings LANGUAGE surface: the UI-language picker
// (System default / English / Français / 日本語) + the
// "share my language with scripts" toggle + the resolved
// language + the push state, in its own sheet — there is no
// unified Settings screen in the iOS shell yet (session 361
// F361.10), so this section lives as its own sheet, the same
// pattern as Camera / Text Mode / LOD / Voice moderation /
// Privacy / Motion smoothing.
//
// Behaviour (core U-63, remote main `b72d1104`):
// - The picker writes the per-account file immediately
//   (`# linkpoint-language-preference v1`) and pushes the
//   preference into the core when a session is live. With no
//   live session the file is written and the push waits for
//   the next login — the value is pushed once per login,
//   always, even when it is the default.
// - The saved choice wins; "System language" (the default)
//   follows the OS; then English (the resolve ladder in
//   `LanguagePreference.swift`). The stored value is the
//   catalogue code, never a display name.
// - `language_is_public` is what scripts read via
//   `llGetAgentLanguage` — a privacy-visible choice, not just
//   a UI one. Default public (the core default).
// - A change in the resolved language sets the purge flag
//   (EXT-8308): the inventory-name cache is purged on the next
//   startup so default item names retranslate. iOS has no
//   inventory-name cache yet (no inventory UI), so the purge
//   is a no-op that clears the flag — the view says so instead
//   of pretending a cache was purged.
// - The picker offers only the shipped catalogues (en/fr/ja)
//   plus System default. German and the other community codes
//   join the picker when their catalogues ship (Aurora: adding
//   a file adds the language) — never before, so a row can
//   never resolve to English behind the user's back.
// - fr/ja are the core's hand-written first-pass (D63.5) —
//   consumed verbatim from the xcstrings catalogue, never
//   re-translated here; native-speaker review is owed.
//
// iOS parameters honoured:
// - Touch input, single-window phone/tablet form factor:
//   SwiftUI Picker + Toggle, no UIKit. Safe areas / notch
//   are the sheet's own (NavigationStack + Form).
// - No background execution: the picker only exists in the
//   foreground sheet, and the push is a foreground task.

import SwiftUI

/// The Language sheet: the U-63 picker + public toggle +
/// resolved language + push state. Reached from the connected
/// view's Language button (post-login — the per-account file
/// needs the logged-in account binding).
struct LanguageSettingsView: View {
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Language") {
                    Picker(
                        "Language",
                        selection: Binding(
                            get: { bridge.languagePreference.language },
                            set: { bridge.setLanguagePreferenceCode($0) }
                        )
                    ) {
                        ForEach(LanguageResolverValue.pickerCodes, id: \.self) { code in
                            Text(pickerRowLabel(code)).tag(code)
                        }
                    }
                    .accessibilityLabel("Language")
                    Text("The saved choice wins. \"System language\" follows this device; anything else is the language the viewer uses until you change it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(
                        "Share my language with scripts",
                        isOn: Binding(
                            get: { bridge.languagePreference.languageIsPublic },
                            set: { bridge.setLanguagePreferencePublic($0) }
                        )
                    )
                    .accessibilityLabel("Share my language with scripts")
                    Text("Scripts can read your language with llGetAgentLanguage. Turning this off keeps it private to the viewer.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Text("Using \(bridge.resolvedLanguageLabel).")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if bridge.languagePreference.purgeCacheOnNextStartup {
                        Text("The language changed — the inventory-name cache will be purged on the next start so default item names retranslate. This device has no inventory-name cache yet, so the flag clears with nothing to purge.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Text(pushStateText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Language")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// One picker row: the native name + the catalogue code
    /// (Aurora's convention — `日本語 (ja)`). The System
    /// default row reads "System language", never a code.
    private func pickerRowLabel(_ code: String) -> String {
        if code == LanguagePreferenceValue.defaultCode {
            return "System language"
        }
        return "\(LanguageResolverValue.nativeName(code)) (\(code))"
    }

    /// The push-state line: what happened to the stored value.
    /// Honest about the seam — the core call exists in base
    /// (U-63 landed), and the line reports the POST result
    /// instead of assuming it.
    private var pushStateText: String {
        switch bridge.languagePush {
        case .pushed:
            return "Saved for this account and sent to the grid as \(bridge.languageGridCode)."
        case .sending:
            return "Saved for this account. Sending the language to the grid…"
        case .noCap:
            return "Saved for this account. This region does not offer the language update, so the grid keeps the last language — the viewer still uses the one you picked."
        case .failed:
            return "Saved for this account. The grid update failed — the viewer still uses the language you picked, and the stored value is sent again at the next login."
        case .pendingBase:
            return "Saved for this account. The core language call is not wired in this build yet — the stored value is sent at the next login once it is."
        case .noSession:
            return "Saved for this account. There is no session right now — the stored value is pushed at the next login."
        }
    }
}
