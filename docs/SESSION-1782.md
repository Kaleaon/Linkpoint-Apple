# Session 1782 - Desktop chrome host wiring

CI 6a5cf783 (c930 taskbar): Lint completed/failure,
Swift Lint in progress, Appetize pending; 887ef85f
Lint + Swift Lint failure, Appetize queued (standing
class). Android b49dea25..ca0d54d3 ahead 1 (verbatim
GroupsScreen extraction), no iOS contract.

Landed the c930-owed Root wiring seam,
DesktopChromeHostView appended to
DockedPanelHostViews.swift (no new file, no pbxproj
change), translated from Android Root.kt @ca0d54d3:

- Menu bar (s1781) + taskbar (c930) render only
  while state.enabled (Android desktopModeEnabled =
  isWide && desktopFloatersEnabled, Root.kt:1330;
  iOS gate is DesktopModeGate, caller sets enabled),
  as safeAreaInset top/bottom so single-window
  content shrinks instead of being covered;
  disabled chrome adds no inset. 32 + 40 = 72pt.
- Dock clicks route through the verbatim
  Root.kt:1385-1398 dock-to-menu-action table (all
  12 ids; INV/RADAR are ToggleFloater inventory/
  radar, VOICE is OpenPreferences) into the same
  dispatch as menu items, unless the caller
  overrides onDockButtonClick.
- s1780 modal overlay composes above content only
  with chrome enabled + title + dismiss handler.
- Nearby chat passes through; caller enforces
  the connected-only send (Root.kt:1371-1376).
- 3 XCTest: dock table, insets, modal gate.

Owed: app-root adoption (LinkpointApp supplying
live state/telemetry/callbacks + pref), studio-plan
wizard sheet, scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica only).
