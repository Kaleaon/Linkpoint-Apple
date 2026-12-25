# Session 1944 — high-contrast gloss fill shift (iOS)

Android ba299c6d..f9591620 (ahead 3): wave-28
Publish #727 remainder d4b29220 plus test/catalog
churn. Taken: `highContrastGlossFill` from
WorldRadialPieMenu.kt. Other production deltas
(DesktopCameraHud density padding, HUD preview
visible-count string) queued, not folded.

In high contrast a mid-luminance gloss fill cannot
reach the 7:1 text floor with any foreground, so
Android shifts active/inactive gloss fills (never
the disabled fill) away from the better-contrasting
endpoint by the smallest blend making 7:1 reachable.

Landed in `Linkpoint/Theme.swift`:
`GlossPipBoyRadialPieContrastPolicy
.highContrastGlossFill` (24-step bisection, no-op
outside HC / when already reachable; iOS RGB is
opaque so no alpha to preserve) plus the s1940
token-carried overload. Host order: shift first,
then pass the shifted fill as `base` to
resolveGlossText. XCTest x1 in
ThemeContrastAuditTests.

UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback. Mac seam
owed at the staged-only gate, never this copy.
