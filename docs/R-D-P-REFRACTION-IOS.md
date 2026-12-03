# R/D/P refraction resolution — iOS parity spec (mirror cycle 112)

Target: Linkpoint-Android remote main `d7fb4747`
(tree `da2c1c12`, parent `09a2beda`, committed
2026-12-03T20:41:11Z = 14:41:11 CST) — "feat(water):
R/D/P refraction resolution — :core contract for the
screen-sample pass". The trunk's R/D/P rule (spec §3
keys R/D/P plus the refraction scales a/b; Phase 5
track, step (c)+(d)): mode R (default SIMPLE), active
offset scale a above / b below by eye side, depth D
(default 1.0 m), dispersion P (channel scales
1+P/1/1−P) and the IOR eta (1/1.33, IOR mode only).
Trunk source (SHA-verified by recomputing the git
blob hash of the fetched content — the compare
`09a2beda...d7fb4747` is exactly 1 commit, 3 files
+210/−2): core `WaterPrimRefraction.kt` (blob
`a255a7eb…`, 4,769 bytes, +99/−0, new), core
`WaterPrimRender.kt` (blob `90851560…`, 26,174 bytes,
+4/−2), test `WaterPrimRefractionTest.kt` (blob
`88f27b1e…`, 4,056 bytes, +107/−0, new, exactly 10
`@Test` methods). Tests on the trunk:
`WaterPrimRefractionTest` 10/10 (new) + 165 core +
50 material tests + WORLD COMPILE OK. Unverified
until a device/CI run proves it, on the trunk as on
iOS — and no shell has drawn a live refraction leg on
screen yet. Full record: `docs/MIRROR-CYCLE-112.md`.

## What landed on iOS this cycle (cycle 112)

- `Linkpoint/WaterPrimRefraction.swift` (NEW) — the
  Swift mirror of the trunk `WaterPrimRefraction`:
  `ior` (1.33), `defaultDepthMeters` (1.0),
  `RefractionPlan` (mode, offsetScale, depthMeters,
  dispersion, eta, channelScales), `resolve` (mode
  nil → SIMPLE; p clamped 0–1; offset scale from the
  eye side, clamped 0–3; depth nil → 1.0, clamped
  0.1–50; eta 1/1.33 in IOR mode, nil in SIMPLE;
  channel scales (1+p, 1, 1−p)), and the per-sync
  feed `plan(for:eyeBelowWater:)` from a prim's
  already-resolved params. Pure Swift — no Filament,
  no UIKit.
- `Linkpoint/WaterPrimRender.swift` — the
  `WaterPrimResolvedParams` KDoc now records R/D/P/a/b
  as resolved by `WaterPrimRefraction` into the plan
  the screen-sample pass will consume (contract-only —
  water.mat has no consumer for them yet), mirroring
  the trunk's `WaterPrimRender.kt` +4/−2.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` —
  `WaterPrimRefraction.swift` wired (`...60226` build
  / `...60227` ref; live max now `...60227`).
- `docs/R-D-P-REFRACTION-IOS.md` (this file) — the
  R/D/P parity spec (F112/D112/O112, test vectors
  R1–R20).

## Decisions (D112)

- **D112.1** — R/D/P is pinned as a CONTRACT (a pure
  resolver), not a shader. The trunk has no screen
  sample and no render-target pass, and neither does
  iOS; the resolver is what the future screen-sample
  pass implements. Nothing in this cycle draws
  refraction, and the docs say so in the same breath
  as the resolver.
- **D112.2** — The Swift mirror keeps the trunk's
  names and semantics exactly: `ior`,
  `defaultDepthMeters`, `RefractionPlan`,
  `resolve(refractionAbove:refractionBelow:mode:
  depth:dispersion:eyeBelowWater:)`. The one
  deliberate rename is the enum: the trunk's
  `RefractionMode.IOR/SIMPLE` is iOS's existing
  `WaterPrimRefractionMode.ior/.simple` (parsed in
  `WaterPrim.swift` since before this cycle) — the
  resolver takes the iOS type, not a second enum.
- **D112.3** — The per-sync feed shape is
  `plan(for:eyeBelowWater:)` on the already-resolved
  params. No renderer struct change: the trunk wired
  nothing into its renderer either (its
  `WaterPrimRenderer.kt` is untouched in d7fb4747),
  and there is no material uniform to set — the
  underwater uniforms are for the fog, not for the
  surface refraction plan. When the pass lands it
  calls this feed once per sync per prim.
- **D112.4** — The KDoc records R/D/P as
  resolved-by-resolver (contract-only), not consumed.
  The trunk's KDoc says the same; the iOS KDoc
  mirrors the trunk's wording, not the cycle-111
  "pass through as-is" line it replaces.
- **D112.5** — iOS parameters: nothing in this chunk
  touches UI, input, or lifecycle — it is pure model
  + seam. When the screen-sample pass lands it runs
  on the single phone/tablet window, touch input,
  safe areas, and iOS entitlements/sandbox as usual;
  the pass samples the scene behind the water on
  that one window, never a second window.
