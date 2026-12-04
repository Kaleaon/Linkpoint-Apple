# WinUI 3 shell bootstrap — iOS parity (mirror cycle 143)

Target: linkpoint-pc remote main
`9c58556e2ab3cc4da53d630c6f299b7bda062144` (tree `2e26023d`,
parent `5beafcae96131a9edd671317ba95d0b0c7fad85e`),
"WinUI 3 shell — CI-first hello-world (blueprint pass 3)"
(+550/−0, 16 files, committed 2026-12-04T22:09:25Z).
This cycle mirrors ONLY the native-shell bootstrap at iOS
parameters — app entry + strings catalogue + CI state. No Swift
file changes: the iOS shell already has all three, verified
below. This is a VERIFY-ONLY leg (parity doc + README).

## F143.1 — Target verified from the pc remote (gh.py readback)

- Commit `9c58556e`, parent exactly `5beafcae`, tree
  `2e26023d`, stats +550/−0, 16 files, all under `winui/` +
  `.github/workflows/winui-ci.yml`:
  `.github/workflows/winui-ci.yml` (+58),
  `winui/.gitignore` (+5), `winui/LinkpointWinUI.sln` (+21),
  `winui/LinkpointWinUI/App.idl` (+8), `App.xaml` (+15),
  `App.xaml.cpp` (+42), `App.xaml.h` (+16),
  `LinkpointWinUI.vcxproj` (+152),
  `LinkpointWinUI.vcxproj.filters` (+56), `MainWindow.idl` (+8),
  `MainWindow.xaml` (+33), `MainWindow.xaml.cpp` (+76),
  `MainWindow.xaml.h` (+18), `app.manifest` (+13),
  `pch.cpp` (+1), `pch.h` (+28). No deletions.
- **Correction to the coordinator brief:** the brief says "NO
  Strings files are in the file list" — true for this commit's
  own file list, but the catalogue files PRE-EXIST in the tree:
  the parent tree `e308bd1a` already holds
  `winui/Strings/en/Resources.resw` (blob `3bdc3a94f536`),
  `winui/Strings/fr/Resources.resw` (`378ae28b4774`) and
  `winui/Strings/ja/Resources.resw` (`ce84fc912d7f`) with the
  SAME blob shas as the `9c58556e` tree. The commit adds no
  Strings file; its message's "loading the Strings/en catalogue
  via PRI" refers to the pre-existing catalogue.
- The PRI claim is real code, not just a message:
  `winui/LinkpointWinUI/MainWindow.xaml.cpp` (blob
  `f0d52788fbf4`) constructs the Windows App SDK MRT Core
  `ResourceLoader` and tries `GetString("screen.login")` then
  `GetString("screen/login")`; on success `CatalogueText` shows
  the value and `StatusText` reads "String source:
  Strings/en/Resources.resw via PRI (ResourceLoader)"; on any
  failure it falls back to the hardcoded `"Login"` (the known
  en value of `screen.login`, read from the catalogue file
  itself) with `StatusText` reading "String source: hardcoded
  fallback — PRI lookup returned nothing". The code's own
  comment says the two candidate ids are tried because the
  dotted-key vs path form "is not documented clearly enough to
  assert from a Linux VM" and "the first real run is a test
  result" — the PRI path is UNTESTED on a real run.
  `MainWindow.xaml` (blob `6e273daf456d`) is a centred
  `StackPanel`: title `TextBlock` "Linkpoint", `GreetingText`
  (hardcoded hello-world line, set in code-behind),
  `CatalogueText` (empty in XAML, filled in code-behind),
  `StatusText` (empty in XAML). `App.xaml.cpp` (blob
  `cca8ed739286`) is the standard `wWinMain` → `Application::Start`
  → `App` → `OnLaunched` makes a `MainWindow` and activates it;
  deliberately no bootstrapper (unpackaged, self-contained).
- **RED CI — do not copy a broken pattern:** `winui-ci.yml`
  (blob `9b9bc5c31f46`) runs on `windows-latest`: checkout,
  setup-msbuild, NuGet restore, **step 5 "Build LinkpointWinUI
  (Release, x64)"** (`msbuild … -m -p:Configuration=Release
  -p:Platform=x64`), output verification, artifact upload.
  Run `47439887394` on head `9c58556e` (branch `main`) is
  `completed / failure` (created 2026-12-04T22:38:03Z, updated
  22:39:50Z). The Windows leg owns identifying the build
  failure; nothing in this leg claims a green WinUI build, and
  no WinUI code, XAML, or CI shape is copied here.

## F143.2 — App entry: VERIFIED-ALREADY

`Linkpoint/LinkpointApp.swift` (tracked, unchanged this cycle):

- `:26` `@main`, `:27` `struct LinkpointApp: App`.
- `:32` exactly ONE `WindowGroup {` in code (the second
  "WindowGroup" hit in the file is the `:4` header comment
  "one WindowGroup only"). Single-window phone/tablet form
  factor; no multi-window scene support — contrast macOS,
  which gets its own multi-window shell in
  `Kaleaon/linkpoint-mac`, never copied here.
- `:29` `@Environment(\.scenePhase)`, `:62–63` `.onChange(of:
  scenePhase)` → `bridge.scenePhaseChanged(phase)`. The
  session is NOT torn down on backgrounding in this milestone
  (no `UIBackgroundModes` declared; iOS may suspend the app;
  on return the bridge re-reads session state and the login
  screen re-appears if the session died). Background keepalive
  is an open follow-up, not silently assumed.
- `:96` `LoginView()` is the root until a session connects
  (`ContentView`, `:90–97`); safe areas honoured by the login
  screen layout (only the background colour extends under
  the notch / Dynamic Island / Home indicator).
- Deep links (`:41–47` `.onOpenURL`, `secondlife://` /
  `sl://` / `hop://` via `CFBundleURLTypes` in `Info.plist`),
  live locale (`:48–55` `.environment(\.locale,
  bridge.appLocale)`), theme and text-scale environments are
  all present at the root.

