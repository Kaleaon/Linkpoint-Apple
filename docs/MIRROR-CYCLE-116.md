# Mirror cycle 116 — iOS leg — render settings (Android `6bb511b5`, render-settings half)

Target: Linkpoint-Android remote main `6bb511b5`
(tree `c10fd43f`, parent `d7fb4747`, committed
2026-12-03T22:08:01Z = 16:08:01 CST) — "feat: add asset upload
workflow and render settings". This cycle mirrors ONLY the
RENDER SETTINGS half. The asset-upload half, haptics, the world
chat bar, and the misc UI touches in the same trunk commit are
queued for later cycles. `SettingsThemeStyle.kt` (+354) is NOT
re-mirrored — covered by the cycle-115 equivalents.
Trunk source (SHA-verified by recomputing the git blob hash of
the fetched content — the compare `d7fb4747...6bb511b5` is
exactly 1 commit, 51 files +11,292/−1,058): `Prefs.kt` (blob
`0f5942f8…`, 22,138 bytes, render keys +112/−6),
`GraphicsSettingsSection.kt` (blob `6c2c1acc…`, 30,203 bytes,
+625), `WorldRenderOptimization.kt` (blob `6806e6f1…`, 21,222
bytes, +543), `AdaptiveVSyncController.kt` (blob `54076733…`,
14,893 bytes, +357), `DevicePowerDisplayMonitor.kt` (blob
`dcf4f7cd…`, 8,226 bytes, +203), `WorldRenderer.kt` (blob
`390573c0…`, 142,507 bytes, +629/−72), tests
`WorldRenderOptimizationTest.kt` (blob `9b489e0e…`, 14,703
bytes, +271, 10 @Test) +
`AdaptiveVSyncControllerTest.kt` (blob `4265ef6a…`, 8,159
bytes, +192, 6 @Test). `PredictiveTexturePreloader.kt` (blob
`a75463f1…`, 22,957 bytes) read as supporting evidence for the
pref only. Tests on the trunk: 16 @Test methods (10 + 6),
transliterated as vectors C1–C24 in
`docs/RENDER-SETTINGS-IOS.md`. Full parity spec:
`docs/RENDER-SETTINGS-IOS.md`.

## Push

- Parent (cycle-115 head): `ff25f53d` (local HEAD
  `5bc4028`, tree `67f56fe3`)
- Code: `4d99966465a195449f9a80cbdc4f990a7c07dfdb` (local
  `b2d49980b45e2c05d1b6b3c8cf73f4c29742606f`, tree
  `b5a9f046ea766563ef9f5f131263b355ea55db3d`)
