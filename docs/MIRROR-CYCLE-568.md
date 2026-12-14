# Mirror cycle 568 — iOS leg

Target: Android PR #569 (merge `fd60d7fb`, head `64337e38`)
"feat(locale): add top-bar language pill and searchable
LanguagePickerSheet", translated to iOS parameters only
(touch, single-window SwiftUI scene, safe areas, scene
lifecycle/background limits, iOS sandbox/entitlements — not
macOS, no shell code copied). This is the app-UI locale,
distinct from the SL grid language preference
(`LanguagePreference`, cycle 24, en/fr/ja + community list):
a UI-language selection never rewrites the grid-told
language, and vice versa.

## Contract mirrored (policy level)

- Catalog: 9 languages (en/es/fr/de/pt/ja/ko/zh-Hans/ar)
  with native autonyms (Español, Français, Deutsch,
  Português, 日本語, 한국어, 简体中文, العربية), 2-letter
  pill codes, BCP-47 normalisation (es-MX→es, pt_BR→pt,
  zh-CN/zh-Hans-CN→zh-Hans, ar-SA→ar), RTL for ar (plus
  fa/he/iw/ps/ur/yi system primaries).
- Login top-bar globe pill: `login_language_button`,
  `globe` SF Symbol + active code, 44pt iOS touch target
  (Android 48dp), VoiceOver value is the active autonym.
- One shared searchable picker sheet for pill + Settings:
  `language_picker_sheet`, search/close/clear/empty
  identifiers as origin, system-default row first with
  resolved native-name subtitle, autonym rows, selected
  checkmark + selected trait, 44pt rows, 0.72 detent
  fraction, 640pt width cap, search above keyboard,
  safe-area owned by the sheet. Search matches native/
  English name, tag, keywords case- and diacritic-folded
  ("espanol" finds Español).
- Settings language panel below Appearance:
  `settings_language_panel` / `settings_language_picker_button`,
  summary is system-default-with-native-name or the explicit
  autonym, anchored after `settings_appearance_panel` by
  identifier.
- Persistence: single key `app_language_tag` ("" = system
  default); legacy `app_locale_tags` migrates once.
  Apply plan: SwiftUI environment locale + layout-direction
  injection, no relaunch for in-app switching.
- Typed login submit blockers: localisation key + optional
  format argument, origin decision order (working,
  name+password, name, password, start location, MFA, ToS).

## Origin defects not copied

- Unknown tags silently normalise to system default —
  `setAppLanguage("xx")` clears an explicit choice, and a
  stored unsupported tag is lost. Here: typed
  `.unsupported`, prior choice preserved, stored value
  reported not overwritten.
- Primary-language match resolves zh-Hant to zh-Hans
  (Traditional shown as Simplified). Here: script mismatch
  and zh-TW are unsupported; only zh / zh-CN / zh-SG /
  zh-Hans resolve to Simplified.
- Dual persistence (`app_language_tag` + `app_locale_tags`
  written together, read in different places) can diverge;
  the pre-host context wrap reads only the new key, so a
  legacy-only user starts in the system language. Here: one
  key, legacy read once for migration then removed.
- Unsupported system locale reports as English "system
  default" while the platform locale stays unsupported.
  Here: resolution source (explicit/system/fallbackEnglish)
  is explicit, and the system row keeps the system's own
  display name.
- Short-code substring search: query "e" matches EN and DE
  alike. Here: code match is exact/prefix; text match is
  folded, so unaccented queries still work without the
  hand-maintained keyword list being load-bearing.
- Hardcoded Settings scroll indices (notifications→4,
  connection→5) drift as panels are added. Here: placement
  anchors by panel identifier.
- Languages offered as if fully localised when only
  shell/settings strings exist (and pt catalogued while
  resources are pt-rBR only). Here: per-language coverage
  is declared against the actual iOS string catalog
  (en source, fr/ja bundled-partial, es/de/pt/ko/zh-Hans/ar
  declared-only with English fallback stated in the apply
  plan).
- Blocker format argument is a nullable passed to the
  string formatter. Here: `formatArg` exists only on the
  grid-ToS case, and a blank grid label degrades to the
  generic ToS key.

Also bundled (owed since s1240): the three
`SharedStateSimStatsPolicy` rejection enums
(StateBlockRejection, TelemetryRejection,
LocalAccountRejection) gain `Error` conformance — they are
`Result` failure types and the module emit failed on them
(Appetize 49267935428). OarEntryRejection is not a Result
failure and is left alone.

## Verification

swift_balance ([], 0) on both new Swift files via
vectors.py import; python replica of normalisation /
resolution / filter / blocker order PASS. No Xcode on this
VM: UNVERIFIED-ON-APPLE.

## Catch-ups

- G-568-1 live wiring: login pill + picker sheet + Settings
  panel SwiftUI consume the plans; environment locale /
  layout-direction injection at the scene root; UserDefaults
  persistence + legacy migration call sites; localisation
  keys (`shell.language.picker.*`, `shell.login.blocker.*`)
  added to Localizable.xcstrings with fr/ja translations;
  `CFBundleLocalizations` declaration for system Settings
  per-app language (absent today); translations for the
  declared-only languages.
- G-568-2 Xcode/Appetize verdict on this head (also first
  verdict past the s1240 emit-module layer).
