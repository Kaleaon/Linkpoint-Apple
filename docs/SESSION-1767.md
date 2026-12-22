# Session 1767 - CardStyle twelve cases

CI b876ef66 + 59c0f9b5 Lint/Swift Lint/Appetize all
completed/failure (standing class). Android
73950c62..f4982252 ahead28: Orbital HUD frosted
chrome (0b0edddd, SurfaceTreatment.FROSTED +
PreviewCardChrome.LIQUID_GLASS for orbital) inside
a Stitch merge train. iOS has no SurfaceTreatment
or PreviewCardChrome at all (code search 0/0) -
that table is a later chunk; this session takes
the c919-owed CardStyle gap it sits on.

Verified live: Android CardStyle has twelve cases
(BOX CRT FLAT SOFT BEVEL GLOSS FROSTED RULE QUIET
CAP TONAL CHAMFER, LayoutPacks.kt); iOS had eight,
so five canonical cards were approximated:
pipboy CRT as box, win95 + skeuomorph BEVEL as
box/soft, frutiger_aero GLOSS as soft,
liquid_glass FROSTED as soft
(GeneratedCanonicalLayoutPacks at f4982252).

Landed, iOS parameters only (44 pt floors and
single-window touch sheet unchanged):

- CardStyle twelve cases, Android order; the five
  canonicalLooks cards corrected.
- listSpacing: crt with box, gloss/frosted with
  soft, bevel in the structured 12 group (Android
  listSpacingFor now routes through density
  tokens; the card table is the iOS form).
- cardChrome per Android cardBorder +
  cardShadowElevation: sharp bevel (zero corner;
  iOS sees cornerMedium, win95 0/0 exact)
  borderless/square/flat, non-sharp bevel bordered
  at elevation 2, frosted elevation 6,
  gloss/soft/tonal 4, crt radius/border like box.
- ProgressTrackTokensPolicy trackShapeFor exact
  twelve-case table: crt like box, bevel
  rectangle/pill/floored-6, gloss/frosted like
  soft. lookIsBordered default already covered
  the new cases.
- Tests updated/added in both suites (win95 card
  expectation, spacing, chrome, track shapes).

Owed: SurfaceTreatment + PreviewCardChrome tables
(orbital frosted, 0b0edddd), titlebar action-button
bevel grammar, studio-plan wizard caller, base
token call sites, scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM).
