# U-64 — In-viewer account creation: iOS shell piece

**Mirror cycle 20, 2026-12-01 ~02:25 CST.** Land code in
`Kaleaon/Linkpoint-Apple` only. The iOS translation of the Windows
loop's U-64 shell spec (`u64-account-creation-spec.md`, session 175),
pinned from the official viewer's own source (design §14 U-64,
survey Apple session 336).

## What landed

| Piece | File |
|---|---|
| Bridge parser (5 actions, split-then-decode, no-log) + system-grid gate + URL constants + document sheets | `Linkpoint/AccountCreation.swift` |
| JOIN sheet (WKWebView + navigation delegate) + ToS / T&C / Privacy sheets | `Linkpoint/AccountCreationView.swift` |
| LINKS row on the login screen (gated) + credential prefill | `Linkpoint/LoginView.swift` |
| Project entries (2 files, fresh ids `...60091`–`...60094`) | `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` |

## Behaviour (translated, never copied)

- **LINKS row.** `CREATE ACCOUNT` sits below the password field, above
  the start-location menu. Visible ONLY when the selected grid's login
  URL passes `AccountCreationGate.isSecondLifeLoginServer` — host or
  subdomain of `lindenlab.com` / `secondlife.com` (Agni, Aditi pass;
  OSgrid, Kitely, custom grids fail). On a failing grid the row does
  not exist — hidden, never greyed. Disabled while a login is in
  flight. Changing the grid recomputes the gate at once; the gate
  never depends on network state. The gate is a transliteration of
  base `Login.kt:139–143` + `hostOf` + `isHostOrSubdomain`
  (G-U64-12 drift warning: if the base's rule ever changes, this copy
  must follow in the same session).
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
  never load as pages. Prefix is exactly `secondlife:///app/floaterjoin/`,
  case-sensitive. Split first, then percent-decode each segment
  (`%2F` cannot smuggle an extra segment). `join` needs exactly two
  segments and a non-empty username; anything else is REJECTED with
  the honest line "The account page sent a reply the viewer couldn't
  use." and the sheet stays open. Unknown actions are ignored
  (forward-safe). Normal web navigation is never intercepted.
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

- **FORGOT PASSWORD?** (G-U64-1): its URL is unpinned and this cycle
  does not guess one. The button is spec-only until pinned from the
  official viewer's `LLPanelLogin` forgot-password handler. A button
  with a guessed URL is worse than a missing button.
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

- `hidden_files/test-vectors/cycle20-ios-u64-vectors.py` — Python
  transliteration of the exact Swift logic: gate hosts incl. evil
  hosts (T13), scheme-parse goldens T1–T12/T14–T16, prefill
  discipline (T18 shape), LINKS-row gating (T17 shape). All pass.
- All Swift files balanced by the proper scanner (strings with
  interpolation + comments handled) —
  `hidden_files/test-vectors/cycle20-ios-check.py`.
- pbxproj referentially validated (cycle-16 discipline): all ids
  unique, 0 dangling, all Swift files on disk have refs + Sources
  entries.
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.

## NOT verified (needs real Apple tooling)

- No Xcode compile here — the `WKWebView` /
  `WKNavigationDelegate` / sheet spellings, the coordinator's
  `decidePolicyFor` signature, and the `AccountCreationDocument`
  `.sheet(item:)` binding are TODO(first-Xcode-build) pins.
  XCFramework not built; no Simulator/device login run, no live
  join leg (Joe-gated).

## Open items carried forward

- G-U64-1 — forgot-password URL unpinned; button spec-only.
- G-U64-2 — ToS age floor unverified; landing chunk checks the live
  ToS page (not this cycle's job — no live fetch of the ToS page
  was attempted).
- G-U64-3 — unverified-account login error unpinned; normal failure
  path shows whatever the grid returns.
- G-U64-4 — Firestorm 7.2.5 re-check owed (no in-viewer join floater
  per the survey; re-check at landing).
- G-U64-5 — scheme case behaviour unpinned; this cycle matches
  case-sensitively (one-place flip in `AccountCreationBridge`).
- G-U64-6 — username containing a literal `/` via `%2F`: the
  prefill carries it verbatim and normal login validation rejects
  it — harmless, confirm the official handler behaves the same.
- G-U64-12 — shell-side gate drift (see above).
- The 0.8 dimming value is recorded, not enforced — the public sheet
  API exposes no opacity control.
