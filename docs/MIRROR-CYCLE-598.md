# Mirror cycle 598 — iOS leg

Target: Android PR #765 (merge `de425195`) — unify
light/particle/weather budgets explicitly.

## What Android did

- `GraphicsPreset` (7 levels) and `DeviceTierDefaults`
  (constrained/standard/high-end) each gained explicit
  `maxFilamentLocalLights` / `maxGlesLocalLights` /
  `maxParticles` / `maxWeatherDrops` ceilings
  (low 6/2/256/256 … mid 16/6/1024/640 … ultra 24/8/1536/1024).
- `AdaptiveFrameGovernor.BudgetSnapshot` gained
  `localLightScale` / `weatherDropScale` /
  `weatherShelterCheckIntervalScale` / `allowProjectorPrefetch`
  (Full 1/1/1, Balanced 0.5/0.5/2, Conserve 0.25/0/4 + no
  projector prefetch).
- New `SharedEffectsBudgetResolver` folds preset + tier + draw
  distance + governor + Battery Saver / thermal throttling into
  one `ResolvedEffectsBudget`; both Filament and GLES renderers
  consume it for local lights (count + range), projector
  prefetch, particles (cap + step divisor) and weather (drop
  count ranged into the geometry, shelter-query gate + interval).

## iOS gap

`AdaptiveFrameGovernor` carried only particle fields,
`FilamentLights` capped at the viewer 256 default, and weather
had no drop budget. No unified resolver existed.

## Landed (policy only, UNVERIFIED-ON-APPLE)

`Linkpoint/EffectsBudgetPolicy.swift` +
`LinkpointTests/EffectsBudgetPolicyTests.swift`, registered in
the Xcode project (C598 ids).

Translation to iOS parameters, not a copy:

- Metal only — no GLES light ceiling column.
- Battery Saver → Low Power Mode (injected); thermal →
  credited `ThermalHeadroomTier.throttled`.
- Backgrounded scene suspends weather/particles/prefetch
  (strict lifecycle), named in `EffectsThrottleReasons`.
- Tier reuses `PlanetDeviceTier` (cycle 597); preset is an
  explicit input, resolved once per frame.

Defects not copied: tier ceilings binding only on constrained;
zero light scale resurrecting one light; non-finite inputs
flowing through unchecked; unbounded shelter-interval product;
per-call-site re-resolution / preset re-inference; redundant
stored shelter-query flag (derived here).

## Catch-up

- G-598-1 live wiring: governor snapshot feed, `FilamentLights`
  cap + light range, weather geometry ranging, particle cap,
  Low Power / thermal / scenePhase observers, diagnostics.
- G-598-2 Xcode build + XCTest run / Appetize.
