# Session 1524 — Numeric metre canvas labels localized

Chunk: the numeric-m remainder left by sessions 1519–1523.
The minimap canvas still drew three verbatim labels in every
locale: the two edge-arrow distance labels (`<n> m`) and the
waypoint flag label (`<n> m · <bearing>°`), plus a verbatim
"Unknown region" cross-region flag fallback.

`MinimapDistanceLabel` (Minimap.swift) now owns both labels:
nil locale keeps the shipped English byte-for-byte, a locale
renders through two new catalog keys
(`shell.minimap.distance_meters`,
`shell.minimap.waypoint_flag_label`) x 11 locales. The metre
symbol genuinely differs in Arabic, Russian and Chinese; the
Latin-`m` locales are identical to English, so both keys join
the global audited passthrough allowlist — the same route
session 1523 used for the waypoint-row formats, and the route
the localization lint itself names. Typed constants join
`L10n.Shell.Minimap` and its allKeys. `MinimapView` threads its
environment locale at all three canvas sites and the
cross-region flag now uses the existing `unknown_region` key.

Left: ping type words (sender-supplied vocabulary — the U-75
ping surface does not exist on iOS yet, so there is no fixed
word list to localize), G-715-1 remainder.

Verification: catalog parity across all 11 locales with
matching placeholders, pre-existing catalog entries
parse-unchanged, allowlist global stays sorted with both added
entries genuine passthroughs, swift_balance clean.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
