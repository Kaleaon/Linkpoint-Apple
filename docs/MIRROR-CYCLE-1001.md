# Mirror cycle 1001 (iOS)

- Apple head at cycle start: 61c276f6 (s1871 sentinel
  policy, verify-already: CapabilityAssetSentinelPolicy
  present once in StreamingCache.swift; CI pending x3).
- Android 4554fac8..691e2e19 ahead 2: 4bf5604c Anim/
  Settings/Sound sentinel (already mirrored s1871) and
  691e2e19 gesture/notecard/landmark/LSL sentinel refusal
  (new; iOS catch-up next, not duplicated here).
- Landed the c1000 staged DiagnosticsArc1000: diagnostics
  ARC section presentation + SwiftUI section view appended
  to Linkpoint/DiagnosticsViews.swift (host-fed labels, no
  invented catalog keys, nil/empty summary = unavailable
  only, 44pt touch rows, host owns sheet/safe areas/
  snapshot, no polling), 3 XCTest appended to
  AvatarComplexityCalculatorTests.swift. No pbxproj change.
- Host wiring still owed: diagnostics host feeding
  AvatarComplexitySummary.fromReports snapshots + per-locale
  labels into DiagnosticsArcSectionView.
- Verification: swift_balance ([],0) x2, replica checks,
  no trailing whitespace, readback after push.
  UNVERIFIED-ON-APPLE (no Xcode). Disk 50 GB below floor,
  source-only.
- Catch-up: Android 691e2e19 sentinel fetches, diagnostics
  host wiring, hop deep-link/QR, deselect base-first, scene
  hooks, bump-core API reconciliation, world-Places mount,
  on-device.
