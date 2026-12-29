# Mirror cycle 1237 (iOS) - bevel per-field adoption at group role title well

Ninety-seventh per-field adoption of the s2066
text-field bevel host, seventy-fourth call site
of the s2157 AccessibleLabeledTextField bevel
opt-in.

Briefed Apple a78c0bb2..9fff1373: s2199 landed
the 95th field (group batch-invite UUID) and
s2200 the 96th/73rd (group role name); neither
duplicated. Head 9fff1373 verified live; CI
Lint workflows failure, Appetize pending,
Swift Lint queued at probe.

The group role title well takes bevelEnabled
forwarded from canEditProperties && isConnected
(matching .disabled(!canEditProperties ||
!isConnected)), rectangular from pack
cornerSmall == 0, and the pack cornerSmall
floored at 8pt or 0 rectangular; theme
environment already on GroupRoleEditorSheet
(s2200). Host on the field control, caption
outside; s2063 gate keeps non-skeuomorph packs
unchanged (host nil on shipped packs, G-544-1).
Label, binding, rounded-border style, disabled
gate, identifier and minHeight untouched. iOS
parameters: touch, single-window sheet, safe
areas and lifecycle/entitlements unchanged;
translated, never copied from macOS.

XCTest x2 pins the fractional above-floor
(164.75 passthrough) and below-floor
(6.5 -> 8) corner arms and the disabled state
resolving a rimless sunken dark plan at
corner 164.

Census: opt-in call sites in file 5 -> 6
(73 -> 74 overall); unadopted in file:
role description, ban UUID.
UNVERIFIED-ON-APPLE (no Xcode here; replica +
balance checks only).
Next: CI of this head, bevel group role
description sibling (98th/75th), tonal,
on-device.
Mac seam owed at gate: bevel fields x97 + prior
queued seams, staged-only.
