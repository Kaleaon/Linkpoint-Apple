# Render settings — iOS parity spec (mirror cycle 116)

Target: Linkpoint-Android trunk commit `6bb511b5` ("feat: add asset
upload workflow and render settings", parent `d7fb4747`, tree
`c10fd43f`, committed 2026-12-03T22:08:01Z = 16:08:01 CST) — the
RENDER SETTINGS half only. The asset-upload half, haptics, the world
chat bar, and the misc UI touches in the same trunk commit are NOT
mirrored here; they are queued for later cycles. `SettingsThemeStyle.kt`
(+354) is NOT re-mirrored — covered by the cycle-115 equivalents.

Trunk source, SHA-verified by recomputing the git blob hash of the
fetched content (all 10 recomputed SHAs match the commit JSON):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---|
| `Prefs.kt` (render keys) | `0f5942f8…` | 22,138 | +112/−6 (file) |
| `GraphicsSettingsSection.kt` | `6c2c1acc…` | 30,203 | +625 |
| `WorldRenderOptimization.kt` | `6806e6f1…` | 21,222 | +543 |
| `AdaptiveVSyncController.kt` | `54076733…` | 14,893 | +357 |
| `DevicePowerDisplayMonitor.kt` | `dcf4f7cd…` | 8,226 | +203 |
| `WorldRenderer.kt` (hooks) | `390573c0…` | 142,507 | +629/−72 (file) |
| `WorldRenderOptimizationTest.kt` | `9b489e0e…` | 14,703 | +271, 10 @Test |
| `AdaptiveVSyncControllerTest.kt` | `4265ef6a…` | 8,159 | +192, 6 @Test |
| `PredictiveTexturePreloader.kt` (supporting evidence only) | `a75463f1…` | 22,957 | +568 |
| `PredictiveTexturePreloaderTest.kt` (supporting evidence only) | `bd1b119a…` | 15,671 | +360 |

