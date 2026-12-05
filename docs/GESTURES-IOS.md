# Gestures — iOS parity spec (mirror cycle 151)

Target: Linkpoint-Android remote main
`b5d51ec95146a749bc021709e31a1bc83cb2188a` (tree `28677c2c`,
parent `0f7a0472`), "fix(ci): restore CI #65 — Gestures chip
wiring, modifier-first lint, procedural pose factoring" (7
files, +120/−31). No base work — every item below is
shell-side; no WORK-QUEUE claim, base-seed untouched (U-67 in
flight, Session 2 flag stands).

## 1. Gestures tool wiring — LANDED this cycle

Android's fix: the Gestures sheet (`WorldGesturesSheet.kt`)
and its test existed, but there was no UI entry point — the
fix adds `GESTURES` to `ActiveWorldTool`, a themed Gestures
HUD chip on `WorldScreen.kt`, and a `GESTURES →
WorldGesturesSheet` branch.

iOS translation, in iOS parameters, never a copy:

- **No HUD chip strip exists to add a chip to.** iOS has no
  3D world view yet and no `ActiveWorldTool` equivalent; the
  connected view's tool surface is `ConnectedView`'s button
  list (`LinkpointApp.swift`). The wiring therefore lands as
  a **"Gestures" button** in `primaryFeatureButtons`, beside
  "Text mode" — where gestures currently live, buried in
  `TextModeView`'s Gestures section.
- **The sheet is new; the feature is not.** `GesturesView`
  (`Linkpoint/GesturesSheet.swift`) lists `bridge.gestures()`
  (inventory asset type 21, U-60) with a Play button per
  gesture, calling `bridge.playGesture(itemId:)` — the core's
  v2 `GesturePlayer`. The shell never re-parses gesture
  assets, exactly as the text-mode surface does. The
  no-asset-fetch guard and the play-failure wording are
  carried verbatim from `TextModeView`'s gestures section so
  the two surfaces never disagree about why a gesture cannot
  play.
- **iOS parameters honoured:** touch-first rows; single-window
  sheet presentation (`.sheet(isPresented: $showingGestures)`,
  the same pattern as Camera / Text mode / Bug reports); safe
  areas by default (List inside NavigationStack); VoiceOver
  labels on every Play button plus
  `session_gestures_button` on the entry button; the list
  refreshes on every open and on Refresh — never a cached
  stale list; no background execution.

What this does NOT do (recorded, not faked): no world-view
HUD, no gesture trigger / chat-trigger playback, no in-world
gesture picker — those need the 3D world view. No gesture
asset parsing on the shell side, ever.

## 2. Procedural-pose factoring rule — SPEC (no renderer yet)

Android's fix: `AvatarRig.kt` factors `proceduralLocalRotations`
+ `proceduralPelvisOffsetZ` out of `computePose`, and
`AvatarRenderer.kt` feeds the two base rotations at its two
`baseRotations` sites and takes a `stepAnimations` parameter.

iOS has no avatar rig and no `computePose` — `Poser.swift`
holds only the bone table (`PoserBoneTable`, `mPelvis` et al.)
and the legacy-pose picker; `XrCameraRig.swift` notes
procedural poses as a future split. So the factoring lands
here as a **rule the iOS avatar-rig work must follow**, not
as code:

- **R151.1** — When the iOS rig gains a pose computation, the
  procedural half (per-bone local rotations + pelvis Z
  offset) MUST be factored out of the pose function into its
  own named values, so tests can reference the procedural
  contribution without running the whole pose.
- **R151.2** — Renderer call sites MUST take the factored
  procedural values as explicit parameters (the two
  `baseRotations` feed sites on Android), never recompute
  them inline.
- **R151.3** — Animation stepping MUST be a parameter
  (`stepAnimations`-style), so tests can freeze the pose.
- **Base-side dependency:** if the rig lives in linkpoint-base
  (the likely home — the Android rig is app-side, the iOS
  shell has no rig yet), the factoring belongs in base
  commonMain and the iOS shell consumes it; record the claim
  when the rig work starts. Until then this rule is a spec,
  not a landing.

## 3. sanitizeFileToken "_" collapse — LANDED this cycle

Android's fix: `BugReportModels.kt` — `sanitizeFileToken`
collapses runs of `_` to one.

iOS adoption: `MacroScriptStore.sanitize` (the shared
file-name sanitizer; the bug-report surface reaches it via
`DiagnosticsStore.fileURL`, which builds report file names
through it) now collapses `_` runs to one. `a  b` files as
`a_b`, never `a__b`. Pinned by
`testSanitizeCollapsesUnderscoreRuns` in
`LinkpointTests/DiagnosticsAndShellTests.swift`.

Known limit (follow-up, not this cycle): the tree carries
several copy-pasted `sanitize` implementations with the same
rule (`PoserStore`, `CameraPresetStore`,
`AccessibilityRemap`/`AccessibilitySettings`,
`DirectorStore`, `AppearanceStore`). Only the
bug-report/diagnostics surface (`MacroScriptStore`) was
changed — the copies keep their old behaviour until a
dedicated dedupe chunk unifies them. Do not assume a file
name from another store collapses `_` runs.

## 4. Diagnostics full-scene heading — SPEC (no scene surface yet)

Android's fix: `SceneDiagnostics.kt` —
`toFullSceneMarkdown` heads the full-scene dump "All
Objects: 200"; `SceneDiagnosticsTest.kt` aligns the face
probe to "Face 19:".

iOS has no scene-diagnostics surface and no
`toFullSceneMarkdown` — `DiagnosticsSummary.swift` covers
the session summary only (version/grid/region/queue/cache/
log/renderer), and `MeshAssetDiagnostics.swift` analyses
single mesh assets (`analyzeFace` / `analyzeAsset`), not a
live scene. So this lands as a **spec the iOS scene
diagnostics must follow** when it arrives:

- **R151.4** — The full-scene Markdown dump MUST head its
  object list `All Objects: N` where N is the live object
  count — the same heading Android emits, so a report from
  either shell reads identically.
- **R151.5** — Face probes in diagnostics output MUST be
  labelled `Face N:` (0-based face index, matching Android's
  "Face 19:" alignment) — never an unlabelled index or a
  1-based label.
- **R151.6** — Until the scene surface exists, no iOS
  diagnostics output may claim a full-scene object count.

## Verification

- Swift brace/paren balance scanner (the vectors' stack
  machine) over every touched Swift file: no errors.
- `vectors.py` R56i tree-mode: leg files, pbxproj ids
  (`…60269` build / `…6026A` file ref), balance, wiring
  pins, sanitize vectors, spec pins.
- No Xcode compile on this VM — Apple proof pending
  (UNVERIFIED-ON-APPLE; first-build pins T76.1–T76.5).
- No live-socket tests; no OpenSim leg (no world view to
  probe — the Gestures sheet reads the loaded inventory,
  which needs a logged-in session; Joe-gated).
