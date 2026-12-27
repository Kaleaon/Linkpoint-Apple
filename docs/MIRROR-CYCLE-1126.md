# Mirror cycle 1126 (iOS) - chat display preferences

Newest Android 9d2c6b70 (map/group-notice/estate/tile active
locale) audited first: no iOS arm. Minimap and world-map
readouts already format through the Environment locale, group
notice timestamps use SwiftUI Text(Date, format: .dateTime)
under the app-set Environment locale, and iOS has no estate
top-objects or map-tile ONLINE/OFFLINE pill host. Apple newest
5c654c6d is s2037's gesture-wait locale, not duplicated.

Queued genuine taken instead: Android 22a15154 independent
chat font size + timestamp preferences. iOS search for
chatFontSize/showTimestamps was empty.

Landed in LocalChatModel.swift: ChatFontSize (small 0.85 /
medium 1.0 / large 1.15 / huge 1.30, storage keys identical,
fromKey trims/lowercases with medium fallback), ChatDisplayPrefs
(defaults medium/true/false, Android preference keys), and
ChatDisplayPrefsPolicy (scaledPointSize identity at medium,
garbage base floors to 0; timestampText nil when hidden,
medium time style with seconds else short, host locale/zone).
XCTest pins the Android 14pt and 2026-01-15 14:22:08 UTC en_GB
vectors. Settings host (picker/toggles/persistence) and
transcript consumption are owed; policy first, as prior cycles.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
