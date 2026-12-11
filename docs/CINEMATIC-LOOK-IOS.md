# CinematicLook — iOS staged contract (mirror cycle 417)

Android source: `087c87c7` CinematicLook core contract, as
briefed by the mirror coordinator. STAGED ONLY — landing
blocked on the s896 execution-risk flag; no push/landing to
Kaleaon/Linkpoint-Apple, not re-asked.

## Contract staged in `CinematicLookPolicy.swift`

- `PhotoLookFilter` (exposure, contrast, saturation,
  temperature): NEUTRAL (0,1,1,0), GOLDEN_FILM (.12,1.08,1.14,.26),
  NOIR (.05,1.32,.04,-.05), CYBER_NEON (.08,1.20,1.38,-.18),
  PASTEL_DREAM (.22,.90,.86,.10), ARCTIC_FROST (.06,1.06,.88,-.34);
  labels Neutral / Golden Film / Noir B&W / Cyber Neon /
  Pastel Dream / Arctic Frost.
- `ToneMapperCurve`: NEUTRAL / ACES / FILMIC / LINEAR.
- `StudioBackdropMode` (isolates, r, g, b): WORLD (false,0,0,0),
  STUDIO_BLACK (true,.02,.02,.03), STUDIO_WHITE (true,.96,.96,.98),
  CHROMA_GREEN (true,.02,.78,.14), SOFT_SLATE (true,.14,.17,.22).
- Defaults: Neutral / Neutral / exposure 0 / contrast 1 /
  saturation 1 / temperature 0 / DoF off / focus 4.0 m /
  f/2.8 / isolate false / WORLD — resolves neutral, inactive.
- Resolve clamps: exposure ±2.5, contrast .4–2, saturation
  0–2, temperature ±1, focus .5–120 m, f-stop 1.4–16;
  circle of confusion = clamp(2.8/fStop, .18, 2.2) (1.0 at
  f/2.8, 2.0 at f/1.4, .18 floor at f/16).
- Active: filter/tone non-neutral, or any grade term deviating
  >0.02 (exposure/temperature from 0, contrast/saturation
  from 1); `isActive` also counts DoF on or an effective
  studio backdrop. Backdrop is effective only when
  isolateSubject is on and mode != WORLD.
- Preset+manual combination: exposure/temperature add,
  contrast/saturation multiply, then clamp (Neutral identity).
- Non-finite inputs resolve to neutral fallbacks (iOS
  hardening for restored prefs; sliders cannot produce NaN).

## iOS translation notes

Swift/SwiftUI, touch, single-window, safe areas owned by the
shell, Filament on Metal (iosArm64/iosSimulatorArm64
XCFramework). Pure value-type policy; shell binds pickers/
sliders at 44pt minimum touch targets inside the safe area
and feeds resolved values to the Metal post/DoF chain. No
macOS shell code copied; no Android UI copied.

## Gaps / catch-up

- G-417-1 (s896): landing blocked on the execution-risk flag;
  needs Joe's go-ahead, not re-asked. Queue after 416.
- G-417-2: preset+manual combination rule (add/multiply) is
  the staged reading of the briefed contract — verify against
  Android 087c87c7 source at landing before wiring.
- G-417-3: live wiring — SwiftUI controls, persistence keys,
  Filament/Metal grade + tone-map + DoF + backdrop rendering,
  photo capture applying the look. None claimed here.
- G-417-4: Xcode compile + XCTest run (Apple proof pending;
  no Xcode in sandbox). `CinematicLookPolicyTests.swift`
  (5 cases) is staged for that first build.

## Verification

`CinematicLookVectors.py` 43/43 PASS (exit 0): presets,
labels, tones, backdrops/gating, defaults, both clamp ends,
CoC, combination+clamp, threshold boundaries, NaN fallback,
Swift contract-string pins. `swift_balance` via fixed
`vectors.py` module import (never argv): both Swift files
errors `[]`, depth 0. Disk 68 GB free (above 55 GB floor),
source-only, no downloads, no localhost connection opened.

## s1014 source verification (2026-12-10)
G-417-2 CLOSED: Android `CinematicLook.kt` resolve() at head
a3f1665c is exactly exposure/temperature add,
contrast/saturation multiply, clamps ±2.5 / .4–2 / 0–2 / ±1,
>0.02 active thresholds — staged contract matches, no change.
Vectors re-run 43/43 PASS.