# Mirror cycle 1123 (iOS) — wearable tint picker policy

Android ec6e03d8 added a unified color tint picker for all 11 tintable
wearable types. iOS already carried the 11 `WearableTintSpec` entries,
atomic RGB apply/read, wire projection and a `ColorPicker` + reset-to-
white section in Shape Studio, so those were not duplicated.

Genuine gap landed here, as presentation-free policy on
`ShapeSliderCatalog.WearableTintRGB` (iOS parameters: the sheet host
presents it single-window, touch-first, 44pt targets, safe areas):

- `hexString` / strict `parseHex` (`#RGB`/`#RRGGBB`, hex digits only;
  signs and `0x` prefixes rejected rather than partially parsed).
- `matchesQuantized` — equality at baked wire-byte precision.
- `hsv` / `fromHSV` — hue wraps, non-finite input degrades to white.
- `quickSwatches` — the eight Android swatches, stable keys.
- `resetTarget(current:saved:)` — reset restores the saved tint first,
  then untinted white, and returns nil (disable the control) when
  already at the target. This supersedes the sheet's unconditional
  reset-to-white once the host adopts it.

Owed host work: Shape Studio hex field + HSV sliders + quick-swatch row
(44pt, localized, accessibility identifiers), reset button wired to
`resetTarget` with the saved wearable's tint, on-device verification.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
