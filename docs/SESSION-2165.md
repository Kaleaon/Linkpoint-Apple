# Session 2165 (Apple / iOS)

c1214 13113772 bevel pick editor
name (thirty-eighth field)
verified; external merge #529
moved head to 29809e30
(ObjectMedia settings sheet, no
ResidentProfileSheet overlap),
landed on it; CI 29809e30
pending/queued x3. Android
df1c9687..179d0e04 ahead156
Stitch merge wave, no new iOS
contract folded.

Bevel per-field thirty-ninth
adoption: the pick editor
description well in
ResidentProfilePickEditorSheet
(pick_editor_description_field),
fourteenth call site of the
s2157 AccessibleLabeledTextField
opt-in, next labeled field after
the c1214 pick editor name well.
The call forwards bevelEnabled
true (the field is never
disabled), bevelIsRectangular
from pack cornerSmall == 0, and
bevelCornerSmallPt as the pack
cornerSmall (floored at 8 pt by
the policy, 0 when rectangular);
theme environment already
present from c1214. The host
applies on the field control
itself inside the min-height
frame, caption label outside
the overlay -- per field, not
to the form; the vertical axis,
line limit, snapshot picker and
save action keep their plain
chrome. The s2063 gate is
skeuomorph-keyed and that pack
is not in LayoutPacks.all yet
(G-544-1), so the host is nil on
shipped packs today and
existing chrome is unchanged;
the overlay is decorative and
hit-test-transparent, so entry
and the touch target are
untouched. iOS parameters:
touch single-window sheet,
safe-area layout unchanged.

XCTest x2 pins the fractional
above-floor (49.5 passthrough)
and below-floor (6.75 -> 8)
corner arms and the enabled
state resolving a rimless
sunken light plan at corner 48.

Census: 0 AccessibleStatusBanner
call sites in the changed file;
opt-in call sites in file 5 -> 6
(13 -> 14 overall).
UNVERIFIED-ON-APPLE (no Xcode
here; replica + balance checks
only).
Next: CI of this head, Android
delta since 179d0e04, bevel
per-field next labeled field
(classified editor name /
description / price, estate
message), tonal call sites,
on-device. Mac seam owed at
gate: bevel fields x39 + prior
queued seams, staged-only.
