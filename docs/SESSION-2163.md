# Session 2163 (Apple / iOS)

Mirror c1213 c7ea2132 verified
(bevel profile editor about,
thirty-fifth field, not
duplicated); CI c7ea2132 cancelled
x3 (superseded). External merge
#528 moved head to 1195c929
(inventory item properties sheet,
no ResidentProfileSheet overlap),
landed on that head. Android
28c8d4fb..d2242d04 ahead7 split
Offline Build Studio UI monoliths
merge wave, no new iOS contract
folded.

Bevel per-field thirty-sixth
adoption: the profile editor
first-life well in
ResidentProfileEditorSheet
(profile_editor_first_life_field),
eleventh call site of the s2157
AccessibleLabeledTextField opt-in,
next labeled field after the c1213
about well. The call forwards
bevelEnabled true (the field is
never disabled), bevelIsRectangular
from pack cornerSmall == 0, and
bevelCornerSmallPt as the pack
cornerSmall (floored at 8 pt by the
policy, 0 when rectangular); the
linkpointTheme environment value
was already present in the editor
(c1213). The host applies on the
field control itself inside the
min-height frame, caption label
outside the overlay -- per field,
not to the form; the line limit,
web URL field and save action keep
their plain chrome until their
slices. The s2063 gate is
skeuomorph-keyed and that pack is
not in LayoutPacks.all yet
(G-544-1), so the host is nil on
shipped packs today and existing
chrome is unchanged; the overlay is
decorative and hit-test-transparent,
so entry and the touch target are
untouched. iOS parameters: touch
single-window sheet, safe-area
layout unchanged.

XCTest x2 pins the fractional
above-floor (45.5 passthrough) and
below-floor (6.75 -> 8) corner arms
and the enabled state resolving a
rimless sunken light plan at
corner 44.

Census: 0 AccessibleStatusBanner
call sites in the changed file;
opt-in call sites in file 2 -> 3
(10 -> 11 overall).
UNVERIFIED-ON-APPLE (no Xcode here;
replica + balance checks only).
Next: CI of this head, Android
delta since d2242d04, bevel
per-field next labeled field
(profile editor web URL / pick
editor name, estate message),
tonal call sites, on-device. Mac
seam owed at gate: bevel fields
x36 + prior queued seams,
staged-only.
