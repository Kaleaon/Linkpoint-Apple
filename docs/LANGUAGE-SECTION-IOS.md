# LANGUAGE section — Settings · 4030 LANGUAGE (U-63 i18n shell layer): iOS piece

Mirror cycle 27, 2026-12-01 ~06:00 CST. Over the WinUI 3 LANGUAGE
section spec (Windows loop session 184,
`language-section-spec.md`, 661 lines, §§0–12, COMPLETE ~05:45
CST — read in full first) and the landed U-63 core (base remote
`b72d1104`, record `765ee1ff`) + the cycle-24 iOS piece (remote
`52bfb7b7`). This cycle mirrors the native-shell section spec,
not the core — the core is unchanged by this cycle, and
linkpoint-base is not touched (U-65 is in flight there; the
Windows-loop Session 2 flag blocks base-seed ops).

## The WinUI spec, translated to iOS parameters

The WinUI spec's decisions D-LANG-1..10, each re-expressed for
touch input, single-window phone/tablet form factor, safe
areas/notch, strict app lifecycle and background limits, and the
iOS entitlements/sandbox — never a copy of the WinUI (or macOS)
shell:

| Decision | WinUI spec | iOS translation (this cycle) |
|---|---|---|
| D-LANG-1 eighth category pill | LANGUAGE is an eighth pill in Settings · 4030 | iOS has no unified Settings screen yet (session 361 F361.10), so the pill IS the Language sheet — the same sheet-per-section pattern as Camera / Text Mode / LOD / Voice moderation / Privacy / Motion smoothing. The pill arrives with the unified Settings screen; the sheet is its home until then. |
| D-LANG-2 LIVE in M2 | Picker, checkbox, Apply, file persist live pre-login and in-session; the cap POST is session-gated | Same. The section is live (`languageSectionAvailable`, `LanguagePreference.capabilityAvailableInM2 = true`); the POST reports `LP_NOT_LINKED` / `.noCap` outside a session or a cap-less region, which gates the POST, never the section. |
| D-LANG-3 own Apply button | Section-local APPLY, never piggybacked on SAVE CHANGES | Landed. The sheet stages picker + toggle in `@State` (`LanguageSettingsView.swift:101-107`) and writes nothing until APPLY (`:155`). `SessionBridge.applyLanguageSettings(code:isPublic:)` (`SessionBridge.swift:3809`) is write-then-update: file FIRST, a failed write returns `.saveFailed` and the session value is unchanged (`LanguageSettingsView.swift:224`). The cycle-24 immediate-apply setters (`setLanguagePreferenceCode` / `setLanguagePreferencePublic` / `updateLanguagePreference(_:)`) are REMOVED — no second path bypasses Apply. |
| D-LANG-4 live switch, no restart | WinUI re-renders its chrome from `.resw` on Apply | Landed for the sheet, mechanism landed for the app. The sheet re-renders at once (picker row stays on the STORED code; the "System language" row's parenthetical shows the newly resolved native name — `pickerRowLabel`, `LanguageSettingsView.swift:235`). The app renders catalogue strings in the resolved language via `.environment(\.locale, bridge.appLocale)` at the root (`LinkpointApp.swift:43`; `appLocale`, `SessionBridge.swift:760`). The sheet is the FIRST catalogue-rendered surface: its title, the System default row, the toggle label and its explainer come from the `shell.language.*` xcstrings keys. The rest of the app's chrome is still hardcoded English literals (O-U63-5) — see Gaps. No "restart to apply" line is ever shown. |
| D-LANG-5 pre-login rule | System language until an account is chosen; the chosen account's stored preference governs; login screen re-renders on account-picker change | Landed in iOS form. No account chosen → the preference is `.default` → the system language (`resolvedLanguageDisplay`). A REMEMBERED account is a chosen one: the bridge loads its stored file at launch (`SessionBridge.init`) and on logout (`rememberedLanguagePreference()`), so `appLocale` and the pre-login sheet start from that account's language. The sheet is reachable pre-login from the login screen's Language button (`LoginView.swift:276`); a pre-login Apply persists to the remembered account's file when one exists, or holds the value pending (`pendingPreLoginLanguage`, `SessionBridge.swift:901`) for the next login to apply (`loadLanguagePreference`, `:3728`). iOS has no account picker — the name field is the analogue; re-resolving the login screen on name-field change is NOT built (G-LANG-iOS-2). |
| D-LANG-6 purge-flag behaviour | Flag set/cleared per contract; pending line while it reads 1; never claims a purge happened | Landed, with the flag lifecycle corrected. Cycle 24 cleared the flag inside every Apply, so the pending line could never show. Now the published value is re-read from the core after the set (`languagePreferenceText()`, `SessionBridge.swift:3764-3767`) so the core-set flag is visible, and the purge runs ONLY at login (`loadLanguagePreference` → `purgeLanguageCacheIfNeeded`, `:3728`) — login IS the next start. The purge line (`LanguageSettingsView.swift`) shows while the flag reads 1; the no-op purge (no inventory-name cache exists yet) clears it then. |
| D-LANG-7 capabilities map | `lp_settings_capabilities_json` gains `"language": true` (shell-side map, not a base getter) | Landed in the tree's own pattern. `LanguagePreference.capabilityKey = "language"` + `capabilityAvailableInM2 = true` (`LanguagePreference.swift:111-116`), `SessionBridge.languageSectionAvailable` (`SessionBridge.swift:739`) — following the `motion_interpolation` pattern (D-U68-5). The iOS shell has no central settings-capabilities JSON yet (the unified Settings screen owns that); the key is recorded here and on the bridge. There is NO `lp_language_capabilities_json` (D-U63-C3) — verified in code, not just in comments. |
| D-LANG-8 no login-screen row | Picker lives only in Settings; login screen renders in the resolved language, carries no picker/checkbox/Apply | Landed. `LoginView` carries exactly one Language control — the navigation button (`LoginView.swift:276`); zero `Picker(`, and the only `Toggle(` is "Remember my name on this device". The button is the iOS equivalent of the WinUI login-shell SETTINGS button: navigation, never the section itself. |
| D-LANG-9 `{name}` substitution shell-side | `lp_language_string` renders placeholders INTACT; the shell substitutes; unknown variables stay literal | Landed as the render-time utility. Five catalogue keys carry a `{name}` (`camera.preset.not_found`, `friends.is_online`, `groups.member_joined`, `inventory.offer_received`, `teleport.offer_received`) — verified intact in all three locales; `String.substitutingName(_:)` (`LanguagePreference.swift:434`) substitutes only `{name}` at render time. The section's own copy contains no `{name}` (its status line is composed in Swift, not from a catalogue template). No caller renders one of the five keys yet (O-U63-5) — the helper is the utility those consumers call, pinned by vectors. |
| D-LANG-10 never re-translate fr/ja | `.resw` generated, never hand-edited; fr/ja consumed verbatim | Landed. The xcstrings catalogue is unchanged by this cycle (350 keys: 346 core + 4 shell-owned). fr/ja re-verified byte-for-byte against the pinned core maps (T20: full FR + full JA, 346 keys each). No catalogue value was edited, added, or "fixed" here. |

## The core surface (read-only — never edited from this repo)

Pinned live this cycle from base-seed at the U-63 commit
`821856c` (`git show`, read-only — the working tree is the U-65
WIP; line numbers below are the LIVE working-tree lines in
`ViewerSession.kt`, which moved since the WinUI spec's pins):

- `resolvedLanguage()` :2269 — the resolved catalogue code.
- `updateLanguagePreference(preference:)` :2281 — sets the
  EXT-8308 flag itself when the RESOLVED language changes, and
  launches the cap POST only then (`if (newResolved !=
  oldResolved) scope.launch { updateAgentLanguage() }`).
- `loadLanguagePreference(text:)` :2291.
- `languagePreferenceText()` :2298 — serializes the current
  core value, flag included (the iOS sync source).
- `markLanguageCachePurged()` :2301.
- `updateAgentLanguage()` suspend :2315 — POSTs
  `{language, language_is_public}` (grid code = first subtag);
  false when the cap is absent or the POST fails; silent by
  design.
- `t(key, vars)` — `{name}`-substituted, English fallback, never
  blank (KDoc at :2273-2277 — the core's own statement of
  D-U63-C6).

## The public-only flip re-POST (D-U63-C4 / K-LANG-9 / O-U63-C6) — VERIFIED, not duplicated

The brief said to verify live and NOT duplicate it if already
there. It is already there, from cycle 24, and this cycle
verified the full chain instead of re-landing it:

- The core posts ONLY on a resolved-language change
  (`ViewerSession.kt:2335-2341` — see above).
- The iOS shell posts on EVERY apply:
  `applyLanguagePreference()` (`SessionBridge.swift:3764`)
  calls `pushAgentLanguage()` unconditionally after the core
  set, and `applyLanguageSettings` (`:3809`) routes every
  Apply through it — including a public-only flip, where the
  body is identical to the last POST except for
  `language_is_public`. The POST is idempotent; the grid
  records the same value twice when the resolved language
  did change.
- `pushAgentLanguage()` (`SessionBridge.swift:3881`) checks the
  cap on the core's public `capabilities` flow, then calls the
  suspend `updateAgentLanguage()` — `.sending` → `.pushed` /
  `.failed` / `.noCap`. (O-U63-2 caveat stands: a change in the
  first seconds after login can read `.noCap` before the caps
  arrive; the core re-posts at login / region change either way.)
- Vectors T10 (four checks) pin the chain. The WinUI spec's
  K-LANG-9 gap ("the bridge does NOT re-POST") does NOT apply
  to iOS — the iOS bridge never had it.

## The Apply status line (spec §3)

On a successful Apply the sheet shows the transient status
line (`LanguageSettingsView.swift:215-227`):

> "Interface language saved for this account — \<native name>
> (\<resolved code>). \<grid line>."

The grid line is "The grid is told now." with a live session
(`bridge.hasLiveSession`, `SessionBridge.swift:746`) and "The
grid is told when you connect." pre-login — never "told now"
without a session (K-LANG-5). A failed file write shows
"Could not save the language preference." and the session
value is unchanged. The existing push-state section below it
keeps reporting the POST result (`.pushed` / `.sending` /
`.noCap` / `.failed` / `.noSession`) — the status line never
claims a POST the push state contradicts.

## What changed in this cycle (files)

- `Linkpoint/LanguageSettingsView.swift` — rewritten: staged
  picker + toggle, own APPLY button (disabled when nothing
  changed), spec status line, catalogue chrome for the four
  `shell.language.*` keys, System-default row with the
  system-resolved parenthetical, "Using \<native> (\<code>)."
  resolved line, purge line unchanged in wording (it can now
  actually show).
- `Linkpoint/SessionBridge.swift` — `applyLanguageSettings`
  + `LanguageApplyOutcome` (new entry point; the three
  immediate-apply methods removed); `applyLanguagePreference`
  syncs the published value from the core and no longer
  purges; `loadLanguagePreference` consumes a pending
  pre-login value and purges at login; `rememberedLanguageAccount`
  / `rememberedLanguagePreference` / `pendingPreLoginLanguage`;
  `appLocale` / `languageSectionAvailable` / `hasLiveSession`;
  init + logout load the remembered account's preference;
  header doc + purge doc updated.
- `Linkpoint/LanguagePreference.swift` — `capabilityKey` /
  `capabilityAvailableInM2` (D-LANG-7); `String.substitutingName`
  (D-LANG-9); the `.noCap` KDoc corrected per K-LANG-3 (OpenSim
  DOES offer the cap once requested — the old "does not" line
  was a request gap).
- `Linkpoint/LinkpointApp.swift` — `.environment(\.locale,
  bridge.appLocale)` at the root (D-LANG-4); Language button
  comment updated.
- `Linkpoint/LoginView.swift` — Language navigation button +
  sheet (D-LANG-5 entry, D-LANG-8 button-only).
- `README.md` — status entry + the same K-LANG-3 correction.
- `docs/LANGUAGE-SECTION-IOS.md` — this file.
- No new Swift files, no pbxproj change (38 Swift files,
  38 Sources entries — the check confirms it).

## Verification

- `hidden_files/test-vectors/cycle27-ios-u63-section-vectors.py`
  — **75/75 pass** (T1–T20 translated + D-LANG-5/D-LANG-8
  + spec pins). First run 72/75: three harness bugs fixed
  in-session (T10's phrase wraps across a `///` comment line;
  T16's `{name}` check caught the view's own header comment;
  T19's no-getter check caught the doc's own denial of the
  getter; the sample key `settings.language` does not exist
  — the core has no such key). Second run 73/75: two more
  harness bugs (the collapsed-phrase check still tripped on
  `///` markers; D8's Toggle check caught the legitimate
  "Remember my name" toggle). The Swift was right in every
  case. Full fr/ja verbatim re-verification included (T20:
  all 346 keys × 2 locales against the pinned core maps).
- `hidden_files/test-vectors/cycle27-ios-check.py` — all 38
  Swift files balanced, 0 errors; pbxproj 93 definitions /
  93 unique ids, 0 duplicated, 0 dangling, 0 unreferenced,
  38 Sources entries == 38 files on disk.
- Cycle-24 regression:
  `cycle24-ios-u63-vectors.py` — 175 passed, **6 failed, all
  six the deliberately superseded immediate-apply API**
  (`updateLanguagePreference(_:)`,
  `setLanguagePreferenceCode`, `setLanguagePreferencePublic`,
  their two view call sites, and the old logout-resets-to-
  `.default` expectation). Each is covered by the new
  cycle-27 vectors (T4, T10–T12, D5). The cycle-24 script is
  NOT edited — it pins cycle 24's landing; this doc records
  the supersession (F-C27-1).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP
  404 = grid listening); no live login leg — Joe-gated.

## Findings

- **F-C27-1 (supersession, intended):** the cycle-24
  immediate-apply API is gone by design (D-LANG-3). Six
  cycle-24 vector checks fail on exactly that API and the old
  logout expectation; nothing else regressed (175 pass).
- **F-C27-2 (CORRECTED session 401 — never true in this tree):**
  `SessionBridge.Prefs.rememberName` (`"linkpoint.rememberName"`)
  and `Prefs.rememberedName` (`"linkpoint.rememberedName"`) are
  DISTINCT UserDefaults keys (`SessionBridge.swift:915-916`,
  `LoginView.swift:70-71`) — the cycle-27 record misread the two
  near-identical strings as one shared key. The toggle's Bool read
  (`LoginView.swift:71`) reads its own key and is not suspect on
  this ground; the language path reads the STRING via the bridge's
  `rememberedName` and is unaffected. No shared-key collision exists.
- **F-C27-3 (stale KDoc, corrected in this tree only):** the
  "OpenSim 0.9.3.0 does not [offer the cap]" line appeared in
  three places — the core's `updateAgentLanguage` KDoc
  (base-seed, Session 2 flag — the main session's to fix, per
  K-LANG-3), the cycle-24 `.noCap` Swift comment, and the
  README. The two iOS ones are corrected here; the base one
  stands until the flag clears.
- **F-C27-4 (catalogue fact):** there is NO `settings.language`
  core key — the catalogue's only language keys are
  `settings.translate_chat` (U-50 chat translation, K-LANG-1
  — not this section's) and the four `shell.language.*`
  shell-owned keys. A vector sample that assumed the key
  existed was the harness bug, not a catalogue gap.

## Gaps

- **G-LANG-iOS-1 — German as first community catalogue**
  (G-LANG-1). Same as WinUI: the picker gains a row when the
  core's `SUPPORTED` gains a code; no code change here.
- **G-LANG-iOS-2 — Login-screen re-render on account change.**
  D-LANG-5's "login screen re-renders when the account picker
  changes" has no iOS analogue yet: there is no account
  picker (the name field is typed, not picked), and the login
  screen's chrome is hardcoded English literals, so
  `appLocale` has nothing to re-render there. The remembered
  account's preference governs `appLocale` pre-login; the
  visible re-render waits on the catalogue rendering of the
  login screen (O-U63-5).
- **G-LANG-iOS-3 — The rest of the app's chrome.**
  `appLocale` + `String(localized:)` is the live-switch
  mechanism, but only the Language sheet uses catalogue keys
  today. Every other view renders hardcoded English literals
  — the 20-key surface gap (O-U63-5) is unchanged by this
  cycle.
- **G-LANG-2/3/4/5/7/8/11/12** (WinUI spec §10) carry over
  unchanged: appearance-parameter names, EventQueue error
  strings, `.ftl` import, fr/ja native-speaker review (release
  gate), per-region cap absence (silent by design), purge
  consumer (no inventory-name cache on any shell yet),
  resource-loader acceptance (UNVERIFIED-ON-APPLE), `{name}`
  edge cases (no test vector for an unknown variable in a
  catalogue value — the helper leaves it literal by
  construction).
- **G-LANG-9** (bridge O-U63-C6 follow-up) does NOT apply to
  iOS — see the re-POST section above.
- **G-LANG-10** (no WORK-QUEUE home for the WinUI wiring
  chunk) is the Windows loop's, not this cycle's.

## NOT verified (needs real Apple tooling)

- No Xcode compile here — `linkpoint_base` module name,
  XCFramework link, the `LanguagePreference` constructor
  export, the suspend `updateAgentLanguage()` handler shape
  (`NSNumber?`), and the `capabilities.value` map bridging
  are TODO(first-Xcode-build) pins (O-U63-1, carried from
  cycle 24). The new `session.languagePreferenceText()` call
  joins them: it is a plain `fun` returning `String` on the
  pinned core surface, so the spelling risk is low, but it is
  still uncompiled.
- No Simulator/device run; no live `UpdateAgentLanguage` POST
  leg (Joe-gated). The `.environment(\.locale)` + `Text`
  LocalizedStringKey rendering path has never run on a device
  — the mechanism is standard SwiftUI, the wiring is new.
- No macOS code — iOS only. The macOS subagent mirrors the
  same WinUI spec to its own parameters in its own repo.

## Open items (carried)

O-U63-1 first-Xcode-build pins (now including
`languagePreferenceText()`); O-U63-2 `.noCap` early-login
caveat; O-U63-4 F-U63-1 (TeleportSession English-only status
literals); O-U63-5 the 20-key surface gap; O-U63-6 German;
O-U63-7 fr/ja native-speaker review; O-U63-8
`systemLanguage()` UNVERIFIED-ON-APPLE. Plus G-LANG-iOS-2
(login-screen re-render on account change) and F-C27-2 (the
shared `linkpoint.rememberedName` key quirk).
