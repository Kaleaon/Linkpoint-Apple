# Session 1935 — Skeuomorph tab indicator (iOS)

Android `5c1ff298` (refreshed `fc961073`, merged
#4977) excludes `usesSkeuomorphTactileBevel()` from
`showIndicator` in `resolveThemedTabRowStyle`: the
recessed tactile bevel alone marks the active
Skeuomorph tab, so the Material indicator would
double-mark it — the same rule s1923 landed for
retro bevel / aqua / gloss, which explicitly kept
the Skeuomorph indicator at the time.

iOS: `SurfaceChromePolicy.usesSkeuomorphTactileBevel
(forLayoutKey:)` (bevel surface, skeuomorph pack
only; win95/winamp stay retro, not tactile) and
`showTabIndicator` now also requires its negation.
The s1923 test moves skeuomorph out of the
keep-indicator list; new
`SkeuomorphTabIndicator1935Tests` pins suppression
and tactile-only-skeuomorph. Unknown/nil keys still
resolve nil / false — no guessed chrome.

Owed, not invented: Android also aligns the tab
bevel arcs to `navIndicatorRadius.topStart/
bottomStart` (the navIndicatorShape clip). iOS has
no navIndicatorRadius table or themed tab host
consuming it (code search 0); that needs the
per-pack radius table plus the tab host, recorded
in mirror catch-up.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode;
verified by swift_balance, a Python replica of the
truth table, and readback. Mirror catch-up: mac
skeuomorph-tab-indicator seam owed at the mac gate
(staged-only); iOS tab host + navIndicatorRadius
table owed; Android is the origin.
