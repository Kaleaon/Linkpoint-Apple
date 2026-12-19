# Session 1567 — CI regression fixes (lint + SwiftPM import)

CI verdicts: d8bd4f77 Lint workflows SUCCESS / guardrails SUCCESS;
6cacee15 (s1566) and e81a7139 (mirror c776) Lint workflows +
static guardrails FAILURE, Swift Lint FAILURE (pre-existing),
Appetize FAILURE (macOS/iOS-device/visionOS base XCFramework
Kotlin/Native, unchanged).

Two regressions, both ours, fixed:

1. Localization lint, 1 error: MinimapView.swift:1032 hardcoded
   "\(bearing) \u00b7 \(badge)" from the s1566 radar-row wiring.
   Migrated to shell.minimap.bearing_elevation_badge
   "{bearing} \u00b7 {badge}" x11 locales (catalog 4622 -> 4623,
   keys sorted) via L10n.Shell.Minimap.bearingElevationBadge
   .formatted(in:values:), same pattern as markerDistanceA11y.
   Bearing names themselves stay English policy strings until
   the intercardinal-key chunk (next).

2. Simulator SwiftPM test target emit-module failure:
   PeopleResidentFallbackPolicyTests "no such module 'Linkpoint'"
   (c776). Both it and RadarElevationPolicyTests (c775, same
   unguarded import, would fail next) now use the standard
   #if canImport(LinkpointCore) conditional import
   (FilamatCacheStoreTests pattern, s1548); both policies
   compile into LinkpointCore.

Replica template substitution PASS, swift_balance clean,
xcstrings re-parsed. UNVERIFIED-ON-APPLE (no Xcode in sandbox);
CI is the proof.
