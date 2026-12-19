# Session 1602 - intercardinal compass l10n

CI: 8d1c9a20 (mirror c791) Lint workflows SUCCESS, Swift
Lint FAILURE pre-existing, Appetize pending at audit;
a0a34d9c Lint SUCCESS, Swift Lint FAILURE pre-existing,
Appetize in progress; a1bd2816 Lint SUCCESS, Appetize
cancelled; 7fac71a8 device/simulator/macOS FAILURE only
the PoseRiggedUnifyPolicyTests layer s1601 fixed
(simulator SwiftPM 4649/0), guardrails Torso lint s1600
fixed, visionOS unknown-platform infra.

Chunk (queued since c765/s1567): the 16-point radar badge
bearing was English policy strings. Added the 8
intercardinal keys shell.radar.compass_{north_north_east,
east_north_east, east_south_east, south_south_east,
south_south_west, west_south_west, west_north_west,
north_north_west} x11 locales, exact Android
social_radar_compass_* values (Android c95240b4; catalog
4669 -> 4677, sorted), typed L10n.Shell.Radar keys in
compass order + allKeys. RadarElevationPolicy now maps
the sector to a key and resolves in a locale parameter
(default en, so existing vectors hold); MinimapView
marker rows pass the environment locale. Tests: fr/ja
exact-value intercardinal asserts. badgeLabel LEVEL stays
hardcoded (no catalog key yet) - separate slice.
UNVERIFIED-ON-APPLE (no Xcode in sandbox); CI is proof.
