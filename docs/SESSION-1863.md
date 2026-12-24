# Session 1863 (iOS) — hop HUD host wiring

- CI at start: e3622892 pending/pending/queued x3;
  7626dcff Swift Lint + Appetize cancelled, Lint failure
  (standing). Android 359c9b6a..8ada2dd6 ahead 136,
  Stitch merge train, no bounded iOS contract taken ahead
  of the queued hop-HUD host wiring.
- Landed the host layer for the s1861 pill + s1862 catalog,
  appended to DockedPanelHostViews.swift (no pbxproj):
  `HopHudLabels.localized(in:bundle:resolve:)` resolves all
  19 fields through their typed L10n keys (16
  hop_itinerary.* + common.state_* + common.cancel),
  bundle miss keeps the English default (s1858 fallback
  pattern); `HopHudHostModel` derives pill presentation,
  paused/collapsed, and the cross-grid prompt/body from
  `HopItineraryUiState` and routes the seven HUD actions
  to the s1860 controller verbs (pause toggles on the
  rendered snapshot); `HopHudHostView` is the SwiftUI
  shell: seeds from `controller.currentState()`, owns the
  single `onStateChange` slot while mounted (main-queue
  hop before `@State`), renders the pill when an itinerary
  is active, and presents the cross-grid confirmation as
  a system alert (confirm/cancel identifiers verbatim,
  dismiss idempotent so alert self-dismissal after
  confirm is harmless). 3 XCTest appended to
  ViewerUriParserTests (localized resolve/fallback, model
  visibility/cross-grid body, dispatch toggle/dismiss).
- Verification: swift_balance ([],0) on both landed Swift
  files via vectors.py import, replica asserts in the land
  script, no trailing whitespace in new content.
  UNVERIFIED-ON-APPLE (no Xcode/macOS SDK on this Linux
  VM); disk 52 GB, below the 55 GB floor, source-only,
  no downloads.
- Owed: mount `HopHudHostView` on the world screen with
  controller ownership (account bind on login, launch/
  cancel seams to NavigationCoordinator, grid-scope
  provider), hop panel (Places list/CRUD/import UI),
  deep-link/QR entry, deselect base-first, scene hooks,
  on-device.
