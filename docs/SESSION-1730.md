# Session 1730 (iOS) - Sun/Moon + projectors summaries

Android d3061f1a localized the Filament-only backend
badge (settings_graphics_badge_filament_only x11).
That badge is GLES-only: iOS is Filament/Metal, so
like Android's Filament backend it never shows
(GltfPbrShadowPolicy already pins this) - verified
not-applicable, no dead key copied.

The same backend-capability family had a real iOS
gap: sunMoonSummary and projectorsSummary were
hardcoded English, byte-identical to Android's
settings_graphics_backend_sun_moon_summary_filament
and ..._projectors_summary_filament. Catalog
shell.graphics.backend_sun_moon_summary_filament +
backend_projectors_summary_filament 2x11 verbatim
Android @d3061f1a (6253->6255, pre-existing
unchanged, 22/22), typed
L10n.Graphics.backendSunMoonSummaryFilament /
backendProjectorsSummaryFilament + allKeys,
SunMoonProjectorSummaryLabels seam in
GltfPbrShadowPolicy.swift (per-field English
degradation; existing constants stay the English
defaults). GLES/ES2 variants not copied - they
describe a backend iOS does not have. Seam only,
no settings call site claimed. 3 XCTest.
CI a827e2ae Lint/Swift Lint/Appetize
completed/failure (standing).
UNVERIFIED-ON-APPLE (no Xcode here).
