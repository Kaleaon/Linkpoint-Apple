# Session 2054 — skeuomorph bevel enabled + preview card

Android head unchanged 7d6bc1e3; queued bevel pair
taken. af6aef2a forwards enabled to the skeuomorph
bevel at floater caption, desktop taskbar toggle,
segmented selector, themed surface and text-field
well (previously defaulted true, so disabled
controls kept full-strength bevels). The palette
scales sheen/arc alphas by 0.38 when disabled.
348f248f gives the SKEUOMORPH_TACTILE Theme Studio
preview card a raised rimless tactile bevel at
cornerMedium and shadowElevation = tonal elevation.

SkeuomorphBevelEnabledPolicy in ThemedToolChrome.swift
mirrors both: surface routing, alpha scale, palette
alphas verbatim (raised/sunken x light/dark x
enabled), and the preview-card arm (other chromes
no bevel, shadow still equals sanitised elevation).
Disabled is never bevel-alpha alone on iOS: host
keeps disabled content colours + VoiceOver trait;
44 pt geometry untouched.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Host adoption owed: five forwarding sites +
preview-card bevel/shadow in AppearancePreview;
mac bevel-enabled seam owed at the gate, staged-only.
