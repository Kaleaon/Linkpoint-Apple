# Session 1867 (iOS) — per-locale HopPanelLabels

CI at start: 47e1e97e (cycle 996 pool null-UUID) pending
x3; eaafd6ce Swift Lint cancelled, Lint failure standing,
Appetize queued. Android unchanged at d1a8b84d since cycle
996, so no new Android contract; this session took the
queued per-locale HopPanelLabels chunk.

Audit: HopPanelLabels (cycle 995) was English-only with no
localized() resolver, unlike HopHudLabels (s1863). Of its
eight fields, three have a verbatim Android hop string
already catalogued in s1862: emptyStops = hud_empty
("No stops yet"), pausedBadge = hud_paused_badge
("Paused"), completedBadge = hud_completed
("Tour complete"). The other five have no Android
hop-panel string to mirror: empty_hint and no_stops_hint
are different sentences from the panel's empty labels,
and Active / Pending / Visited / Deferred never stand
alone in Android strings (deferred exists only as the
stop tag), so they keep their English defaults rather
than invented translations.

Landed, appended to DockedPanelHostViews.swift (no
pbxproj): HopPanelLabels.catalogKeys (the three dotted
keys in field order) and HopPanelLabels.localized
mirroring HopHudLabels.localized (typed L10n keys,
bundle miss keeps English). HopPanelHostView now takes
optional labels; nil resolves localized(in: locale) from
the SwiftUI environment, explicit labels still inject.
2 XCTest in ViewerUriParserTests (resolve/fallback with
the five uncatalogued fields pinned to English, catalog
keys match typed keys).

Verification: swift_balance ([], 0) on both landed Swift
files via vectors.py import, replica asserts in the land
script, no trailing whitespace. UNVERIFIED-ON-APPLE (no
Xcode); disk 51 GB below the 55 GB floor, source-only.

Still owed: actual world/Places mount of HopHudHostView +
HopPanelHostView with controller ownership, account
binding, launch/cancel seams, hop deep-link/QR, deselect
base-first, scene hooks, on-device. Panel fields without
an Android string stay English until Android adds keys.
