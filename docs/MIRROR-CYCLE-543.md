# Mirror cycle 543 — iOS leg (PR #363 passwordless local-simulator auto-start)

Origin: Android PR #363 "Enable passwordless local simulator
auto-start" (merge bbf7a101, head 0abf714d, base bfc2a50d,
4f +148/-10: ViewerHost.kt, LoginScreen.kt,
strings_shell.xml, LoginMfaFlowTest.kt), read exactly via
gh.py. Android delta: password optional whenever Grid.LOCAL
is selected in every LocalGridStatus (Stopped/Starting/
Hosting/Failed), replacing the Hosting-only gate for the
submit blocker and disconnect reconnect; label "Password
(optional)"; ViewerHost.login resolves live login URL +
activeSecret after ensureLocalGridReady returns Hosting
(resolveLocalLoginTarget, entered password fallback on null
secret for LAN invite codes); retainedSecret empty and no
save/clear of saved password for local logins; external
grids unchanged.

Apple head before this leg: 84c67298 = cycle-542 iOS test
fix (try at rethrows sites, parent 1792e9c7; Appetize
49147537933 full success per Apple loop — G-542-2 closed).
Identified, not reverted; this leg lands on top.

Credited prior iOS coverage: LocalRegion/LocalRegionStatus/
LocalRegionSettings (cycle 180), LoginFormValidator,
TosAcceptance, SimulatorConnectionGatePolicy (cycle 542).
Code search: passwordOptional / resolveLocalLogin /
"Password (optional)" total 0 — genuine gap.

Landed: `LocalSimulatorAutoStartPolicy` + 9 XCTest + pbxproj
C543 + this doc + xcstrings login.password_optional /
login.password_optional_hint. Semantics: (1) password
optional + ToS exempt only for the built-in local grid,
independent of hosting status; (2) submit/reconnect gating
in LoginFormValidator order; (3) auto-start plan by status
(start-then-resolve / await existing / resolve immediately /
failed retries) with iOS lifecycle translation — scene not
active defers to foreground, since iOS cannot host
backgrounded; (4) post-start resolution: live URL + active
secret, entered invite-code fallback, external grids never
rewritten; (5) credential plan: retain nothing, neither
save nor clear, save toggle disabled for local; (6) label/
hint localization keys, 44pt frame unchanged, VoiceOver
hint. No Android/macOS shell copied.

Origin defects recorded, not copied: key-string-only trust
(a custom grid keyed "local" would inherit passwordless
login — here built-in origin required); resolve silently
returning preset URL + entered password when not Hosting
(here typed notHosting refusal); empty activeSecret
overriding a typed invite code via `?:` (here empty falls
back); whitespace-only password passing external gating
(here blocked); ResolvedLoginTarget toString printing the
secret (here redacted); save-password toggle enabled but
inert for local (here disabled by plan); hosting login URL
unvalidated before sending the entered password (here
loopback/private-LAN http only, octet ranges checked).

Catch-up: G-543-1 live wiring (LoginView label/hint +
validator inputs, SessionBridge auto-start await +
resolveTarget + credential plan, scenePhase mapping,
disconnect-banner reconnect; embedded engine BF-180-2
still gates real hosting); G-543-2 Xcode/Appetize verdict.
Policy only, UNVERIFIED-ON-APPLE. Base candidate post-U-67:
password-optional/resolve contract in commonMain.

Appetize 49151026050 on f73171ed completed/failure at step 8
(SwiftPM), steps 9-16 skipped: sole cause was the two new
login.password_optional / login.password_optional_hint keys
shipping en-only, failing AppLocalizationTests en/fr/ja parity
and LocalizationCatalogPolicyTests fr/ja coverage. Fixed by
adding fr/ja localizations for both keys (catalog parity
re-verified locally: every dotted key has non-empty en/fr/ja).
Policy unchanged; G-543-2 re-verdict owed on the fix head.

Appetize 49151819684 on 927feb8c completed/SUCCESS, steps 1-16
(step 8 SwiftPM 19:15-19:17Z, step 12 zip 19:23-19:27Z,
step 14 LinkpointTests 19:27-19:37Z, steps 15/16 upload) --
cycle-543 iOS slice compile+simulator-test verified,
G-543-2 closed. G-543-1 live wiring + on-device remain.
