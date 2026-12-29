# Session 2186 - bevel per-field adoption at contact editor notes well

Seventy-third per-field adoption of the s2066
text-field bevel host, forty-eighth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

Apple head c70812a2 (mirror c1227, 72nd, SLURL)
verified live, not duplicated; CI c70812a2 Lint
workflows + Swift Lint failure, Appetize queued
at probe. Android b5bd1fb0..7dbbe8e7 ahead2:
mirror c1227 ThemedInline banner + CI guardrail
fix, no new iOS contract folded.

The notes well takes bevelEnabled true (no
disabled gate on the field), rectangular from
pack cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular. Theme
environment value already present in
ContactEditorSheet from s2184. Host on the field
control inside the min-height frame, caption
outside; s2063 gate keeps non-skeuomorph packs
unchanged (host nil on shipped packs, G-544-1).
Label, notes binding, vertical axis,
accessibilityIdentifier and line-limit modifier
untouched; contact editor labeled fields
complete.

XCTest x2 pins the fractional above-floor
(115.25 passthrough) and below-floor
(4.75 -> 8) corner arms and the enabled state
resolving a rimless sunken light plan at
corner 114.

Census: opt-in call sites in file 3 -> 4
(47 -> 48 overall); unadopted in file: none.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel next labeled field
in census, tonal call sites, on-device.
Mac seam owed at gate: bevel fields x73 + prior
queued seams, staged-only.
