# Gamepad Controller Mapping Visualizer — iOS

Mirror cycle 123 (Dec 4, 2026). The iOS shell-side piece of the
gamepad controller mapping visualizer, mirroring Linkpoint-Android
`738b1860` ("feat: add gamepad controller mapping visualizer",
committed 2026-12-03T22:28:16Z = 16:28:16 CST, parent `c3c5a6e0`,
tree `8755f001`; CI #55 + Publish #76 both success, v2.0.0.76 LIVE).

## Trunk source (read at ref `738b1860`, blob-SHA-verified)

| Trunk file | Status | Lines | Blob SHA | Bytes |
|---|---|---|---|---|
| `app/src/main/kotlin/app/linkpoint/viewer/input/WorldInput.kt` | modified | +320/−40 | `48fe258806ea5ddaa685f9d2968556f2ed9fd1b4` | 44,403 |
| `app/src/main/kotlin/app/linkpoint/viewer/ui/ControllerMappingDiagram.kt` | added | +1063 | `b022846485adc1751f47b82478683ee0de3b9bba` | 45,843 |
| `app/src/main/kotlin/app/linkpoint/viewer/ui/ControlsSettingsScreen.kt` | modified | +246/−149 | `12ebb97027d45bf82f1a49ae735c015e3e553030` | 35,599 |
| `app/src/main/kotlin/app/linkpoint/viewer/ui/MoreScreens.kt` | modified | +32/−4 | `87cbdc50546aabd71ea5d99987a36135f0a0d3c3` | 31,969 |
| `app/src/test/kotlin/app/linkpoint/viewer/input/GamepadVisualMappingTest.kt` | added | +120 | `a6b0b5eb74e79f4a7a6ede626fbc4497cce33afb` | 6,376 |

The local Android tree (`~/workspace/linkpoint-android`) is STALE —
it predates `738b1860` — so nothing was read from it. The five files
above were fetched via the PAT API Contents endpoint at ref
`738b1860` and each blob SHA was verified by recomputing the git blob
hash of the fetched content (copies in the Apple goal's
`hidden_files/c123-ref-android/`).

## What the trunk landed

- `InputConfig.DEFAULT` gamepad bindings, `SL_STANDARD` preset:
  A=JUMP_FLY_UP, B=CROUCH_FLY_DOWN, X=INTERACT_RETICLE,
  Y=TOGGLE_FLY; R1=TOGGLE_MOUSELOOK, L2=ZOOM_OUT, R2=ZOOM_IN,
  THUMBR=RESET_CAMERA; D-pad UP/DOWN/LEFT/RIGHT = MOVE_FORWARD /
  MOVE_BACKWARD, TURN_LEFT / TURN_RIGHT. Full SL_STANDARD also binds
  L1=TOGGLE_VOICE_MUTE, L3=TOGGLE_RUN, Start=OPEN_QUICK_MENU,
  Select=TOGGLE_HUD (renamed from TOGGLE_ZEN_HUD in O7-a slice 1,
  pc be19cf5b — the old name stays a parse alias).
- `SL_CAMERA_ORBIT` (flycam) preset: same face/shoulder bindings,
  L1=SIT_OR_STAND, D-pad = ORBIT_UP/DOWN/LEFT/RIGHT,
  `leftStickMode` = SL_TURN (vs SL_STRAFE for SL_STANDARD).
- Rebind via `withGamepadButtonMapped` (reassign clears the previous
  owner; null unbinds); a custom config matches no built-in preset
  (`matchingGamepadPreset`). Preset + left-stick mode round-trip
  through serialization (`v=2`, `pad=`, `leftStickMode=`, `g.<ACTION>=`
  lines).
- UI: `ControllerMappingDiagram.kt` — Canvas-drawn gamepad diagram
  with clickable buttons, preset chips, rebind dialog, restore —
  wired into `ControlsSettingsScreen` + `MoreScreens` (the More
  screen's "Controller: … · \<preset\> Gamepad" summary line).

## iOS files

| iOS file | Change |
|---|---|
| `Linkpoint/WorldInput.swift` | Gamepad model: `GamepadLeftStickMode`, `GamepadZone`, `GamepadButtonSpec`, `GamepadButtonCatalog` (16), `GamepadPreset` (SL_STANDARD / SL_CAMERA_ORBIT), `GamepadLiveState`; `WorldInputConfig.leftStickMode` + `boundButton(for:)` / `actionForGamepadButton(_:)` / `matchingGamepadPreset()` / `withGamepadButtonMapped(_:_:)` / `withGamepadPreset(_:)` / `shortActionLabel` / `leftStickSummary` / `rightStickSummary()`; `leftStickMode=` serialize/parse; defaults corrected to SL_STANDARD; controller `gamepadLive` + `visualMapperActive` + live-button/stick telemetry |
| `Linkpoint/GamepadMappingView.swift` | NEW — `GamepadMappingDiagramView`: preset picker, tappable SwiftUI gamepad diagram (shoulders / D-pad / View-Menu / face diamond / twin sticks), rebind action-picker sheet, Restore SL Standard + Clear Pad, left-stick mode rows, live-press status line |
| `Linkpoint/WorldInputSettings.swift` | "Controller mapping" section in the Controls pane: NavigationLink to the diagram with the preset + Jump/Fly summary (the trunk MoreScreens line, in the Controls pane) |
| `LinkpointTests/GamepadVisualMappingTests.swift` | NEW — XCTest mirror of the five trunk tests (V123-1..V123-5) |
| `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` | New file refs `…6024B` (GamepadMappingView.swift) + `…6024D` (GamepadVisualMappingTests.swift), build files `…6024C` + `…6024E`, group + Sources entries |
| `README.md` | Cycle 123 mirror-status entry |

## Decisions

- **D-GP-IOS-1** Rebind is tap-a-button → action picker sheet (the
  trunk's `AssignGamepadButtonDialog` shape): every bindable action
  grouped by category, plus Unbound, plus Cancel. Choosing applies
  `withGamepadButtonMapped` (reassign clears the previous owner;
  Unbound clears the button). Live physical capture (press a pad
  button to bind it) waits on the GCController adapter — the sheet
  says so instead of pretending to listen.
- **D-GP-IOS-2** Presets are a segmented Picker (SL Standard /
  SL Camera & Flycam); when the config matches neither, the pane
  shows "Custom mapping" and no segment is selected — the trunk's
  `activePreset == nil` state, verbatim.
- **D-GP-IOS-3** Left-stick mode is two radio rows (the trunk's
  `ThemedRadioRow` shape). Picking a mode alone does NOT apply a
  preset — the trunk keeps mode and bindings independent except
  through `withGamepadPreset`.
- **D-GP-IOS-4** "Clear Pad" unbinds all 16 buttons (the trunk's
  `onClearAllGamepad`); "Restore SL Standard" applies the preset
  (with a confirm alert — the destructive-action iOS convention).
  Both are explicit buttons, never a swipe or hidden gesture.
- **D-GP-IOS-5** The diagram sets `controller.visualMapperActive`
  while mounted so physical presses highlight the diagram without
  driving the world (the trunk's `visualMapperActive` gate); it
  clears it on disappear, which resets the live state.
- **D-GP-IOS-6** Persistence rides the existing per-account file
  store (`WorldInputSettingsStore`, D-WC-IOS-2): the diagram edits
  the same `WorldInputConfig` the Controls pane owns. No second
  store and no UserDefaults mirror of the same table — the brief's
  "UserDefaults" line assumed the Animesh-preference pattern, but
  this config already owns its file store, and a second store would
  split one config across two sources of truth. Per-account
  persistence is preserved (same account directory, same file).

## Findings (trunk vs iOS)

- **F123.1 — Defaults corrected to SL_STANDARD.** The pre-123 iOS
  `defaultGamepadButtons` were a partial table: no D-pad movement,
  no LT/RT zoom, and Sit/Stand on D-pad Down (which SL_STANDARD
  leaves unbound). The defaults are now the trunk's 16 SL_STANDARD
  bindings verbatim. Existing stored configs parse from these
  defaults for missing lines, so a partial stored file now resolves
  to SL_STANDARD where it previously resolved to the partial table.
- **F123.2 — Serialize stays `v=1`.** The trunk bumped to `v=2`
  for the gamepad + left-stick lines; the iOS format is shell-owned
  and its parse is fail-safe (unknown lines dropped, missing values
  fall back to defaults), so the `leftStickMode=` line is additive
  under `v=1` and older builds ignore it. No version bump was
  needed to carry the new line.
- **F123.3 — Catalog is 16, not 17.** `WorldGamepadButton` has 17
  cases; `dpadCenter` has no trunk counterpart and is not on the
  diagram. The catalog count (16) matches the trunk exactly.
- **F123.4 — No Android KeyEvent codes anywhere.** The buttons are
  `WorldGamepadButton` values; the GCController element mapping is
  the adapter's pin (O-U74-IOS-3). The diagram never maps a trunk
  integer code.
- **F123.5 — MoreScreens summary lives in the Controls pane.**
  iOS has no More screen; the "Controller: … · \<preset\> Gamepad"
  summary (preset + Jump/Fly pads) is the subtitle of the
  NavigationLink in the Controls pane.
- **F123.6 — No live leg claimed.** No live ViewerSession exists in
  the shell yet for this UI to drive; the diagram persists settings
  only, exactly like the rest of the Controls pane.

## Test vectors (mirroring `GamepadVisualMappingTest.kt`)

Run in `LinkpointTests/GamepadVisualMappingTests.swift` (XCTest —
unrun here, no Xcode on this VM) and in `vectors.py` R39 (Python
mirror of the same assertions, run here).

- **V123-1** `standardSecondLifeGamepadDefaultsMatchJumpCameraAndMovementControls`:
  `WorldInputConfig.default` matches `.slStandard`; A=jumpFlyUp,
  B=crouchFlyDown, X=interactReticle, Y=toggleFly; R1=toggleMouselook,
  L2=zoomOut, R2=zoomIn, R3=resetCamera; D-pad = moveForward /
  moveBackward / turnLeft / turnRight.
- **V123-2** `visualButtonRebindReassignsAndUnbindsCleanly`:
  A→jumpFlyUp, Y→toggleFly initially; rebind Y to jumpFlyUp →
  Y→jumpFlyUp, toggleFly unbound, preset match nil; unbind Y →
  no action on Y, jumpFlyUp unbound.
- **V123-3** `gamepadPresetsAndLeftStickModeRoundTripThroughSerialization`:
  `withGamepadPreset(.slCameraOrbit)` matches `.slCameraOrbit`,
  `leftStickMode` = `.slTurn`, D-pad Left/Right = orbitLeft/Right;
  `parse(serialize())` keeps `.slTurn`, matches `.slCameraOrbit`,
  D-pad Up = orbitUp, L1 = sitOrStand.
- **V123-4** `catalogCoversAllSixteenPhysicalControlsWithLabels`:
  16 catalog buttons, all distinct; every spec has a non-empty
  glyph, full name, and SL hint and resolves by button; every
  `WorldAction` has a non-empty short label; `shortActionLabel(nil)`
  = "Unbound".
- **V123-5** `visualMapperTelemetryTracksGamepadPressesInSettingsWithoutWorldActive`:
  `worldActive = false`, `visualMapperActive = true` → pressing A
  returns false (not consumed), A in `gamepadLive.pressedButtons`,
  `lastButton` = A; releasing A removes it; setting
  `visualMapperActive = false` empties the live state and clears
  `lastButton`.
- **V123-6** Source rules (vectors.py): `GamepadMappingView.swift`
  contains no `Color(0x` hardcoded hex and uses Buttons + Picker
  only (no raw Switch / Slider / Checkbox); the diagram file and
  the model file both balance-scan clean.
- **V123-7** Round-trip guard (existing cycle-78 test, re-pinned):
  `parse(default.serialize()) == default` still holds with the new
  `leftStickMode=` line; `dispatchGamepadButton(.buttonY)` still
  fires `.toggleFly` with the world active.

## Verification

- Swift balance scanner over all touched Swift files: clean (part
  of the `vectors.py` R39 tree-mode run — 212 passed / 0 failed /
  0 pending targeted: R3 + R4 + R5 + R39 pr123 + R39 tree).
  The full-suite run was killed mid-way by a service restart on the
  VM (no failure — the process was SIGTERM'd at ~6.5 min with no
  output); the R1–R38 baselines stand from the cycle-122 leg's
  1984/0/2 --landed run, and the R3/R4 pins this cycle touches
  (line counts, pbxproj ids, git status) all pass in the targeted
  run.
- pbxproj referentially validated (R4): all refs resolve, live max
  `…6024E`, claimed ids `…6024B`–`…6024E` present.
- OpenSim leg: grid answering HTTP 404 (R5; the service was down
  once during the cycle and was recovered with `ensure-running.sh`).
- Landed: code commit `43e77f21` on Kaleaon/Linkpoint-Apple main
  (parent exactly `2e6bd884`, tree `74935aaa` == local tree,
  7 files +1204/−5) — verified by independent `gh_commit.py` +
  `gh_head.py` readback. This doc was filled with the landed shas
  in the follow-up commit.
- No Xcode compile on this VM — Apple proof pending (T123.1).

## Pending

- **T123.1** First Xcode build (module name, export shapes, the
  diagram view + test target compile).
- **T123.2** GCController live binding (O-U74-IOS-3): the adapter
  that feeds `gamepadLive` + drives the world from a real pad, and
  live-capture rebind in the diagram sheet.
- **T123.3** Live leg: no live ViewerSession in the shell yet for
  this UI to drive.
- **T123.4** VoiceOver order of the diagram clusters on device.
