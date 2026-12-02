# World HUD accessibility + input focus — iOS parity spec (mirror cycle 78)

## Target

Linkpoint-Android remote main `8c719052`
(full `8c719052f149677711630e220100df564eb7bd59`,
2026-12-02T22:05:34Z = 16:05:34 CST; parents `3b4b525a` +
`06b3d3e9`, tree `7fb6c65f9733f61c5c3a12bb5ad592c03d9c6102` —
"fix(a11y,input): add accessible WorldSurfaceView,
single-pointer HUD/world controls, and viewport-scoped key
handling", Merge PR #17). Branch commit
`06b3d3e9032bb99af829a000a48a6d91159e1581`.

All seven merge blobs re-fetched from the committed remote
and SHA-verified by recomputation (see R2 in the vectors):
`WorldInput.kt` `1d19549a7ec5ef554c65e7877b96d4a39728cbba`
(30,508 bytes), `ControlsSettingsScreen.kt`
`94ebc2f4ec3e46bbee3996590eaf4f6ee4d9d186` (30,515),
`WorldScreen.kt` `e1eb176c1928fe1116aa53013aeb97b0eb7dd3f6`
(52,364), `HudRenderer.kt`
`447d8905a3d5ed03d70762fbe972ca5dd087fd9d` (18,266),
`WorldRenderer.kt`
`a1ccf7cdae361120202948fb9d0204e2cb7bcc67` (107,770),
`WorldSurfaceView.kt`
`b5bdfc4dc6c3a5fd70594f0fcc607ffe40c5fa47` (16,653, NEW),
`WorldInputTest.kt`
`60db5de9d324038c4b34941d3a4f50468ff1a05e` (9,823).
Nothing was read at remote head `e71692c4` (Joe's AI Studio
push, 80+ files — see F78.2).

Remote heads at leg start (~17:25 CST Dec 2, 2026):
base `f251ca87` (U-67 still in flight, NOT landed),
Android `e71692c4` (the target `8c719052` is its ancestor
— ahead 5 / behind 0, verified by the gate sessions),
pc `cfbe72b3` at leg start (moved to `45d25747` by the
cycle-78 Windows leg during this leg), Apple `3d2b47a0`
(cycle-77 iOS recovery — LANDED, local HEAD `9f8f2f6`,
tree `6f1f2f22` == remote tree), mac `09dd66e1`
(cycle-78 macOS follow-up — LANDED), linux `e8d25eaf`
at leg start (moved to `8ab0bb47` by the cycle-78 Linux
leg during this leg).

Lock: shared Apple STATE.md session 475 carries a
completion line (~17:17 CST) — the lock did not apply.
This leg RECOVERS the stranded cycle-78 iOS piece: the
cycle-78 iOS leg was interrupted mid-piece (no final
report) leaving one untracked file,
`Linkpoint/WorldInput.swift` (36,133 bytes, mtime 16:42
CST) — assessed first (see F78.9), then finished around
it. Disk: 53 GB free at leg start (BELOW the 55 GB floor;
source-only, no downloads; already reported once — do not
re-report).

## Scope guard (enforced)

PR #17's diff is 7 files (the brief's 4-file list was
incomplete — see F78.1). Mirrored ONLY the
accessibility + input-focus surface, in iOS parameters:

- The accessible world surface (model + `UIView` +
  virtual-node builders), the viewport-scoped key router
  + focus controller + pointer split, and the Controls
  settings pane (+ rebind capture UI) — the four brief
  items, plus the `SessionBridge` wiring that owns them.
- The portable numbers (500 ms / 24 pt tap, 350 ms nudge,
  0.28 rad turn step, 1.4 m zoom step, HUD scale [0.4, 1.9])
  as pinned constants, not as live behaviour — the
  world view that would consume them does not exist yet.

NOT mirrored this cycle (inventoried, with the reason):
- `WorldScreen.kt`'s on-screen controls (D-pad, zoom ±,
  fly Up/Down, HUD scale ±/reset buttons), the 360° scrim,
  and the capture-status live region — world-view UI, no
  world view exists on iOS to host them. They are
  specified as requirements for the world-view chunk
  (O78.1), not landed as code.
