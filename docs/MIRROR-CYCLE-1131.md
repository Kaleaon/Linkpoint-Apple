# Mirror cycle 1131 (iOS): deed/info area locale

Queued c1130 catch-up, non-conflicting with s2045
(Android newest picker/watermark/occluder/RLVa arms
stay with the Apple loop; s2044 queued-chat
fbb9d6ed not duplicated).

The parcel-info Area row and the deed sheet's Area
row still interpolated the raw integer
(`\(area) m\u{00B2}`), so a 16384 m\u{00B2} parcel
read ungrouped while the buy-land sheet (c1130)
grouped per the active UI locale. The deed sheet
also had no Environment locale at all.

- `LandCommerceCopy.areaValue(_:locale:)` composes
  `ActiveLocaleAmountPolicy.wholeNumber` + unit
  suffix once; parcel-info, buy-land and deed rows
  all call it, so the shape cannot drift.
- `DeedParcelSheetView` gains
  `@Environment(\.locale)` (iOS parameters: touch
  sheet, 44pt rows and safe areas unchanged; no
  macOS/menu-bar surface touched).
- XCTest pins en_US/de_DE grouped shapes plus
  small/zero areas.

Hosts still owed: queued-chat bubble host +
transcript + catalog (s2044), chat-prefs settings
host, capsule/terrain/badge-caller/Frutiger hosts,
keepalive/pinned/outfit. Land Impact row remains
ungrouped (separate chunk). UNVERIFIED-ON-APPLE
(no Xcode here; replica + balance checks only).
