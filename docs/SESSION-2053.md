# Session 2053 — tonal surface border suppression

Android delta since d69543ec: 7d6bc1e3 ExperiencesScreen
raw-error leaks audited already-iOS (s2052: the store
keeps only fixed capability strings plus the
core_error_generic key, so no raw text reaches the
hub/profile banner; the Android presence-only banner
arm has no iOS raw source to gate). Queued 3005a24c
taken instead (iOS tonalBorder/TonalBorder search 0).

TonalSurfaceBorderSuppressionPolicy in Theme.swift:
Android shouldSuppressTonalSurfaceBorder verbatim
(default-routed absent/solid caller border suppressed
only for tonal at standard contrast; high contrast,
default-border opt-out, rule-routing opt-out and
non-solid brush borders preserve), the tonal arm of
the role router (card/tile/badge/panel suppress,
viewport overlay never), and the effective caller
border width (0 suppressed, sanitised caller width
preserved; high-contrast floors stay with
HighContrastOverlayBorderPolicy / the host).
Suppression only removes a stroke inside the host's
existing safe-area / 44 pt touch geometry; no
hover-only reveal is introduced on iOS.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Card/tile/badge/panel host adoption (command palette,
texture console, parcel audio, reader typography,
teleport history and direct border controls in the
Android commit) owed; mac tonal-suppression seam
owed at the gate, staged-only.
