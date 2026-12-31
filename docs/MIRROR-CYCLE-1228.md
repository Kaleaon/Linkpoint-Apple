# Mirror cycle 1228 (iOS) - bevel per-field adoption at custom theme name well

Seventy-fourth per-field adoption of the s2066
text-field bevel host, forty-ninth call site of
the s2157 AccessibleLabeledTextField bevel opt-in.

Apple head 2bee9446 (s2186, 73rd, contact editor
notes) verified live, not duplicated; CI 2bee9446
Lint workflows + Swift Lint + Appetize failure
at probe. Android 71770a0e..bfca612b ahead1:
TelemetryVerbositySettingsCard extraction, no new
iOS text-field contract folded.

Fresh census (sorted paths, line order): 142
AccessibleLabeledTextField call sites, 48 adopted,
94 unadopted; first unadopted is the custom theme
name well in CustomThemeStudioView.swift
(custom_theme_name_field), the only labeled field
in that file.

The theme-name well takes bevelEnabled true (no
disabled gate on the field), rectangular from
pack cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular. Theme
environment value already present in
CustomThemeStudioView. Host on the field control
inside the min-height frame, caption outside;
s2063 gate keeps non-skeuomorph packs unchanged
(host nil on shipped packs, G-544-1). Label,
theme-name binding, prompt, accessibility
label/hint/identifier, minHeight and the padded
background/clip/overlay modifiers untouched.

XCTest x2 pins the fractional above-floor
(117.75 passthrough) and below-floor
(3.75 -> 8) corner arms and the enabled state
resolving a rimless sunken dark plan at
corner 116.

Census: opt-in call sites in file 0 -> 1
(48 -> 49 overall); unadopted in file: none.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel next labeled field
in census (DiagnosticsViews endpoint override),
tonal call sites, on-device.
Mac seam owed at gate: bevel fields x74 + prior
queued seams, staged-only.
