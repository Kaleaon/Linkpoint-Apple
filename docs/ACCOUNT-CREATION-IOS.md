# U-64 — In-viewer account creation: iOS shell piece

**Mirror cycles 20 + 26, 2026-12-01.** Land code in
`Kaleaon/Linkpoint-Apple` only. The iOS translation of the Windows
loop's U-64 shell spec (`u64-account-creation-spec.md`, session 175),
pinned from the official viewer's own source (design §14 U-64,
survey Apple session 336).

## Cycle 26 — wired to the landed core (2026-12-01 ~05:26 CST)

Core: linkpoint-base `JoinFlow`, remote main `0f915818` (tree
`002f389d`, 2026-12-01T11:19:43Z; record `docs/WORK-QUEUE.md:2297`),
pinned from the GitHub API/raw this cycle (commit + file list +
all 237 lines of `JoinFlow.kt` + 169 lines of `JoinFlowTest.kt`
read off remote main; snapshots kept at
`hidden_files/cycle26-core/`). Base-seed untouched (read-only
reference; U-65 is next; the Windows-loop Session 2 flag still
blocks base-seed ops).

What changed vs cycle 20:
- **URLs are core calls now** (`AccountCreationURLs` reads
  `JoinFlow.shared.joinURL / .termsOfServiceURL /
  .termsAndConditionsURL / .privacyPolicyURL /
  .forgotPasswordURL` + floater geometry
  `.joinFloaterWidth / .joinFloaterHeight /
  .joinFloaterOverlayOpacity`). No Swift literal copy of any URL
  remains. **G-U64-1 CLOSED:** the forgot-password URL is pinned
  (`http://secondlife.com/account/request.php`, http as shipped —
  the core carries it verbatim and the shell does not upgrade it).
- **FORGOT PASSWORD? built** (`LoginView` LINKS row): same core
  system-grid gate as CREATE ACCOUNT, opens EXTERNALLY via
  `openURL` — never in a floater, never in the WKWebView sheet
  (the official viewer opens it via `LLWeb::loadURLExternal`).
- **Gate is a core call now** (`JoinFlow
  .isAccountCreationAvailable / .isForgotPasswordAvailable`,
  plus the login-URL form
  `LoginClient.shared.isSecondLifeLoginServer`). The
  transliterated `hostOf` / `isHostOrSubdomain` are DELETED.
  **G-U64-12 CLOSED:** there is no shell-side gate left to drift.
