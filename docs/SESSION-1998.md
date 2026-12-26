# Session 1998 — opaque HUD chip subtitle foreground

Android delta since `8dfd313f` is 3 commits (`97610109`):
semantic-token guardrail fixes (`17262523`: emoji glyph
titleLarge, RLVa raw code/log on `look.monoFontFamily`,
LCARS badge measurer on `tokens.labelLetterSpacing`) plus
test-harness work. iOS audit at `afbcf852`: no emoji-grid
or LCARS badge-measurer host; RLVa raw rules already render
through `linkpointMonospacedFont` (the pack design system
has no custom mono families to select). CI `afbcf852` and
`a9be9199`: all completed/failure, standing.

Queued train `28376d3b` (themed slider/switch, opaque
foreground tokens) taken for its opaque-foreground arm:
Android replaced alpha-dimmed foregrounds with opaque
tokens; iOS has no terrain-sculpt/material-editor host for
the slider/switch arms, but `ThemedHudChipLabel` still
rendered its subtitle as `foreground.opacity(0.8)`.

## Landed

- `ThemedToolChromeGeometry.hudChipSubtitleForeground`
  (alpha weight 0.8 kept as a named constant): opaque
  composite of the chip foreground over the chip background
  token, raised to the AA text floor against that
  background. Hierarchy/hue preserved; no alpha reaches
  the renderer.
- `ThemedHudChipLabel` subtitle consumes the verdict.
- XCTest: every `NavChrome` x active/inactive meets AA;
  white-on-black composite returned untouched; flat
  mid-grey raised to the floor.

## Flagged / owed

- The verdict is against the opaque background token; the
  rendered chip fill is translucent over the world, so a
  bright world can still shift effective contrast (same
  caveat as `hudChipColors`; reduce-transparency renders
  opaque). A backdrop-aware verdict needs a sampled world
  colour the shell does not publish.
- Terrain-sculpt slider / material-editor switch hosts and
  the emoji/LCARS token hosts remain owed on iOS; the
  Android arms are recorded, not faked.
- UNVERIFIED-ON-APPLE (no Xcode here).