- **D112.6** — The resolver coerces to the spec
  ranges as well as the parser does (the trunk's
  choice, ported verbatim), so it is safe on raw
  floats passed by a direct caller. The parser's
  clamps stay the first line of defence.

## Findings (F112)

- **F112.1** — The trunk R/D/P rule, pinned from the
  fetched `WaterPrimRefraction.kt` (blob `a255a7eb…`,
  4,769 bytes, SHA-verified): R default SIMPLE; IOR
  eta 1/1.33, SIMPLE eta nil; a/b 0–3 with the eye
  side picking which is active; D 0.1–50 m, default
  1.0 (the spec gives no default and EEP has none —
  1.0 m is the trunk's shallow-water default, a trunk
  choice ported as a model fact); P 0–1, channel
  scales (1+P, 1, 1−P); EEP defaults a 0.0299 / b
  0.2 (from eep.ts, quoted in the trunk test).
- **F112.2** — Scope, proven by grep on the trunk
  blobs at d7fb4747, not assumed: water.mat (blob
  `d7b21dda…`, 22,874 bytes) and underwater.mat (blob
  `b04a2dce…`, 6,247 bytes — the cycle-111 one, pinned
  by R30) contain ZERO "refraction" mentions at
  d7fb4747 — no consumer for R/D/P/a/b in either
  material today. The trunk commit message's "no
  RenderTarget / readPixels anywhere in app/ or
  core/" is the trunk's stated scope, recorded as
  such; the .mat grep is the independently verified
  half.
- **F112.3** — The trunk's `WaterPrimRender.kt`
  change is KDoc-only (+4/−2, blob `90851560…`,
  26,174 bytes): "R/D/P/a/b are resolved by
  WaterPrimRefraction into the refraction plan the
  screen-sample pass will consume — water.mat has no
  consumer for them yet (the trunk has no screen
  sample), and they are recorded here so the renderer
  can grow into them without a second parse."
  `ResolvedWaterParams` carries `refractionMode` /
  `refractionDepth` / `dispersion` (nullable, lines
  110–112) beside the resolved `refractionAbove` /
  `refractionBelow` (lines 106–107), resolved
  description-over-EEP at lines 497–503 — exactly
  the shape iOS already has.
- **F112.4** — iOS already parses R/D/P/a/b
  (`WaterPrim.swift:193–209`) and carries them on
  `ResolvedWaterParams` (`WaterPrimRender.swift:
  376–382`, resolved at :928–934) — wired in, not
  re-parsed. The parser clamps match the trunk's:
  a/b 0–3, D 0.1–50, P 0–1; R `i` → `.ior`, `s` →
  `.simple`, anything else ignored.
- **F112.5** — Defaults are no-change defaults: no
  keys → SIMPLE, the EEP scales (0.0299 above / 0.2
  below), depth 1.0 m, P 0, eta nil, channel scales
  (1, 1, 1) — a prim without R/D/P renders exactly
  as before, and the plan for it is the identity
  plan the first render-target pass can draw.
- **F112.6** — The eye side is a caller input, not
  a stored field: `eyeBelowWater` picks `b` below
  and `a` above. On iOS the renderer entry already
  knows whether the eye is inside a prim's volume
  (`WaterPrimRendererEntry.isEyeInsideVolume`); the
  pass will feed that signal in when it lands. The
  resolver itself takes a Bool and stays pure.
- **F112.7** — P = 1 is the full split: red samples
  at twice the offset, blue at zero, green at one —
  (2, 1, 0). P = 0 samples all channels at the same
  offset. The green channel is always 1: dispersion
  never moves green, only spreads red and blue
  around it.
- **F112.8** — The trunk test's 10 methods are all
  transliterated (R1–R10 below); the consumer
  vectors R11–R20 pin the feed, the identity plan,
  the full split, and the no-consumer scope.
