# Adaptive quality (DeltaFPS) — iOS parity spec (mirror cycle 142)

Target: linkpoint-pc remote main
`be19cf5b2f59a6ac32b029e919967e5f5f8ae925` (tree `ac5a4e02`,
parent `e044a8413030c150ffdeea85f3360728a9aa2185`), local twin
`c257520` (tree `ac5a4e02`). The pc commit is a 7-feature bundle
— this cycle mirrors ONLY the adaptive-quality (DeltaFPS) slice,
named fifth (slice 5). Slices 1–4 were mirrored in cycles
138–141; font scaling (slice 6) and O4 panel migrations + PANELS
launcher (slice 7) are NOT folded in — they queue for later
cycles.

The Windows leg (verify-only, source platform) delivers the
authoritative slice spec + vectors in its report. This spec pins
the slice from the PC diff itself; where the two disagree, the
diff wins. The Windows leg's report arrived during this leg and
was reconciled before landing: its controller/thresholds/goldens
match the diff exactly (no disagreement — nothing to override),
and its five flagged defects were dispositioned as D142.5
(no VRAM counter — already the design), D142.8 (ceiling
erosion — fixed, not copied), D142.9 (threading — documented
for the renderer leg), D142.10 (Battery Saver dead band —
documented), plus the custom-preset ceiling rule, which D142.8
also covers (a stored hand-picked ceiling survives slider
tweaks instead of falling back to Recommended).

## What the PC does

The official viewer's DeltaFPS work and Cool VL's low-VRAM
engineering share one idea: when the frame rate stays low,
quality steps DOWN on its own; when headroom returns, it steps
back UP — but never above the level the user chose. The PC
implements that decision as a pure controller plus wiring:

| PC piece | Location (twin `c257520`) | Behaviour |
|---|---|---|
| `PcAdaptiveQualityController` | `PcRenderOptimization.kt:646–705` | `evaluate(fps)` — see the rules below |
| `PcAdaptiveQualityDecision` | `PcRenderOptimization.kt:638–644` | `targetLevel: Int?` (nil = keep), `reason: String` |
| Thresholds / evidence | `PcRenderOptimization.kt:693–701` | LOW_FPS 24, HIGH_FPS 55, LOW_SAMPLES_TO_DROP 6, HIGH_SAMPLES_TO_RESTORE 20, COOLDOWN_SAMPLES 10, MIN_LEVEL 0 |
| `onFpsSample` hook | `View3DPanel.kt:252`, `:551` | `var onFpsSample: ((Int) -> Unit)?`, invoked with each computed FPS value (~2/sec, 500 ms window) |
| Controller field + checkbox | `Main.kt:1300–1301` | `private var adaptiveQuality: PcAdaptiveQualityController? = null` + `JCheckBox("Adaptive quality (auto-lower preset on sustained low FPS, restore on headroom)")` |
| Wiring | `Main.kt:3116–3117` | `panel3d.onFpsSample = { fps -> onAdaptiveFpsSample(fps) }` + `armAdaptiveQuality(AppConfig.load())` at 3D-view build |
| `armAdaptiveQuality` | `Main.kt:5107–5119` | Disabled → controller nil. Ceiling = `matchingPresetForBridge(config.toRenderSnapshot())?.level` or `PcGraphicsPreset.RECOMMENDED.level` (Mid, 2) when custom. An existing controller whose ceiling is unchanged is kept. |
| `onAdaptiveFpsSample` | `Main.kt:5121–5135` | Evaluates; on a decision, applies the preset snapshot (`applyGraphicsPresetSnapshot`, `byLevel(target)`) and re-pins `currentLevel = target` — applying rewrites the stored preset, which would otherwise raise the ceiling. |
| Manual preset | `Main.kt:5142` | `applyGraphicsPresetFromUi` calls `adaptiveQuality?.onUserPreset(preset.level)` — the picked preset becomes ceiling + current, counters reset. |
| Opt-in flag | `AppConfig.kt:276`, `:451`, `:552` | `adaptiveQualityEnabled: Boolean = false`, persisted as property `adaptive_quality_enabled`, round-trips through properties. |
| Preset ladder | `PcRenderOptimization.kt:61–165` | 7 levels: LOW 0, LOW_MID 1, MID 2, MID_HIGH 3, HIGH 4, HIGH_ULTRA 5, ULTRA 6; `RECOMMENDED = MID`; `byLevel` clamps. |

### The controller rules, verbatim

`evaluate(fps)`:

1. `fps <= 0` → `(null, "no sample")` — and the cooldown
   counter is NOT incremented.
2. `samplesSinceChange++` (starts at COOLDOWN_SAMPLES, so the
   first real sample can decide immediately).
