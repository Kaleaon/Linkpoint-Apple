// Linkpoint for iOS — UI language preference + resolve ladder (U-63, mirror cycle 24).
//
// The pure-Swift mirror of linkpoint-base's core i18n surface
// (remote main `b72d1104`, record `765ee1ff` — read-only reference
// at ~/workspace/linkpoint-repos-work/base-seed, HEAD `704026e`):
// `LanguagePreference` (`# linkpoint-language-preference v1` file
// format) and `LanguageResolver` (the Aurora resolve ladder +
// grid code + native names). The core owns the format and the
// ladder; this file is the shell-side transliteration so the
// Settings picker, the per-account file, and the offline
// (pre-login / no-session) resolve use the same values the core
// uses — never a second, divergent copy. The live resolve, when
// a session exists, comes from the core
// (`session.resolvedLanguage()`); this mirror is used before
// login and when no session is live.
//
// The fr/ja translations in the xcstrings catalogue are the
// core's hand-written first-pass (D63.5) — copied verbatim from
// `StringsTable`, never re-translated or "fixed" here;
// native-speaker review is owed, not this cycle's to do.
//
// iOS parameters honoured (translation, never a copy of the
// macOS code):
// - Touch input, single-window phone/tablet form factor: the
//   picker lives in its own Language sheet (there is no unified
//   Settings screen in the iOS shell yet — session 361 F361.10),
//   the same sheet-per-section pattern as Camera / Text Mode /
//   LOD / Voice moderation / Privacy / Motion smoothing. SwiftUI
//   Picker, no UIKit. Safe areas / notch are the sheet's own.
// - Sandbox: Application Support is app-private storage — the
//   per-account file (`LanguagePreferenceStore`) never leaves the
//   sandbox.
// - No background execution: the file is read at login while the
//   app is foregrounded, written on every settings edit while the
//   app is foregrounded; the once-per-login push happens in
//   `finishLogin`, never in the background.
// - Strict app lifecycle: a language change while the app is
//   backgrounded is impossible — the picker only exists in the
//   foreground sheet, and the push is a foreground task.
//
// What this file does NOT do:
// - No re-translation: fr/ja come from the core table verbatim.
// - No German / community catalogue: the resolver knows the
//   community codes (Aurora's queue — German first), but the
//   picker offers only the shipped catalogues (en/fr/ja) plus
//   System default. A community catalogue joins by being added
//   to the available set, with no code change here — the picker
//   grows a row when its catalogue ships, never before.
// - No appearance-parameter names, no EventQueue error strings:
//   follow-ups, not this chunk.
// - No macOS code: the macOS shell has its own parameters and
//   its own subagent; nothing here is shared with it.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): the bridge calls
// `session.loadLanguagePreference(text:)`,
// `session.updateLanguagePreference(preference:)`,
// `session.languagePreferenceText()`,
// `session.markLanguageCachePurged()` and
// `session.resolvedLanguage()` — the core surface landed with
// U-63 (`ViewerSession.kt`, remote main `b72d1104`). The exact
// Kotlin-export spellings (lowerCamelCase accessors, the
// `LanguagePreference` data-class constructor's parameter order,
// the suspend `updateAgentLanguage()` completion-handler shape)
// are TODO(first-Xcode-build) pins, following the tree's
// established Kotlin-enum / suspend patterns. This file itself
// needs no framework and is the part that can be checked here
// (brace/paren scan + the doc's test vectors, run against the
// core's own test goldens).

import Foundation
import linkpoint_base

/// The UI-language preference (U-63) — the Swift mirror of the
/// core's `LanguagePreference` data class. The stored value is
/// the catalogue code — `"default"` means the system language
/// (Aurora's convention) — never a display name.
///
/// Persistence follows the ViewerMode precedent (D56.5): the
/// shell owns the per-account file, the core owns the format.
/// The preference survives disconnect/relog — it is a
/// per-account preference, not per-login state.
/// `languageIsPublic` is what scripts read via
/// `llGetAgentLanguage` — a privacy-visible choice, not just a
/// UI one. A change in the resolved language sets
/// `purgeCacheOnNextStartup` (EXT-8308): the shell purges the
/// inventory-name cache on the next startup so default item
/// names retranslate, then clears the flag via
/// `markLanguageCachePurged`.
///
/// The `Value` suffix is the tree's established collision rule
/// (cf. `VoiceProcessingSettingsValue`, `TrustRankValue`): the
/// core's `LanguagePreference` / `LanguageResolver` arrive from
/// the `linkpoint_base` framework, so the Swift mirrors carry
/// the suffix and convert through `toBase()`.
struct LanguagePreferenceValue: Equatable {

