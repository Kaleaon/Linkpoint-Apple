# Session 1426 (iOS) — G-696-1 wearable guard host + CI format fixes

CI verdicts read this session (Linkpoint-Apple):

- `78a08dac`: Swift Lint & Format success, Lint success,
  Appetize failure (iphoneos type-check timeout at
  `WorldViewportHostView.swift:531`, simulator localization/SwiftUI
  lint step, visionOS XCFramework step, macOS SwiftPM tests step).
- `fa3a7a56` (c695) and `8c84f3b1` (s1425): Lint success,
  Swift Lint & Format failure at the SwiftFormat step,
  Appetize cancelled.
- `ef16368e` (c696): Lint failure and Swift Lint & Format
  failure; Appetize queued at read time.

Job logs named the sole layers, and this landing fixes them:

- SwiftFormat: `AccessibleStatusAnnouncer695Tests.swift`
  conditional-import indent (lines 4/6) and blank line at start
  of the test-class scope (line 11);
  `WearableSaveSwitchGuardPolicyTests.swift` sortImports
  (lines 1/2) — now the repo conditional-import convention
  (`LinkpointCore` / `Linkpoint`, indented).
- Lint reachability: 75 unreachable files over the 74 ceiling,
  sole unallowlisted file `WearableSaveSwitchGuardPolicy.swift`
  (c696 policy had no call site). Fixed by wiring the host,
  not by allowlisting.

G-696-1 host wiring in `ShapeStudioSheet` (the iOS wearable
editor; shape slot 0):

- `@State saveSwitchGuard` owns the c696
  `WearableSaveSwitchGuard`; appearance-sync state mirrors into
  it via `onChange(of: syncState)` (`setSyncActive`), so sync
  holds the switch lock without cancelling a save.
- Category chips (the layer analogue in this editor) and
  sliders disable while `!canSwitchLayer`; reset disables while
  saving; Save disables via `canSaveInPlace` while saving and
  Save-As disables while saving. A second save tap coalesces:
  `beginSave` returns nil and the tap is dropped.
- Save / Save-As snapshot slot, display name, and visual params
  at tap time; the request is built from the snapshot params,
  and on success `savedBaseline` becomes the snapshot params —
  never whatever the editor shows at completion time. Stale
  generations finish as nil and change nothing.

Verification: `swift_balance` `([], 0)` on all three edited
Swift files via `vectors.py` import; exact-anchor replacements
asserted against fresh remote content; no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox); SwiftFormat,
Lint reachability, and Appetize verdicts owed on this commit.

Nothing to mirror: iOS shell host wiring of the c696 policy
(Android PR #1498 behaviour already landed there) plus
Apple-internal CI conformance.