- Record: `0d15110a2200d7e42e770a688c34766f121ac71b` (local
  `62cce96e6faf850b2e110b2527f87d7bd1d0e17e`, tree
  `0ddafde9bd54399c1d310b5319b993bd9b4c8344`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/GraphicsRenderSettings.swift` (NEW) — the model:
  `GraphicsPreset` (7 SL-standard presets, trunk values
  verbatim, RECOMMENDED = Mid, `byKey("balanced")` = Mid),
  `GraphicsQualitySnapshot` (+ `clamped()` /
  `approxEquals()`), `SavedGraphicsPreset` +
  `SavedGraphicsPresetCodec` (JSON wire keys verbatim,
  max 12, names sanitized to 32 chars, decode fail-open),
  `WorldRenderOptimization` (clamps 32–512 m / 300–2500 /
  0.5–4.0x, dynamic-resolution min-scale tiers, resolution
  profile, 30 FPS frame gate, preset matching / nearest
  level, streaming tiers, sync intervals),
  `VSyncMode` (adaptive / strict / low_latency, default
  adaptive, unknown keys fall back to adaptive) +
  `DevicePowerState` (iOS snapshot from `UIDevice` /
  `ProcessInfo` / `UIScreen` — real iOS APIs only) +
  `VSyncDecision` (+ `iosFramePacing` CADisplayLink mapping)
  + `AdaptiveVSyncController` (resolve + hysteresis +
  frame gate), `GraphicsRenderPreferences` (the 9 trunk
  `Prefs` render keys, trunk defaults, per-account
  UserDefaults JSON blob `linkpoint.graphicsRender.<grid>:
  <name>`).
- `Linkpoint/GraphicsSettingsView.swift` (NEW) — the Graphics
  & Quality SwiftUI sheet: Battery Saver toggle, V-Sync
  segmented picker + live summary, Quality & Speed slider
  0–6 + 7 tier chips ("High+" for High-Ultra), saved presets
  (save dialog / load / delete, cap 12), draw-distance
  slider (32–512), max-objects slider (300–2500),
  dynamic-resolution toggle (disabled while Battery Saver
  is on), predictive preloading toggle, LOD slider
  (0.5–4.0x), DISABLED haptics toggle with the honest line,
  Reset to Recommended (Mid).
- `Linkpoint/SessionBridge.swift` (+34) — bridge publishes
  `graphicsRenderPreferences`, loads them at login, and
  `updateGraphicsRenderPreferences` persists under the
  account. No renderer application yet — the Metal world
  view does not exist (O116.5).
- `Linkpoint/LinkpointApp.swift` (+8) — "Graphics" button +
  sheet.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8) —
  both new files (live max `...60231`).
- `docs/RENDER-SETTINGS-IOS.md` (NEW) — the render-settings
  parity spec (F116/D116/O116, test vectors C1–C24).
- `docs/MIRROR-CYCLE-116.md` (this file) — the cycle
  record.
- `vectors.py` (Apple goal hidden_files, extended in
  place — not a repo file) — R33: target commit pin, trunk
  blob pins, trunk rule pins, the 16 trunk tests
  transliterated as Python mirrors + the consumer vectors
  C1–C24 + source pins, balance scan, pbxproj validation;
  R3/R4 re-pinned to cycle 116 (swift count 119, live max
  `...60231`, SessionBridge 7559 lines, LinkpointApp 420).

## Findings

- F116.1 trunk rule pinned from the fetched blobs (7 presets,
  clamps, min-scale tiers, Battery Saver 50%–72% + 30 FPS,
  V-Sync modes + fallback, codec v1 max 12 / fail-open,
  frame gate with 2 ms tolerance + cubemap bypass).
- F116.2 BRIEF-NUMBERS TRAP: the coordinator brief states
  draw 64–256 m default 160, objects 300–2000 default 1200,
  LOD 0.5–2.0x default 1.0x — the fetched trunk CODE says
  32–512 m default 128, 300–2500 default 1000, 0.5–4.0x
  default 1.25. The code governs; this cycle implements the
  code values and pins the discrepancy in the spec so no
  later cycle "fixes" the code to the brief.
- F116.3 `LodPreferences` conflict (viewer defaults 192 m /
  1.0x) documented, not merged — the renderer leg picks one
  source of truth (O116.1).
- F116.4 battery-saver vs dynamic-resolution interaction
  carried as a documented rule (the toggle shows
  managed-by-Battery-Saver while it is on).
- F116.5 vsync fallback on unknown keys carried
  (Adaptive, never stranded).
- F116.6 preset-codec versioning / fail-open carried (the
  version lives in the key `saved_graphics_presets_v1`).
- F116.7 WorldRenderer hooks read, not ported — no iOS
  consumer yet (O116.5).
- F116.8 trunk tests are real unit tests (10 + 6 @Test),
  transliterated as vectors; `shouldCastShadows` and the
  GPU-skinning gates have no iOS equivalent and are pinned
  as documented absences (C4, C10).
- F116.9 iOS power snapshot uses only real iOS APIs; the
  thermal mapping (serious/critical → throttling) is a
  labelled Linkpoint choice (O116.4).
- F116.10 V-Sync iOS mapping documented, not claimed — no
  Metal vsync semantic is asserted (O116.5).
- F116.11 haptics: pref key only, toggle disabled, O115.1
  stands.
- F116.12 no base-seed touch (U-67 in flight), no WORK-QUEUE
  claim, no macOS code, no asset-upload symbols; s287
  honoured (PR #6 never fetched); disk 53 GB, BELOW the
  55 GB floor — no downloads, trunk blobs via the GitHub API
  only (already reported once — do not re-report).

## Verification

- Vectors: tree `1680 passed, 0 failed, 1 pending`
  (vectors.py R33, run before the push; the 1 pending is the
  standing superseded R7 pin, same class as cycle 115's);
  `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file touched
  (vectors.py R33T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live max
  `...60231`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.

## Still open

- Cycle 116 close (coordinator's).
- O116.1–O116.8 (carried); O115.1–O115.5; O112.1–O112.6;
  O111.1–O111.6; O110.1–O110.5; O105.1–O105.6;
  O104.1–O104.5; O97.1–O97.6; O96.1–O96.6; O95.1–O95.6;
  O92.2–O92.4; O87-4…O87-7; O90.1–O90.6; BF-89-1 +
  BF-87-1/2 + BF-85-1; O-SD-1/O-SD-2; O-MS-1/O-MS-2.
- First Xcode build + Simulator/device leg.
- macOS cycle-88 record `c40ef47` still stranded
  locally (branch `stranded-c88-record`), recovery
  conditional on Joe's go-ahead.
- U-67 IN PROGRESS (base-seed, NOT landed).
