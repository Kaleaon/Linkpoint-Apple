# Mirror cycle 775 (iOS) — land staged c765 radar elevation

Apple delta ec5e98c5..d8bd4f77 = s1564 production McpBridge
main-actor start fix (118d9c2e) + s1565 test-only manifest
audit (d8bd4f77); iOS origin, nothing to mirror in.

Landed oldest staged chunk c765: RadarElevationPolicy
(Android RadarElevationLogic, 261c7255) — 16-point per-avatar
badge bearing (22.5-degree sectors, non-finite nil, zero
North), elevation delta via the existing
RadarAccessibility.saturatingRoundedMeters, badge label
(+Nm/-Nm/LEVEL/em dash, RLVa hide). Tests added; both files
registered in project.pbxproj (ids 02B8-02BB, app + test
Sources phases). Replica: 51 compass checks PASS.
swift_balance clean. UNVERIFIED-ON-APPLE (no Xcode).

Queued: L10n intercardinal keys + radar-row wiring, land
c766-c770/c772/c774 staged, ground-sit/PiP audit.
