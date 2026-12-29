# Session 2190 - bevel per-field adoption at gesture-editor trigger well

Eightieth per-field adoption of the s2066
text-field bevel host, fifty-fifth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

Apple head 5f146469 (mirror c1230, 79th,
gesture-editor description) verified live, not
duplicated; CI 5f146469 Lint workflows completed
failure, Swift Lint in progress, Appetize queued
at probe. Android fd41d3ce..9cb57670 ahead 3
(CI fix, verbatim extract, mirror c1230
ThemedInline), no new iOS contract folded.

The trigger well takes bevelEnabled forwarded
from item.canOwnerModify, matching its
.disabled(!item.canOwnerModify) gate, rectangular
from pack cornerSmall == 0, and the pack
cornerSmall floored at 8pt or 0 rectangular.
Theme environment already present from c1230.
Host on the field control, caption outside;
s2063 gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1). Label,
trigger binding, disabled gate and onChange
untouched. iOS parameters only: touch field in a
single-window sheet, safe-area and entitlements
unchanged; nothing copied from macOS.

XCTest x2 pins the fractional above-floor
(131.75 passthrough) and below-floor
(4.75 -> 8) corner arms and the enabled state
resolving a rimless sunken dark plan at
corner 130.

Census: opt-in call sites in file 1 -> 2
(54 -> 55 overall); unadopted in file:
replace-with and the step fields.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel gesture-editor
replace-with sibling (81st/56th), tonal call
sites, on-device.
Mac seam owed at gate: bevel fields x80 + prior
queued seams, staged-only.
