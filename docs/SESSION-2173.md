# Session s2173 (iOS) - bevel per-field adoption at calendar composer location well

Fifty-second per-field adoption of the s2066 text-field
bevel host, twenty-seventh call site of the s2157
AccessibleLabeledTextField bevel opt-in.

Mirror c1219 e9c38106 verified live head (calendar
composer event title, fifty-first field, not
duplicated); CI e9c38106 pending x3. Android
d5821604..a31aed01 ahead81 merge/RLVa/UI wave; no
iOS text-field contract folded from it.

The calendar composer location well in
CalendarEventComposerView
(calendar_composer_location_field) takes bevelEnabled
true (no disabled gate on the field), rectangular
from pack cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular. Theme environment
present from c1219. Host on the field control inside
the min-height frame, caption outside; s2063 gate
keeps non-skeuomorph packs unchanged (host nil on
shipped packs, G-544-1). Label, prompt, accessibility
label/identifier preserved exactly; location binding,
autocapitalization/autocorrection modifiers and notes
sibling untouched.

XCTest x2 pins the fractional above-floor (65.5
passthrough) and below-floor (3.25 -> 8) corner arms
and the enabled state resolving a rimless sunken
dark plan at corner 64.

Census: banner 0 in file, opt-in call sites in file
1 -> 2 (26 -> 27 overall; 142 labeled calls total).
UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only).
Next: CI of this head, Android delta since a31aed01,
bevel calendar composer notes field, tonal call
sites, on-device. Mac seam owed at gate: bevel
fields x52 + prior queued seams, staged-only.