    /// The settings-capabilities key for the whole LANGUAGE
    /// section (D-LANG-7, mirror cycle 27): one key,
    /// `language`, `true` in M2 — the picker, the toggle,
    /// Apply and the file persist are live. This is the
    /// SHELL-side map entry (`SessionBridge.
    /// languageSectionAvailable`), not a base getter:
    /// D-U63-C3 forbids `lp_language_capabilities_json`
    /// because availability is session-gated + per-region
    /// cap, reported by `LP_NOT_LINKED` on the verbs. The
    /// iOS shell has no central settings-capabilities JSON
    /// yet (the unified Settings screen owns that); the key
    /// is recorded here and on the bridge, following the
    /// `motion_interpolation` pattern (D-U68-5).
    static let capabilityKey = "language"

    /// The M2 capability value: `true`. The core surface is
    /// landed, the picker + toggle + Apply + file persist
    /// are live pre-login and in-session.
    static let capabilityAvailableInM2 = true

    /// The stored code for "follow the system language"
    /// (Aurora's convention).
    static let defaultCode = "default"

    /// A fresh store: system language, public, no purge pending.
    static let `default` = LanguagePreferenceValue()

    /// The saved catalogue code (`"default"` = the system
    /// language).
    var language: String
    /// Whether the agent language is public to scripts
    /// (`llGetAgentLanguage`).
    var languageIsPublic: Bool
    /// Set when the resolved language changes; the shell clears
    /// it after purging (EXT-8308).
    var purgeCacheOnNextStartup: Bool

    init(
        language: String = defaultCode,
        languageIsPublic: Bool = true,
        purgeCacheOnNextStartup: Bool = false
    ) {
        self.language = language
        self.languageIsPublic = languageIsPublic
        self.purgeCacheOnNextStartup = purgeCacheOnNextStartup
    }

    /// Serializes this preference to the shell's per-account file
    /// format — byte-identical to the core's `serialize()`:
    /// `# linkpoint-language-preference v1` + the three keys.
    func serialize() -> String {
        "# linkpoint-language-preference v1\n"
            + "language=\(language)\n"
            + "language_is_public=\(languageIsPublic)\n"
            + "purge_cache_on_next_startup=\(purgeCacheOnNextStartup)\n"
    }

    /// Convert to the core model for
    /// `updateLanguagePreference` (Kotlin data-class
    /// constructors lose their default arguments in Swift, so
    /// every parameter is passed explicitly).
    func toBase() -> linkpoint_base.LanguagePreference {
        linkpoint_base.LanguagePreference(
            language: language,
            languageIsPublic: languageIsPublic,
            purgeCacheOnNextStartup: purgeCacheOnNextStartup
        )
    }

    /// Parses the per-account file format — the core's `parse()`
    /// transliterated. Tolerant by design: blank lines, `#`
    /// comments and unknown keys are ignored. An unknown
    /// `language` code is kept verbatim — the resolver fails it
    /// to English, and keeping it preserves the choice for when
    /// a catalogue for it arrives (Aurora: adding a file adds
    /// the language). An unparseable `language_is_public` /
    /// purge value fails safe to the default (public / no purge).
    static func parse(_ text: String?) -> LanguagePreferenceValue {
        var language: String? = nil
        var languageIsPublic = true
        var purgeCacheOnNextStartup = false
        for rawLine in (text ?? "").components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[line.startIndex..<eq]
                .trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: eq)...]
                .trimmingCharacters(in: .whitespaces)
            switch key {
            case "language":
                language = value.isEmpty ? nil : value
            case "language_is_public":
                languageIsPublic = parseBool(value, default: true)
            case "purge_cache_on_next_startup":
                purgeCacheOnNextStartup = parseBool(value, default: false)
            default:
                break
            }
        }
        return LanguagePreferenceValue(
            language: language ?? defaultCode,
            languageIsPublic: languageIsPublic,
            purgeCacheOnNextStartup: purgeCacheOnNextStartup
        )
    }

    /// The core's bool parse: "true"/"1" → true, "false"/"0" →
    /// false, anything else → the default. Case-insensitive.
    private static func parseBool(_ value: String, default: Bool) -> Bool {
        switch value.lowercased() {
        case "true", "1": return true
        case "false", "0": return false
        default: return `default`
        }
    }
}

/// The language resolve ladder + grid code (U-63) — the Swift
/// mirror of the core's `LanguageResolver`, pinned from Aurora's
/// own sources (`aurora-i18n-lib.rs`, `resolve_language` /
/// `select`) and the official viewer's tier-one set.
///
/// Ladder, for a wanted code (the saved preference, or the
/// system language when the preference is `"default"`):
/// 1. the regional mapping below (scripts are never swapped);
/// 2. the exact catalogue;
/// 3. the parent (strip subtags one at a time:
///    `zh-Hant-TW` → `zh-Hant` → `zh`);
/// 4. another region of the same language (`pt-PT` reads
///    `pt-BR` when its own catalogue is missing);
/// 5. English.
///
/// The ladder takes the available set as a parameter and never
/// hardcodes three languages: a community catalogue (German
/// first — tier-one in the official viewer, next in Aurora's
/// queue) joins by being added to the available set, with no
/// code change here.
enum LanguageResolverValue {

