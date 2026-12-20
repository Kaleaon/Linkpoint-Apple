# Mirror cycle 822 (iOS) — planet viewport VoiceOver labels

Android `c2bf41dc` "i18n(planet): localize planet viewport
TalkBack description" — `planet_viewport_content_description{,_named}`
2 keys x11 locales, named takes the trimmed planet name as
`%1$s`, blank name selects unnamed. Landed on iOS in
session 1647 as `PlanetViewportDescriptionLabels` in
AccessibleControls with typed `L10n.Shell.World` accessors
and catalog keys
`shell.world.planet_viewport_content_description{,_named}`
(`%1$s`->`%1$@`, pt-rBR->pt-BR, zh-rCN->zh-Hans).

iOS parameters: single-window touch shell, VoiceOver
`accessibilityLabel` on the planet viewport element,
event-time (element-build) resolution so locale changes
re-resolve; no macOS window/menu parameters. No iOS planet
viewport surface exists yet, so no call site — wiring lands
with the surface, no fake caller.

Defects not copied: Android's unnamed resource silently
ignores the extra format argument and a placeholder-less
named template would drop the name — the iOS resolver
degrades to English keeping the name instead; blank,
raw-key, double-specifier, stray-`%` and control-char
templates likewise degrade, and substitution is literal so
a `%` in the planet name is never a specifier.

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).
Catch-up: expanded/collapsed TalkBack defaults (`19487cf3`),
AO per-slot/mouselook/SmartSit iOS facet, Traveller wiring,
Privacy Shield seam, c817 plurals, PiP didStart, cache
16/20, capture/mic, on-device.
