# Mirror cycle 1121 (iOS) - Groups primary navigation

Android 08bbf96e added Groups as a first-class primary
navigation destination (canonical model 12 -> 13). Apple head
at leg start was cc156016 (session 2031 floater drag elevation
over s2030 Liquid Glass HC and the s2029/cycle-1120 IM guard);
none of that duplicated this target.

Landed `PrimaryNavDestination` + `GroupsPrimaryNavigationPolicy`
in `Linkpoint/ShellChromePanelPolicy.swift`: all 13 destinations
in canonical order (Groups after Radar) with label, test-tag key
(Friends keeps legacy "people"), compact-primary flag, telemetry
bucket (Groups -> PEOPLE), compat More subscreen (GROUPS) and
destination-keyed LCARS code (04-GRP); the default compact bar
stays 6 items (Chat/Friends/Map/World/Inventory/More); the opt-in
Groups pin swaps exactly one swappable slot (Friends/Map/
Inventory/Chat, default Map) in place, and nil / non-swappable /
garbage persisted route values fail closed to the default bar --
never a 7-item bar, never a duplicated Groups. Compact selection
projects Radar to Friends only while Friends is still present
(after a Friends-for-Groups swap it falls to More, not a missing
tab). Route resolution covers canonical names plus PEOPLE /
BLOCKED / AREA_SEARCH / L$ aliases, trimmed and case-insensitive.

iOS translation: pure value policy for the touch, single-window
shell; the host renders allItems in the regular-width rail/pivot
and the resolved compact items in the bottom bar inside the safe
area at 44 pt touch targets, persisting the pin host-side.

Owed: shell host consuming the policy (rail + compact bar +
Groups screen routing), Settings pin toggle + slot picker with
l10n, wearable tint ec6e03d8, RLVa fail-closed, self-update
cancellable 8041a326, IM sheet host, HUD-chip producer/host,
wearable/banner/settings hosts, on-device. UNVERIFIED-ON-APPLE
(no Xcode on the Linux VM).
