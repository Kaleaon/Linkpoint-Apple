# Session 1762 - typed terrain RAW xfer failures

2026-12-22 ~06:50 CST. Apple head unchanged
0614abd2 (mirror c915 Pose preview renderer);
CI 0614abd2 and db543386 both Lint + Swift Lint +
Appetize completed/failure, standing class.
Android 1598cf9b..89544f1b ahead 56: Metro
adaptive grids / compact-height rail / book-nav
Stitch merge train, no bounded iOS contract taken.

Advanced the queued typed core-failure mappers
(Android ddbbe67c), terrain half: iOS had no
TerrainRawXfer surface (code search 0). The 13
settings_estate_admin_terrain_* strings (11 xfer
failures + read/write selected-file errors) land
in Localizable.xcstrings x11 verbatim from Android
strings_settings.xml @89544f1b -- Android-localized
in all 10 locale variants, %1$d -> %1$lld --
with typed L10n.Settings.estateTerrain* keys +
allKeys (raw Android key vocabulary, s1754
precedent).

TerrainRawXferFailure mirrors core's sealed
interface case-for-case (invalidFileSize carries
actual/expected, downloadSizeExceeded declared/
max), and TerrainRawXferErrorLabels renders each
case with Android mapper parity: invalid size
renders expected first, size-exceeded shows the
declared byte count only when present. Per-field
English degradation with exact-specifier template
guards. 4 XCTest.

Still owed: estate terrain tab caller wiring
(RAW download/upload over Xfer -- no packet path
invented here), and the studio-plan half of
ddbbe67c (parse/rez typed failures + world_build_
rez_studio_plan_* catalog).

UNVERIFIED-ON-APPLE (no Xcode here; disk 59 GB
above floor, source-only).
