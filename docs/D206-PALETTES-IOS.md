# Design D206 — warn-on-surf2 lift + pri escapes (iOS)

Mirror cycle 157 (Dec 5, 2026). Target: Linkpoint-Android remote
main `d8dc1da7ba5d803f1a5c897e03e6e81037e1f941` (parent
`8a5f81cc4378b427c7f1da1724f3bc825fbd562e`), "feat(theme): port
design D206 (W1) warn-on-surf2 lift + pri escapes"
(`Palettes.kt` +8/−8, `ThemeAndLayoutTest.kt` +52/−0).

## What D206 does

Design D206 lifted `warn`/`sec2`/`info` together on 7 palettes so
raw warn-on-surf2 reaches >= 4.55:1, and folded in the D127
aero/solarpunk `pri` escapes (`pri` darkened, `onpri` white). 25
token updates across 8 palettes, copied verbatim from
`docs/index.html` PALETTES post-D206 values on Android.

## What landed (iOS shell)

`Linkpoint/Palettes.swift` — the 25 token values, regenerated
programmatically from `Palettes.kt` @ `d8dc1da7` (never retyped):
pre-change iOS values matched `Palettes.kt` @ `8a5f81cc` exactly,
and the 8 touched palettes now match `d8dc1da7` token-for-token
(all tokens, not just the 25). Keys, palette ids, names, light
flags and notes are unchanged — values only.

| Palette | Token(s) | New value(s) |
|---|---|---|
| aero | pri, onpri | 0xFF12729F, 0xFFFFFFFF |
| nouveau | sec2, info, warn | 0xFF8C502F (all three) |
| calm | sec2, info, warn | 0xFF506E87 (all three) |
| forest | sec2, info, warn | 0xFFA4B99D (all three) |
| rose | sec2, info, warn | 0xFFCDB0B0 (all three) |
| slatec | sec2, info, warn | 0xFF92BCCB (all three) |
| slateg | sec2, info, warn | 0xFFACB7C1 (all three) |
| solarpunk | pri, onpri, sec2, info, warn | 0xFF1D7B43, 0xFFFFFFFF, 0xFF90630D (sec2/info/warn) |

## Contrast bars (verified with the WCAG formula, same as iOS `ColorContrast`)

- warn-on-surf2 >= 4.55:1 on the 7 lifted palettes:
  nouveau 4.55, calm 4.56, forest 4.56, rose 4.58, slatec 4.56,
  slateg 4.57, solarpunk 4.55 — matching Android's numbers
  (2.36/2.50/3.70/4.27/3.42/3.93/1.40 before the lift).
- pri-vs-bg >= WCAG AA text (4.5:1) on aero (4.89, was 2.11)
  and solarpunk (5.01, was 2.49).

## Test pin

`LinkpointTests/DiagnosticsAndShellTests.swift` —
`testD206WarnOnSurf2LiftAndPriEscapes` mirrors Android's
`ThemeAndLayoutTest.d206WarnOnSurf2LiftAndPriEscapes`: all 25
values plus the 4.55 warn-on-surf2 bar and the pri-vs-bg escapes,
using iOS `ColorContrast.contrastRatio` / `wcagAAText`.

## Coverage gaps (recorded, not invented)

- **onwarn is not expressible on iOS either.** No palette in
  `Palettes.swift` carries an `onwarn` token and `PaletteDef`
  (a `[String: UInt32]` token map) has no onwarn slot — the same
  gap Android recorded (its `PaletteDef` carries no onwarn
  token). No token was invented; the bar stays the raw `warn`
  token against `surf2`, as on Android.
- **D206's Grid Console parts have no iOS surface** (no console
  log screen; same finding as Android — no console `sec2` usage
  to align).
- **No base work** — shell-side token values only; base-seed
  untouched (U-67 in flight). No macOS code.

## Verification

No Xcode compile on this VM — Apple proof pending (first Xcode
build, palette picker on device). Vectors R58i tree-mode +
`--landed` (see `docs/MIRROR-CYCLE-157.md`).
