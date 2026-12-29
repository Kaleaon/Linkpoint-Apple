# Mirror cycle 1217 (iOS) - bevel per-field adoption at estate access-add UUID well

Forty-fifth per-field adoption of the s2066 text-field
bevel host, twentieth call site of the s2157
AccessibleLabeledTextField bevel opt-in.

Briefed range 3b7ec8e0..84fd7dc3 inspected live: c1216
estate message (43rd) and s2168 kick resident UUID
(44th, 84fd7dc3) already landed, not duplicated; head
had advanced to merge b9b2d3b8 (PR #532) with the
RegionEstate opt-in count still 2, so this cycle takes
the next unlanded field in census order.

The estate access-add UUID well in RegionEstateView
(region_estate_access_add_input) forwards bevelEnabled
from the same authority/capability gate that
conditionally renders the field (enabled forwarded,
not hardcoded; the field is absent rather than
disabled when the gate is off), rectangular from pack
cornerSmall == 0, and the pack cornerSmall floored at
8pt or 0 rectangular. The linkpointTheme environment
value landed with c1216. Host on the field control
inside the min-height frame, caption outside; s2063
gate keeps non-skeuomorph packs unchanged (host nil
on shipped packs, G-544-1). Placeholder string and
accessibility identifier preserved exactly; UUID
parsing, add action, draft clearing and the
conditional gate untouched; the top-objects filter
sibling in the same file stays plain for a later
slice.

XCTest x2 pins the fractional above-floor (51.5
passthrough) and below-floor (0.75 -> 8) corner arms
and the gate-off state resolving a rimless sunken
dark plan at corner 50.

Census: 0 AccessibleStatusBanner call sites in the
changed file; opt-in call sites in file 2 -> 3
(19 -> 20 overall).
UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only).
Next: CI of this head, bevel per-field next labeled
field (top-objects filter), tonal call sites,
on-device. Mac seam owed at gate: bevel fields x45
+ prior queued seams, staged-only.
