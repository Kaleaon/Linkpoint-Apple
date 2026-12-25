# Session 1937 - Gloss/Pip-Boy radial pie HC floors

Android b4571eaf raised gloss and Pip-Boy radial pie
branches to the high-contrast floors (text 7.0, chrome
4.5; AA otherwise), matching frosted a5f1b0d6 / cycle
1050. iOS audit at 50cbd6db: FrostedRadialPieContrastPolicy
and ensureMinContrastAgainstAll exist; no
bestOnGlossedColor, gloss/Pip-Boy pie seam, or pie host.

Landed in Theme.swift: ColorContrast.aeroGlossUpperPeak
(0.14 dark / 0.05 mid / 0.22 light smoothstep),
aeroGlossCompositedSurface, bestOnGlossedColor (preferred
else alternate only if both base and peak-glossed surface
meet the ratio, else ensure against both), and
GlossPipBoyRadialPieContrastPolicy reusing the frosted
floors: resolveGlossText at textFloor, resolvePipBoy with
strokes at chromeFloor against all six backdrops and text
at textFloor against its inactive/active partition
(malformed backdrop count ensures against all). XCTest
covers floors, gloss base+glossed 7.0, Pip-Boy stroke 4.5
x6 and text 7.0 per partition.

Owed, not invented: radial pie host + gloss/Pip-Boy tint
builders; host must pass effective high contrast (theme
OR linkpointHighContrast) -- Android's live caller still
omits it (c1051 defect, not copied). Gloss outer rim not
raised to chromeFloor on Android; flagged, not fixed
here. UNVERIFIED-ON-APPLE. Mirror catch-up: mac
gloss/Pip-Boy pie seam owed at gate, staged-only.
