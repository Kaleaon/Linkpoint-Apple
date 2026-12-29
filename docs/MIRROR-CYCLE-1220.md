# Mirror cycle 1220 (iOS) - bevel per-field adoption at calendar composer notes well

Fifty-third per-field adoption of the s2066 text-field
bevel host, twenty-eighth call site of the s2157
AccessibleLabeledTextField bevel opt-in.

Briefed Apple e9c38106 (c1219 calendar title,
51st/26th); queued calendar location was taken by
Apple loop s2173 at b90fdd5d (52nd/27th) while this
leg was probing - first land attempt aborted on the
moved head, nothing pushed, not duplicated. CI
b90fdd5d pending x3; CI e9c38106 cancelled x3
(superseded). Census 142 AccessibleLabeledTextField
calls, 27 adopted. This takes the next field,
calendar composer notes.

The calendar composer notes well in
CalendarEventComposerView
(calendar_composer_notes_field) takes bevelEnabled
true (no disabled gate on the field), rectangular
from pack cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular. The linkpointTheme
environment value added at c1219 is reused. Host
on the field control inside the min-height frame,
caption outside; s2063 gate keeps non-skeuomorph
packs unchanged (host nil on shipped packs,
G-544-1). Label and identifier preserved exactly;
notes binding, vertical axis, line limit and
location sibling untouched.

XCTest x2 pins the fractional above-floor (49.75
passthrough) and below-floor (1.25 -> 8) corner arms
and the enabled state resolving a rimless sunken
light plan at corner 51.

Census: opt-in call sites in file 2 -> 3
(27 -> 28 overall).
UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only).
Next: CI of this head, bevel next census field
(BuildStudio texture UUID / general name), tonal
call sites, on-device. Mac seam owed at gate: bevel
fields x53 + prior queued seams, staged-only.
