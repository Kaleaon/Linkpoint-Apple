# Mirror cycle 725 (iOS): map label scrim composite AA

Android 28f2ea74 (newest past 937ba33d at cycle start; head
28f2ea74) enforces map label ink against the rendered scrim
composite: labels draw `overlayScrim` at alpha 0.78 over
arbitrary tiles, but derivation only enforced the opaque pair,
so a bright tile showing through collapsed AA.

iOS residue was stronger: the minimap region label drew bare
`overlayInk` at 0.85 opacity directly over the tile, with no
scrim at all, and `mapCartographicPalette` ensured the ink
only against the opaque `scheme.scrim`.

Landed in iOS parameters (touch minimap, SwiftUI):

- `MapCartographicPalette.labelScrimAlpha = 0.78` single-sourced
  (Android `MAP_LABEL_SCRIM_ALPHA`).
- `labelScrim(_:)` deepens a dark scrim toward black (lightens
  a light one toward white) only as far as needed for the
  extreme ink to meet AA against the worst-case composite;
  already-admitting scrims are untouched.
- Derivation ensures `overlayInk` against the opaque scrim and
  both tile-extreme (black/white) composites.
- The minimap region label now rides the scrim at
  `labelScrimAlpha` with opaque ink.
- Tests: composite AA across all palettes/layouts, plus
  mid-luminance scrim cases (0x808080 / 0xB0B0B0).

Not claimed: other overlayInk text over tiles (range-ring
labels, YOU, distance labels) still draws without a scrim;
the fainter minimap wash carries no text. Notecard draft
persistence/connection guard (c724 remainder) and radar
saturation host check (Android 5e46c8b6; iOS s1470 trap
hardening predates it) remain queued.

UNVERIFIED-ON-APPLE: no Xcode on this VM; balance + Python
replica only.