- **Parse is a core call now** (`JoinFlow.shared.parse(url:)`,
  result mapped through `actionName` + the `Join` subtype's
  `.prefill()`). Four cycle-20 divergences corrected:
  D64.3 blank username (`%20`) / empty password now REFUSED
  (cycle 20 accepted both); extra segments past the password now
  IGNORED (cycle 20 rejected `join/a/b/c`); scheme now
  CASE-INSENSITIVE (cycle 20 let `SecondLife:///...` fall through
  to navigation); query/fragment suffixes now STRIPPED (cycle 20
  read `close?x=1` as unknown). `+` still stays `+`, malformed
  `%` still fails the parse, `%2F` still cannot smuggle a segment.
  **G-U64-5 CLOSED** (scheme case is the core's now) and
  **G-U64-6 CLOSED** (split-then-decode is the core's rule).
- Swift keeps only the classification the core cannot express:
  floaterjoin-vs-normal-navigation and, for a core null, the
  rejected-vs-ignored split (`join` word + no action → the
  honest error line; any other word → ignored). The
  classification mirrors the core parse's own preamble so the
  two can never disagree about what counts as a bridge URL.
- The view's allowed-hosts navigation check is now a view-local
  `isAllowedHost` (the navigation rule, not the core gate).

Core-call spellings used (TODO(first-Xcode-build) — unproven
until the first Xcode build; conventions per SessionBridge:
object → `.shared`, nested class → concatenated name,
UPPER_SNAKE const → lowerCamelCase):
`JoinFlow.shared.joinURL / .termsOfServiceURL /
.termsAndConditionsURL / .privacyPolicyURL / .forgotPasswordURL /
.joinFloaterWidth / .joinFloaterHeight / .joinFloaterOverlayOpacity /
.isAccountCreationAvailable(grid:) / .isForgotPasswordAvailable(grid:) /
.parse(url:)`; `JoinFlowJoinActionJoin` + `.prefill()`;
`LoginClient.shared.isSecondLifeLoginServer(loginUrl:)`. If the
built framework names any of these differently, the fix is in
`AccountCreation.swift` only.

## What landed (cycle 20)

| Piece | File |
|---|---|
| Bridge parser (5 actions, split-then-decode, no-log) + system-grid gate + URL constants + document sheets | `Linkpoint/AccountCreation.swift` |
| JOIN sheet (WKWebView + navigation delegate) + ToS / T&C / Privacy sheets | `Linkpoint/AccountCreationView.swift` |
| LINKS row on the login screen (gated) + credential prefill | `Linkpoint/LoginView.swift` |
| Project entries (2 files, fresh ids `...60091`–`...60094`) | `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` |

## Behaviour (translated, never copied)

- **LINKS row.** `CREATE ACCOUNT` + `FORGOT PASSWORD?` sit below
  the password field, above the start-location menu. Visible ONLY
  when the selected grid passes the core JoinFlow gate
  (`isAccountCreationAvailable` / `isForgotPasswordAvailable` —
  host or subdomain of `lindenlab.com` / `secondlife.com`; Agni,
  Aditi pass; OSgrid, Kitely, custom grids fail). On a failing
  grid the row does not exist — hidden, never greyed. Disabled
  while a login is in flight. Changing the grid recomputes the
  gate at once; the gate never depends on network state. The gate
  is a CORE CALL (cycle 26) — no shell-side copy remains to drift.
  FORGOT PASSWORD? opens externally via `openURL`; it never opens
  in a floater or the WKWebView sheet.
- **JOIN sheet.** A SwiftUI `.sheet` (centred on iPad,
  swipe-dismissable on iPhone) holding a `WKWebView` that loads
  exactly `https://join.secondlife.com/`. Single instance — one Bool
  drives the sheet, so a second tap while it is open does nothing.
  Dismiss: swipe-down, the labelled CLOSE button, the page's `close`
  action, or a successful `join` prefill. The official 0.8 screen
  dimming is the recorded design value; the sheet dims the login
  screen behind it, and the exact opacity is not settable through the
  public sheet API — not faked. The official 1024×768 floater size
  is a desktop reference and is not forced onto a phone screen.
  Load failure shows RETRY (reloads the JoinURL only) + CLOSE, never
  a blank frame. Closing abandons the flow and persists nothing.
- **Navigation rule.** The sheet navigates ONLY within
  `*.secondlife.com` / `*.lindenlab.com`. Any other navigation is
  blocked and shown as the local line "This page tried to leave the
  account-creation flow." The join page must never become a general
  browser.
- **SLapp bridge.** `secondlife:///app/floaterjoin/{ACTION}` URLs are
  intercepted in `decidePolicyFor` BEFORE the frame navigates and
  never load as pages. The parse is the CORE's (`JoinFlow.parse`,
  cycle 26): scheme case-insensitive, empty host, path
  `app/floaterjoin/<action>/...`, action words lowercase exact,
  query/fragment stripped, extra segments ignored. `join` needs a
  non-empty, non-blank username and a non-empty password (D64.3);
  anything else is REJECTED with the honest line "The account page
  sent a reply the viewer couldn't use." and the sheet stays open.
  Unknown actions are ignored (forward-safe). Normal web navigation
  is never intercepted. The credential prefill comes from the
  core's `Join.prefill()` (remember-name + remember-password true,
  password redacted in `toString`).
- **Document sheets.** `tos` / `tc` / `privacy` open separate sheets
  over the join sheet — TERMS OF SERVICE
  (`https://lindenlab.com/tos`), TERMS AND CONDITIONS
  (`https://lindenlab.com/legal/second-life-terms-and-conditions`),
  PRIVACY POLICY (`https://lindenlab.com/privacy`). Same web shape,
  no bridge interception inside a sheet, read-only, CLOSE to dismiss;
  the join page is not reloaded when a sheet closes.
