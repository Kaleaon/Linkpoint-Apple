# Session s2181 - bevel per-field adoption at auto-replace entry replacement well

Sixty-fourth per-field adoption of the s2066
text-field bevel host, thirty-ninth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

s2180 270079ea verified live head, not duplicated;
CI 270079ea pending/queued x3. Android
14d8ef2f..337648e2 ahead8 (adaptive height caps,
compile regression fixes, appearance localization
merges #7002/#7004/#7007), no new iOS contract
folded.

The auto-replace entry replacement well
(auto_replace_entry_replacement_input) takes
bevelEnabled true (no disabled gate on the field),
rectangular from pack cornerSmall == 0, and the
pack cornerSmall floored at 8pt or 0 rectangular.
The linkpointTheme environment value is already
present in AutoReplaceEntryEditorSheet. Host on
the field control inside the min-height frame,
caption outside; s2063 gate keeps non-skeuomorph
packs unchanged (host nil on shipped packs,
G-544-1). Label, identifier, replacement binding,
error clearing and keyword sibling untouched;
ChatAutoReplaceSettingsView labeled fields
complete.

XCTest x2 pins the fractional above-floor (98.75
passthrough) and below-floor (7.75 -> 8) corner
arms and the enabled state resolving a rimless
sunken dark plan at corner 97.

Census: opt-in call sites in file 2 -> 3
(38 -> 39 overall); unadopted labeled fields in
file: none.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel next labeled field
in census, tonal call sites, on-device.
Mac seam owed at gate: bevel fields x64 + prior
queued seams, staged-only.
