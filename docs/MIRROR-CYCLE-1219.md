# Mirror cycle 1219 (iOS) - bevel per-field adoption at calendar composer event title well

Fifty-first per-field adoption of the s2066 text-field
bevel host, twenty-sixth call site of the s2157
AccessibleLabeledTextField bevel opt-in.

Past c1218 d756ab8c, Apple loop s2171/s2172 landed
BuildStudio Repeat U/V (49th/50th) at aa8c9a25 and
39a98d01, not duplicated; CI 39a98d01 pending x3.
Queued calendar event title was still unadopted in
census, so this takes it. Android briefed 15048c4b
had moved to aa41131b (ahead57 merge/RLVa wave);
no iOS text-field contract folded from it.

The calendar composer event title well in
CalendarEventComposerView
(calendar_composer_title_field) takes bevelEnabled
true (no disabled gate on the field), rectangular
from pack cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular. The linkpointTheme
environment value is added to
CalendarEventComposerView (none was present). Host
on the field control inside the min-height frame,
caption outside; s2063 gate keeps non-skeuomorph
packs unchanged (host nil on shipped packs,
G-544-1). Label string and accessibility identifier
preserved exactly; title binding, date/duration
siblings and location/notes fields untouched.

XCTest x2 pins the fractional above-floor (63.5
passthrough) and below-floor (2.75 -> 8) corner arms
and the enabled state resolving a rimless sunken
light plan at corner 62.

Census: banner 0 in file, opt-in call sites in file
0 -> 1 (25 -> 26 overall).
UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only).
Next: CI of this head, Android delta since aa41131b,
bevel calendar composer location field, tonal call
sites, on-device. Mac seam owed at gate: bevel
fields x51 + prior queued seams, staged-only.
