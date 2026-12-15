# Mirror cycle 597 — iOS leg: planet render budgets

Target: Android PR #798 (merge `1aebebab`, head `2779b6c8`, 11f) —
device-tier quality/mesh budgets, memory-trim draining, adaptive
30 FPS pacing, and fail-fast GLES 2.0 pre-flight for
`PlanetRenderer`/`PlanetScreen`, Worlds kept decoupled from Second
Life. Audit at Apple `f2292624`: no `PlanetRenderProfile`,
`DeviceTier`, or `MemoryTrimTier` anywhere; `ThermalHeadroomTier`
(cycle 509) and `WorldRenderOptimization` (dynamic-resolution
floor, battery-saver scales, vsync-skip gate) credited and reused.

## iOS translation (own parameters, not a copy)

New `Linkpoint/PlanetRenderBudgetPolicy.swift` (pure Foundation) +
`LinkpointTests/PlanetRenderBudgetPolicyTests.swift`:

- **Device-tier profile:** constrained/standard/high-end with the
  budget-relevant defaults (64 m/500 vs 128 m/1000). Mesh 24/16 on
  constrained (5,484 cubesphere vertices) vs 48/32 (20,940) —
  >73% fewer vertices; collision `heightAt` untouched. Quality
  band + power state also scale mesh (Low/power 24/16, Low-Mid
  36/24). AA (FXAA/TAA/MSAA→1x) and temporal dithering off on
  constrained or throttled; post-processing always on.
- **Resolution precedence:** PiP 0.50/0.65 > Low Power Mode
  (iOS Battery Saver) or throttled 0.50/0.72 > pre-throttle
  base-floor/0.90 > tier floor (constrained 0.60, else 0.70)/1.0,
  dynamic resolution always enabled, optional post-FX capped
  outside the normal band.
- **Pacing:** 30 FPS cap on constrained, Low Power, throttled, or
  PiP, planned as a CADisplayLink preferred frame rate plus the
  credited vsync-skip gate (2 ms tolerance, cubemap bypass,
  clock-jump renders). ProMotion native rates untouched uncapped.
- **Memory trim:** moderate/normal/aggressive with Android's GPU
  texture fractions 0.75/0.50/0.0; iOS signals map memory warning
  → aggressive, scene backgrounding → normal. Trims coalesce to
  the most severe pending tier, drain on the render thread, and
  `flushAndWait` only when stopped/backgrounded; destroyed
  renderers drop pending trims.
- **Trim registry:** one current renderer per kind (planet /
  Second Life); GPU-cache invalidation reaches Second Life only
  and only when a cache family is flushing.
- **Metal pre-flight:** no Metal or a known Filament init failure
  skips native init, constructs no renderer, shows the
  requirement notice, keeps Leave working, files no bug report.
  iOS has no GLES fallback renderer to construct instead.

## Android defects not copied

- The single-slot `ActiveRenderEngineRegistry` lets registering
  the planet renderer evict the Second Life engine (and vice
  versa), so trims silently stop reaching one of them. iOS keeps
  per-kind slots.
- `PlanetScreen` evaluates pre-flight with
  `filamentInitError = null`, discarding a known init failure.
  iOS evaluation takes the real init state and never masks it.
- `resolveRenderProfile` never passes `deviceTier` into the
  resolution resolver, so the tier policy branch is dead for
  planet profiles; the pinned scales are reproduced directly
  with the precedence stated, not via the dead branch.
- Mesh resolution is chosen once at load; a later tier/power
  change never rebuilds the mesh. Recorded as G-597-1 wiring
  work rather than silently inherited.

## Verification

- `swift_balance` via `vectors.py` import: `([], 0)` x2.
- Python replica: profile table, vertex counts, pacing count,
  trim coalescing/registry, pre-flight table — PASS.
- **UNVERIFIED-ON-APPLE** — no Xcode in the mirror sandbox;
  policy only, no live wiring yet. Appetize/on-device proof owed.

## Catch-up

- G-597-1: live wiring — device-tier probe (physical memory/GPU
  family), planet renderer applying profile (Filament View
  options, CADisplayLink rate, mesh rebuild on tier/power change),
  memory-warning/background trim dispatch, Metal pre-flight in
  the planet screen with localized notice.
- G-597-2: Xcode/Appetize build + on-device constrained-tier and
  Low Power pacing check.
