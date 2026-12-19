# Session 1603 - unicode escape fix + LEVEL l10n

CI: 3e6de836 Lint workflows SUCCESS, Swift Lint FAILURE
pre-existing, Appetize pending at audit; 8d1c9a20 Lint
SUCCESS, Swift Lint FAILURE pre-existing, Appetize in
progress (guardrails SUCCESS, visionOS unknown-platform
infra, simulator FAILURE emit-module: LocalizedStringsTests
256-257 invalid Swift unicode escapes from mirror c791
D-pad labels, device/macOS in progress); a0a34d9c Lint
SUCCESS, Swift Lint FAILURE pre-existing, Appetize FAILURE
with device SUCCESS, simulator SUCCESS, guardrails SUCCESS,
visionOS infra, macOS FAILURE InventoryView:215/1696
type-check timeouts (next layer; PoseRigged s1601 fix
cleared device/simulator).

Fix: Swift requires the braced unicode escape form; c791
and s1602's compass test used the unbraced form. Converted
every unbraced escape in LocalizedStringsTests and
RadarElevationPolicyTests to braced form (same code points).

Chunk: badgeLabel LEVEL was hardcoded English. Added
shell.radar.elevation_level x11 locales, exact Android
radar_elevation_level values (Android c95240b4; catalog
4677 -> 4678, sorted; ko value copied verbatim from
Android even though it reads as a mistranslation - parity
first, Android-side fix mirrors in), typed
L10n.Shell.Radar.elevationLevel + allKeys,
badgeLabel(deltaMeters:hideLocation:locale:) default en,
MinimapView passes environment locale, fr/es exact-value
tests. UNVERIFIED-ON-APPLE; CI is proof.
