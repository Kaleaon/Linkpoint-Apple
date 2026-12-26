# Session 1988 - themed clickable surface disabled colours

CI 8e762fae Lint/Swift failure standing, Appetize
in progress; 91b9e6c7 all failure. Android
44e39e91..d22d70f8 ahead55 merge train (cyberpunk/
HUD token migration, Tier-1 l10n, tablet tests,
density tokens); genuine 05baf9da taken: unspecified-
backdrop disabled dimming stays consistent.

Android resolveThemedClickableSurfaceColors now
returns contrastBg = Unspecified whenever the
backdrop is unspecified, so disabled content/border
take plain alpha dimming instead of a contrast
floor against the container colour itself; with a
backdrop, blend + floors as before. Its test now
asserts disabled content contrast (composited over
surfaceContainer) is below enabled yet >= WCAG AA
chrome.

iOS audit at 8e762fae: ThemedControlStateTokens
(s1931) exists, no clickable-surface resolver
(code search 0). Landed
ThemedClickableSurfaceDisabledPolicy in Theme.swift:
enabled passthrough; transparent container stays
transparent; backdrop blends container opaque at
disabled alpha (0.45 / HC 0.65), content/border
blend then ensureMinContrast at disabledContentFloor
(3.0 / HC 4.5) / disabledBorderFloor (2.0 / HC 4.5);
nil backdrop = alpha-only dimming (05baf9da rule);
non-finite alphas sanitise to 0. XCTest x5.

Owed: host wiring (clickable surfaces passing real
backdrop + effective HC flag, no double native
dimming), 425aa110 localized errors, playlist HLS
f8e0c37c, region-transition ea360ba8, sheet
e0f244df, floaters/segmented/chip hosts, SeeAVs,
badge, background host, hover wiring/slider,
on-device. Mac disabled-surface seam owed at gate,
staged-only. UNVERIFIED-ON-APPLE.