- **F112.9** — No base-seed touch (U-67 in flight
  there), no WORK-QUEUE claim — no base work in
  this cycle. s287 honoured (PR #6 never fetched).
  Disk 53 GB, BELOW the 55 GB floor — no downloads
  of any kind; trunk blobs read via the GitHub API
  only (already reported once — do not re-report).

## Divergences (D112, recorded not papered over)

- **Div-1** — The iOS KDoc edit is +1 line net (the
  trunk's is +2): the iOS wording wraps one line
  tighter. The meaning is identical and the R31
  check pins the iOS text, not the trunk's line
  delta.
- **Div-2** — The trunk's `RefractionPlan` is a
  Kotlin `data class` with a `FloatArray`; iOS uses
  a Swift struct with `[Float]` and synthesised
  `Equatable`. Same fields, same order, same
  semantics.
- **Div-3** — The trunk test asserts with JUnit
  (`assertEquals` / `assertArrayEquals` / `assertNull`
  at 1e-6); iOS has no XCTest run in this sandbox
  (no Xcode), so the vectors live in vectors.py
  (R31) as the runnable pin, mirroring the trunk
  assertions numerically.

## Open items (O112)

- **O112.1** — The screen-sample pass itself: a
  render target + scene-behind-water sample on iOS
  (Filament Metal), consuming `RefractionPlan` once
  per sync per prim. No trunk pass exists to mirror
  yet — this is a forward build, not a mirror.
- **O112.2** — water.mat / underwater.mat landing
  on iOS (D93.2, unchanged): the materials must
  gain the R/D/P consumer when the pass lands.
- **O112.3** — The eye-below-water signal: wire the
  renderer entry's eye-inside-volume into the
  `plan(for:eyeBelowWater:)` call when the pass
  lands.
- **O112.4** — First Xcode build + Simulator/device
  leg (Apple proof pending, unchanged).
- **O112.5** — Cycle 112 close (coordinator's).
- **O112.6** — O111.1–O111.6 (carried); O110.1–
  O110.5; O105.1–O105.6; O104.1–O104.5; O97.1–O97.6;
  O96.1–O96.6; O95.1–O95.6; O92.2–O92.4; O87-4…O87-7;
  O90.1–O90.6; BF-89-1 + BF-87-1/2 + BF-85-1;
  O-SD-1/O-SD-2; O-MS-1/O-MS-2.

## Test vectors (R1–R20, mirrored from the trunk's `WaterPrimRefractionTest` 10/10 + the consumer contract)

All floats compared at 1e-6 unless noted. EEP
defaults: a 0.0299, b 0.2.

- **R1** — Defaults, no keys: mode SIMPLE,
  offsetScale 0.0299 above / 0.2 below, depthMeters
  1.0, dispersion 0, eta nil, channelScales
  (1, 1, 1). (Trunk: `defaultsAreSimpleWithEepScales`.)
- **R2** — Eye side switches the scale: above 0.5 /
  below 1.5 → 0.5 above, 1.5 below. (Trunk:
  `eyeSideSwitchesScale`.)
- **R3** — Description scales win over EEP: a 0.04 /
  b 0.2 → 0.04 above, 0.2 below. (Trunk:
  `descriptionScalesWinOverEep`.)
- **R4** — Scale clamped to 0–3: a 9 → 3, a −1 → 0,
  b 9 → 3. (Trunk: `scaleClampedToSpecRange`.)
- **R5** — IOR mode carries eta: mode IOR → eta
  1/1.33 (≈ 0.7518797). (Trunk: `iorModeCarriesEta`.)
- **R6** — SIMPLE explicit has no eta: mode SIMPLE →
  eta nil. (Trunk: `simpleModeExplicitHasNoEta`.)
- **R7** — Depth passthrough: D 5 → 5, D 0.1 → 0.1,
  D 50 → 50. (Trunk: `depthPassthrough`.)
- **R8** — Depth clamped to 0.1–50: D 100 → 50,
  D 0.01 → 0.1. (Trunk: `depthClampedToSpecRange`.)
- **R9** — Dispersion spreads channels: P 0.5 →
  dispersion 0.5, channelScales (1.5, 1, 0.5).
  (Trunk: `dispersionSpreadsChannels`.)
- **R10** — Dispersion clamped to 0–1: P 2 → 1,
  channelScales (2, 1, 0); P −0.5 → 0, channelScales
  (1, 1, 1). (Trunk: `dispersionClampedToSpecRange`.)
- **R11** — P = 1 is the full split: channelScales
  (2, 1, 0) — red at twice the offset, blue at zero,
  green untouched.
- **R12** — P = 0 is no split: channelScales
  (1, 1, 1) — all channels sample at the same offset.
- **R13** — Mode nil → SIMPLE with eta nil; explicit
  SIMPLE identical to absent R.
- **R14** — The per-sync feed: `plan(for:eyeBelowWater:)`
  from a prim's resolved params (a 0.04 / b 0.2,
  no R/D/P) returns the R1-shape plan with offsetScale
  0.04 above / 0.2 below — the feed resolves, it does
  not re-parse.
- **R15** — The feed with IOR mode carries eta
  1/1.33; with SIMPLE mode eta is nil.
- **R16** — The feed passes D and P through: D 5 →
  depthMeters 5, P 0.5 → channelScales (1.5, 1, 0.5).
- **R17** — The feed with D absent → depthMeters 1.0
  (the shallow-water default, not 0).
- **R18** — SIMPLE eta stays nil even at full
  dispersion: P = 1 in SIMPLE mode → eta nil,
  channelScales (2, 1, 0).
- **R19** — Region water has no description and sets
  no R/D/P: there is no plan for it — the feed takes
  a prim's resolved params only.
- **R20** — No .mat consumer: water.mat and
  underwater.mat at d7fb4747 contain zero
  "refraction" mentions — the plan is a contract the
  screen-sample pass will consume, not a shader
  input today.

## Verification (cycle 112)

- Vectors: tree `1548 passed, 0 failed, 1 pending`
  (vectors.py R31, run before the push; the 1 pending
  is the standing gh-read pend — same class as cycle
  111's); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R31T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4:
  build-file refs resolve, Sources resolve, every
  Swift file has a ref + build file, live max
  `...60227`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
