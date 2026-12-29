# Mirror cycle 1224 (iOS leg) - bevel per-field adoption at AO new-set-name well

Sixty-fifth per-field adoption of the s2066
text-field bevel host, fortieth call site of the
s2157 AccessibleLabeledTextField bevel opt-in.

Briefed Apple head 270079ea (s2180, 63rd field,
38th opt-in); live head had raced to 3311ecd3
(s2181, 64th/39th, auto-replace replacement),
verified not duplicated, CI queued/pending x3.
Fresh census first unadopted labeled field:
ClientAoSettings new-set-name.

The AO new-set-name well takes bevelEnabled true
(no disabled gate on the field; the Create button
gate is untouched), rectangular from pack
cornerSmall == 0, and the pack cornerSmall floored
at 8pt or 0 rectangular. The linkpointTheme
environment value is already present in
ClientAoSettingsView. Host on the field control
inside the min-height frame, caption outside;
s2063 gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1). Label,
newSetName binding, minHeight, onSubmit and the
animation-name / asset-UUID siblings untouched.

XCTest x2 pins the fractional above-floor (99.75
passthrough) and below-floor (6.75 -> 8) corner
arms and the enabled state resolving a rimless
sunken dark plan at corner 98.

Census: opt-in call sites in file 0 -> 1
(39 -> 40 overall); unadopted labeled fields in
file: animation name, asset UUID.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel AO animation-name
field, tonal call sites, on-device.
Mac seam owed at gate: bevel fields x65 + prior
queued seams, staged-only.