- `nudgeHudOffset()` (`WorldRenderer.kt:321`) — dead code
  in PR #17, no caller (spec trap T10). Not mirrored as a
  feature; the drag path + reset button are the pan.
- `WorldInputTest.kt`'s four tests as Swift tests —
  iOS has no Swift test target; the contract is pinned by
  the Python mirrors in the vectors file (R1), in the
  established pattern.
- `strings.xml` additions (iOS strings live in
  `Localizable.xcstrings`); PR #5, PR #7 — later cycles'
  targets, per the pick rule.
- The pre-existing staged pieces (`PhotoTools` / `Poser` /
  `PHOTO-STUDIO-IOS.md` / `MIRROR-CYCLE-53.md`) — NOT
  leg output, left untracked exactly as they were (the
  cycle-53 photo studio lands in order later).

## Android surface table (file:line pins at merge `8c719052`)

| Piece | Android source | What it does |
|---|---|---|
| Accessible view | `WorldSurfaceView.kt:46-140` (NEW, 378 lines) | Focusable `SurfaceView`, contentDescription "3D World Viewport", `ExploreByTouchHelper`-equivalent delegate, `performClick` tap routing, focus callbacks |
| Virtual node | `WorldSurfaceView.kt:22-44` | `VirtualWorldNode`: virtualId, bounds, label, roleDescription, isHudPrim, localId, centre, hitPriority |
| Virtual ids | `WorldSurfaceView.kt:372-376` | HUD `0x10000000 \| (localId & 0x0FFFFFFF)`; scene `0x20000000 \| (localId & 0x0FFFFFFF)` |
| Node cache | `WorldSurfaceView.kt:370` (`NODE_CACHE_TTL_MS = 750`), `193-208` | Rebuild at most ~1.3 Hz; `invalidateVirtualNodes()` clears + fires content-changed |
| Hit priority | `WorldSurfaceView.kt:227-237` | HUD prim first, then hitPriority, then smaller rect |
| Hover | `WorldSurfaceView.kt:214-225` | Hover enter/exit tracks the top-priority node, TalkBack only |
| Focus | `WorldSurfaceView.kt:116-123` | `onFocusChanged` → host-focus clear + `onViewportFocusChanged` |
| Key gates | `WorldInput.kt:491-586` (`handleKeyEvent`) | Capture → worldActive/textInput/overlay → viewportFocused (keyboard only) → enabled |
| `viewportFocused` | `WorldInput.kt:369-382` | Default true; losing it clears held axes |
| `overlayOpen` | `WorldInput.kt:384-395` | Default false; opening it clears held axes |
| Capture exemptions | `WorldInput.kt:503-532`, `667-672` | Esc/Back cancel (listener required), Tab passes, Return/Space activate a focused dialog button |
| Shift+Tab | `WorldInput.kt:555-556` | Always passes through, even when bare Tab is bound |
| Quick menu default | `WorldInput.kt:237` | `OPEN_QUICK_MENU`: Tab → Ctrl+F |
| Gamepad motion gate | `WorldInput.kt:449` | Blocked by `!worldActive`, overlay open, gamepad disabled — NOT by viewport focus |
| Input defaults | `WorldInput.kt:135-141` | Deadzone 0.15, sensitivity 1.0×, turn speed 2.1 rad/s, invert off/off, keyboard/gamepad on |
| Input serialize | `WorldInput.kt:185-200` | key=value: deadzone/sensitivity/turnSpeed/invertY/invertX/kb/pad |
| HUD nodes | `HudRenderer.kt:154-258` (`virtualNodes`) | 8-corner projection, label rule, 36 px min target, row sort |
| HUD activation | `HudRenderer.kt:260-308` (`activateVirtualPrim`) | Ray-pick at centre, fallback face 0 / UV (0.5, 0.5) — never a silent no-op |
| HUD tap | `HudRenderer.kt:131-148` (`onTap`) | Returns Boolean; false when no prim hit |
| Scene selection | `WorldRenderer.kt:805-863` (`selectInteractiveTargets`) | ≤20 nodes, ≤64 m, ≤1 Hz, avatars + scripted/named/hover-text first, fallback fill |
| Scene projection | `WorldRenderer.kt:865-964` (`buildVirtualAccessibilityNodes`) | Camera-basis projection, 48 px min target, centre within ±1.15 NDC |
| Scene activation | `WorldRenderer.kt:966-…` (`handleVirtualNodeClick`) | Ray-pick at centre, fallback synthetic `PickHit` — the sheet always opens |
| HUD geometry | `WorldRenderer.kt:2035-2038`, `315-332` | Scale [0.4, 1.9], pan ±1.5, step 0.15, reset 1/0/0; `adjustHudScale` / `resetHudLayout` |
| Tap rule | `WorldRenderer.kt:1924-1974` (`Touch`) | Down records; drag past 24 px slop orbits/pans; up within 500 ms taps (TalkBack waives duration) |
| Camera near | `WorldRenderer.kt:2042` | `CAMERA_NEAR = 0.1` |
| Focus wiring | `WorldScreen.kt:197-211` | `anyOverlayOpen` → `overlayOpen`; `viewportHoldsFocus = !composeHudFocused && surfaceHasViewFocus` |
| Focus entry | `WorldScreen.kt:509-520` | Surface tap clears Compose focus; window-focus-to-nothing counts as viewport focus |
| Step constants | `WorldScreen.kt` (file end) | `STEP_NUDGE_MS = 350`, `STEP_TURN_RAD = 0.28`, `CAMERA_ZOOM_STEP_METERS = 1.4`, `HUD_SCALE_STEP = 0.15` |
| Live region | `WorldScreen.kt:604` | Capture-status banner `liveRegion = Polite`; 360° scrim (WCAG 2.3.1) |
| Settings toggles | `ControlsSettingsScreen.kt:171-221` | Row-level `toggleable(role = Switch)` + spoken On/Off; inner Switch inert |
| Settings sliders | `ControlsSettingsScreen.kt:250-306` | Label hidden; slider carries name + value |
| Binding rows | `ControlsSettingsScreen.kt` (`BindingRow`) | "Action, Slot: binding" + "Rebind …" action labels |
| Capture dialog | `ControlsSettingsScreen.kt:412-447` | Bind-Esc / Bind-Tab buttons; conflict Overwrite/Cancel only |
| Key-scope tests | `WorldInputTest.kt:89-204` | Focus/overlay passthrough; focus-loss clears axes; capture exemptions; id distinctness |

