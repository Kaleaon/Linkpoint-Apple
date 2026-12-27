# Mirror cycle 1130 (iOS) - buy-land caller adoption

Origin delta c24a8622..30f7d987 verified genuine and
not duplicated: c1129 ActiveLocaleAmountPolicy
(Android 53239dab) plus s2043 Frutiger Aero control
gloss gate (Android e56655cb). Neither is re-landed.

Queued host adoption landed: BuyLandSheetView already
held the SwiftUI Environment locale but rendered price,
area, balance, shortfall and the buy-button amount as
ungrouped interpolations. All five now route through
ActiveLocaleAmountPolicy with that Environment locale
(single-window touch sheet, 44pt rows unchanged);
LandCommerceCopy.shortfallMessage now requires the
locale explicitly, so no caller can silently fall back
to the process default. A negative balance now keeps
the signed "-L$ X" shape instead of "L$ -X".

Still owed: conference collation + settings preview
audit, tab-strip badge caller, capsule/terrain hosts,
Frutiger control host wiring, on-device proof.

UNVERIFIED-ON-APPLE: no Xcode here; swift balance +
replica checks only.
