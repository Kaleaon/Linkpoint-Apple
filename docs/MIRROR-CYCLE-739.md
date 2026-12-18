# Mirror cycle 739 (iOS): host session-context wiring

Apple 66234efd..08dff965 is iOS-origin (s1495 contributor
registration, s1496 filamat cache, s1497 native fingerprint,
s1498 persisted breadcrumbs) — nothing to re-mirror. Android
30f6f459..7d639daf is those same diagnostics contracts
(44541f07/d9ea7928, already landed s1497/s1498) plus test-only
gesture/GroupChat changes. Linux c645e602..eacc2403 is the
c735 region-handoff contract iOS already has (c735). c735/c736
contracts (region-handoff, UI-sound atomicity, @recvim=n,
breadcrumbs) are all present on iOS.

Chunk: the s1498 catch-up — host `contextProvider` /
`noteCurrentScreen` wiring, in iOS parameters (single-window
touch shell, scene lifecycle):

- `AutoBugReporter.attachContextProviderIfNeeded`: first
  attach wins; a repeated root `onAppear` (new scene) neither
  replaces the provider nor re-persists through a swapped
  closure capturing torn-down stores.
- `AutoBugReporter.hostSnapshot(...)`: trims store values and
  maps blank/nil to the "—" absent marker, so the signed-out
  login screen never persists empty strings as real
  grid/avatar/region values. Redaction stays in `sanitized()`.
- Root `onAppear` attaches the provider with weak captures of
  lifecycle/teleport/rendering stores (the singleton reporter
  must not retain a scene's stores): grid key, signed-in
  display name, minimap region, connected/not-connected (no
  associated-value state dump), layout-pack key.
- `ContentView` notes login/reconnecting/shell on appear and
  on lifecycle state change; `SessionShellHost` notes
  `tab:<tab>` on appear and tab change. `noteCurrentScreen`
  dedupes, so repeats record nothing.

Catch-up remains: RegionHandoff host wiring, UI-sound host
wiring, material-compiler writer, l10n audit, G-708-1 /
G-702-1 / G-693-1 / G-701-1, on-device. UNVERIFIED-ON-APPLE
(no Xcode; balance + replica only).
