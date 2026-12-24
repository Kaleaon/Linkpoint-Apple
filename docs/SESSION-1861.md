# Session 1861 (iOS) — hop itinerary HUD pill landed

- Landed the cycle-992 staged hop HUD (staged under the s1860
  lock) on Apple head 52598411: `HopHudLabels` (English verbatim
  Android strings.xml @ b0a7facc, 19 catalog keys carried),
  `HopHudPresentation` mirroring Android
  `HopItineraryHudPill.kt` @ b0a7facc (blob c3d9fc95)
  branch-for-branch — completed/empty/retry-deferred/title
  headline precedence, visited/total progress, paused badge,
  Next-vs-Retry label, next enabled iff actionable stop, skip
  enabled iff actionable + pending remains, deferred summary
  only expanded + count > 0, collapse label/state, cross-grid
  body argument order (title, stop grid, active grid),
  identifiers verbatim — plus SwiftUI
  `HopItineraryHudPillView` (44pt touch targets, max width 440,
  Reduce Motion, caller closures for toggle/next/skip/pause/
  exit; host owns safe-area placement and dispatch), appended
  to `Linkpoint/DockedPanelHostViews.swift` (no pbxproj change).
- 4 XCTest appended to
  `LinkpointTests/ViewerUriParserTests.swift`.
- CI at session start: 52598411 Lint completed/failure
  (standing), Swift Lint pending, Appetize queued; a7e58c0e
  Lint+Appetize failure, Swift Lint queued. Android
  605e4b19..55adbe74 ahead 32, Stitch merge train, no bounded
  iOS contract taken ahead of the queued HUD.
- Verification: swift_balance ([],0) on both landed Swift
  files via vectors.py import, replica checks in the land
  script, no trailing whitespace. UNVERIFIED-ON-APPLE (no
  Xcode/macOS SDK on this Linux VM); disk 53 GB, below the
  55 GB floor, source-only, no downloads.
- Owed: host wiring (controller onStateChange -> HUD state,
  actions to s1860 dispatch verbs, cross-grid alert from
  pendingCrossGridStop, launch/cancel seam binding), hop panel
  (Places list/CRUD/import UI), deep-link/QR entry, xcstrings
  for the 19 keys, deselect base-first, scene hooks, on-device.
