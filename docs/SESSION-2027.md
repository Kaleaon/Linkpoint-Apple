# Session 2027 - surface backdrop rim HC chrome floor

CI 7a8a4e03 (mirror c1118) pending x3; e10e81e8 Swift
Lint queued, rest cancelled; b5e520e0 all cancelled.
Android 7b3e64ce..5439c43c ahead 23 genuine (nav
recovery, benchmark harnesses, occlusion host, GPU
memory, control states, reader typography, HC tab/
button 7aa9bb7e = c1118, not duplicated).

Taken: Android 5439c43c, the c1117/c1118 residual -
resolveThemedSurfaceBackdropPolicy hardcoded WCAG AA
chrome for the frosted rim; now highContrast ->
chromeFloor (4.5 HC) at both rim sites, callers pass
look.highContrast. iOS had no backdrop-rim seam
(backdropRim/surfaceBackdrop search 0).

Landed ThemedSurfaceBackdropRimPolicy in Theme.swift:
defaultRimBorderColor (frosted ensures outlineVariant
against contrastRef + host-supplied composite envelope,
other treatments against contrastRef alone, both at
chromeFloor) and rim routing (solid caller border on a
frosted shader surface becomes the rim and suppresses
the surface border; non-solid caller border neither
routes nor suppresses; garbage width -> 1 pt). XCTest
AA-keep / HC-raise, envelope, routing, garbage width.
Host supplies the envelope (no iOS liquidGlassTint
producer yet), glass/Reduce-Transparency gating, and
the HC feed.

Owed: frosted card/surface host consuming the rim,
liquid-glass tint/envelope producer, Android delta
above, Filament/Metal pooled-lookup host, cyberpunk
detent, emoji focus, estate/inventory/HUD/SLURL
queued, compact hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here).
