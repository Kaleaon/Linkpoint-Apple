# Session 1781 - Desktop menu bar view

CI 99f3fac2 + a4b6abc4 Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
8618db36..b49dea25 ahead1 InventoryActionBottomSheet
verbatim extraction, no iOS contract.

Landed the s1777-owed SwiftUI DesktopMenuBarView,
appended to DockedPanelHostViews.swift (no new file,
no pbxproj change), consuming DesktopChromePresentation
+ DesktopChromeLabels + the s1775 chrome model
(Android DesktopChrome.kt @b49dea25 :109-427 read live):

- 32pt bar, 6pt horizontal padding, 8pt spacing,
  desktop_menu_bar identifier; host renders iff
  DesktopChromeState.enabled, view does not re-gate.
- 6 FMENU dropdowns (File/Edit/View/World/Build/Help)
  in a horizontal scroll row, items from
  DesktopChromeModel.menuItems (View floaters dynamic),
  separators as Divider, checked checkmark with the
  localised floaterOpen label, shortcut labels
  monospaced 10pt when non-blank, disabled unless
  isInteractive, dropdown min width 216 / item min
  height 32, header/item identifiers verbatim.
- Dispatch routing verbatim Android :163-168:
  toggleFloater to onToggleFloater, else onMenuAction.
- Telemetry strip: balance button, region (max 180,
  tail truncation), FPS, clock, theme-studio palette
  button; strip/balance/region/fps/clock/theme
  identifiers verbatim; text from
  DesktopTelemetryPresentation fallbacks.
- 2 XCTest pinning dispatch routing and the
  metrics/identifiers/menu order.

Owed: DesktopTaskbarView, Root wiring of chrome +
host + modal, studio-plan wizard sheet, scene
adapter/hooks, on-device. UNVERIFIED-ON-APPLE
(no Xcode on this VM; balance + replica only).
