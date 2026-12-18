# Session 1523 — Logo/crystal default descriptions localized

Chunk: the logo/crystal remainder left by session 1522, plus
the localization-lint failure on session 1521's head
(2dbee773, run 50344199155: 41 errors).

Lint fix: session 1521's five `shell.minimap.waypoint_row_*`
format keys are placeholder/coordinate-only templates
(`{waypoint} · {coords}`, `{distance} m · {bearing}°`) that are
legitimately identical to English in most locales. They are
now on the global audited passthrough allowlist
(`scripts/localization-passthrough-allowlist.json`, sorted),
which is the route the lint itself names for such keys.
Session 1522's radar keys were already clean (no value equals
English outside `en`).

Logo/crystal: `LinkpointLogoSpec`, `CrystalLoaderDefaults`,
`LinkpointCrystalDefaults` and `TeleportCrystalHeroDefaults`
gain `defaultContentDescription(in:)` (and
`defaultFullContentDescription(in:)`) backed by 5 new
`shell.logo.*` catalog keys x 11 locales under a new typed
`L10n.Shell.Logo` enum (aggregated into the shell allKeys).
The older `chrome.linkpoint_logo` entry was not reused: its
translations carry picker "Option:" prefixes in several
locales. `resolveContentDescription` takes an optional locale:
the shipped English default (or its localized form) resolves
in that locale (Full upgrades, Mark speaks the localized
default), custom descriptions pass through, nil locale keeps
the shipped English exactly. `LinkpointLogoLockupView` threads
its environment locale, so the lockup VoiceOver label is
localized end to end. The crystal mark is not drawn on iOS yet,
so its defaults are ready for their hosts.

Left: ping types (sender-supplied words), numeric m labels on
canvas, G-715-1 remainder.

Verification: catalog parity across all 11 locales, no
non-English value equals English, pre-existing catalog entries
parse-unchanged, allowlist global stays sorted and every added
entry is a genuine passthrough, swift_balance clean.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