iOS parameters vs WinUI: WinUI is a desktop multi-window
shell with a title bar and mouse/keyboard input; iOS is one
window, touch input, safe areas, strict lifecycle and
background limits, iOS entitlements/sandbox. The bootstrap
translates, it does not copy: the WinUI `MainWindow` +
`App.xaml.cpp` shape has no iOS counterpart beyond "one app
entry, one root window, one login screen".

## F143.3 — Strings catalogue: EXISTS, login screen NOT wired

`Linkpoint/Localizable.xcstrings` (tracked, unchanged this
cycle):

- Format version 1.0, `sourceLanguage` en, **350 keys**.
- 16 `login.*` keys, all present with en values:
  `login.add_custom_grid` "Add custom grid",
  `login.avatar_name` "Avatar Name",
  `login.avatar_name_example` "e.g. Ruth Resident",
  `login.cancel_adding_grid` "Cancel adding grid",
  `login.grid_name` "Grid Name",
  `login.grid_name_placeholder` "grid name",
  `login.login_uri` "Login URI",
  `login.login_uri_placeholder` "login URI (e.g.
  login.example.com:8002)", `login.open_settings` "Open
  Settings", `login.password` "Password",
  `login.remove_profile` "Remove Profile",
  `login.save_custom_grid` "Save custom grid",
  `login.save_profile` "Save Profile",
  `login.saved_profile` "Saved Profile",
  `login.select_saved_profile` "Select saved account
  profile", `login.toggle_logo_animation` "Toggle logo
  animation".
- In the project: `project.pbxproj` build-file id
  `A1B2C3D4E5F600A3` ×2 (definition + Resources phase),
  file-ref id `A1B2C3D4E5F600A4` ×3 (definition + build-file
  `fileRef` + group children), `lastKnownFileType`
  `text.xcstrings`, in the Resources build phase. Live
  pbxproj max stays `...60266` (AdaptiveQuality.swift,
  cycle 142); no new file, no new id this cycle.
- **But `Linkpoint/LoginView.swift` uses ZERO
  `String(localized:)`** — every visible string is a
  hardcoded literal, pinned: `:227` `Text("Grid")`, `:257`
  `Text("Saved profile")`, `:262` `Button("-- Custom profile
  --")`, `:279` `Button("Save")`, `:284` `Button("Remove")`,
  `:292` `TextField("Avatar name", …)`, `:304`
  `SecureField("Password", …)`, `:351` `Button("CREATE
  ACCOUNT")`, `:361` `Button("FORGOT PASSWORD?")`, `:374`
  `Text("Start at")`, `:378` `Button("Last location")`,
  `:379` `Button("Home")`, `:385` `Button("Custom region or
  SLurl…")`, `:447` "Enter a valid region name, Region/x/y/z,
  or SLurl", `:497` "Before logging in, read the Terms of
  Service published by … on its website.", `:540`
  `Text("Log in")`, `:595` "Passwords are sent only to the
  grid's login service and are never stored."
- Catalogue consumption in the whole shell is one live call
  site: `Linkpoint/LanguageSettingsView.swift:238`
  (`String(localized: "shell.language.system_default")`).
  The other two `String(localized:` hits are comments
  (`LinkpointApp.swift:45`, `SessionBridge.swift:833`). The
  Language sheet is the first catalogue-rendered surface;
  the rest of the chrome is still hardcoded English literals
  (O-U63-5, `docs/I18N-IOS.md:236`).

## F143.4 — CI state: last green is STALE, recent runs RED

- Last fully green Appetize run recorded: **run 50, head
  `a20d55b3`, 2026-12-01** (`docs/APPETIZE.md`): the workflow
  compiles the whole shell, links the core, zips and verifies
  `Linkpoint.appetize.zip` (6,898,223 bytes), uploads it as
  the `linkpoint-appetize` artifact; verified after download
  (one `Linkpoint.app` at the zip top level, bundle id
  `app.linkpoint.viewer`, version 2.0.0, arm64 Mach-O,
  LC_BUILD_VERSION platform 7 = iOS Simulator). The app has
  never been *run* — compile+link+package is proven,
  behaviour is not.
