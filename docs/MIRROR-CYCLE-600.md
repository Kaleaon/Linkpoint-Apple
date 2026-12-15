# Mirror cycle 600 — iOS leg

Target: newest substantive Android landing ending at
`eddd26e63f157a4f02712bd42535b6a83c792b6e`
("fix(ci): clear Publish #582 verify failures from Dec 14 merge
sweep", 24 files +75/-60), identified from the primary source.
It is unshipped: `v2.0.0.575` predates it and the direct tag
lookups for `v2.0.0.576`, `v2.0.0.582`, and `v2.0.0.583` return
404. The fallback (#776 CI ratchet) was not needed.

Production semantics mirrored (the rest was stale-test updates
and removal of an unused `inventory_library_read_only_badge`
string, which has no counterpart key in the iOS catalog):

1. Area-search beacon chip gains `checked = isBeaconActive`.
2. Radar census header: stacked column + wrapping flow row
   (6/4 spacing) instead of one squeezed row with a horizontal
   scroll strip; chips only in avatar mode.
3. llTextBox field gains an inline `errorMessage` when the
   reply exceeds the 254-byte UTF-8 limit, with a live byte
   counter; submit requires 1...254 bytes.

iOS translation (`CheckedChipFlowErrorPolicy`, Foundation-only):
explicit action/toggle chip kind with VoiceOver `.isSelected`
only for checked toggles, 44pt touch floor, radar header layout
decided from safe-area-adjusted width + Dynamic Type scale
(stacked compact/large-text, inline regular width, chips always
flow-wrapped, never horizontal scroll), and a textbox byte state
whose over-limit error is a localisation key rendered once.

Defects not copied: hardcoded English over-limit literal
rendered twice (double announcement); beacon checked conflated
with visual active while its label also flips; unconditional
header stacking wasting regular-width space.

Catch-up: G-600-1 live wiring (area-search/radar chip surfaces
apply the selected trait, radar header consumes the plan,
ScriptDialogView shows counter + inline error and gates Submit,
localisation key added to Localizable.xcstrings);
G-600-2 Xcode/Appetize verdict. UNVERIFIED-ON-APPLE (no Xcode).
