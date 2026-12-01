# U-61 camera presets + LEAP-style camera API — iOS shell-side piece

Mirror cycle 9, Nov 30, 2026. Base core side LANDED in
linkpoint-base remote main `fe95aaba` (local `c32d129`, tree
`9e63fb91`); suite 1189 → 1218 (+29: CameraTest 20 +
CameraSessionTest 9); konanc clean; live leg LIVE-LEG-OK vs local
OpenSim. This doc is the iOS parity spec for that core: the Swift
mirror of the preset data + resolve math, the preset picker UI, the
per-account `# linkpoint-camera-presets v1` file, the live-camera
drive wiring, and the LEAP `getCamera` read-out, surfaced read-only.

## Base surface wired against (remote main fe95aaba, read via the GitHub API / raw — the local base-seed clone is STALE at the a117d74 claim and was NOT used for pinning)

All paths under `src/commonMain/kotlin/app/linkpoint/core/`:

| Core symbol | File:line | What the shell mirrors / calls |
|---|---|---|
| `CameraPreset.FRONT` (2.2, 0, 0)/(0, 0, 0) | `scene/Camera.kt:197` | `CameraPresetValue.front` |
| `CameraPreset.REAR` (-3.0, 0, 0.75)/(1.0, 0, 1.0) | `scene/Camera.kt:204` | `CameraPresetValue.rear` |
| `CameraPreset.SIDE` (-1.0, 0.7, 0.5)/(1.5, 0.7, 1.0) | `scene/Camera.kt:211` | `CameraPresetValue.side` |
| `OVER_SHOULDER_LEFT` (-2.0, 0.4, -0.2)/(0.9, 0.7, 0.2), scale 1.5 | `scene/Camera.kt:218` | `CameraPresetValue.overShoulderLeft` |
| `OVER_SHOULDER_CENTRE` (-2.0, 0, -0.2)/(0.9, 0, 0.2), scale 1.5 | `scene/Camera.kt:226` | `CameraPresetValue.overShoulderCentre` |
| `OVER_SHOULDER_RIGHT` (-2.0, -0.4, -0.2)/(0.9, -0.7, 0.2), scale 1.5 | `scene/Camera.kt:234` | `CameraPresetValue.overShoulderRight` |
| `DEFAULT_FOV_RADIANS` 1.047197551 (60°) | `scene/Camera.kt:187` | `CameraPresetValue.defaultFovRadians` |
| `DEFAULT_OFFSET_SCALE` 1.0 | `scene/Camera.kt:189` | `CameraPresetValue.defaultOffsetScale` |
| `DEFAULT_ZOOM_FRACTION` 0.90322577953338623 | `scene/Camera.kt:191` | `CameraPresetValue.defaultZoomFraction` |
| `DEFAULT_ACTIVE_NAME` "Rear View" | `scene/Camera.kt:194` | `CameraPresetValue.defaultActiveName` |
| `CameraPreset.resolve` (focus = avatar + rotated focus offset; camera = focus + rotated camera offset × zoom × scale; lookAt) | `scene/Camera.kt:170` | `CameraPresetValue.resolve` |
| `CameraState.lookAt` (Shepperd's method) | `scene/Camera.kt:105` | `CameraQuat.lookAt` |
| `CameraPresetSettings` (active + customs, override/reset rules) | `scene/Camera.kt:265` | `CameraPresetSettingsValue` |
| `serialize()` / `parse()` (`# linkpoint-camera-presets v1`) | `scene/Camera.kt:295` / `:321` | `CameraPresetSettingsValue.serialize()` / `.parse()` — same bytes |
| `DEFAULT_STATE` (Rear View at origin, facing +X) | `scene/Camera.kt:312` | `CameraPresetSettingsValue.defaultState` |
| `LeapCameraApi.API_NAME` "LLAgent" / `OP_GET_CAMERA` "getCamera" | `scene/LeapCamera.kt:37` / `:40` | `LeapCameraReply.apiName` / `.opGetCamera` |
| `LeapCameraApi.getCameraReply` | `scene/LeapCamera.kt:47` | `LeapCameraReply.getCameraReply` |
| `LeapCameraApi.dispatch` | `scene/LeapCamera.kt:67` | `LeapCameraReply.dispatch` |
| Session verbs: `cameraPresetSettings` / `cameraState` StateFlows, `updateCameraPresetSettings`, `loadCameraPresetSettings`, `cameraPresetSettingsText`, `applyCameraPreset`, `saveCameraPreset`, `deleteCameraPreset`, `resetCameraPresets`, `updateCameraState`, `leapCameraReply`, `dispatchLeapCamera` | `ViewerSession.kt:524-535`, `:2097-2206` | `SessionBridge` camera section |
| `Vec3` / `Quat` (+, -, ×, dot, cross, length, normalized, rotate, aroundZ, IDENTITY) | `scene/Math.kt:5` / `:16` | `CameraVec3` / `CameraQuat` (renamed — never collide with the framework's exported types) |

Core test vectors mirrored (CameraTest, `src/commonTest/.../scene/CameraTest.kt`): T1–T13 below track the core tests 1:1 — the numbers are the core's own, re-verified by a Python transliteration of the Swift logic (see Verification). T14–T16 are session-logic extras in the CameraSessionTest shape (apply/delete/drive).

## iOS parameters

- **Touch-first:** every preset is a large touch row with an Apply button; custom offsets take numeric steppers (the honest equivalent of a 3D drag — there is no Filament camera to drag yet).
- **Single-window:** the picker is a sheet over the connected view, like the `/lua` console and the text-mode view. No multi-window code (contrast macOS, which gets its own shell in `Kaleaon/linkpoint-mac` — never copied here).
- **Safe areas:** a List inside a NavigationStack lays out inside the safe area (notch / Dynamic Island / Home indicator) by default; nothing extends under it.
- **VoiceOver:** every button is a labelled text button; preset rows name the preset and whether it is active.
- **Sandbox:** the preset file lives in Application Support (`linkpoint/camera/<grid>_<name>/camera-presets.txt`), app-private, no file provider, no iCloud sync. Account pieces are sanitized (letters/digits/`-_.` only) so a grid key or avatar name can never escape the account directory.
- **Lifecycle:** the file is read at login while foregrounded and written on every preset edit while foregrounded; nothing here starts background work. The stored file survives logout (per-account preference, NOT cleared on connect/disconnect) — only the live account binding and live camera state are dropped.
- **Live camera drive:** the bridge drives the live camera through `updateCameraState` (`driveCamera(to:)`); the picker drives through `applyCameraPreset`. The core holds the state of record for LEAP + consumers.

## The chunk

- `Linkpoint/CameraPresets.swift` (new, pure Swift, Foundation only): `CameraVec3` / `CameraQuat` (core `Math.kt` mirror, incl. `lookAt` Shepperd port), `CameraModeValue`, `CameraStateValue`, `CameraPresetValue` (the six built-ins + `resolve`), `CameraPresetSettingsValue` (active/customs, `serialize`/`parse` byte-mirror of the core format), `LeapCameraReply` (`getCameraReply`/`dispatch`).
- `Linkpoint/CameraPresetStore.swift` (new): the per-account file in Application Support, sanitized account directory, load/save/exists.
- `Linkpoint/CameraView.swift` (new): the picker sheet — built-ins + customs with Apply, active marker, save-custom form (name + camera/focus steppers, copy-active button, delete-custom for customs only), Reset, LEAP read-out section (read-only, monospace), FoV shown read-only.
- `Linkpoint/SessionBridge.swift`: camera section — `cameraPresetSettings` / `cameraState` / `leapCameraReply` published state, `cameraAccount` binding, load-at-login (file → `loadCameraPresetSettings` before the world view can meet the camera), `applyCameraPresetSettings` / `persistCameraPresetFile` (core's own `cameraPresetSettingsText()` when live), apply/save/delete/reset verbs, `refreshCameraState()` (pull snapshot; live StateFlow collector is the follow-up), `driveCamera(to:)`, and the core-type conversions with TODO(first-Xcode-build) pins.
- `Linkpoint/LinkpointApp.swift`: ConnectedView "Camera" button + sheet.
- pbxproj: 3 new sources, 17 total.

## Test vectors (mirroring CameraTest; verified by transliteration — see Verification)

T1 — built-in values: REAR camera (-3.0, 0, 0.75), focus (1.0, 0, 1.0); FRONT (2.2, 0, 0)/(0, 0, 0); SIDE (-1.0, 0.7, 0.5)/(1.5, 0.7, 1.0); FoV 1.047197551; offsetScale 1.0; zoomFraction 0.90322577953338623. (Core `officialRearPresetValues` / `officialFrontPresetValues` / `officialSidePresetValues`, CameraTest.kt:28/…).

T2 — Penny Patton values: all three OTS presets scale 1.5; Left camera (-2.0, 0.4, -0.2) focus (0.9, 0.7, 0.2); Centre (-2.0, 0, -0.2)/(0.9, 0, 0.2); Right (-2.0, -0.4, -0.2)/(0.9, -0.7, 0.2); FoV/zoom are the official defaults. (Core `pennyPattonOverTheShoulderValues`.)

T3 — Rear resolves behind the avatar: avatar (128, 128, 30) facing +X → focus (129, 128, 31); position (129 − 3z, 128, 31 + 0.75z) with z = 0.90322577953338623; mode ThirdPerson; FoV default. (Core `rearViewResolvesBehindTheAvatar`, CameraTest.kt:67.)

T4 — Front resolves in front: focus (128, 128, 30); position (128 + 2.2z, 128, 30). (Core `frontViewResolvesInFrontOfTheAvatar`.)

T5 — Resolve rotates with the avatar: 180° about Z → focus (127, 128, 31); position (127 + 3z, 128, 31 + 0.75z). (Core `resolveRotatesWithTheAvatar`.)

T6 — offsetScale scales the camera offset only: OTS Centre at origin → focus (0.9, 0, 0.2); position (0.9 − 2.0s, 0, 0.2 − 0.2s) with s = 0.90322577953338623 × 1.5. (Core `offsetScaleScalesTheCameraOffsetOnly`.)

T7 — lookAt maps +X onto the focus direction: for (128,128,30)→(129,128,31), (0,0,0)→(−2,1,0.5), (10,−5,22)→(10,−4,22): `q.rotate(+X)` equals the normalized focus direction, q is unit length, up stays up (z > 0). Degenerate (eye == target) returns identity. Every built-in resolved at yaw 0.7 looks at its focus. (Core `lookAtMapsForwardOntoFocusDirection` / `lookAtDegenerateReturnsIdentity` / `resolvedStateLooksAtItsFocus`.)

T8 — default settings are Rear View with no customs; activePreset() is REAR. (Core `defaultSettingsAreRearViewWithNoCustoms`.)

T9 — settings round-trip: a custom "My View" (camera (-2.5, 0.3, 0.1), focus (0.8, 0.3, 0.4), fov 1.2, scale 1.25, zoom 0.5) serializes and parses back to an equal settings value, and is the active preset. (Core `settingsRoundTrip`, CameraTest.kt:145.)

T10 — parse is tolerant: unknown active name fails safe to Rear View; a broken custom keeps the preset defaults (camera (-3.0, 0, 0.75), FoV default); unknown keys ignored; a blank-named block is dropped; exactly 1 custom survives. (Core `parseIsTolerant`, CameraTest.kt:158.)

T11 — custom overrides a built-in by name and reset restores it; `withoutCustom` leaves built-ins alone. (Core `customOverridesBuiltInByNameAndResetRestoresIt` / `withoutCustomLeavesBuiltInsAlone`.)

T12 — LEAP reply shape: state (1,2,3)/(0,0,0,1)/(4,5,6)/1.047197551 → keys exactly {position, rotation, fov, focus_position}; position [1.0, 2.0, 3.0]; rotation [0.0, 0.0, 0.0, 1.0]; fov 1.047197551 (Double); focus [4.0, 5.0, 6.0]. Dispatch answers only ("LLAgent", "getCamera"). (Core `leapGetCameraReplyShape` / `leapDispatchAnswersOnlyLLAgentGetCamera`.)

T13 — default state is Rear View at the origin: focus (1, 0, 1); position (1 − 3z, 0, 1 + 0.75z); mode ThirdPerson. (Core `defaultStateIsRearViewAtTheOrigin`.)

T14 — session apply logic (CameraSessionTest shape): Rear applies at the region position (128/128/30); an unknown name fails safe to Rear View; save → apply → delete of a custom falls back to Rear View.

T15 — file round-trip: the serialized text starts with the `# linkpoint-camera-presets v1` header and parses back to the same custom; parsing empty text gives Rear View with no customs.

T16 — live-camera drive: a mouselook state driven through `updateCameraState` replaces the preset state, and the LEAP reply reads it back (position/focus from the driven state).

## Camera floater (mirror cycle 11) — the shell-side follow-up to cycle 9

The floater extends `CameraView.swift` (same sheet, no new file,
no pbxproj change): the picker gains tap-to-select for editing,
the zoom + FoV sliders as preset editors, the current-pose
readout, the mode row, and the `READ-ONLY · NO TRANSPORT` line on
the LEAP read-out. `SessionBridge.saveAndApplyCameraPreset` is the
floater's save-then-apply verb; `LinkpointApp` still presents the
same "Camera" sheet from the connected view.

### Control map — Windows UI spec translated to iOS (never copied)

Source: the Windows session-160 spec (`u61-camera-presets-ui-spec.md`),
§§1/3/5/6. Each row is the Windows control, then its iOS translation:

| Windows control | iOS translation |
|---|---|
| Child `Window`, non-modal, owned by the session window | SwiftUI sheet over the connected view (iOS is single-window; no child window exists) |
| `ListView` single-select + per-row APPLY | `List` rows: tap selects for editing (loads the draft), per-row Apply applies the saved preset. Selecting never makes a preset active; Apply does |
| SAVE CURRENT → `ContentDialog` name prompt | The save form's `TextField` (name typed in the sheet, not a dialog) |
| Zoom slider + FoV slider (preset editors) | Two SwiftUI `Slider`s bound to the draft (`draftZoomFraction`, `draftFovDegrees`); zoom shown as a plain number (3 decimals), FoV in degrees (1 decimal, stored as radians — no degree-round-trip loss) |
| Esc discards unsaved slider edits (Catznip snap, K10) | **iOS has no Esc.** The draft lives only in the view's `@State` and is never written until Save, so swiping the sheet down discards it implicitly; the in-sheet "Discard edits" button restores the selected preset's saved values without leaving the sheet. Selecting another preset also discards unsaved edits — no silent save, no dirty-check dialog |
| Save-replace confirm (WinUI K9 deviation) | SwiftUI `.alert` when saving over a built-in's name with no custom of that name yet |
| Current-pose readout (`POSITION` / `FOCUS` / `FoV` / `MODE`, `—` before the first arrival) | `bridge.cameraState` rendered read-only; all four rows show `—` while `cameraState` is nil — no fabricated origin pose |
| Mode row (display live, switching contract-only in M2) | Same: the mode row shows the live mode; the switcher is disabled with the honest line (Mouselook/Flycam need the 3D view; Orbit is U-66). ThirdPerson is driven by the preset list |
| LEAP line `READ-ONLY · NO TRANSPORT` | Same line, in the LEAP read-out section |

### Slider ranges — OPEN (O-U61-UI-3)

`CameraFloaterSliderRanges` is the single named constant holding
both ranges (zoom `0.0...2.0`, FoV `10.0...120.0°`). The bounds are
a PROVISIONAL bracket only, chosen to hold every pinned value with
margin (zoom 0.90322577953338623, FoV 60°) — they are NOT a grounded
value and must be re-pinned from Catznip R13 or
`llfloatercamerapresets.cpp` at the follow-up. The preset's saved
values are the truth, never the bracket: a saved value outside the
bracket is clamped into the DRAFT on load and the status line says
so; the file is never rewritten by a load.

### Floater test vectors F1–F8 (verified by transliteration — see Verification)

F1 — draft load: selecting Rear View loads draft zoom
0.90322577953338623, FoV 60.0°.

F2 — slider-edit round-trip (Windows T7 shape): edit Side View to
zoom 0.5, FoV 45°; save → serialize → parse back equal (FoV stored
as π/4 rad); Rear View's FoV/zoom untouched — FoV is per preset.

F3 — cancel restores saved values: move both sliders, Discard →
draft back to the saved values; the serialized file is
byte-identical (nothing written).

F4 — delete-custom: deleting the active custom falls the active
name back to "Rear View" (the bridge rule).

F5 — reset: Rear View active, zero customs.

F6 — corrupt-file fail-safe: a blank-named block is dropped, a bad
`fov=` fails safe to the preset default, a good `zoom_fraction=`
survives, unknown keys ignored; an unknown `active=` fails safe to
"Rear View" via `activePreset()`.

F7 — LEAP reply display: a driven state renders position / rotation
/ fov / focus, with the FoV label `1.0472 rad (60.0 deg)`.

F8 — out-of-range saved values clamp in the draft only: a custom
with zoom 2.5 / FoV 2.6 rad clamps to 2.0 / 120.0° in the draft with
a note; the file keeps `zoom_fraction=2.5` until a save.

### Verification (cycle 11)

- All 17 Swift files brace/paren/bracket-balanced by the proper
  scanner (strings with interpolation + comments handled; scanner
  at `hidden_files/test-vectors/cycle11-ios-check.py`, copied from
  cycle 9 — no new files, so the pbxproj is unchanged: 48 ids, 0
  dangling, all 17 Swift files on disk have Sources entries).
- Floater vectors F1–F8 verified numerically by a Python
  transliteration of the exact Swift draft/clamp/save logic
  (`hidden_files/test-vectors/cycle11-ios-floater-vectors.py`,
  11 checks); cycle-9 vectors T1–T16 re-run this cycle, 16/16.
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — the shell code has never
  compiled, and the core's own live leg (LIVE-LEG-OK) covers the
  verbs.

NOT verified (needs real Apple tooling): no Xcode compile here —
the floater adds no new framework pins (`saveAndApplyCameraPreset`
reuses the cycle-9 `saveCameraPreset` / `applyCameraPreset`
conversions), but the `Slider` + `.alert` + `CaseIterable` shapes
are TODO(first-Xcode-build) pins in code; XCFramework not built;
no Simulator/device login run.

## Verification

- All 17 Swift files brace/paren/bracket-balanced by a proper scanner (strings with interpolation + comments handled; scanner + vectors at `hidden_files/test-vectors/cycle9-check.py` / `cycle9-camera-vectors.py`).
- Test vectors T1–T16 verified numerically by a Python transliteration of the Swift logic (float32 where the core uses Float).
- pbxproj referentially validated (all ids resolve, 0 dangling, 17 Sources entries, 17 Swift files on disk have refs + build files).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 = grid listening); no live login leg — the shell code has never compiled, and the core's own live leg (LIVE-LEG-OK: presets resolved at the live region position, LEAP `getCamera` read-back, custom save/apply/delete/reset) covers the verbs.

NOT verified (needs real Apple tooling): no Xcode compile here — framework module name + `CameraPreset` / `CameraPresetSettings` / `CameraState` / `Vec3` / `Quat` / `CameraOffset` constructor spellings + `CameraMode` enum cases + `cameraPresetSettings` / `cameraState` StateFlow `.value` reads + Kotlin `List<CameraPreset>` → Swift Array bridging are TODO(first-Xcode-build) pins in code; XCFramework not built; no Simulator/device login run.

## Honest gaps (recorded, not hidden)

- Camera floater + FoV slider LANDED in mirror cycle 11 (see the
  floater section above). FoV is now editable per preset via the
  sliders; the picker still shows it per preset as well.
- No LEAP transport (child process, stdin/stdout LLSD pumps) in core or here — the read-out is the compatibility surface only.
- Kokua's five extra presets (Left/Right/Top/FPS/Nearer) are UNPINNED in core — no values invented here.
- No orbit controller (U-66's job); `CameraModeValue.orbit` is a mode value only.
- No `setCameraParams` / `removeCameraParams` (follow-cam, permission-gated) — not in scope.
- The resolve starts from the avatar root position; the viewer's live camera adds `mThirdPersonHeadOffset` on top of the frame centre, which neither the core nor this mirror models — the shell refines with head height once the renderer knows it.
- No live StateFlow collector — `refreshCameraState()` is a pull snapshot on appear/Refresh, same standing item as the voice gate and text mode.
- The picker resolves presets against the session's tracked avatar position via the core's `applyCameraPreset` (region position, 128/128/30 when not yet known — the same fallback `sendAgentUpdate` uses); the Swift `resolve` is used for offline preview math and the vectors, not for the live drive.