- **Credential prefill.** On a valid `join/<username>/<password>` the
  decoded username fills the name field verbatim (no `parseName`
  normalisation — the normal login path validates it), the decoded
  password fills the password field and lives ONLY there, the
  Remember toggle turns on and the name is saved to the existing
  per-name store (the remember-name half; iOS keeps a single
  remembered-name slot, so the prefill overwrites that slot — the
  multi-profile "save only if absent" shape does not exist here).
  Remember-password has no M2 effect (K-U64-4): there is no password
  store to set it on. The sheet closes; focus lands on Log in. The
  user then logs in normally — the prefill changes nothing about the
  login call. After a first login (`LoginResult.firstLogin == true`)
  the U-56 onboarding mode engages per its own rules; this flow
  builds no onboarding UI.
- **No-log rule.** The join handoff carries the plaintext password in
  the URL. It passes straight to the login form's SecureField and
  nowhere else: never to `os_log`, never to telemetry, never into an
  error string. No page URL, title, console message, or navigation
  event is logged from the sheet. The rejection line never includes
  the URL or any segment of it.

## Deliberately NOT built

- **Registration API client** (`check_name` / `create_user` /
  `get_last_names`): NOT the viewer path, never built.
- **Account creation on OpenSim / custom grids:** out-of-viewer by
  design (grid admin). The LINKS row does not exist there.
- **`lp_grid_create_account`:** the offline-grid local-account
  feature (K-U64-2) — a different feature, not reused.
- **Version wiring:** the hardcoded "2.0.0" in `LoginView` is U-40's
  chunk, not this one — untouched.
- **No live join leg:** no agent attempts a live join against
  `join.secondlife.com`. Creating a Linden account is a real-world
  action with a real identity attached — Joe-gated.

## Verification

- `hidden_files/test-vectors/cycle26-ios-u64-vectors.py` — the
  delegated semantics: a faithful transliteration of core
  `JoinFlow.parse` + the core gate, run against all 15
  `JoinFlowTest` cases, the Swift-side classification, the
  cycle-20 T1–T20 vectors re-run with corrected expectations
  (C1–C5), and static checks that the core calls are present and
  the transliteration is gone. **162/162 checks pass.**
- All Swift files balanced by the proper scanner (strings with
  interpolation + comments handled) —
  `hidden_files/test-vectors/cycle26-ios-check.py` (38 files, 0
  errors).
- pbxproj referentially validated (cycle-16 discipline): 93 ids,
  all unique, 0 dangling, 38 Sources entries matching the 38
  Swift files on disk. No new files this cycle — pbxproj
  untouched.
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.

## NOT verified (needs real Apple tooling)

- No Xcode compile here — the core-call export spellings
  (`JoinFlow.shared.*`, `JoinFlowJoinActionJoin`, `.prefill()`,
  `LoginClient.shared.isSecondLifeLoginServer`) plus the
  `WKWebView` / `WKNavigationDelegate` / sheet spellings are
  TODO(first-Xcode-build) pins. XCFramework not built; no
  Simulator/device login run, no live join leg (Joe-gated).

## Open items carried forward

- G-U64-2 — ToS age floor unverified; landing chunk checks the live
  ToS page (not this cycle's job — no live fetch of the ToS page
  was attempted).
- G-U64-3 — unverified-account login error unpinned in the core's
  own terms (D64.6: unknown reasons surface the grid's message
  verbatim; no reason invented); the shell shows whatever the
  grid returns.
- G-U64-4 — Firestorm 7.2.5 re-check owed (no in-viewer join floater
  per the survey; re-check at landing).
- G-U64-1 — CLOSED (cycle 26: forgot-password URL pinned, button
  built, external openURL).
- G-U64-5 — CLOSED (cycle 26: scheme case is the core's now).
- G-U64-6 — CLOSED (cycle 26: split-then-decode is the core's rule).
- G-U64-12 — CLOSED (cycle 26: no shell-side gate remains).
- The 0.8 dimming value is recorded, not enforced — the public sheet
  API exposes no opacity control.
