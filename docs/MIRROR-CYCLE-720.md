# Mirror cycle 720 (iOS)

Android delta ffd685ee..8cabf528 (38 commits, Stitch burst) — genuine
user-facing chunk taken: 376c1e5f "Fix custom theme polarity heuristic,
status contrast audit, and effects forwarding".

Apple ancestry: 04a2492f (c719) -> 03b81d29 (s1463 DestinationGuide
service hardening, sole parent 04a2492f, ahead 1 / behind 0) ->
fdc8c47f (s1464 store boolean guards, landed mid-leg; this cycle
re-chained onto it, target files byte-identical across both heads).

## Landed (iOS translation, not copy)

- Contrast audit 18 -> 27 pairs: success/warning/danger (`ok`/`warn`/
  `err`) now audited against `bg`/`surf`/`surf2`, not only their
  on-color text. Status colors are read as text/icons on surfaces in
  the touch UI, so an invisible-on-surface status color now warns in
  Theme Studio instead of shipping silently.
- `CustomThemeCodec.inferLightPolarity(bg:surf:ink:fallbackLight:)`:
  ink darker than both surfaces = light theme, ink lighter than both
  = dark, ambiguous ink falls back to the base palette polarity, no
  ink falls back to surface luminance. `mergeWithPalette` now samples
  the merged ink/surfaces; the old `bg luminance > 0.45` rule called
  a mid-tone background with dark text "dark", flipping the whole
  shell (preferredColorScheme, derived on-colors) the wrong way.
- Android's third fix (`effects = base.effects`) is not applicable:
  iOS `PaletteDef` has no effects field to drop.

Android audits 34 pairs; the 7 extra pairs reference derived tokens
(`priC`/`surfC` family) iOS does not derive — not invented here.

## Verification

swift_balance ([], 0) on both edited files (vectors.py import),
python replica PASS (all 9 new pairs >= 6.19:1 on the sample theme;
polarity cases incl. mid-tone-bg regression), no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
