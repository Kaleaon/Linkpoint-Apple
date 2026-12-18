# Session 1494 — DeviceTier host launch call-site wiring

Follow-up named by session 1493: the propagation entry point
existed and was tested, but no host called it, so the bounded
stores kept their default caps on every device. Android
`5726655a` propagates from ViewerHost; this session wires the
iOS equivalent. No new Android delta this session (Android
head unchanged at `4fb2c978`, Apple at `a9de813d`).

## Audit

- `applyCurrentDeviceTier` had exactly one caller: its own
  XCTest. Tree/code search confirmed no host call-site.
- Store ownership: `SocialChatStore` privately owns the
  chat-log store (`chatLogStore`, injected or
  `ChatLogStore.appStore()`); `CommerceInventoryStore` owns
  the lookbook store (`outfitLookbookStore`, internal `let`);
  bug reports are `AutoBugReporter.shared`, already touched
  at launch by the diagnostics refresh path.
- The app host is `LinkpointApp`: `bridge.socialChatStore`
  and `bridge.commerceInventoryStore` are the live owners,
  and the root `WindowGroup` content's `onAppear` is where
  the other launch wiring already happens.
- All touched files are in the SwiftPM `LinkpointCore`
  target (only `LinkpointApp.swift` is excluded), so the
  policy referencing the owner types compiles in both the
  package and the Xcode app target.

## Landed (iOS terms)

- `SocialChatStore.applyDeviceTierCaps(_:)` forwards the
  chat caps to its private store through the s1493
  `updateMaxLogBytes` anchor (nil store skipped), plus a
  `chatLogCaps` readback so tests/diagnostics can see the
  caps in force without the store escaping its owner.
- `CommerceInventoryStore.applyDeviceTierCaps(_:)` forwards
  the lookbook caps through `updateLimits`. The lookbook
  store is now injectable via `init` (default unchanged) so
  tests can point enforcement at a temporary root instead of
  the app container.
- `DeviceTierPolicy` gains the owner overload
  `applyCurrentDeviceTier(socialChatStore:
  commerceInventoryStore:bugReporter:inputs:)` — classify,
  then propagate through the owners; nil owners skipped,
  matching the store form from s1493 (kept as-is).
- `LinkpointApp` root `onAppear` calls it first, before the
  navigation/automation wiring, with the bridge's owners
  and `AutoBugReporter.shared`, so caps are in force before
  any session work can grow a store past a constrained
  ceiling.
- `AutoBugReporter`'s stale "propagation still owed"
  comment now points at sessions 1493-1494.

## Deliberate choices

- `onAppear` can fire again when a new scene is created;
  re-applying the same tier is idempotent (each store
  enforces only when a cap lowers below what is on disk),
  so no once-only latch was added — a latch would also
  block a future legitimate reclassification.
- No tier is persisted and no caps are written to defaults,
  preserving s1493/Android's consult-at-apply-time rule.
- Thermal/Low Power still never lower caps (s1493); this
  session only adds the call-site.
- AssetCacheManager registration and the
  MobileMaterialCompiler/filamat cap remain queued; neither
  exists on iOS yet.

## Verification

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
`swift_balance` via `vectors.py` import on all touched Swift
files, a Python replica of the owner-propagation logic
(including nil-owner and re-apply cases), and no trailing
whitespace. XCTest covers the owner path end to end with
real stores on temporary roots. Details in the session
report.
