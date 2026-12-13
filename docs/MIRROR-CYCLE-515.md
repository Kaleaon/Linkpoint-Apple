# Mirror cycle 515 (iOS) — anti-aliasing quality/settings (Android PR #386)

Android PR #386 (merge `dbda1e28`) enables Filament SSAO + AA
(FXAA/TAA/MSAA) + SSR with quality tiers. Cycle 514 landed the
SSAO slice; this leg lands the AA slice (remainder G-514-1).
SSR remains the recorded remainder, not dropped.

## Credited prior iOS surface (not duplicated)

`GraphicsRenderSettings.swift` already owned the 7-step
`GraphicsPreset` ladder, snapshot, saved-preset codec,
matching/nearest preset, per-account prefs, and (cycle 514)
`SsaoQuality` + `resolveSsao`; `ThermalHeadroomPolicy`
(cycle 509) owned the thermal tiers. No AA policy existed
(fxaa/msaa hits were comments/docs only). Apple head at leg
start: `065ed0f0` (s1164 duplicate-fallback fix on cycle
514's `b785f8ed`); the Apple loop was complete and heads.py
free before this leg wrote.

## Landed

- `AntiAliasingMode` (none/fxaa default/taa/msaa_4x,
  keys/labels/ordinal, `byKey` case-insensitive fallback to
  fxaa) — Android exact.
- Preset ladder: FXAA for Low/Low-Mid/Mid/Mid-High, TAA for
  High/High-Ultra/Ultra; MSAA 4x is a user pick only.
- Snapshot field (defaulted fxaa), `approxEquals`, codec
  `aa` key with legacy-blob fallback to fxaa,
  `matchingPreset` break, nearest-preset ordinal weight 0.4.
- `WorldRenderOptimization.resolveAntiAliasing`: throttle
  forces TAA off, MSAA samples drop to 1, FXAA stays.
- Prefs: `antiAliasingModeKey` (trunk key
  `anti_aliasing_mode`), optional so a pre-515 per-account
  blob still decodes; preset/snapshot application rewrites
  it; normalized on clamp.

## Divergences (Android defects not copied)

- Dead TAA-to-MSAA fallback: Android's fallback branch can
  never run, so throttled TAA silently loses AA. Here the
  fallback is live and lands on FXAA; throttled MSAA likewise
  falls back to FXAA at 1 sample instead of no AA.
- Phototools battery inconsistency: Android's Phototools
  path treats Battery Saver differently from its throttle
  path. Here battery, Low Power Mode, and thermal
  throttling are one coherent gate with identical effect,
  differing only in the reported reason.

## iOS translation (not a macOS/Android copy)

Swift + SwiftUI shell, Filament on Metal, single-window
touch: OS Low Power Mode is a second system battery gate
beside the in-app toggle; thermalState `.fair`
(pre-throttle, cycle 509) caps TAA to FXAA (MSAA left alone
— no temporal history buffers to shed); an
inactive/background scene resolves AA off (strict lifecycle,
no GPU buffers held through suspension); AA covers the full
drawable including under notch/home indicator — safe-area
insets inset SwiftUI chrome only, never the AA pass.

## Catch-up / remainder

- G-515-1: SSR slice of PR #386 (preset/codec `ssr`,
  dynamic-sky-IBL gate, thickness/bias/maxDistance/stride).
- G-515-2: live wiring — Filament FXAA/TAA post-processing +
  MSAA render-target samples on Metal, settings picker row
  (44 pt touch target), bridge feeding Low Power Mode /
  thermal tier / scene phase into `resolveAntiAliasing`.
  Policy/settings only this cycle; no renderer seam faked.
- G-515-3: Xcode/Appetize run of the new vectors.

UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize owed.