3. `fps < 24` → lowSamples++, highSamples = 0; `fps > 55` →
   highSamples++, lowSamples = 0; otherwise both reset to 0.
   (24 and 55 themselves are the dead band — neither low nor
   high.)
4. `samplesSinceChange < 10` → `(null, "cooldown")`.
5. `lowSamples >= 6 && currentLevel > 0` → currentLevel--,
   lowSamples = 0, samplesSinceChange = 0,
   `(currentLevel, "sustained low fps (\(fps))")`.
6. `highSamples >= 20 && currentLevel < ceilingLevel` →
   currentLevel++, highSamples = 0, samplesSinceChange = 0,
   `(currentLevel, "sustained headroom (\(fps))")`.
7. Otherwise `(null, "holding")`.

`onUserPreset(level)`: ceiling = current = level, both counters
0, `samplesSinceChange = COOLDOWN_SAMPLES`.

### The PC's SelfTest goldens (pass 2, `SelfTest.kt`)

- V-P2-8 (`:17685–17691`): controller(ceiling 3), 60 samples of
  10 fps → drops in 1..3, `currentLevel == 0` (steps down one
  level at a time, never below LOW).
- V-P2-9 (`:17692–17700`): controller(ceiling 4, current 2), 80
  samples of 60 fps → restored == 2, `currentLevel == 4`
  (restores toward the ceiling, never above it); then
  `onUserPreset(1)` → ceiling == 1, current == 1; and
  `controller(ceiling 2).evaluate(0).targetLevel == null`.
- AppConfig vector (`:17794–17798`): `adaptiveQualityEnabled`
  defaults off and round-trips through properties.
