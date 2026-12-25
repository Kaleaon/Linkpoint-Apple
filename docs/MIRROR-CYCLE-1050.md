# Mirror cycle 1050 — frosted radial pie HC floors (iOS)

Android `a5f1b0d6` raised the frosted radial-pie inactive
text/chrome floors to 7.0/4.5 in high contrast and passed
`minTextContrast=textFloor` to `resolveLiquidGlassTint` so
the composite envelope supports the raised floor.

iOS audit at `2c3ed9f7`: no radial pie host, liquid-glass
tint resolver, or composite-envelope builder (code search
0 for each); only the c1048 default-token seam exists.

Landed the pure seam in `Linkpoint/Theme.swift`:
`FrostedRadialPieContrastPolicy` — text/chrome floors,
`tintMinTextContrast` (host must deepen the envelope at
that floor before resolving), and `resolveInactive`
(glass-on ensure against the envelope; glass-off Android
pair: onSurface stroke at 0.16 alpha, onSurface text).
The touch pie host must pass the effective flag (theme OR
environment) and build the envelope over its
safe-area-aware backdrop. Gloss/Pip-Boy branches unchanged,
matching Android. Tests in `ThemeContrastAuditTests`.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, a Python replica of the contrast math, and
readback. Mirror catch-up: mac frosted-pie HC seam owed at
the mac gate (staged-only); iOS pie host + tint/envelope
builders owed; Android is the origin.
