# Session 1569 — SwiftPM localization resolution + guardrail

CI db9c8a25: localization lint PASSED (s1568 allowlist held),
Notecard CRLF fix held — simulator suite ran to completion:
4613 tests, 94 failures (previously truncated by the Notecard
crash). Lint workflows + guardrails FAILURE on one unwired
policy symbol (RadarElevationPolicy.compassPoints, 1876 > 1875).
Swift Lint FAILURE pre-existing. macOS/iOS-device/visionOS
still base XCFramework Kotlin/Native.

Largest failure cluster (~35 asserts, SlurlAndMinimap +
RLVa notice): localized strings returned their catalog keys
verbatim ("shell.minimap.zoom_close" instead of "CLOSE").
Root cause: Package.swift excluded Localizable.xcstrings from
the SwiftPM LinkpointCore target, and both resolvers
(LocalizedStrings.resolve via LocalizedStringResource,
AppLocalization.string via Bundle.main .lproj) look in
Bundle.main — which under `swift test` is the test runner and
contains no compiled catalog. In the Xcode app target
Bundle.main carries the compiled catalog, so this is a
test-environment gap, not an app bug — but it also meant no
SwiftPM test could ever verify a resolved translation.

Fixes:

1. Package.swift: Localizable.xcstrings moves from `exclude`
   to `resources: [.copy(...)]` on LinkpointCore, so the raw
   catalog ships in the SwiftPM resource bundle (Bundle.module).
   `.copy` (not `.process`) keeps this independent of SwiftPM
   string-catalog compilation support.
2. AppLocalization: when bundle lookup returns the key itself,
   fall back to parsing the raw catalog copy (SWIFT_PACKAGE
   only; nil in the app target, where the compiled catalog
   resolves first). Same locale-candidate walk as the .lproj
   lookup, plain stringUnit + plural variations (other, then
   one). Parsed once, cached.
3. LocalizedStrings.resolve: same key-returned check, delegating
   to AppLocalization.string so both resolver paths share the
   fallback.
4. RadarElevationPolicy.compassPoints is now private (only
   compassPoint(dx:dy:) reads it), clearing the unwired-policy
   ratchet without a baseline bump.

Replica extraction against the live catalog blob PASS
(zoom_close en, distance_meters de, compass_north de,
logo default en, RLVa far-touch en, rotate-waiting en).
swift_balance clean. UNVERIFIED-ON-APPLE; CI is the proof.
Remaining clusters: accessibility audits 2, AppLocalization
ratchet 3 literals, LocalizedStrings count 452v395, AppLanguage
autonym, Diagnostics persisted session, EEP + ExtEnvironment,
Filament 3, GroupInfo 2, sound 2, LiveRegions trim, plus the
newly visible post-crash tail (RenderBackend 5, Sculpt 72v64,
SessionModal sheet, SpatialAudio 2, StagedMaterial 21v20,
SystemDialog 2, ThemeContrast, TouchTarget 2, UiCopyHygiene 2,
UiFontScale 1, VoiceMixer 7, WaveStore, WorldMap wiring,
WorldTools wiring 3, ParcelAudio wiring).