- (15 pass-2 vectors total; the other 12 belong to the other
  bundle slices and are not this cycle's scope.)

## iOS mapping

| PC | iOS |
|---|---|
| `PcAdaptiveQualityDecision` | `AdaptiveQualityDecision` (`Linkpoint/AdaptiveQuality.swift`) — same two fields |
| `PcAdaptiveQualityController` | `AdaptiveQualityController` (`Linkpoint/AdaptiveQuality.swift`) — same constants, same `evaluate(fps:)` order, same reasons, same `onUserPreset(level:)` |
| `PcGraphicsPreset` ladder | `GraphicsPreset` (`Linkpoint/GraphicsRenderSettings.swift`) — already existed (0 Low … 6 Ultra, `RECOMMENDED = .mid`, `byLevel` clamps) |
| `AppConfig.adaptiveQualityEnabled` | `GraphicsRenderPreferences.adaptiveQualityEnabled` (`Linkpoint/GraphicsRenderSettings.swift`) — default `false`, same trunk key, persisted per account in the same UserDefaults JSON |
| `SessionWindow.adaptiveQuality` + `armAdaptiveQuality` | `SessionBridge.adaptiveQualitySession` (`AdaptiveQualitySession`) + `SessionBridge.armAdaptiveQuality()` — armed at login prefs load and on every manual settings commit; ceiling prefers the stored hand-picked ceiling (D142.8), then the matched preset, then Recommended |
| `onAdaptiveFpsSample` | `SessionBridge.feedAdaptiveFpsSample(_:)` + `applyAdaptivePreset(_:reason:)` — feeds the session, applies a decided step without re-arming |
| `JCheckBox` in graphics settings | SwiftUI Toggle "Adaptive quality" in `GraphicsSettingsView` (Adaptive Quality (DeltaFPS) section) + status line reading `bridge.adaptiveQualityStatus` |
| `applyGraphicsPresetFromUi` re-pin | `SessionBridge.noteUserPreset(_:)` — called by the view after a tier-chip tap, a slider commit to an exact preset, and Reset to Recommended |
| `View3DPanel.onFpsSample` | `AdaptiveQualitySession.feed(fps:)` — the seam; see D142.3 |

## Decisions

- **D142.1 — Verbatim controller.** The Swift controller copies
  the PC logic statement for statement, including the
  `fps <= 0` early return without incrementing the cooldown
  counter, the dead band at exactly 24/55, and the reason
  strings. The Python mirrors in vectors.py (R51i) run the PC
  goldens against a transliteration of the same logic.
- **D142.2 — Ceiling rule.** `armAdaptiveQuality` takes the
  ceiling from `WorldRenderOptimization.matchingPreset(snapshot)`
  or `GraphicsPreset.recommended` (Mid, level 2) when the
  settings are custom — the PC's `?: RECOMMENDED.level` rule,
  with the iOS snapshot (bridge shadow detail + glow) that the
  settings view already uses for preset matching.
- **D142.3 — Sampler unwired, honestly.** The Metal world view
  does not exist yet (O116.5), so NOTHING calls
  `feedAdaptiveFpsSample` today: the session arms at the ceiling
  and the applied level never moves. No frame rate is guessed,
  no sampler is fabricated, and the status line says it is
  waiting for frame-rate samples. The feed cadence is pinned
  for the renderer leg: ~2/sec, the PC `onFpsSample` cadence.
- **D142.4 — Manual preset re-pins; saved presets do not.** A
  tier-chip tap, a slider commit, and Reset to Recommended all
  call `noteUserPreset` (the PC `applyGraphicsPresetFromUi`
  re-pin). Applying a *saved* preset (a snapshot, not a preset)
  re-arms only via the settings commit — the PC has no
  equivalent call there, and none is invented.
- **D142.5 — No VRAM counter.** There is no separate VRAM
  counter on iOS, exactly as on PC: the preset ladder itself is
  the texture/VRAM discipline — every step down lowers draw
  distance, object budget and LOD together.
- **D142.6 — Adaptive apply does not re-arm.** Applying a step
  persists the preset's fields but does not call `arm`, so the
  ceiling stays the user's original preset — the PC's re-pin of
  `currentLevel` after applying, expressed the iOS way (the
  session already holds the level; re-arming would collapse the
  ceiling to the stepped-down level).
- **D142.7 — Old stored JSON still loads.** Adding
  `adaptiveQualityEnabled` (and the optional
  `adaptiveQualityCeilingLevel`) to the Codable
  `GraphicsRenderPreferences` is backward-compatible: Swift's
  synthesized decoder uses `decodeIfPresent` for
  default-valued properties, so a stored JSON without the keys
  decodes with the defaults (`false` / `nil`) and `clamped()`
  on load. No migration, no wipe of existing graphics prefs.
- **D142.8 — Ceiling stored, not re-derived (the Windows leg's
  CEILING EROSION flag).** The Windows leg's cycle-142 spec
  flags a PC defect NOT to copy blindly: applying an adaptive
  step persists the lowered preset, so re-deriving the ceiling
  from the applied fields ratchets it down across sessions. iOS
  stores the ceiling separately —
  `GraphicsRenderPreferences.adaptiveQualityCeilingLevel`, an
  optional preset level written ONLY by
  `SessionBridge.noteUserPreset` (a hand-picked preset) and
  never by an adaptive step. `armAdaptiveQuality` prefers it,
  then the matched preset, then Recommended. A user who never
  picked a preset gets the PC rule unchanged (matched or
  Recommended). Within a session the controller also survives
  re-arms unchanged when the ceiling is unchanged (D142.6).
- **D142.9 — Threading (Windows leg's flag #3).** The PC
  controller is unsynchronised across the render thread
  (`evaluate`) and the EDT (`onUserPreset` / re-pin), and this
  session copies that shape. No live race exists today —
  nothing feeds samples — but the renderer leg MUST feed
  samples and manual picks from one thread (main) when it
  wires `feedAdaptiveFpsSample`; the seam documents it.
- **D142.10 — Battery Saver makes adaptive inert (Windows leg's
  flag #5).** Battery Saver caps FPS at 30, which sits inside
  the 24–55 dead band, so with Battery Saver on, adaptive
  quality can neither drop nor restore. This is PC behaviour
  too, not an iOS invention — recorded here so nobody "fixes"
  the dead band to chase it.

## Verification

- R51i targeted tree-mode (vectors.py `run_r51_ios_pr142` +
  `run_r51_ios_tree`): PC target pins (parent/tree/stats/13
  files/slice +/-), trunk rules from the fetched
  `PcRenderOptimization.kt` + `SelfTest.kt` blobs, Swift source
  pins, Python mirrors of the controller running the PC goldens
  (V-P2-8, V-P2-9, AppConfig round-trip), Swift balance checks.
- R51i record-tree `--landed` (vectors.py
  `run_r51_ios_landed`): 5 remote blobs + 6 chain checks, run
  against the follow-up tree created by the API before the ref
  PATCH.
- pbxproj referentially validated (new file
  `AdaptiveQuality.swift`, ids `...60265`/`...60266`, next claim
  block).
- Local OpenSim answering (HTTP 404 = grid listening) — no live
  leg exists for this slice (no renderer, no FPS feed).
- Disk 64 GB free at cycle start — above the 55 GB floor;
  source-only, no downloads.

## Still open

- Apple proof: no Xcode/swiftc on this VM — first Xcode build
  must compile `AdaptiveQuality.swift` + the bridge/view edits
  and confirm the new Toggle renders.
- Renderer leg: wire `feedAdaptiveFpsSample` from the Metal
  world view's frame loop (~2/sec computed FPS, the PC
  `onFpsSample` cadence) — until then the level stays at the
  user's preset.
- Live leg: sustained-low-FPS step-down + headroom restore on a
  real device, in a busy region, once the feed exists.
- The remaining be19cf5b slices: font scaling (slice 6) and O4
  panel migrations + PANELS launcher (slice 7) queue for later
  cycles.
