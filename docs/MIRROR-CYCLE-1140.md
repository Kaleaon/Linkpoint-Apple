# Mirror cycle 1140 (iOS) - asset-picker fetch-state host

Android 5775abee..13b350b7 is an unused-import
cleanup (70b1d1bd since is CI docs/tooling), no iOS
contract; Apple b9504276..5a0df2b8 is s2057 preview
elevation, origin verified, not duplicated. Queued
asset-picker host taken instead (s2047 holder,
share picker adopted c1134).

InventoryAssetPickerSheetView now owns an
InventoryPickerFetchState: folder fetches route
through runFetch, failures render the classified
catalog banner (L10nKey localized in the sheet
locale, 48 pt retry, inventory_picker_fetch_*
identifiers) instead of the previous hardcoded
English error, and retry is consumed exactly once
via shouldFetchFolder -- the old refreshNonce
stayed positive forever and refetched every
already-loaded folder after the first retry.
Loading keeps the existing AsyncLoadStateView row;
folder navigation clears the error; cancellation
still propagates silently from runFetch. Touch
geometry and safe areas unchanged.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Catch-up: profile texture picker + estate terrain
picker fetch-state hosts, bevel five forwarding
sites, tonal direct-border hosts, remaining
phone-sheet surfaces, watermark host wiring,
on-device. Mac asset-picker seam owed at the
gate, staged-only.
