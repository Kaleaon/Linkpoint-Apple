# Session 1778 - Desktop floater host pure seam

CI 8b98ec97 + 5d1922fa: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
a968a26e..4b91a63d ahead 2 (ChatComposer extraction +
import/test fixes), no iOS contract.

Landed the owed floater-host pure seam appended to
LayoutModel.swift (Android DesktopFloatersHost.kt
:45-148 + LayoutPackStateController.enforceFloaterRect
read live @4b91a63d; iOS gap code-search 0):

- DesktopScreenMode + screenMode(forScreenId:):
  trimmed/lowercased, world_3d/world base, login/
  connecting/appearance_sheet/settings_backup modal
  overlay, everything else (unknown included) floater.
- DesktopNavDestination + floaterPanelId: Android's
  10 panel mappings, world/more nil (iOS has no
  NavDestination type; string-keyed enum mirrors it).
- enforceFloaterRect: 216x96 floor capped by the
  viewport, then LpLayoutModel.clampFloatRect.
- resolveFloaterRect: persisted rect wins (enforced);
  chat/friends/radar/inventory/map deterministic
  defaults verbatim (inventory y=height-460 for a
  440 height preserved), other panels cascade by
  registry index % 8 x floatCascadeDp (24).

4 XCTest. SwiftUI host (drag/resize, z-order focus,
shade, minimized tray, modal overlay view), menu-bar/
taskbar views, floater registry wiring, studio-plan
wizard sheet still owed. UNVERIFIED-ON-APPLE.
