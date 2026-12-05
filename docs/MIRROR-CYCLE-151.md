# Mirror cycle 151 — Android CI #65 fix (iOS)

Target: Linkpoint-Android remote main
`b5d51ec95146a749bc021709e31a1bc83cb2188a` (tree `28677c2c`,
parent `0f7a0472`), "fix(ci): restore CI #65 — Gestures chip
wiring, modifier-first lint, procedural pose factoring" (7
files, +120/−31). No base work — every item is shell-side;
no WORK-QUEUE claim, base-seed untouched (U-67 in flight,
Session 2 flag stands).

## What landed (iOS shell)

1. **Gestures tool wiring** — a "Gestures" button on
   `ConnectedView`'s primary-feature button list (beside "Text
   mode") opening a new `GesturesView` sheet
   (`Linkpoint/GesturesSheet.swift`): the inventory gesture
   list (`bridge.gestures()`, U-60) with a Play button per
   gesture through the core's v2 `GesturePlayer`
   (`bridge.playGesture(itemId:)`). This is the iOS
   translation of Android's GESTURES HUD chip + sheet branch:
   iOS has no world view and no HUD chip strip, so the button
   list is the tool surface. The sheet itself is new; the
   gesture feature (inventory list + playback) already
   existed in TextModeView — this cycle gives it its own
   entry point, which is exactly what the Android fix did.
   pbxproj ids `…60269` (build) / `…6026A` (file ref).
2. **sanitizeFileToken "_" collapse** —
   `MacroScriptStore.sanitize` now collapses runs of `_` to
   one (`a  b` → `a_b`), matching Android's `BugReportModels`
   change. This is the file-token surface the bug-report
   store uses (`DiagnosticsStore.fileURL`). Pinned by
   `testSanitizeCollapsesUnderscoreRuns`.
3. **Spec** (`docs/GESTURES-IOS.md`) — the procedural-pose
   factoring rule (R151.1–R151.3: procedural rotations +
   pelvis offset factored out of the pose computation;
   renderer feed sites as parameters; stepping as a
   parameter) and the diagnostics full-scene heading rules
   (R151.4–R151.6: "All Objects: N" heading, "Face N:"
   labels). Both are spec-only: iOS has no avatar rig /
   pose computation and no scene-diagnostics surface yet.
   The pose rule records a base-side dependency if the rig
   lands in base.

## What did NOT land (scope guard)

- E-1, the Shout fix, and everything else in the Android
  tree — NOT this cycle. Only the b5d51ec9 substance above.
- The `modifier-first lint` half of the Android commit is a
  Kotlin lint rule with no Swift analogue in this shell —
  nothing to mirror.
- The other copy-pasted `sanitize` implementations
  (`PoserStore`, `CameraPresetStore`, `AccessibilityRemap`,
  `DirectorStore`, `AppearanceStore`) keep their old
  behaviour; only the bug-report surface changed. A dedupe
  chunk unifies them later.
- No world-view HUD, gesture triggers, or in-world gesture
  picker — those need the 3D world view.

## Verification

- Swift brace/paren balance scanner over every touched
  Swift file: no errors.
- `vectors.py` R56i tree-mode 18/0/0 (targeted re-run after two
  fixes to the R56i checks themselves: pbxproj mention count
  4→6 — the fileRef line names the file twice — and the spec
  pin `"Face N:"`→`Face N:` plus the missing
  UNVERIFIED-ON-APPLE tag in the spec doc).
- No Xcode compile on this VM — Apple proof pending.
- No live-socket tests; no OpenSim leg (no world view to
  probe; the Gestures sheet needs a logged-in session).

## Cycle record

- Code commit: local `fb4142f6c1c9b441cae74780c4ce70f8e279ce4d`
  → remote `0fcd0fcdfb51dbc0b2e89b9a9a19f756b083a544`
  (tree `7170041fb2f1dd7eba0efd022d73816d99ce3ee7`, verified
  remote tree == local tree; parent remote `32903ac2`).
- Record commit: local `7b58b4be57faa0aaec4b4cf08c51f3aae815b586`
  → remote `232d05b7e627fe5062d7a21178fde02a0e57a5a5`
  (tree `dc32c69f9131a37aebbc2eeff6185e79c7a52ef3`, verified
  remote tree == local tree; parent remote `0fcd0fcd`).
- Parent: local `fe65b02` (cycle-146 follow-up) / remote
  `32903ac2` (re-read immediately before pushing).