- Since run 50, the last FIVE Appetize runs on `main` all
  completed with conclusion **failure**: `47443645508` (head
  `8401e4ec`, cycle-142 code, 2026-12-04T23:04:12Z),
  `47432073495` (head `912ba101`, cycle-141 code,
  2026-12-04T21:47:52Z), `47426291016` (head `36b55f6d83`,
  cycle-140 code), `47418720522` (head `55efb0b544`,
  cycle-139 code), `47403770118` (head `81aae83155`,
  cycle-138 code).
- The two most recent were checked step-by-step: BOTH failed
  at **step 7 "Run SwiftPM unit tests (LinkpointCore)"**;
  steps 8–15 (XCFramework build, Appetize build + zip,
  verify, upload) were SKIPPED. The Xcode shell build has
  therefore NOT been attempted since run 50 — the failure is
  upstream of it, in the SwiftPM core tests. The other three
  runs are recorded as conclusion failure only; their failing
  step was not re-checked this cycle.
- This leg's push is docs-only (`docs/` + `README.md`) and
  matches NO `appetize.yml` trigger path (`Linkpoint/**`,
  `LinkpointTests/**`, `Package.swift`, `scripts/**`, the
  workflow itself), so it fires no new Appetize run. The
  SwiftPM unit-test failure is the Appetize gate's problem to
  fix first — it is NOT this leg's chunk, and no green build
  is claimed anywhere it has not run.

## Decisions

- **D143.1 VERIFY-ONLY, no gap invented.** The brief's land
  condition was "if there is no strings catalogue, add one".
  The catalogue exists (350 keys, in the pbxproj, with all
  16 `login.*` keys), the app entry exists (single
  `WindowGroup`, `scenePhase` observed), and the CI route
  exists (Appetize workflow + run-50 green on record). So
  this leg lands the parity doc + README only. No Swift
  file is touched; no pbxproj id is claimed.
- **D143.2 LoginView wiring is OWED, not landed.** The
  catalogue has the keys but the login screen does not read
  them — and the values do NOT match the literals exactly:
  catalogue "Avatar Name" vs literal "Avatar name",
  "Saved Profile" vs "Saved profile", "Save Profile" vs
  "Save", "Remove Profile" vs "Remove". Wiring LoginView
  through `String(localized:)` would CHANGE visible strings
  unless the catalogue values are edited to the exact
  existing literals (the brief's "keeping the exact existing
  strings" rule). That value-alignment decision plus the
  re-wire is a real chunk for a later cycle, recorded here
  as owed — it is not a mechanical swap and it is not
  folded into a verify-only leg. (O-U63-5 already records
  the hardcoded-chrome state; O-U63-4 covers the teleport
  mirror's `statusText` literals.)
- **D143.3 Do NOT copy the WinUI pattern.** Two reasons:
  (a) its CI is RED (run `47439887394`, step 5 build
  failure — Windows leg owns the diagnosis); (b) its own
  PRI lookup is untested — the code says the first real run
  is the test result, and it guesses between two resource
  ids. The iOS catalogue path (`.xcstrings` + `String
  (localized:)`) is the platform-native one and already
  exists; the WinUI `ResourceLoader` shape has no iOS
  analogue. The WinUI lesson worth carrying is the
  honesty pattern: `MainWindow.xaml.cpp` prints WHICH
  string source won (PRI vs hardcoded fallback) — the iOS
  equivalent (a diagnostics line naming the catalogue vs
  literal source) is a follow-up, not this cycle.
- **D143.4 iOS CI is RED too — say so.** Run 50 green is
  Dec 1; every Appetize run since has failed, the last two
  at the SwiftPM unit-test step. The shell has not been
  re-proven green at the current head `2579d8ce`, and the
  app has never been run. No claim in this doc upgrades
  that. The SwiftPM failure investigation belongs to the
  diagnostics / core side; the Appetize gate cannot go
  green until the unit tests do.
- **D143.5 No base work.** Nothing in this target has a
  shared-core part; `base-seed` was not touched (U-67 in
  flight; Session 2 flag blocks base-seed ops). No
  WORK-QUEUE claim.

## Still owed

- LoginView catalogue wiring + the case-alignment decision
  (D143.2) — the `login.*` values vs literals table above
  is the spec for it.
- SwiftPM unit tests (LinkpointCore) failing on the
  Appetize workflow since run 50 — investigate before the
  shell can be re-proven green at the current head.
- First Xcode build, Simulator/device run, live login leg
  (O-SL-1) — Apple proof pending, as ever; no Xcode
  compile on this VM.
- WinUI build failure diagnosis (Windows leg, run
  `47439887394` step 5) — when it goes green, re-check
  whether its PRI lookup actually resolves
  `screen.login`, and whether the iOS diagnostics line
  (D143.3) should follow.
- The remaining `be19cf5b` bundle slices (font scaling,
  O4 panels — queued from cycles 141–142).
