# Session 1646 — CI root-cause fixes (plural category + vtool platform)

CI on `8bc0c57e` (s1645): macOS + unsigned iphoneos device
SUCCESS; guardrails FAILURE exactly the known outfit-copy 3
(1874 > 1871, log-confirmed); lint/strict/ShellCheck FAILURE
(known debt). Two fresh, fixable failures, both root-caused
from job logs:

1. Simulator: 4725 tests, 1 failure —
   `LocalRegionEngineTests.testLocalRegionStartFailureLabels`
   expected "…within 1 second." and got "…within 1 seconds."
   `AppLocalization.plural` relied on the `.lproj`
   `.stringsdict` lookup to select the CLDR category; under
   SwiftPM there is no compiled catalog, so it fell back to
   `string(...)` → `rawCatalogString`, which always prefers
   the `other` variation. Fix: `rawCatalogPluralString`
   selects the category (via the existing `pluralCategory`)
   for the language of the localization actually found in
   the copied raw catalog, with `other`/remaining categories
   as fallbacks; the app target (raw catalog nil) keeps the
   compiled-stringsdict path unchanged. This also fixes the
   same latent singular bug for every other plural caller
   under SwiftPM (upload summaries, login timeout).

2. visionOS Simulator: `error: unknown platform: xrsimulator`
   — s1645's SDK-name guess was wrong in the other direction
   (`visionossimulator` was rejected on `3cbaabb1`, both
   Xcode 16.4). Fix: pass the numeric `LC_BUILD_VERSION`
   platform IDs to `vtool -set-build-version` (11 =
   `PLATFORM_VISIONOS`, 12 = `PLATFORM_VISIONOSSIMULATOR`),
   which vtool parses generically regardless of its name
   table.

Android delta since `31194639`: head `c2bf41dc`, 37 commits —
AO per-slot cycling / mouselook / Smart Sit (88a4220f + PR
#2254), GLES low-memory reclamation (#2282), FrameTiming
benchmark fixes (#2283), Filament CommandBufferAge (#2286),
core test synchronization (#2281), and `c2bf41dc` planet
viewport TalkBack i18n (2 keys x11). The planet slice is the
next wireable mirror chunk (no `planet` keys in the iOS
catalog yet); AO/GLES/benchmark work is Android-internal or
needs its own surface audit. Queued surfaces re-checked:
Privacy Shield spoken labels still have no iOS shield/spoken
seam; no local-texture/mesh-scanner surface; PiP `didStart`
still has no live caller.

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).