    /// Catalogue codes with a shipped translation in this chunk.
    static let supported: [String] = ["en", "fr", "ja"]

    /// Community catalogue codes Aurora ships at release
    /// (known, unshipped here — the resolver knows them,
    /// coverage reports them absent).
    static let community: [String] = [
        "de", "es", "it", "nb", "pl", "pt-BR", "pt-PT",
        "ru", "tr", "uk", "zh-Hans", "zh-Hant",
    ]

    /// The catalogue codes the picker offers: System default
    /// (the `"default"` code) + the shipped catalogues. The
    /// community codes are NOT offered — a row appears only
    /// when its catalogue ships (Aurora: adding a file adds the
    /// language).
    static let pickerCodes: [String] = [LanguagePreferenceValue.defaultCode] + supported

    /// The native name shown in a Preferences list
    /// (`日本語 (ja)` — Aurora's convention).
    static func nativeName(_ code: String) -> String {
        switch code {
        case "en": return "English (US)"
        case "en-GB": return "English (UK)"
        case "en-AU": return "English (AU)"
        case "fr": return "Français"
        case "ja": return "日本語"
        case "de": return "Deutsch"
        case "es": return "Español"
        case "it": return "Italiano"
        case "nb": return "Norsk (bokmål)"
        case "pl": return "Polski"
        case "pt-BR": return "Português (Brasil)"
        case "pt-PT": return "Português (Portugal)"
        case "ru": return "Русский"
        case "tr": return "Türkçe"
        case "uk": return "Українська"
        case "zh-Hans": return "中文 (简体)"
        case "zh-Hant": return "中文 (繁體)"
        default: return code
        }
    }

    /// Normalizes a BCP 47 code: `_` → `-`, language subtag
    /// lowercase, 4-letter script Titlecase, 2-letter region
    /// UPPERCASE (`en_US.UTF-8` → `en-US`, `zh_hans` →
    /// `zh-Hans`). Junk → `"en"`.
    static func normalize(_ code: String) -> String {
        let base = code
            .components(separatedBy: ".").first?
            .components(separatedBy: "@").first?
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "_", with: "-") ?? ""
        if base.isEmpty || base == "C" || base.lowercased() == "posix" { return "en" }
        let parts = base.components(separatedBy: "-").filter { !$0.isEmpty }
        if parts.isEmpty { return "en" }
        var out: [String] = []
        for (i, p) in parts.enumerated() {
            if i == 0 {
                out.append(p.lowercased())
            } else if p.count == 4 {
                out.append(p.lowercased().capitalized)
            } else if p.count == 2 {
                out.append(p.uppercased())
            } else {
                out.append(p.lowercased())
            }
        }
        return out.joined(separator: "-")
    }

    /// The pinned regional mappings: `zh-CN`/`zh-SG` →
    /// `zh-Hans`, `zh-TW`/`zh-HK`/`zh-MO` → `zh-Hant` (scripts
    /// never swapped); `pt-AO`/`pt-MZ` → `pt-PT`; `no`/`nn` →
    /// `nb` (Bokmål); `en-AU` tries `en-GB` before `en`;
    /// `en-NZ`/`IE`/`ZA`/`IN`/`SG`/`HK`/`MY`/`MT` select
    /// `en-GB`; `en-CA` selects `en`. Anything else passes
    /// through.
    static func mapRegional(_ code: String) -> String {
        switch normalize(code) {
        case "zh-CN", "zh-SG": return "zh-Hans"
        case "zh-TW", "zh-HK", "zh-MO": return "zh-Hant"
        case "pt-AO", "pt-MZ": return "pt-PT"
        case "no", "nn": return "nb"
        case "en-AU": return "en-GB"
        case "en-NZ", "en-IE", "en-ZA", "en-IN", "en-SG", "en-HK", "en-MY", "en-MT": return "en-GB"
        case "en-CA": return "en"
        default: return normalize(code)
        }
    }

    /// Resolves `preference` against `systemLanguage` and
    /// `available`. `"default"` follows the system language;
    /// anything else is the saved choice and wins. Falls back
    /// exact → parent → same-language region → English (see the
    /// enum doc). Never returns a code outside `available`
    /// except `"en"` when even that is absent (it never is).
    static func resolve(
        _ preference: String,
        systemLanguage: String,
        available: [String] = supported
    ) -> String {
        let wanted = mapRegional(
            preference == LanguagePreferenceValue.defaultCode ? systemLanguage : preference
        )
        if available.contains(wanted) { return wanted }
        var cur = wanted
        while cur.contains("-") {
            cur = String(cur.split(separator: "-").dropLast().joined(separator: "-"))
            if available.contains(cur) { return cur }
        }
        let primary = wanted.components(separatedBy: "-").first ?? wanted
        if let same = available.first(where: {
            ($0.components(separatedBy: "-").first ?? $0).lowercased() == primary.lowercased()
        }) {
            return same
        }
        if available.contains("en") { return "en" }
        return available.first ?? "en"
    }

    /// The grid code for a resolved language: the first subtag
    /// (`zh-Hans`/`zh-Hant` → `zh`, `pt-BR` → `pt`) — the grid
    /// gets the Legacy Viewer code, which scripts compare with
    /// `llGetAgentLanguage`.
    static func gridCode(_ resolvedLanguage: String) -> String {
        normalize(resolvedLanguage).components(separatedBy: "-").first?.lowercased() ?? "en"
    }

    /// The device's system language — the same source the
    /// core's Apple `systemLanguage()` actual reads
    /// (`NSLocale.preferredLanguages`, WWDC23 session 10155's
    /// `Bundle.main.preferredLocalizations` family). An in-app
    /// override is a per-`Locale` / `environment(\.locale)`
    /// choice in the shell, not the OS setting, so it never
    /// flows through here. "en" when the list is empty.
    static func systemLanguageCode() -> String {
        guard let first = Locale.preferredLanguages.first,
              !first.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "en"
        }
        return first
    }
}

