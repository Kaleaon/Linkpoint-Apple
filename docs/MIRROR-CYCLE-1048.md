# Mirror cycle 1048 (iOS) - radial/hairline
# high-contrast default state tokens

Android dd9c3b1a (the only commit in
4c747669..dd9c3b1a): resolveRadialPieSliceColors
and resolveHairlineChipTabTokens built their
default ThemedControlStateTokens without the
high-contrast flag, so default-reliant callers
silently got standard disabled alpha (0.45) and
contrast floors in high-contrast mode. The fix
adds a highContrast parameter feeding the
default-token resolver; explicit tokens still win.

iOS audit at c2f1458f (s1931 themed control state
tokens, verified-already, not duplicated): no
radial pie menu or hairline chip tab surface
exists yet (full-tree filename audit, 3723
entries), and ThemedControlStateTokens.Surface
listed only the five 4c747669 surfaces.

Landed in Linkpoint/Theme.swift: Surface gains
radialPieSlice and hairlineChipTab (seven total;
s1931 count assertion updated 5 to 7), and a
default-token seam - defaultTokens(highContrast:
explicit:) plus named radialPieSliceTokens /
hairlineChipTabTokens entry points. Explicit
tokens win; otherwise the default resolves
honouring the caller's flag, so high-contrast
defaults equal explicit high-contrast tokens
(Android's new test, mirrored in XCTest x3).

Flagged, not copied: the Android commit updates
no caller, so its radial/hairline hosts still owe
passing the effective flag. iOS hosts, when the
surfaces land, must pass theme OR the
linkpointHighContrast environment flag (s1931
routing rule); touch/single-window parameters
unchanged, no macOS shell code copied.

UNVERIFIED-ON-APPLE (no Xcode here).