iOS landing: `Linkpoint/GraphicsRenderSettings.swift` (NEW — model:
presets, snapshot, preset codec, optimization heuristics, V-Sync
controller, power snapshot, persisted preferences),
`Linkpoint/GraphicsSettingsView.swift` (NEW — the Graphics &
Quality SwiftUI sheet), `Linkpoint/SessionBridge.swift` (bridge
owns the per-account prefs: load at login + update setter),
`Linkpoint/LinkpointApp.swift` ("Graphics" button + sheet),
`Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (both new files,
live max `...60231`).

## F116 — findings (trunk rule, pinned from the fetched blobs)

- F116.1 **The trunk's render-settings rule, verbatim.** Seven
  SL-standard presets Low→Ultra (`GraphicsPreset`, RECOMMENDED =
  Mid); per-preset draw distance / max objects / LOD factor /
  dynamic resolution / shadow detail / shadow scale / glow / sky
  IBL / GPU skinning / VRAM / ARC (table in D116.1 below). Clamps:
  draw 32–512 m, objects 300–2500, LOD 0.5–4.0x. Dynamic-resolution
  min scale tiers 0.60 / 0.70 / 0.80. Battery Saver forces 50%–72%
  render scale + 30 FPS cap in every V-Sync mode. V-Sync modes
  adaptive / strict / low_latency, default adaptive, unknown keys
  fall back to adaptive. Saved presets: JSON codec v1
  (`saved_graphics_presets_v1`), max 12, names sanitized to 32
  chars, decode fail-open to empty. Frame gate: 30 FPS cap with a
  2 ms tolerance, cubemap capture bypasses it.
- F116.2 **BRIEF-NUMBERS TRAP — the coordinator brief's numbers do
  NOT match the trunk code, and the code governs.** The brief states
  draw distance 64–256 m default 160, max objects 300–2000 default
  1200, LOD 0.5–2.0x default 1.0x. The fetched code says draw
  32–512 m default 128 (`DEFAULT_DRAW_DISTANCE_METERS`), objects
  300–2500 default 1000 (`DEFAULT_DRAWN_OBJECTS`), LOD 0.5–4.0x
  default 1.25 (`DEFAULT_LOD_FACTOR`) — confirmed in `Prefs.kt`
  (defaults read the `WorldRenderOptimization` constants), in
  `GraphicsSettingsSection.kt` (sliders use MIN..MAX), and in the
  trunk tests (clamp 8→32, 1024→512; 50→300, 9999→2500; 0.1→0.5,
  8.0→4.0). The brief's numbers match no trunk constant (160 m is
  the Mid-High preset's draw distance, not a default; 1200 objects
  and 1.0x LOD match no preset at all). This cycle implements the
  CODE values and pins the discrepancy here so no later cycle
  "fixes" the code to the brief.
- F116.3 **`LodPreferences` conflict — documented, not merged.**
  iOS already has `LodPreferences` (cycle 14) with VIEWER defaults:
  draw distance 192 m, LOD factor 1.0, ranges 16–512 m / 0.01–4.0x.
  The trunk's new mobile defaults (128 m / 1.25x, 32–512 m /
  0.5–4.0x) are different values for the same two quantities. This
  cycle does NOT merge them and does NOT rewire `LodPreferences`:
  the renderer leg must pick one source of truth (O116.1). Until
  then the Graphics panel is the SL-style panel and the LOD sheet
  stays the viewer-default sheet.
- F116.4 **Battery-saver vs dynamic-resolution interaction (trap,
  carried as a documented rule).** `resolveRenderResolutionProfile`
  overrides dynamic resolution entirely while Battery Saver is on
  (enabled = true, 0.50–0.72, no HQ upscaling) — even if the user
  turned dynamic resolution off. The trunk panel shows the toggle
  as on-but-disabled while Battery Saver is on; the iOS view does
  the same. A naive port that ORs the two flags would render at
  native resolution under Battery Saver.
- F116.5 **V-Sync fallback on unknown keys (trap, carried).**
  `VSyncMode.byKey` falls back to Adaptive on any unknown key or
  null — a stored key from a newer build can never strand the
  renderer. The iOS `VSyncMode.byKey` does the same, and
  `GraphicsRenderPreferences.clamped()` normalises the stored key
  through it on every load/save.
- F116.6 **Preset-codec versioning / fail-open (trap, carried).**
  The trunk codec has no version field — the version lives in the
  SharedPreferences KEY (`saved_graphics_presets_v1`). Decode is
  `runCatching { … }.getOrDefault(emptyList())`: malformed JSON,
  a non-object entry, or an empty name drops that entry (or the
  whole list), never throws. The iOS codec mirrors this exactly,
  including the per-entry `opt*` decode defaults (draw 128, objs
  1000, lod 1.25, dynRes true, shadows 1, shadowScale 1.0, glow
  true, skyIbl true, gpuSkin true, vram 256, arc 120000).
- F116.7 **WorldRenderer hooks read, not ported.** The trunk
  `WorldRenderer.kt` hooks (draw-distance / max-objects / LOD
  setters with clamps, `resolveRenderResolutionProfile` applied to
  `view.dynamicResolutionOptions`, the vsync frame gate in the
  render loop, `syncIntervalNanos`, `avatarStreamingPriorityTier`
  in candidate ordering, `shouldCastShadows` in the shadow pass,
  `runPredictiveTexturePreload`, `faceRequiresCpuSkinning` /
  `canUseOpaqueGpuSkinning` in the skinning path) have NO iOS
  consumer — there is no Metal world view yet. The pure functions
  are mirrored in the model; the renderer-application half stays
  with the renderer leg (O116.5). Nothing here claims a live
  renderer effect.
- F116.8 **Trunk tests are real unit tests (10 + 6 @Test), not
  source-grep tests.** They are transliterated as vectors C1–C16
  below (two tests have no iOS equivalent this cycle — see C4 and
  C10 — and are pinned as documented absences, not silent skips).
- F116.9 **iOS power snapshot uses only real iOS APIs.**
  `DevicePowerState.current` reads `UIDevice` battery state/level
  (monitoring enabled, the documented requirement), `ProcessInfo`
  Low Power Mode, `ProcessInfo.thermalState`, and
  `UIScreen.maximumFramesPerSecond`. The thermal mapping is a
  labelled Linkpoint choice: Android throttles at
  `THERMAL_STATUS_MODERATE` and iOS has no exact twin, so
  `serious`/`critical` count as throttling and `fair` does not
  (O116.4). No battery API is invented.
- F116.10 **V-Sync iOS mapping is documented, not claimed.**
  The trunk `VSyncDecision` carries Filament
  `Renderer.FrameRateOptions` fields and an Android
  `Surface.setFrameRate` hint — none have Metal equivalents, so
  they are carried as resolved numbers and the iOS pacing is
  `VSyncDecision.iosFramePacing` (CADisplayLink
  `preferredFramesPerSecond` + frame interval from the integer
  vsync divisor). No Metal vsync semantic is claimed (O116.5).
- F116.11 **Haptics: pref key only.** `hapticFeedbackEnabled`
  persists (default true, trunk parity) and the view shows the
  toggle DISABLED with the honest line. iOS has no haptics infra
  (O115.1 stands); nothing in this cycle performs haptics.
- F116.12 **No base-seed touch (U-67 in flight), no WORK-QUEUE
  claim, no macOS code, no asset-upload symbols.** s287 honoured
  (PR #6 never fetched); disk 53 GB, BELOW the 55 GB floor — no
  downloads of any kind, trunk blobs read via the GitHub API only
  (already reported once — do not re-report).

## D116 — decisions (iOS translation)

- D116.1 **Preset table (verbatim from the trunk).**

| Preset | Draw | Objs | LOD | DynRes | MinScale | Shad | ShadScale | Glow | SkyIBL | VRAM | ARC |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Low | 64 | 500 | 0.75x | on | 0.60 | 0 | 0.5x | off | off | 128 | 50k |
| Low-Mid | 96 | 750 | 1.0x | on | 0.65 | 0 | 0.75x | off | on | 192 | 80k |
| Mid | 128 | 1000 | 1.25x | on | 0.70 | 1 | 0.75x | on | on | 256 | 120k |
| Mid-High | 160 | 1300 | 1.5x | on | 0.75 | 1 | 1.0x | on | on | 320 | 160k |
| High | 224 | 1600 | 2.0x | off | 0.85 | 2 | 1.0x | on | on | 512 | 200k |
| High+ | 320 | 2000 | 2.5x | off | 0.90 | 2 | 1.25x | on | on | 768 | 260k |
| Ultra | 512 | 2500 | 4.0x | off | 1.00 | 2 | 1.5x | on | on | 1024 | 350k |

  GPU skinning is on for all seven. RECOMMENDED = Mid.
  `byKey("balanced")` = Mid; unknown keys → Mid.
  Short label for High-Ultra is "High+" (trunk `shortLabel`).
- D116.2 **One JSON blob per account, trunk keys pinned on the
  fields.** The trunk stores flat SharedPreferences keys; iOS
  stores one `GraphicsRenderPreferences` blob under
  `linkpoint.graphicsRender.<grid>:<name>` (the shell's
  settings-store pattern). Each field's doc comment records its
  trunk key so a preset blob means the same thing on both
  platforms. The saved-presets JSON wire keys (`draw`, `objs`,
  `lod`, `dynRes`, `shadows`, `shadowScale`, `glow`, `skyIbl`,
  `gpuSkin`, `vram`, `arc`) are verbatim from the trunk codec.
- D116.3 **Trunk panel tabs become Form sections.** The trunk's
  four tabs (General / Mesh & Avatars / Lighting & Shadows /
  Hardware & XR) become Form sections. The Hardware & XR tab
  (VRAM budget, stereo preview, IPD, head tracking) is NOT
  mirrored: those trunk prefs are a later cycle's scope and the
  VRAM/ARC/shadow-scale/sky/GPU-skinning fields have no iOS store
  yet (O116.2) — they ride the snapshot as trunk codec defaults.
- D116.4 **Preset matching uses the bridge shadow detail.**
  The snapshot is built from the render prefs plus
  `bridge.shadowDetail` and `bridge.glowOn`. Consequence: the
  bridge shadow-detail default is 2 while the trunk preset
  default is 1, so a fresh Mid preset can read "Custom (~Mid)"
  until the shadow-detail default is reconciled (O116.3). The
  view states this in its header comment, not in a footnote
  the user never sees — the status line itself is honest.
- D116.5 **Duplicate saved-preset names replace (Linkpoint
  choice).** The trunk's `host.saveGraphicsPreset` duplicate
  behaviour was not in the fetched blobs (it lives in
  `ViewerHost.kt`, outside the render-settings half), so the iOS
  save replaces a same-name preset (case-insensitive) instead of
  inventing trunk behaviour (O116.7).
- D116.6 **Renderer-consumer pure functions without an iOS
  scene model stay out.** `shouldCastShadows` (needs
  `SimObject`/`PCode`) and `faceRequiresCpuSkinning` /
  `canUseOpaqueGpuSkinning` (need the rigged-mesh model) are NOT
  stubbed on iOS — they stay with the renderer leg (O116.5).
  Their trunk tests are pinned as documented absences (C4, C10).
- D116.7 **Slider drafts follow the `LodSettingsView` pattern.**
  Sliders bind to @State drafts so the thumb tracks the drag and
  commit on edit end; tier chips, saved presets, and Reset sync
  the drafts in `commit(_:)`.

## O116 — still open (carried)

- O116.1 `LodPreferences` vs `GraphicsRenderPreferences` — the
  renderer leg must pick one source of truth for draw distance
  and LOD factor (F116.3).
- O116.2 VRAM budget / ARC / shadow scale / dynamic sky IBL /
  GPU skinning have no iOS store yet — they ride the snapshot as
  trunk codec defaults (D116.3).
- O116.3 Bridge shadow-detail default (2) vs trunk preset
  default (1) — preset matching reads "Custom (~Mid)" on a fresh
  Mid preset (D116.4).
- O116.4 Thermal mapping (`serious`/`critical` → throttling,
  `fair` → not) is a Linkpoint choice — revisit when the Metal
  renderer can observe real thermal behaviour (F116.9).
- O116.5 Renderer leg: apply these prefs to the Metal world view
  (WorldRenderer hooks, `shouldCastShadows`, skinning gates,
  predictive preloader engine); confirm `iosFramePacing`
  against a real CADisplayLink run; XCTest transliteration of
  C1–C16 at the first Xcode build.
- O116.6 Predictive preloader engine has no iOS equivalent —
  only its on/off pref is mirrored (F116.1).
- O116.7 Trunk `saveGraphicsPreset` duplicate-name behaviour
  unpinned (lives in `ViewerHost.kt`, outside this half) — iOS
  replaces same-name presets (D116.5).
- O116.8 Asset-upload half of `6bb511b5`, haptics infra,
  world chat bar, misc UI touches — queued for later cycles.
- O115.1–O115.5 (carried); O112.1–O112.6; O111.1–O111.6;
  O110.1–O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–O97.6;
  O96.1–O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7; O90.1–
  O90.6; BF-89-1 + BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2; O-MS-1/
  O-MS-2. First Xcode build + Simulator/device leg.

## Test vectors C1–C24

C1 (trunk test 1 — bounds clamping): `clampDrawDistance(8) = 32`,
`(1024) = 512`, `(256) = 256`; `clampMaxObjects(50) = 300`,
`(9999) = 2500`, `(1200) = 1200`; `clampLodFactor(0.1) = 0.5`,
`(8.0) = 4.0`, `(2.5) = 2.5`.
C2 (trunk test 2 — presets): 7 presets; `byLevel(0) = low`,
`byLevel(6) = ultra`; `byKey("balanced") = mid`; each step
strictly increases draw / objects / LOD and never regresses
shadow detail; every preset round-trips through
`matchingPreset(toSnapshot())` and `nearestPresetLevel`; a
custom snapshot (Mid with draw 192) matches nothing and its
nearest level lies in Mid…High.
C3 (trunk test 3 — codec): encode/decode round-trips two presets;
`"  Clubbing   Mode  "` sanitizes to `"Clubbing Mode"`; draw 72
and ARC 45,000 survive; ULTRA draw 999 clamps to 512 and lod 9.0
clamps to 4.0; `decode("not-json")` is empty.
C4 (trunk test 4 — `shouldCastShadows`): NO iOS equivalent this
cycle (no `SimObject`/`PCode` scene model). Pinned absence: the
iOS tree contains no `shouldCastShadows` function — the name
appears only in the model header comment as the documented
reason it is absent (D116.6). The trunk rule (HUD never casts; avatars ≤ 96 m; non-avatars ≤
min(draw × 0.65, 96 m); tiny props < 0.28 m radius beyond 28 m
never cast; fully transparent prims never cast) is recorded here
for the renderer leg.
C5 (trunk test 5 — min scale tiers): `dynamicResolutionMinScale`
(64, 500) = 0.60; (160, 1300) = 0.70; (320, 2000) = 0.80.
C6 (trunk test 6 — battery-saver profile): eco profile enabled,
min 0.50, max 0.72, no HQ upscaling (even from dynRes off,
512 m / 2500 objs); normal profile (dynRes off, 320 / 2000)
disabled, min 0.80, max 1.0, HQ upscaling on.
C7 (trunk test 7 — 30 FPS gate): Battery Saver renders exactly
30 frames per second of ticks on 60, 90, and 120 Hz displays;
disabled mode renders every frame; cubemap capture bypasses
the cap.
C8 (trunk test 8 — streaming tiers): self avatar 0, self
attachment 0, nearby other avatar (15 m) 1, nearby other
attachment (20 m) 1, distant other avatar (60 m) 2, nearby
world prim 2.
C9 (trunk test 9 — sync intervals): streaming 120,000,000 ns,
idle 500,000,000 ns, streaming < idle.
C10 (trunk test 10 — GPU skinning eligibility): NO iOS
equivalent this cycle (no rigged-mesh model). Pinned absence:
the iOS tree contains no `faceRequiresCpuSkinning` /
`canUseOpaqueGpuSkinning` function — the names appear only in
the model header comment as the documented reason (D116.6). The
(fullbright / alpha < 0.99 / invisible / non-BoM alpha faces
require CPU skinning; opaque GPU skinning needs 1–255 bones,
all faces rigged, no CPU face) is recorded here for the
renderer leg.
C11 (trunk vsync test 1 — mode keys): `byKey("adaptive")` =
adaptive, `("STRICT")` = strict, `("low_latency")` =
low-latency, `("unknown")` = adaptive, `(null)` = adaptive.
C12 (trunk vsync test 2 — adaptive across displays): charging
120 Hz → interval 1, 120 FPS, headroom 0.06, fixed-source off;
unplugged healthy 120 Hz → interval 2, 60 FPS, fixed-source on;
unplugged healthy 90 Hz → interval 1, surface hint 60 Hz;
unplugged moderate battery (35%) 90 Hz → interval 2, 45 FPS;
constrained (low battery 15% / OS saver / thermal) 120 Hz →
interval 4, 30 FPS, fixed-source on.
C13 (trunk vsync test 3 — Battery Saver caps all modes): for
every mode, 60 Hz → interval 2, 30 FPS; 120 Hz → interval 4,
30 FPS.
C14 (trunk vsync test 4 — strict vs low-latency): strict 60 Hz
→ interval 1, headroom 0.15, history 15, fixed-source on;
low-latency 120 Hz → interval 1, headroom 0.0, history 5,
surface hint 0, fixed-source off.
C15 (trunk vsync test 5 — hysteresis): a single behind frame
does not flip state; 4 consecutive behind frames step down
(stepped resolve at 60 Hz charging → interval 2, 30 FPS,
stepped-down true, fixed-source on); 6 consecutive healthy
frames recover (interval 1, 60 FPS, stepped-down false).
C16 (trunk vsync test 6 — frame pacing): 120 Hz adaptive
battery → exactly 60 rendered frames per 120 ticks; 90 Hz
thermal-constrained → exactly 30 per 90 ticks; cubemap
capture bypasses throttling.
C17 (consumer — prefs): defaults draw 128 / objects 1000 /
LOD 1.25 / dynRes on / battery saver off / vsync adaptive /
predictive on / haptics on / no saved presets; ranges draw
32–512, objects 300–2500, LOD 0.5–4.0; stored values outside
range clamp on load and save.
C18 (consumer — persistence): per-account key
`linkpoint.graphicsRender.<grid>:<name>`; load returns
defaults with nothing stored; save/load round-trips (incl.
saved presets via the codec); unknown stored vsync key
resolves to adaptive.
C19 (consumer — settings UI): the view contains the Battery
Saver toggle, a 3-mode V-Sync picker, the 0–6 quality slider,
7 tier chips ("High+" for High-Ultra), the saved-presets
section (cap 12, save dialog, delete), draw-distance slider
(32–512), max-objects slider (300–2500), dynamic-resolution
toggle disabled while Battery Saver is on, predictive
preloading toggle, LOD slider (0.5–4.0), the DISABLED haptics
toggle with the honest line, and Reset to Recommended (Mid).
C20 (consumer — wiring): the bridge publishes
`graphicsRenderPreferences`, loads them at login, and
`updateGraphicsRenderPreferences` persists under the account;
`LinkpointApp` has a "Graphics" button and sheet.
C21 (consumer — pbxproj): both new files appear in the
BuildFile, FileReference, Group-children, and Sources sections;
live max is `...60231`; no ID is reused or dangling.
C22 (consumer — scope): the iOS tree contains no asset-upload
symbols (`AssetUpload`, `WorldChatBar`, `LinkpointHaptics`),
no macOS code, and no base-seed change.
C23 (consumer — iOS mapping): `iosFramePacing` derives from
the integer vsync divisor; `DevicePowerState.current` reads
only `UIDevice` / `ProcessInfo` / `UIScreen`; the thermal
`serious`/`critical` mapping is labelled a Linkpoint choice.
C24 (consumer — brief-numbers trap): this spec states the
trunk CODE values (128 / 1000 / 1.25) govern and the brief's
160 / 1200 / 1.0x appear only in the F116.2 trap note; no iOS
constant carries a brief number.
