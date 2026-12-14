# Mirror cycle 619 (iOS) - login draft restore + language a11y

Target: Android PR #619 (merge
`377ad1779768036af3c5bf92de3caa073bd88913`, head
`d1953d9dac72982056fe73345b683435e350d7b5`, merged
2026-12-14T17:28:41Z) "Preserve login draft state across
recreation and add language button accessibility" -
13 files +249/-24 (ViewerHost, LoginScreen,
LanguagePicker, 9 string files, contract tests).
Owed since cycle 582; landed here as policy + vectors.

## Contract mirrored

- Process-local in-memory `LoginFormDraft`
  (accountKey, password, passwordVisible,
  passwordEditedManually, unlockedAccountKey) held by
  the host beside login UI state; plaintext password
  never enters saved state (Android
  savedInstanceState/Prefs; here UserDefaults,
  @SceneStorage/@AppStorage, state restoration,
  plaintext Keychain).
- Restore only on accountKey match ("$gridKey|$name"
  on Android); empty key never matches; empty draft
  stores nothing (hasRestorableState gate).
- Draft cleared after successful session connect, on
  account change, and when saved passwords are
  cleared.
- `resolveRestoredDestination(customStartMode,
  customStartInput, start)`: custom mode parses the
  custom input, else a `uri:` start parses itself,
  else nil - custom SLurl/region starts no longer
  reset across recreation.
- Login language button localised accessibility label
  `shell_login_language_cd` ("Language: %1$s", active
  autonym); system-default labels re-resolve when the
  system locale changes (Android
  `LocalConfiguration.current`).

## iOS audit (at 1e3b895e)

Credited, not duplicated:

- `LoginView`: password is `@State` only, SecureField,
  "Passwords are never stored" (no saved-password
  store, K-U64-4); init already seeds customStartMode/
  customStartInput/selectedDest from a stored `uri:`
  start (cycle 74). Gap vs #619: no host-held draft, so
  a manually typed password and custom-region input
  die on scene recreation (e.g. language change), and
  the language control is a toolbar menu item with a
  hint, not the pill with a naming label.
- `AppLanguagePillPolicy` (cycle 568): pill identifier
  `login_language_button`, 44pt target, accessibility
  label key + active autonym value, pure
  resolveActive/pillCode/systemDefaultNativeName of
  (selectedTag, systemTag) - the reactivity contract
  is already pure-function shaped; this cycle pins the
  #619 label key + re-resolution explicitly.
- `SlurlParser.parse` / `SlurlDestination`: shared
  destination parsing (region/x/y/z).

## Defects not copied

- No lifetime bound on Android: plaintext password and
  restored biometric-unlocked state survive failed
  logins and indefinite backgrounding until
  success/account-change. Here: 10-minute expiry from
  last sync + clear on scene background.
- Android restores `unlockedAccountKey` across
  recreation, keeping the biometric gate satisfied
  with the saved password in plaintext memory. Here an
  unlocked marker alone restores nothing and never
  satisfies a gate after recreation; saved-password
  unlock re-prompts.
- Android syncs an autofilled saved password into the
  draft (non-manual but non-empty is "restorable"),
  duplicating a Keystore secret into plain memory.
  Here only a manually edited password (or visibility
  alone) is restorable.
- `"$gridKey|$name"` string key: ambiguous if either
  side contained `|`, case-sensitive on the name.
  Here a structured pair; name compared
  case-insensitively (SL names are), grid key exact.
- Bare-nullable destination collapses unparseable
  custom input into "no destination". Here typed
  `.destination` / `.none` / `.invalidCustomInput`;
  blank custom input is `.none`, not an error.

## Landed

- `Linkpoint/LoginDraftRestorePolicy.swift`
- `LinkpointTests/LoginDraftRestorePolicyTests.swift` -
  15 XCTest vectors (dual-import header per s1273).
- pbxproj C619 registration + reachability allowlist.
- This doc.

## iOS parameters

Draft held by the session host (not the view), synced
on form change, seeded on login-form build; cleared on
login success, account change, saved-password clear,
scene background, expiry. No password visibility toggle
exists in LoginView today - `passwordVisible` is
modelled for parity and restores only with a restored
manual password. Language label key
`shell.login.language_cd` needs catalog entries (en
source "Language: %1$s"); no iOS locale parity claimed
for Android's 9 translated strings. 44pt pill target,
VoiceOver label names the active autonym. Same vectors
for iosArm64 / iosSimulatorArm64.

## Verification / catch-up

swift_balance + python replica; no Xcode here -
**UNVERIFIED-ON-APPLE**.
Catch-up G-619-1: live wiring - host-held draft +
LoginView seed/sync/clear, destination resolution in
init, language pill label + catalog entries;
G-619-2: Xcode/Appetize verdict.
