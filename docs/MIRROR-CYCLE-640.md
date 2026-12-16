# Mirror cycle 640 — iOS leg

Target: newest Android landing `22137145..448af79a` (4 commits:
#853 Friends panel-width completion `53031753` + merge, #856
renderer recovery `fa32f3cc` + style `448af79a`).

- #853: verified-already on iOS — cycle 638 landed the
  `ViewThatFits` Friends/Nearby picker translation (`f2f979a1`);
  the Android completion adds the panel-width threshold/reflow
  plus Robolectric tests, no new iOS contract.
- #856: genuine delta, mirrored here in iOS parameters. Android
  writes a render-attempt marker before a Filament start and, if
  a later launch finds it still set with Filament persisted,
  auto-reverts to Lumiya GLES instead of crash-looping the same
  configuration. iOS has one GPU API (Metal), so the reversion
  tier is Reduced Metal, not a GLES backend:
  - `RenderBackendProbe.encodeRenderAttemptMarker` /
    `interruptedRenderAttemptDetail` /
    `buildInterruptedAttemptFallback` — pure policy, exact key
    matching (the forgiving `byKey` default never turns garbage
    into a recovery); no marker, malformed marker, or an
    already-reduced persisted backend recovers nothing.
  - `RenderingSettingsStore` checks the marker once per process
    at first `bindSession` (later binds must not mistake this
    process's live attempt for an interrupted one), persists the
    reversion to Reduced Metal, surfaces the fallback status,
    and exposes `markRenderAttemptStarted` /
    `clearRenderAttemptMarker` for the viewport start path.
  - Tests mirror Android `RenderAttemptRecoveryTest`'s marker
    cases in `RenderBackendSelectorTests`.

Queued items: G-639-1 (simulator layer) already landed by Apple
session s1342 as `8ac81653` on top of cycle 639's `c3a4597c`, so
this leg builds on `8ac81653`. Appetize successor `49675118993`
(c3a4597c) was still in progress; `49678347189` (8ac81653)
pending at leg start.

Catch-up: wire `markRenderAttemptStarted` /
`clearRenderAttemptMarker` into the actual Filament viewport
start/ready path (`WorldViewportHostView` census); staged
optional-material non-fatal half of #856 against
`StagedMaterialPreloadPolicy`; G-638-1 remainder
(`copyTaskInventoryToFolder` base verb, macOS-target
redeclaration/UNNotificationResponse, SwiftLint layer);
Appetize verdicts. UNVERIFIED-ON-APPLE (no Xcode on this VM;
swift_balance + replica only).