/// The last agent-language push attempt (U-63): the result of
/// posting `{language, language_is_public}` to the
/// UpdateAgentLanguage capability. Mirrors the
/// `RecordingConsentPushResult` shape — the view reads this,
/// never the raw Bool, so a failed or unoffered POST is shown
/// honestly instead of assumed.
enum LanguagePushResult: Equatable {
    /// No session exists — nothing to push to. The stored
    /// value is pushed at the next login.
    case noSession
    /// The core language call is not wired in this build yet
    /// (TODO(first-Xcode-build) pin) — the stored value is
    /// re-pushed at the next login once it is.
    case pendingBase
    /// The POST is in flight — the stored value is saved, the
    /// grid answer is pending.
    case sending
    /// The POST landed (`r.ok`) — the grid has the language.
    case pushed
    /// The region does not offer the UpdateAgentLanguage cap
    /// — the grid keeps the last language either way; the
    /// viewer still uses the pick. (OpenSim 0.9.3.0 DOES
    /// offer it once requested — the U-63 live leg proved
    /// it; the old "does not" line was a request gap,
    /// K-LANG-3. A `.noCap` in the first seconds after login
    /// can also mean the caps have not arrived yet, O-U63-2.)
    case noCap
    /// The cap exists but the POST failed or threw — silent by
    /// design in the core; the stored value is sent again at
    /// the next login.
    case failed
}

/// `{name}` substitution, shell-side (D-LANG-9, mirror cycle
/// 27): the core's `lp_language_string` renders placeholders
/// INTACT and the shell substitutes them at render time
/// (D-U63-C6). Five catalogue keys carry a `{name}` today
/// (`camera.preset.not_found`, `friends.is_online`,
/// `groups.member_joined`, `inventory.offer_received`,
/// `teleport.offer_received`) — their values pass through the
/// xcstrings catalogue untouched, and whatever renders one
/// calls this. Only `{name}` is substituted: an unknown
/// variable stays literal, never blank, never dropped. The
/// Language section's own copy contains no `{name}` — its
/// status line is composed in Swift, not from a catalogue
/// template — so the section never shows an unsubstituted
/// placeholder. No caller in this chunk renders one of the
/// five keys yet (O-U63-5, the 20-key surface gap); the
/// helper is the render-time utility those consumers call,
/// pinned by the cycle-27 vectors.
extension String {
    func substitutingName(_ name: String) -> String {
        replacingOccurrences(of: "{name}", with: name)
    }

    func substitutingDestination(_ destination: String) -> String {
        replacingOccurrences(of: "{destination}", with: destination)
    }

    func substitutingReason(_ reason: String) -> String {
        replacingOccurrences(of: "{reason}", with: reason)
    }

    func substitutingStatus(_ status: String) -> String {
        replacingOccurrences(of: "{status}", with: status)
    }

    func substitutingPlaceholders(_ values: [String: String]) -> String {
        values.reduce(self) { result, pair in
            result.replacingOccurrences(of: "{\(pair.key)}", with: pair.value)
        }
    }
}
