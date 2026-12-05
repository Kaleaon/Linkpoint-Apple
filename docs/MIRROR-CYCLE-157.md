# Mirror cycle 157 — Android design D206 port (W1) (iOS)

Target: Linkpoint-Android remote main
`d8dc1da7ba5d803f1a5c897e03e6e81037e1f941` (tree TBD, parent
`8a5f81cc4378b427c7f1da1724f3bc825fbd562e`), "feat(theme): port
design D206 (W1) warn-on-surf2 lift + pri escapes"
(`Palettes.kt` +8/−8, `ThemeAndLayoutTest.kt` +52/−0). No base
work — shell-side token values only; base-seed untouched (U-67
in flight). No macOS code.

## What landed (iOS shell)

1. **D206 palette values** (`Linkpoint/Palettes.swift`, 25
   changed lines) — the 25 token values regenerated
   programmatically from `Palettes.kt` @ `d8dc1da7`, never
   retyped. Verified: pre-change iOS values matched
   `Palettes.kt` @ `8a5f81cc` exactly, the Android diff
   `8a5f81cc` → `d8dc1da7` is exactly those 25 tokens, and the 8
   touched palettes now match `d8dc1da7` token-for-token. Keys
   and palette ids unchanged, values only. See
   `docs/D206-PALETTES-IOS.md` for the full table.
2. **Test pin** (`LinkpointTests/DiagnosticsAndShellTests.swift`)
   — `testD206WarnOnSurf2LiftAndPriEscapes` mirrors Android's
   `ThemeAndLayoutTest.d206WarnOnSurf2LiftAndPriEscapes`: all 25
   values, warn-on-surf2 >= 4.55 on the 7 lifted palettes, and
   pri-vs-bg >= WCAG AA text (4.5) on aero/solarpunk, via iOS
   `ColorContrast`.
3. **Docs** — `docs/D206-PALETTES-IOS.md` (new) and this record.

## Contrast bars (verified)

warn-on-surf2: nouveau 4.55, calm 4.56, forest 4.56, rose 4.58,
slatec 4.56, slateg 4.57, solarpunk 4.55. pri-vs-bg: aero 4.89,
solarpunk 5.01. Computed with the WCAG formula (identical to
iOS `ColorContrast.contrastRatio`); the numbers match Android's
commit message exactly.

## Coverage gaps (recorded, not invented)

- `onwarn` is not expressible on iOS either — no palette
  carries an `onwarn` token (same gap as Android).
- D206's Grid Console parts have no iOS surface (no console log
  screen).
- iOS parameters: palette values are platform-neutral tokens;
  the picker UI reads them through `LinkpointTheme`, so no
  touch / safe-area / lifecycle translation was needed for this
  cycle — the values flow to the existing palette tiles.

## Verification

- Vectors R58i tree-mode 13/0/0 (isolated re-run after the
  `noOnwarn` check fix; full suite 2640 passed / 27 failed /
  2 pending — the 27 are stale pinned-reference regression
  checks, not this leg: R3 line counts, R4 cycle-78 tree state,
  R7 pinned to Android @ 9caf359c which predates D219 + D206
  (its palTokens/packGeometry/v4RawValues failures ARE this
  leg's correct changes), R43 tone-mapping trunk refs, R45T/R47T
  old-head tree states; the one genuine leg failure,
  R58iT.noOnwarn, was the check tripping on the word "onwarn"
  in the Palettes.swift header comment — fixed to match the
  token syntax `"onwarn":` and re-run clean).
- Swift brace/paren balance scan on touched files (vectors
  R58iT).
- No Xcode compile on this VM — Apple proof pending.

## Push

- Code commit: local `1ca279487e95e1eedd38231047ea7c917d062f3d`
  → remote `1383be5ca0cca23bc34b889a7a13873f0a38af9c`
  (tree `2efecc1a4b5cf36122da5c84baf09e33d931906b`, verified
  remote tree == local tree; parent remote `87bcdc11`).
- Record commit: local `7febd062738fdd52c68ee785b34a83f5907f4f98`
  → remote `8caf4f14ad7ba6d0a87fdc9c1b3a4b8ee0c9d26f`
  (tree `673fd556bd9e3e41b43c68c0e2c796ecfebb6776`, verified
  remote tree == local tree; parent remote `1383be5c`).
- Parent: local `93a985c` (cycle-152 follow-up) / remote
  `87bcdc11` (re-read fresh immediately before pushing; remote
  tree `2852a90a` == local parent tree).

## Vectors

- R58i tree-mode: 13/0/0
- R58i `--landed`: TBD
