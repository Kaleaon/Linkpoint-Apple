# Mirror cycle 855 (iOS) - live Mini-Map cockpit mount

Apple 3f2fc949..fa67f05e is s1688 alone (Gestures
quick-play labels i18n, Android aea0d64b): iOS-origin
contract out, nothing to mirror in. Android
eb3506e4 phototools look-header reflow is
verified-already on iOS: the grading reset is its own
full-width row (ExposureToneMappingControlsContent),
never squeezed beside a title/badge. Drawer, Landmark
bar, and Stand band are already zen-gated in the host.

Advanced instead: the opt-in Mini-Map flag was dead.
hud_show_minimap fed HudCockpitGatePlan.showMiniMap
(c853/s1686) and WorldHudSlotArchitecture decided
zen/sheet/pick suppression, but no host surface
mounted on either signal. HudMiniMapMountPolicy is
now the single mount decision (gate AND slot AND not
snapshot capture, exhaustive 8-mask tests), and
WorldViewportHostView mounts a safe-area
top-trailing Mini-Map chip (>=44 pt, existing
connected-minimap label, no new catalog keys) opening
MinimapView as a sheet. The 256 pt corner canvas
overlay (D-U79-2) remains owed and is not faked.

UNVERIFIED-ON-APPLE (no Xcode here).
