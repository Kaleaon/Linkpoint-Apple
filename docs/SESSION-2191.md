# Session 2191 - bevel per-field adoption at gesture-editor replace-with well

Eighty-first per-field adoption of the s2066
text-field bevel host, fifty-sixth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

Apple head d042ae42 (s2190, 80th,
gesture-editor trigger) verified live, not
duplicated; CI d042ae42 Lint workflows, Swift
Lint and Appetize all completed failure at
probe. Android 9cb57670..0a5a6f17 ahead 1
(CI header-rule fix), no new iOS contract folded.

The replace-with well takes bevelEnabled
forwarded from item.canOwnerModify, matching its
.disabled(!item.canOwnerModify) gate, rectangular
from pack cornerSmall == 0, and the pack
cornerSmall floored at 8pt or 0 rectangular.
Theme environment already present from c1230.
Host on the field control, caption outside;
s2063 gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1). Label,
replace-with binding, disabled gate and onChange
untouched. iOS parameters only: touch field in a
single-window sheet, safe-area and entitlements
unchanged; nothing copied from macOS.

XCTest x2 pins the fractional above-floor
(133.75 passthrough) and below-floor
(3.75 -> 8) corner arms and the disabled state
resolving a rimless sunken light plan at
corner 132.

Census: opt-in call sites in file 2 -> 3
(55 -> 56 overall); unadopted in file:
the step fields (animation/sound name+asset-id,
chat message, wait seconds).
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel gesture-editor
step-field sibling (82nd/57th), tonal call
sites, on-device.
Mac seam owed at gate: bevel fields x81 + prior
queued seams, staged-only.
