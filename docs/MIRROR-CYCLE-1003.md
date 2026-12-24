# Mirror cycle 1003 (iOS)

- Target: Apple d0b430a1..104899de is s1874's .oxp export
  audit sentinel policy (Android 1a6b296c), iOS-origin
  verified-already, not duplicated. Android
  1a6b296c..27ad84c5 (sentinel task-asset masking/refusal)
  is a fresh catch-up contract, not taken this cycle.
- Chunk landed: the cycle-1002 staged diagnostics ARC
  host (DiagnosticsArcHostSnapshot +
  DiagnosticsArcHostSectionView) appended to
  Linkpoint/DiagnosticsViews.swift, mounted in
  BugReportsView's List behind optional
  `arcSummary`/`onArcRefresh` parameters (nil default:
  login hosts show the unavailable row, no environment
  assumption, no fabricated zeroes), 4 XCTest appended to
  AvatarComplexityCalculatorTests.swift.
- Snapshot builder dedupes nearby reports by avatarId
  (highest score, then triangles), and its prim-scene
  form reuses bodyAttachmentsByOwner + evaluate exactly
  as evaluateSelf, self included for badging, evaluated
  self as fallback. Refresh is an explicit 44pt tap
  only; no polling or background work. iOS parameters:
  single-window sheet, host owns safe areas/detents.
  No localization keys invented.
- Caller feed still owed: hosts holding
  RenderingSettingsStore compute the snapshot at sheet
  presentation and pass it in.
- UNVERIFIED-ON-APPLE (no Xcode on this VM); disk below
  the 55 GB floor, source-only, no downloads.
