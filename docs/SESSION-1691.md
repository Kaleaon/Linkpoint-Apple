# Session 1691 - declutter slice 12: Settings sections collapsed by default

CI 6bcb3bcb/cab231a4: Swift Lint + ShellCheck failure class,
Appetize pending/cancelled. Android 3e5c11f2..e7a77a03 is 15
merge/CI-fix commits (ES2 backface normals, localization parity,
tools namespace) -- no shell contract. Advanced queued declutter
slice 12 (Android e2997c0d; slices 4 and 9 landed c845/s1674):
Android Settings panels all start collapsed except the brand
header and Appearance, so Settings opens as a scannable list of
headers; search, deep links, and header taps reach every body.

iOS parameters: UnifiedSettingsHubView is push-navigation
sections of destination rows, not inline panels, and has no
brand-header section. SettingsHubSectionCollapsePolicy
(MoreHubStyle.swift, beside the slice-9 policy) starts only
appearance_interface expanded; notifications, connection,
graphics, controls/voice/privacy, and account/system start
collapsed. Section headers are 44 pt toggle buttons with
chevron and the existing localized expanded/collapsed
accessibility value; searching forces every section expanded
(matches never hidden, toggle inert while searching); a
pending settings scroll target expands its panel section
before scrolling; an initial destination still pushes directly.
Panel section ids and accessibility identifiers unchanged.

UNVERIFIED-ON-APPLE (no Xcode here; CI/Appetize and on-device
owed). Catch-up: declutter 8/5/3/11, Chat Intelligence
aeaafdbe, tombstones 7792cb5c, MCP full-control iOS, AO/map-
More, RLVa verdict.
