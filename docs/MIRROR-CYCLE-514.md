# Mirror cycle 514 (iOS) — SSAO quality/settings (Android PR #386)

Android PR #386 (merge `dbda1e28`, head `56499656`) enables
Filament SSAO + AA (FXAA/TAA/MSAA) + SSR with quality tiers.
This iOS leg lands the SSAO slice first, per the cycle brief;
AA and SSR are the recorded remainder (below), not dropped.

## Credited prior iOS surface (not duplicated)

`GraphicsRenderSettings.swift` already owned the 7-step
`GraphicsPreset` ladder, `GraphicsQualitySnapshot`,
`SavedGraphicsPresetCodec`, `matchingPreset`/`nearestPresetLevel`,
battery-saver resolution profile, and per-account
`GraphicsRenderPreferences`; `ThermalHeadroomPolicy` (cycle 509)
owned the thermal tiers. No SSAO/AA/SSR surface existed
(code search 0). Apple head at leg start: `bb123453` — the
SessionBridge canonical-signatures fix (Appetize step 12) on
cycle 513's `5a820923`. During the leg a Stitch burst (20
commits, PRs #106/#111/#116, head `a6af7336`) and an Apple-loop
LoginView split (`5873b11f`) landed; none touch
GraphicsRenderSettings. Chained on the fresh head, not raced.

## Landed

- `SsaoQuality` (off/low/medium/high, keys/labels/default
  medium, `byKey` case-insensitive fallback) — Android exact.
- Preset ladder: Low off, Low-Mid low, Mid/Mid-High medium,
  High/High-Ultra/Ultra high — Android exact.
- Snapshot field (defaulted), `approxEquals`, codec `ssao`
  key with legacy-blob fallback to medium, `matchingPreset`
  break, nearest-preset ordinal weight 0.4 — Android exact.
- `WorldRenderOptimization.resolveSsao` numeric profile
  (resolution 0.5/1.0, radius 0.30/0.35/0.40, intensity
  0/0.85/1.0/1.15, bilateral 0.05/0.08/0.05/0.04) — Android
  exact; Battery Saver / thermal-throttled force off — exact.
- Prefs: `ssaoQualityKey` (trunk key `ssao_quality`), preset
  field, applied by preset/snapshot, normalized on clamp.
  Optional in the stored JSON so a pre-514 per-account blob
  still decodes instead of resetting every graphics pref.

## iOS translation (not a macOS/Android copy)

Swift + SwiftUI shell, Filament on Metal, single-window touch:
OS Low Power Mode is a second system battery gate beside the
in-app toggle; thermalState `.fair` (pre-throttle, cycle 509)
caps High to Medium before serious/critical forces off; an
inactive/background scene resolves SSAO off (strict lifecycle,
no GPU buffers held through suspension); High drops to half
resolution when the native-scale drawable long edge exceeds
2048 px (buffer bound, quality label kept); SSAO covers the
full drawable including under notch/home indicator — safe-area
insets inset SwiftUI chrome only, never the AO buffer.

## Catch-up / remainder

- G-514-1: AA slice of PR #386 (AntiAliasingMode, preset/codec
  `aa`, TAA post-processing rule, MSAA fallback) — next.
- G-514-2: SSR slice (preset/codec `ssr`, dynamic-sky-IBL gate,
  thickness/bias/maxDistance/stride) — after AA.
- G-514-3: live wiring — Filament `View.ambientOcclusionOptions`
  on Metal, settings picker row (44 pt touch target), bridge
  feeding Low Power Mode / thermal tier / scene phase / drawable
  size into `resolveSsao`. Policy/settings only this cycle; no
  renderer seam faked.
- G-514-4: Xcode/Appetize run of the new vectors.

UNVERIFIED-ON-APPLE: no Xcode on this VM; Appetize owed.
