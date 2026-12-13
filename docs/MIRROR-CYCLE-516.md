# Mirror cycle 516 (iOS) — PR #386 SSR slice

Remainder G-515-1 from cycle 515 (AA, 591ba6a6); SSAO was
cycle 514. Apple head movement first: 591ba6a6 -> 10fc8bba
(s1165 pbxproj duplicate-ID fix, not SSR — code search for
`ssrEnabled` / `ScreenSpaceReflection` was 0), not raced.

## Android semantics identified (PR #386, merge dbda1e28)

- `ssrEnabled` is a plain Bool, default false (Prefs
  `ssr_enabled`); no SSR quality enum.
- Preset ladder: off Low..Mid-High, on High/High-Ultra/Ultra.
- Snapshot/codec: `ssr` Bool, legacy fallback false;
  matching exact, nearest-preset mismatch weight 0.6.
- `resolveQualityPostOptions`: effective SSR =
  requested && dynamicSkyIbl && !(batterySaver ||
  thermalThrottling); parameters thickness 0.10, bias 0.01,
  maxDistance 3.0, stride 2.0 (returned even when off);
  `requiresPostProcessing` whenever effective SSR (or TAA).
- UI: Graphics toggle disabled on GLES / battery / no-IBL.

## Landed (policy/settings only)

Extended `GraphicsRenderSettings.swift` (the cycle-514/515
home): preset rung, snapshot field, codec `ssr`,
matching/nearest (0.6), optional per-account pref
(trunk key `ssr_enabled`, nil = legacy false),
`WorldRenderOptimization.resolveSsr` + `SsrProfile` /
`SsrGateReason`, 9 XCTest vectors, pbxproj C516.

## Divergences (Android defects not copied)

- GLES silent no-op: Android's GLES renderer accepts
  `ssrEnabled` and does nothing. Here an unsupported
  backend resolves off with explicit `.backendUnsupported`.
- Phototools battery inconsistency: its checked state
  ignores Battery Saver while the resolver forces SSR off.
  Here battery / Low Power Mode / thermal throttling are
  one coherent gate (cycle-515 rule), reason-only difference,
  and any future toggle reads the same profile.
- Mistyped codec values (`"ssr": "true"`) never enable SSR.
- Non-divergence, recorded: thermal pre-throttle does NOT
  cap SSR (Android exact), unlike the SSAO/AA caps of
  cycles 514/515. Cycle-515's FXAA-under-throttle fallback
  divergence is AA-only; SSR has no fallback mode.

## iOS translation

Swift + SwiftUI, Filament Metal, single-window touch: OS
Low Power Mode is a second system battery gate; inactive/
background scene resolves SSR off (strict lifecycle, no GPU
buffers held through suspension); SSR covers the full
drawable incl. safe areas (insets chrome only).

## Catch-up

- G-516-1: live wiring — Filament Metal
  `screenSpaceReflectionsOptions` + post-processing keep-
  alive, settings toggle (44 pt touch target, gated states
  from `resolveSsr` reasons), bridge feeding Low Power
  Mode / thermal tier / scene phase / IBL / backend.
- G-516-2: Xcode/Appetize run of the new vectors.

UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize owed.
