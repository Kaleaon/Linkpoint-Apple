# Session 1779 - Desktop floater composition seam

CI 7952eeff + 8b98ec97: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
4b91a63d..7a1827ee ahead 1 (GroupDetailView extraction
only), no iOS contract.

Landed the floater-host composition pure seam appended
to LayoutModel.swift (Android DesktopFloatersHost.kt
:170-415 read live @7a1827ee; iOS gap code-search 0):

- DesktopFloaterEntry/Composition + compose: zen hides
  floaters and tray; open entries in registry order
  skipping world_3d/missing/closed; visible sorted by
  stackIndex (stable), top index focused ties included,
  rects via DesktopFloaterHostPolicy; minimised keep
  registry order, no rect; shaded set threaded through.
- titleLabelKey: Android's 12 localised title keys,
  nil = registry title verbatim.
- contentRoute: Android panel-content routing incl
  groups/notices->peopleHub, area_search->areaSearch,
  blacklist->blockedList, unknown/settings->more.
- shouldShowModal all-three-present gate; host/tray/
  modal/login identifiers, tray + modal metrics,
  liveViewport 1dp floor.

4 XCTest. SwiftUI host view (drag/resize callbacks,
z-order focus wiring, shade/minimise/close actions,
tray chips, modal presentation), menu-bar/taskbar
views, studio-plan wizard sheet still owed.
UNVERIFIED-ON-APPLE.
