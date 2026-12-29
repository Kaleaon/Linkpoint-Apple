# Mirror cycle 1230 (iOS) - bevel per-field adoption at gesture-editor description well

Seventy-ninth per-field adoption of the s2066
text-field bevel host, fifty-fourth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

Apple head 7254d425 (s2189, 78th, Director
key-color, DirectorViews labeled fields complete)
verified live, not duplicated; CI 7254d425 Lint
workflows + Swift Lint + Appetize all completed
failure (standing class) at probe.

Fresh census (sorted paths, line order): 142
AccessibleLabeledTextField call sites, 53 adopted
via the opt-in, 89 without it. First without the
opt-in is the Experiences search well, but that
field already carries the s2149 external
textFieldWellBevelHost (twenty-first field), so
it was not duplicated; the next truly unadopted
labeled field is the gesture-editor description
well in GestureEditorSheetView.swift.

The description well takes bevelEnabled forwarded
from item.canOwnerModify, matching its
.disabled(!item.canOwnerModify) gate, rectangular
from pack cornerSmall == 0, and the pack
cornerSmall floored at 8pt or 0 rectangular.
GestureEditorSheetView gains the linkpointTheme
environment value. Host on the field control
inside the min-height frame, caption outside;
s2063 gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1). Label,
description binding, disabled gate and onChange
untouched. iOS parameters only: touch field in a
single-window sheet, safe-area and entitlements
unchanged; nothing copied from macOS.

XCTest x2 pins the fractional above-floor
(129.75 passthrough) and below-floor
(5.75 -> 8) corner arms and the disabled state
resolving a rimless sunken light plan at
corner 128.

Census: opt-in call sites in file 0 -> 1
(53 -> 54 overall); unadopted in file: trigger,
replace-with and the step fields.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel gesture-editor
trigger sibling (80th/55th), tonal call sites,
on-device.
Mac seam owed at gate: bevel fields x79 + prior
queued seams, staged-only.
