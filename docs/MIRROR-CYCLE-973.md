# Mirror cycle 973 — inventory date-filter sheet UI (iOS)

Origin verified: Apple 59d86537..2d8c5868 (session 1837) wired the
cycle-972 date-filter policy through the list pipeline with the
persisted last-logoff stamp — genuine iOS-origin, not duplicated.

Landed: the owed filter-sheet date section in
`InventoryFilterSheetView` (single-window sheet, 44pt targets):
Since Logoff switch with summary / no-prior-logoff fallback summary
(Android e5500925 strings, verbatim in all 11 locales), newer/older
segmented picker and hours/days number-pad fields disabled while
Since Logoff is on (Android relativeDateEnabled), age input through
`InventoryDateFilter.parseAgeInput`. Active-filter chip
(`inventory_active_filter_date`) removes only the date rule; its
label is Since Logoff, or direction + age parts from the new pure
`ageComponents` (days first, sanitised). 8 new L10n keys
(`shell.inventory_ext.filter_*`) in LocalizedStrings + allKeys and
Localizable.xcstrings (11 locales each, sorted insertion).

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out: macOS date
section/chip owed at the mac gate.
