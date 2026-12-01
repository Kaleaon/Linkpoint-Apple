# LOD UI — iOS shell-side piece (design §6)

Mirror cycle 14, 2026-11-30. The SwiftUI LOD settings section +
debug overlay from the LOD UI spec (`lod-ui-spec.md`, Windows
session 167, COMPLETE ~23:45 CST): the shell UI layer on top of
the cycle-13 iOS LOD piece (`MeshLod.swift` + SessionBridge Mesh
LOD section — `lodFactor` default 1.0, `selectMeshLod` /
`requestMeshLod` / `peekMeshLod`, published `meshLodCount` /
`meshLodFailedCount`; remote `1345eda0`).

## What landed on iOS

- `Linkpoint/LodPreferences.swift` (new, pure Swift, Foundation
  only): `LodPreferences` — the three persisted prefs of the
  Settings LOD section (`lodFactor` default 1.0, `drawDistance`
  default 192 m, `showLodDebug` default off) + the constants
  (`minLodFactor` 0.01, `maxLodFactor` 4.0 — a Linkpoint choice,
  O-LOD-UI-1; `defaultAvatarLodFactor` 0.5 shown-only, NOT
  persisted; draw-distance range 16–512 m, Linkpoint choice,
  G-LOD-9) + `clamped()` + per-account UserDefaults persistence
  (the shell's settings-store pattern — see O-LOD-UI-4).
- `Linkpoint/LodDebugOverlay.swift` (new, SwiftUI): `LodSelectedObject`
  / `LodHistogram` / `LodDebugSnapshot` (the renderer's snapshot,
  nil = no frame yet) + `LodDebugFormat` (pure formatting: detail
  number only, distance 1 decimal, radius 2 decimals, tan 4
  decimals, lodFactor 2 decimals, histogram strip "N · N · N · N")
  + `LodDebugOverlayView` ("MESH LOD" title, histogram strip,
  per-selected-object card, 1 Hz poll timer).
- `Linkpoint/LodSettingsView.swift` (new, SwiftUI): the Settings
  LOD section (SETTINGS · 4030) — lodFactor slider 0.01–4.0 with
  2-decimal readout + RESET to 1.0, DISABLED avatar LOD factor
  control (0.5 shown, honest line), draw-distance slider 16–512 m
  with the frustum help line, showLodDebug toggle (default OFF),
  and the debug overlay shown below while the toggle is on.
- `Linkpoint/SessionBridge.swift`: `lodFactor` is now `@Published`
  + `@Published drawDistance` / `showLodDebug` /
  `lodDebugSnapshot` + `lodAccount`; `applyLodPreferences` /
  `updateLodPreferences` / `setLodFactor` / `resetLodFactor` /
  `setDrawDistance` / `setShowLodDebug` / `currentLodPreferences`;
  prefs loaded at login before the world view can meet the
  renderer, account binding dropped + snapshot cleared at logout;
  `refreshLodDebugSnapshot()` (feed point — no renderer histogram
  yet) + `noteLodDebugSnapshot(_:)` (renderer feed point) +
  `clearLodDebugSnapshot()`; header note.
- `Linkpoint/LinkpointApp.swift`: "LOD" button in `ConnectedView`
  + `.sheet` presenting `LodSettingsView`.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`: 3 new sources,
  21 total.
- README status updated.

## Source surface (LOD UI spec, session 167)

| Spec item | Spec § | iOS mirror |
|---|---|---|
| lodFactor slider 0.01–4.0, default 1.0, RESET → 1.0 | §3.1 | `LodSettingsView` slider + RESET button; `LodPreferences.maxLodFactor` 4.0 (Linkpoint choice, O-LOD-UI-1) |
| Avatar LOD factor DISABLED, "Avatar LOD is not modelled yet", default 0.5 shown, NOT wired, NOT persisted | §3.2 | `LodSettingsView` disabled slider; `defaultAvatarLodFactor` shown-only |
| Draw-distance slider 16–512 m, default 192, "Distance cull only — frustum culling is a later chunk" | §3.3 | `LodSettingsView` slider; `LodPreferences` 16/192/512 |
| No Quality Preset, no texture-discards control, no per-object LOD override | §3.4 | Section footer states the absence |
| showLodDebug toggle, default OFF, one value in Settings + (iOS: no GFX strip yet) | §4.1 | `LodSettingsView` toggle; `showLodDebug` in `LodPreferences` |
| Telemetry verbosity does NOT toggle the overlay | §4.1 | Help line in the toggle section |
| Per-selected-object card: LOD detail + name, distance 1 dp, radius 2 dp, tan 4 dp, lodFactor 2 dp | §4.2 | `LodDebugOverlayView` + `LodDebugFormat`; "No selection" until selection exists (G-LOD-4) |
| Detail NUMBER only until lodName strings pinned | §4.2 / O-LOD-UI-2 | `detailLabel` returns "LOD 2" — no name shown, no side "fixed" |
| Histogram strip "lowest N · low N · medium N · high_lod N", DRAWN only, 1 Hz poll, "—" before first frame, zeros as 0 | §4.3 | `histogramStrip`; 1 s `Timer` in the overlay view; nil snapshot → "—" |
| Overlay displays the renderer's resolved detail + reported inputs, NEVER recomputes (K-LOD-3); "—" for unreported inputs | §4.2 / K-LOD-3 | Snapshot model carries optionals; formatter renders "—"; no resolver call in the overlay |
| No click-to-force-LOD, no tan/threshold editing, mesh LOD only ("MESH LOD") | §4.4 | View is display-only; title "MESH LOD" |
| Persist `renderVolumeLodFactor` / `drawDistance` / `showLodDebug` in the shell settings store; histogram + selected are session state, never persisted | §7 | `LodPreferences` UserDefaults; snapshot cleared on logout |
| Resolver contract §5 (tan formula, 0.01 rounding, thresholds, degenerate inputs) | §5 | Already landed in cycle 13 (`MeshLod.selectDetail`); display vectors re-asserted below |
| C-ABI surface `lp_lod_json` / `lp_set_lod_factor` / `lp_set_draw_distance` | §6 | NOT proposed here — no C-ABI claim in this cycle (base-seed flag-blocked, U-62 in flight); the shell owns the values today, TODO(first-Xcode-build) pins in code |

## The rule, verbatim (spec §5, as the UI sees it)

`tan = (lodFactor * radius) / distance`, `radius = 0.5·|scale|`,
`lodFactor` default 1.0. `tan` is rounded to 0.01 (half away
from zero) BEFORE the threshold test. Thresholds: ≤ 0.03 → 0;
≤ 0.06 → 1; ≤ 0.24 → 2; else 3. No hysteresis. Degenerate
inputs: distance ≤ 0 / NaN → detail 3; radius ≤ 0 → detail 0.
Draw distance is NOT lodFactor (K-LOD-2). The overlay never
recomputes detail in the shell (K-LOD-3).

## Test vectors (display)

Verified by a Python transliteration of the exact Swift
formatting logic (`hidden_files/test-vectors/cycle14-ios-lod-ui-vectors.py`):

- **D1 — T11 overlay display check (canned payload).** Histogram
  {12, 40, 88, 5} + selected {detail 2, d 4.17, r 1.0, tan 0.2398}
  → strip "12 · 40 · 88 · 5", distance "4.2 m", radius "1.00 m",
  tan "0.2398", lodFactor "1.00". The detail renders as "LOD 2"
  (number only — the "medium" name half of T11 is pending the
  O-LOD-UI-2 pin; the UI does not invent it). Resolver agreement:
  tan 0.2398 rounds to 0.24 → detail 2, so the card and the
  resolver agree on the canned payload.
- **D2 — "—" before the first frame.** Nil snapshot → strip "—",
  card "No selection". Zeros are 0, never "—": histogram
  {0, 0, 0, 0} → "0 · 0 · 0 · 0".
- **D3 — "—" per unreported input.** Selected {detail 3, all
  inputs nil} → distance/radius/tan/lodFactor all "—", detail
  still "LOD 3" (the renderer resolved it; the inputs are what
  it cannot report).
- **D4 — formatting edges.** Distance 0.04 → "0.0 m" (1 dp);
  radius 0.125 → "0.12 m" (2 dp — exact binary half, rounds to
  even, same in Swift `%.2f` and the Python transliteration);
  tan 0.00004 → "0.0000"; lodFactor 4.0 → "4.00"; lodFactor
  0.01 → "0.01". (Float32 note: a radius of 0.005 would render
  "0.00 m" in Swift, because Float32 0.005 is 0.0049999… — the
  transliteration emulates Float32 so the check is exact.)
- **D5 — prefs clamping.** lodFactor 0.0 → 0.01; 9.9 → 4.0
  (Linkpoint cap); drawDistance 0 → 16; 999 → 512; defaults
  (1.0, 192, off) survive a round trip; avatar 0.5 is NOT in
  the persisted value.
- **D6 — resolver re-assert (display agreement).** T5 pair:
  d=29 → detail 0, d=28 → detail 1 (rounding flips the detail);
  T4 boundary: d=4.17, r=1.0 → detail 2; T10 degenerate: d=0 →
  3, r=0 → 0. (Full resolver vectors were verified in cycle 13;
  these are the display-agreement subset.)

## iOS parameters (translation, never a copy of WinUI 3)

- Touch input, single-window phone/tablet form factor, safe
  areas: full-width sliders with large tap targets, Dynamic
  Type text, VoiceOver labels on every control, sheet
  presentation (swipe-down dismisses; every edit is saved
  immediately, so there is no draft to lose — unlike the camera
  floater's edit-cancel draft).
- No unified Settings screen in the iOS shell yet: the LOD
  section lives as its own sheet from the connected view (the
  Camera / Text Mode pattern). A unified Settings screen is the
  follow-up that hosts this section under SETTINGS · 4030.
- No 3D-view GFX strip on iOS yet: the Settings toggle is the
  only `showLodDebug` control until the world view lands.
- The overlay is shown inside the settings sheet while the
  toggle is on — labelled as not attached to a live 3D view.
  It is a component awaiting its view, not a live surface.

## Honest gaps (recorded, not hidden)

- **No Filament world view yet** — the overlay component exists
  but is NOT attached to a live 3D view; the per-object card
  shows "No selection" until selection exists (G-LOD-4).
- **No renderer histogram feed yet** — `refreshLodDebugSnapshot`
  is a feed point; the strip stays "—" until the renderer feeds
  a snapshot (O-LOD-UI-3). The draw-signature LOD carriage is
  per object (via `selectMeshLod`), not a counted histogram.
- **lodName strings UNPINNED (O-LOD-UI-2)** — the card shows the
  detail number only. Neither the s235 capture ("lowest/low/
  medium/high_lod") nor the Windows SelfTest ("lowest_lod"/
  "high_lod") is "fixed" here.
- **MAX_LOD_FACTOR UNPINNED (O-LOD-UI-1)** — slider caps at 4.0
  as a Linkpoint choice, labelled so.
- **Pref scope UNDECIDED (O-LOD-UI-4)** — per-account UserDefaults
  is the shell's existing settings-store pattern, not a scope
  decision; only the key changes if Joe decides per-machine.
- **Histogram poll cost unmeasured (G-LOD-11)** — 1 Hz assumed.
- **No C-ABI surface yet (§6)** — `lp_set_lod_factor` /
  `lp_set_draw_distance` / `lp_lod_json` are not proposed here;
  the shell owns the values today. The C-ABI claim is a later
  chunk (base-seed flag-blocked this cycle, U-62 in flight).
- **No Xcode compile here** — `Slider` + `.onChange` + `Timer`
  shapes, `@Published` wiring, and the XCFramework link are
  TODO(first-Xcode-build) pins. Apple proof pending.
- **No live login leg** — the shell code has never compiled, and
  the core's own live leg covers the verbs. No live LOD
  observation exists yet on any platform (spec §8.5).

## Verification (this cycle)

- All 21 Swift files brace/paren/bracket-balanced by the proper
  scanner (strings with interpolation + comments handled;
  `hidden_files/test-vectors/cycle14-ios-check.py`).
- pbxproj referentially validated — all Swift files on disk have
  refs + build files (21 sources).
- Display vectors D1–D6 verified numerically by a Python
  transliteration of the exact Swift logic
  (`hidden_files/test-vectors/cycle14-ios-lod-ui-vectors.py`).
- Local OpenSim answering on `http://127.0.0.1:9000/` (HTTP 404 =
  grid listening); no live login leg — Joe-gated.
