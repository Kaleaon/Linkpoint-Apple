# Mirror cycle 1052 iOS leg (Android fc961073)

Target note: the c1051-specced gloss/Pip-Boy radial
pie HC policy already landed in s1937 (3114e824,
GlossPipBoyRadialPieContrastPolicy + bestOnGlossedColor
in Theme.swift), and Android b4571eaf..26d73d70 is
test/compile fixes only (spotless pie-floor test,
await races, dead-Elvis compile fix) with no iOS
contract. So this leg took the next queued item:
top-bar bevels from fc961073 (Root voice button +
AccessibleControls master-mute refresh).

Landed in ThemedToolChromeGeometry
(Linkpoint/ThemedToolChrome.swift):
TopBarButtonChrome (retroBevel / skeuomorphBevel /
themedBorder, Android `when` order) and
topBarButtonBevelState(forLayoutKey:selectedOrChecked:
isPressed:cornerSmall:) reusing the s1923/s1935
key-keyed usesRetroBevelChrome /
usesSkeuomorphTactileBevel predicates. Skeuomorph
branch pins Android exactly: cornerRadius =
max(cornerSmall, 8), raised = !(selectedOrChecked ||
pressed), drawRim = true (no explicit border in this
branch, so no duplicate-rim suppression -- unlike
the s1932 HUD icon button; rim colour is the host's
border colour). Pressed is only sampled under
skeuomorph on Android, so it cannot depress retro /
themed-border chrome here either.

Owed, not invented: host wiring (iOS top-bar voice /
master-mute buttons consuming this state, pressed
tracking via touch), bevel renderer. UNVERIFIED-ON-
APPLE. Mirror catch-up: mac top-bar bevel seam owed
at gate, staged-only.
