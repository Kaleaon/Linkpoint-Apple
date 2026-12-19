# Session 1551 — SlurlAndMinimap SwiftPM test cluster

CI on d6b62811: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE. Simulator SwiftPM
test compile: 355 unique error lines including 136 non-Swift
(base XCFramework / linker) lines; largest Swift cluster was
SlurlAndMinimapTests.swift with 41 unique errors. The s1550
GroupInfoAdminHub cluster dropped to 11.

Two root causes, both fixed:

1. `MapRadarLogoAccessibility.swift` was in Package.swift's
   LinkpointCore `exclude` list, but SlurlAndMinimapTests (and
   EntityStatusAccessibilityTests) reference its types:
   RadarAvatar, RadarAccessibility, RadarMarkerKind,
   LinkpointLogoSpec, CrystalLoaderDefaults,
   LinkpointCrystalDefaults, TeleportCrystalHeroDefaults.
   The file imports only SwiftUI (UIAccessibility appears in
   comments only) and every type it references — L10n,
   LinkpointRGB, ColorContrast, linkpointFont,
   RadarDistanceRounding, the linkpointTheme environment key —
   already lives in an included file, so it is now included
   in LinkpointCore instead of excluded.
2. `testMinimapModelLabelsLocalized` called `marker(_:name:)`,
   which is a local helper inside
   `testMinimapShownamesGate1485`, not in scope there. The two
   markers are now built directly with the same field values.

Test/manifest only; nothing to mirror. UNVERIFIED-ON-APPLE:
written on Linux, proof is the Appetize simulator job.
Next clusters: McpBridgeRuntimeTests (24),
GroupInfoSheetModerationTests (20), WorldSoundEngineTests (18).
