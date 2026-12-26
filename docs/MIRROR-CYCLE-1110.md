# Mirror cycle 1110 (iOS) - core_error_* catalog keys

Android 10fd2b2e..f016491c ahead1 is test-only (catalog frame
pump / font-scale toggle determinism), no iOS contract. This
leg lands the c1109/s2016 owed catalog entries: the classifier
emitted core_error_timeout, core_notice_not_connected,
core_error_capability_unavailable,
core_error_server_request_failed, core_error_offline and
core_error_generic, but Localizable.xcstrings held none of
them (audit 0/6), so resolution would have surfaced raw keys.

Added all six keys with all 11 catalog locales
(ar/de/en/es/fr/it/ja/ko/pt-BR/ru/zh-Hans), values taken
programmatically from Android res/values*/strings.xml at
f016491c (66 values, verified equal after insertion; JSON
re-parsed, 6479 -> 6485 keys). XCTest pins the emitted key
set so a future category cannot ship uncatalogued.

Owed: estate/material host call-site migration to the mapped
error (no iOS EstatePathfinding/MaterialEditor host yet;
RegionEstateView has no raw-error site), logTag diagnostic
logging, outfits/terrain/particle-chip hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode; CI/Appetize owed). Mac
catalog-key seam owed at gate.
