# Mirror cycle 1106 (iOS) — large-type effective font scale at minimap / top-banner / keypad breakpoints + density-token banner padding

Android origin: 9a22c0f34f50ffe91a6b967e2ae8ed7fafed62c3
(guardrail cluster: raw fontScale reads in minimap, top-center
banner slot and block keypad switch to currentEffectiveFontScale()
so in-app Large Type applies; chat top-banner vertical padding
moves from literals to density tokens compactSpacing/microSpacing,
STANDARD-identical; rail-indicator 4dp cap documented and
focus-ring shape radius tokenised — those two arms have no iOS
seam yet and are not claimed here).

iOS audit @ a39b7c50: s1961 EffectiveFontScalePolicy (1.35 floor)
landed in UiFontScale.swift but no breakpoint consumed it;
bannerStartPadding / shouldStackAxisButtons / TwoByTwo /
minimapChrome / chat_reconnecting_banner code searches returned
0, compactSpacing only in docs. This cycle is the breakpoint
application, not a duplicate of the floor.

Landed in Linkpoint/UiFontScale.swift:
LargeTypeBreakpointPolicy — minimapChromeFontScale (effective,
idempotent floor), topBannerStartPaddingPt (64 when effective
>= 1.5 or container < 340pt, else 12), shouldStackKeypadAxisButtons
(effective >= 1.5; the 1.35 floor alone never stacks, verbatim),
shouldUseTwoByTwoPresetGrid (>3 presets and screen <360pt or
container <320pt or effective >= 1.3, which the floor trips;
Android's dropped max(raw, effective) not reintroduced), and
chatBannerVerticalPaddingPt (reconnecting/incoming-call =
compactSpacing, incoming-call feedback = microSpacing, horizontal
stays listSpacing; garbage tokens fall back to the STANDARD
literals 6/4). Unknown/non-finite width is never narrow and
non-finite scale never trips a breakpoint (iOS garbage rule).

iOS parameters: touch, single-window, safe-area measured widths
are the host's to feed; Dynamic Type / shell multiplier is the
scale input the surface already derives, and which setting drives
the large-type flag remains the host's call. Owed hosts: minimap
overlay + viewport placement, top-center banner slot, block
keypad, chat top banners, and the density-token producer
(s2010 phototools drawer seam). UNVERIFIED-ON-APPLE (no Xcode).