Cross-check source: the Android leg's parity spec
(`mirror78-android-spec.md`, S1–S18 / V1–V18 / T1–T13)
in the new-version goal's `hidden_files/` — this spec
uses its rule numbers throughout. The macOS sibling spec
(`docs/WORLD-INPUT-A11Y-MACOS.md` in mac-seed) was read
as the translation reference; iOS decisions are numbered
D-WA-IOS-* / D-WF-IOS-* / D-WC-IOS-* and diverge from the
macOS D-* choices where iOS parameters differ (noted per
finding below).

## What landed

### 1. Input model + controller — `Linkpoint/WorldInput.swift` (recovered, was stranded untracked)

Trunk `WorldInput.kt`, in iOS parameters. Recovered
from the interrupted cycle-78 leg, verified against the
merge blob (see F78.9), and landed unchanged — no
content edit was needed:

- `WorldAction` (24 actions, trunk names as raw values)
  + `WorldActionCategory` + `label` + `isHold`.
- `WorldKey` (raw value = the `UIKeyCommand` input string
  where one exists; `uiKeyInput == nil` for PgUp/PgDn/
  Home/Numpad-Enter/DPAD-Center — the HID path) +
  `displayLabel` + `isNavigationKey` +
  `isDialogActivationKey`.
- `WorldGamepadButton` (physical buttons; the
  GCController element mapping is the adapter's pin).
- `WorldKeyChord` (exact-chord matching, traversal-chord
  detection, shell-owned `key:shift:ctrl:alt` wire
  format) + `WorldInputConfig` (trunk defaults verbatim
  — see F78.10 — serialize/parse `v=1`, conflict
  detection, `withKeyBinding` refusing Shift+Tab,
  `shapeAxis` deadzone + quadratic smoothing).
- `WorldInputAxes` + `WorldInputController` (UIKit-free):
  the four gates in trunk order, rebind capture with the
  Esc/Tab/dialog-button exemptions, gamepad bypass of
  ONLY the viewport-focus gate, `clearHeld` on every
  losing edge, sticks/triggers with deadzone shaping.
  `viewportFocused` defaults FALSE (D78.7 / trap T7 —
  the trunk defaults true).

### 2. Model + surface — `Linkpoint/WorldAccessibility.swift` (new)

Trunk `WorldSurfaceView.kt` + `HudRenderer.kt`
virtual-nodes + `WorldRenderer.kt` scene projection, in
iOS parameters (decisions D-WA-IOS-*):

- `WorldVirtualNode` (virtualId, UIKit-coordinate frame,
  label, roleDescription, isHudPrim, localId, centre,
  hitPriority) — the trunk's `VirtualWorldNode` with NO
  coordinate flip (D-WA-IOS-2: UIKit shares Android's
  top-left origin).
- `WorldVirtualId` — collision-free mapping (D-WA-IOS-5,
  trap T2): HUD `2^60 | localId`, scene `2^61 | localId`,
  full id kept, both positive. The trunk's 28-bit mask is
  NOT copied.
- `compareWorldNodeHitPriority` — the trunk's rule:
  HUD first, higher priority, smaller rect.
- `WorldNodeCache` — 750 ms TTL.
- `hudNodeLabel` + `firstHoverLine` — the trunk's label
  rule (S3): `name: hover` / whichever / "<root> Button",
  suffix `(HUD, Link N)` / `(Link 1)` / `(HUD)`; hover
  text = first non-empty line, ≤64 chars.
- `WorldHudNodeBuilder.hudNodes` — projects HUD prims
  through a renderer-supplied closure (D-WA-IOS-6 — iOS
  has no HUD placement math yet, so the builder does
  bounds / minimum-target / sort / label only and invents
  no placement math), 48 pt single floor (D-WA-IOS-4,
  trap T1), off-screen prims dropped, VoiceOver row sort.
- `WorldSceneNodeBuilder.selectInteractiveTargets` +
  `sceneNodes` — ≤20 / ≤64 m / avatar half-extents /
  48 pt floor / centre ±1.15 NDC / near plane 0.1 (S4,
  S5); `WorldCameraPose` (eye/center/up/fov).
- `WorldHudLayoutLimits` — scale [0.4, 1.9], step 0.15,
  pan ±1.5 (S18). `nudgeHudOffset` deliberately absent
  (trap T10 — dead code in PR #17).
- `WorldVirtualNodeActivation` — the activation contract
  (S6): HUD node → ray-pick at centre, fallback face 0 /
  UV (0.5, 0.5) via the bridge; scene node → ray-pick at
  centre, fallback synthetic pick + action sheet.
- `WorldSurfaceView: UIView` — the accessible host (S1):
  `isAccessibilityElement = false`, `accessibilityElements`
  = host element ("3D World Viewport", activatable →
  centre tap, the trunk's `performClick`) + virtual
  button children (D-WA-IOS-1); role words fold into
  traits + label text (D-WA-IOS-3); first-responder
  gain/loss → `onViewportFocusChanged`; window key/resign
  → `onWindowFocusStateChanged`; touch-down →
  `onViewportTouchDown` + become-first-responder; tap =
  touch-up within 500 ms and 24 pt Manhattan travel,
  duration waived while VoiceOver runs (D-WA-IOS-7);
  drag past the slop reports deltas via
  `onWorldDragDelta`; second finger reports the pinch
  factor via `onPinchScale` only (D-WA-IOS-8);
  `invalidateVirtualNodes()` clears the cache + posts
  layout-changed — on ANY HUD transform change including
  drag-pan (trap T11). Touch-cancel promotes the
  remaining finger to primary, re-anchored (no jump, no
  phantom tap); both fingers lifting in one event still
  evaluates the primary's tap.

### 3. Focus + pointer split — `Linkpoint/WorldInputFocus.swift` (new)

Trunk `WorldInput.kt` `handleKeyEvent` + `WorldScreen.kt`
focus wiring + `WorldRenderer.kt` `Touch`, in iOS
parameters (decisions D-WF-IOS-*). The gate logic lives
once, in `WorldInputController` — this file owns the
view side only:

- `WorldStepInput` — the portable step numbers (S11):
  nudge 350 ms, turn step 0.28 rad, zoom step 1.4 m.
- `WorldPointerSplit` + `WorldPointerCapture` — decided
  once at touch-down (D-WF-IOS-4): HUD rect owns, else
  world owns and captures; released on touch-up /
  touch-cancel / Escape. Click-through never happens.
- `WorldKeyCommandSpec` + `WorldKeyCommandSpecs` — the
  install list for the world view's `UIKeyCommand`s
  (O-U74-IOS-3): one spec per distinct bound chord with
  a command input; the traversal chord is refused at
  install time as well as in `withKeyBinding` (trap
  T13); chords without a command input are skipped (the
  HID path). `chord(forInput:modifiers:in:)` resolves a
  received command back to its chord (nil for the
  traversal chord, even if the responder chain built it
  some other way).
- `WorldInputFocusController` — the four flags forwarded
  into the input controller (`worldActive` /
  `textInputFocused` / `viewportFocused` / `overlayOpen`,
  setters clearing held keys on the losing edge —
  D-WF-IOS-2); `viewportFocused` defaults FALSE (trap
  T7 — D-WF-IOS-1); `noteSurfaceTap` / `noteHudFocusTaken`
  / `noteWindowFocusChanged` (the trunk's focus entry/exit);
  `handleEscape` (cancel rebind capture → release pointer
  capture → pass through, D-WF-IOS-6 — Escape as a world
  action, camera reset, flows through the controller's
  key path, not here).
- Gamepad is NOT viewport-gated (D-WF-IOS-5, trap T8):
  the controller enforces it; this file forwards the
  same flags to both paths.

### 4. Controls settings — `Linkpoint/WorldInputSettings.swift` (new)

Trunk `InputConfig` + `ControlsSettingsScreen.kt`, in
iOS parameters (decisions D-WC-IOS-*). The model is
`WorldInputConfig` — this file adds only the store and
the pane, never a second binding table:

- `WorldInputSettingsStore` — per-account file
  `world-input/<grid>_<name>/world-input-settings.txt`
  (the `AccessibilitySettingsStore` precedent), the
  config's own `v=1` format (D-WC-IOS-2).
- `WorldRebindCapture` — the capture-sheet coordinator:
  action + slot, captured input, cancel flag. The
  controller's `captureListener` writes into it (the
  sheet installs it on appear, clears it on disappear).
- `WorldInputSettingsView` — the CONTROLS pane (S16):
  row-level switches with spoken On/Off, sliders with
  name + value and hidden decorative labels, every
  control ≥48 pt (trap T1's single floor); per-action
  primary + alternate rebind rows ("Action, Primary Key:
  <label>" + "Rebind …"); capture sheet with the trunk's
  prompt, Bind Esc / Bind Tab buttons (S15), Clear
  Binding / Cancel; conflict alert Overwrite / Cancel
  only (Swap removed); gamepad conflicts overwrite
  directly (the trunk's conflict dialog is
  keyboard-chord shaped); Reset to viewer defaults;
  honest footer (remap editor is separate; strafe is
  keyboard/controller only — trap T3; bare Tab can be
  bound, Shift+Tab never — trap T13; gamepad capture
  has no Esc cancel — trap T9). Defaults/ranges are the
  trunk's verbatim (D-WC-IOS-1): deadzone 0.15
  (0.04–0.40), sensitivity 1.0× (0.25–2.5), turn speed
  2.1 rad/s (0.8–4.0).

### 5. Wiring

`SessionBridge.swift`: `worldInputController` (one shared
instance for the Controls sheet + the world view);
`worldInputAccount` (per-account binding); `loadWorldInputSettings()`
/ `applyWorldInputConfig(_:)` (persist-first, the
D-LANG-3 write-then-update rule; no account → memory
only); login hook loads the account's stored config into
the controller before the world view can meet a keypress;
logout hook drops the binding + `clearHeld()` (a key held
across logout never moves the avatar on the next login);
`touchObject(localId:face:uv:st:)` — the S6 fallback
surface (face 0, UV 0.5, 0.5 by default at the call site),
built from base `Messages.GrabSurfaceInfo` (constructor
labels are a first-Xcode-build pin, T78.7).
`LinkpointApp.swift`: "Controls" button + sheet in
`ConnectedView` (the Accessibility / Camera pattern —
no unified Settings screen yet).
`project.pbxproj`: ids `...6014D`/`...6014E`
(`WorldInput`), `...6014F`/`...60150`
(`WorldAccessibility`), `...60151`/`...60152`
(`WorldInputFocus`), `...60153`/`...60154`
(`WorldInputSettings`) — build files, file refs, group
children, Sources phase. Live max before the leg:
`...6014C`. Tree: 92 → 96 Swift files.

## Findings

- F78.1 brief correction: PR #17 touches SEVEN files,
  not four. The brief's list omits `WorldRenderer.kt`
  (+279/−10 — touch routing, scene-node projection,
  `buildVirtualAccessibilityNodes`,
  `handleVirtualNodeClick`), `WorldSurfaceView.kt` (NEW
  +378 — the accessible view itself), and
  `WorldInputTest.kt` (+118 — the key-scope contract).
  The Android leg's spec confirms the same correction
  independently (its §1). All seven blobs were fetched
  at the merge and SHA-verified; the three extra files
  are load-bearing for this mirror.
- F78.2 remote Android head `e71692c4` is Joe's AI Studio
  push (80+ files, 16:42 CST) — all trunk reads at
  `8c719052` only, never at remote head. The cycle-78
  target `8c719052` is verified an ancestor of the head
  (ahead 5 / behind 0, gate sessions 473–475).
- F78.3 T1 divergence (deliberate): one 48 pt floor for
  HUD and scene nodes, not the trunk's 36 px HUD / 48 px
  scene split. iOS uses points throughout, so the floor
  is a real accessibility floor on every display (the
  macOS D-WA-5 choice).
- F78.4 T2 divergence (deliberate): collision-free
  virtual ids (full localId, `2^60`/`2^61` spaces), not
  the trunk's 28-bit mask (the macOS D-WA-6 choice).
- F78.5 T7 divergence (deliberate): `viewportFocused`
  defaults FALSE on iOS — unfocused until the viewport
  affirmatively gains first responder. The trunk
  defaults true (the macOS D-WF-5 choice, recorded in
  the stranded file as D78.7).
- F78.6 T13 divergence from macOS (deliberate, trunk
  shape): bare Tab CAN be bound deliberately on iOS
  (the trunk's Bind-Tab affordance — the settings pane
  offers it explicitly); only Shift+Tab can never be
  bound. macOS refuses Tab as a world key in every mode
  (D-WF-3 there). The controller enforces both halves
  and the spec builder is the second guarantee.
- F78.7 T3 gap (recorded, not hidden): the trunk's D-pad
  offers turn where the old pad offered strafe, and
  `strafe = hwStrafe` only — touch-only users cannot
  strafe. On iOS strafe is keyboard/gamepad-only; no
  on-screen strafe control exists. The Controls pane
  footer names the gap; the D-pad is never presented as
  a full replacement (O78.3).
- F78.8 T4 requirement: while a HUD is displayed, surface
  gestures address the HUD and the world is unreachable
  (S9) — the world-view chunk MUST keep a visible
  HUD-hide affordance (HUD chip / "None" menu item).
  This view never hides the HUD itself (O78.7).
- F78.9 Stranded-file assessment: `WorldInput.swift`
  (36,133 bytes) was COMPLETE — the full input model +
  controller (24 actions, chords, config with
  serialize/parse, controller with the four gates,
  capture, axes, sticks/triggers). Verified against the
  merge blob `1d19549a` (defaults match
  `DEFAULT_SL_KEYS` / `DEFAULT_GAMEPAD_BUTTONS` line for
  line, including F/Home for toggle-fly and Ctrl+F for
  quick-menu; the four gate orderings and the capture
  exemptions match `handleKeyEvent` lines 492–583).
  Landed unchanged. What was MISSING around it — and
  what this leg wrote — was the accessible surface, the
  focus controller + pointer split, the settings pane +
  rebind capture UI, the bridge wiring, the pbxproj
  entries (the stranded file was never wired), and the
  docs.
- F78.10 Trunk defaults verified line for line
  (`WorldInput.kt:207-263`): W/S/A/D + DPAD, Shift+A/D
  strafe, E/PgUp, C/PgDn, F/Home toggle-fly, Ctrl+R run,
  M mouselook, Esc reset, Ctrl+=/− zoom, Alt+arrows
  orbit, Space interact, Ctrl+Shift+S sit, Alt+V mute,
  Enter chat, Ctrl+Alt+H zen, Ctrl+F quick-menu;
  gamepad A/B/X/Y, R1, L3 run, R3 reset, L1 mute, Start
  quick-menu, Select zen, DPAD-Down sit. The iOS
  `WorldInputConfig.defaultKeys` /
  `defaultGamepadButtons` match exactly.
- F78.11 T5: `performClick()` always returns true on
  Android — the tap-handled signal is `onSurfaceTap`'s
  Boolean, not the press's. The iOS host element returns
  the handler's Bool from `accessibilityActivate` and
  reports nothing itself.
- F78.12 T6, iOS form: VoiceOver waives the tap
  DURATION limit (`UIAccessibility.isVoiceOverRunning`),
  the trunk's TalkBack waiver — but the 24 pt slop test
  still applies, and a VoiceOver long-press drag still
  orbits/pans.
- F78.13 T10: `nudgeHudOffset()` is dead code in PR #17
  (no caller) — NOT mirrored as a feature. HUD pan is
  drag-only (+ reset button) on both platforms.
- F78.14 T11: the trunk invalidates virtual nodes on
  HUD select/scale/reset only, leaving TalkBack bounds
  stale across a drag-pan. iOS invalidates on ANY HUD
  transform change, including drag-pan.
- F78.15 S17: the capture-status live region + 360°
  scrim are world-view UI. Specified here as a
  requirement (polite announcement; opaque scrim over
  the 6 rapid camera flips, WCAG 2.3.1); not landed —
  no world view exists to host them (O78.1).
- F78.16 T9: the gamepad capture path has no Esc/Back
  cancel on Android — only the dialog Cancel button.
  The iOS capture sheet's Cancel button is the
  controller-only cancel path, and the sheet says so.
- F78.17 disk 53 GB, below the 55 GB floor (already
  reported once — do not re-report).
- F78.18 The cycle-77 payment modal was NOT re-pushed:
  it is already on remote at `3d2b47a0` (tree verified
  == local HEAD tree at leg start; parent `0e5a297a`).
  This leg's push chains onto `3d2b47a0` only.
- F78.19 The pre-existing staged pieces
  (`PhotoTools` / `Poser` / `PHOTO-STUDIO-IOS.md` /
  `MIRROR-CYCLE-53.md`) were left untracked exactly as
  they were — NOT leg output, NOT swept in.
- F78.20 Vectors self-correction (recorded, not a leg
  finding): the R4 pbxproj check first ran with a 24-char
  id regex and reported five files "unwired" — wrong.
  Every id in this project's pbxproj is 16 hex chars
  (`A1B2C3D4E5F6` + 4-char suffix), and the corrected
  check validates all 95 on-disk Swift files. There is NO
  unwired-files drift: every tracked Swift file has a
  file ref + build file. The earlier "F78.20 unwired
  set" claim is withdrawn, not carried forward.
- F78.21 OpenSim flap at record-push time: the local
  grid service (`opensim`, port 9000) answered HTTP 404
  at the tree-mode vectors run (~17:45 CST) but was
  `inactive` and connection-refused at the --landed run
  (~17:57 CST) and on two re-probes. NOT restarted by
  this leg — the grid is shared infrastructure, outside
  the leg's scope; the R5 check had already demonstrated
  the grid listening 12 minutes earlier. Flagged for the
  coordinator: check/restart the opensim service before
  the next cycle's probe.

## Base follow-up F78-B1 (recorded, NOT claimed)

No base work for this target. The trunk's
`WorldInputController` is app-side (Android), not
linkpoint-base — there is no `WorldInput` core half to
claim, and U-67 is still in flight (base-seed is
read-only this cycle). When the renderer chunk lands,
it consumes base surfaces that already exist:
`session.scene` + `session.nameOf` (HUD/scene node
labels) and `session.touchObject` (HUD prim activation,
including the face/UV surface the bridge now builds) —
no new base API is needed for the a11y half. If the
renderer chunk finds a missing base seam (e.g. no
per-face pick entry point for the synthetic-pick
fallback, S6), that is its follow-up, not this leg's.

## Still open

- O78.1 world view (Filament) + wire
  `WorldSurfaceView` + the focus controller + the
  D-pad / zoom / fly / HUD-scale buttons + the 360°
  scrim + the polite live region (S8, S11, S17).
- O78.2 `UIKeyCommand` / GameController input path
  (O-U74-IOS-3): install the specs from
  `WorldKeyCommandSpecs`, feed `dispatchKeyDirect` /
  stick setters, verify V13–V17 on device.
- O78.3 strafe control or confirmed gap (T3, F78.7).
- O78.4 first Xcode build: T-WA-IOS-1 (VoiceOver exposes
  the host element + button children; activation reaches
  `accessibilityActivate`), T-WA-IOS-2 (layout-changed
  re-reads the children), T78.7 (`GrabSurfaceInfo`
  constructor labels), T78.1–T78.3 (key path, capture
  sheet delivery, spoken values).
- O78.5 first live leg: VoiceOver walkthrough on a real
  iPhone with a HUD worn in-world, Joe-gated.
- O78.6 HUD placement math (D-WA-IOS-6): the world-view
  chunk supplies the HUD-space → view-point closure from
  its HUD layout when it lands.
- O78.7 HUD-hide affordance in the world view (T4,
  F78.8).
- First Xcode build, Simulator/device login, renderer
  remainder (Filament world view replacing
  ConnectedView); O-SD-1/O-SD-2; O-MS-1/O-MS-2; Vercel
  ingest function deploy (bug-reporting delivery);
  base-seed refresh (voice-gate `5569886f`) owed to the
  main session.
- U-67 IN PROGRESS; U-68 claim once U-67 lands; F383.2
  base half; iOS U-51 + cycle-51–64 + cycle-67 + cycle-69
  staged pieces landing in order; cycle-78 close
  (coordinator's — Windows + Linux landed during this
  leg, macOS landed, iOS this leg).
- Disk: 53 GB free at close (BELOW the 55 GB floor;
  source-only, no downloads; already reported once — do
  not re-report).

## Gate note for the 20-min loop

Remote Apple head is now (see `docs/MIRROR-CYCLE-78.md`
for the landed shas — this spec rides in the code
commit). Remote Android head `e71692c4` (the cycle-78
target `8c719052` is its ancestor — ahead 5 / behind 0);
remote base head `f251ca87` (U-67 still IN PROGRESS, NOT
landed). Re-read remote heads before any push, per the
push-race rule. The working iOS tree is
`~/workspace/linkpoint-apple` (96 Swift files, pbxproj
live max `...60154`, next claim block from `...60155`).
