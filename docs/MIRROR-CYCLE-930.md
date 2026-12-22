# Mirror cycle 930 (iOS) - Desktop taskbar view

Target verified live: Apple a4b6abc4..99f3fac2 is
session 1780's modal overlay + login container
(genuine, iOS-origin, not re-landed); session 1781
then landed the menu bar (887ef85f) on top.
Android 79ed6e15..b49dea25 is two verbatim
extractions (MapScreenDialogs,
InventoryActionBottomSheet), no iOS contract.
linkpoint-pc 1d232f75..5c3e5317 is lint-workflow
merges only, no iOS contract. CI 99f3fac2
Lint/Swift Lint/Appetize all completed/failure
(standing class).

Landed the s1781-owed SwiftUI DesktopTaskbarView,
appended to DockedPanelHostViews.swift (no new
file, no pbxproj change), consuming
DesktopChromePresentation +
DesktopFloaterPillPresentation +
DesktopChromeLabels (Android DesktopChrome.kt
@b49dea25 :430-692 read live):

- 40pt bar, 8pt horizontal padding/spacing,
  desktop_taskbar identifier; host renders iff
  DesktopChromeState.enabled, view does not
  re-gate. 26pt visual control height is the
  desktop contract; hit frames expand to the
  full 40pt bar (touch-first iOS parameters).
- Nearby-chat form 260-340x26: placeholder iff
  draft exactly empty (whitespace hides it,
  preserved), submit trims / sends only
  non-empty / clears only on send, SAY button,
  return-key send, focus reported to caller and
  cleared on disappear (Android DisposableEffect).
- Open-floater pills only, focused > minimized >
  unfocused state keys, minimized prefix/italic,
  focused semibold, verbatim identifiers.
- CAM HUD toggle (14pt video icon, localised
  label, selected trait when active) and dock
  buttons (mono 10pt, disabled unless enabled,
  content descriptions, verbatim identifiers).
- 3 XCTest: submit semantics, metrics/identifiers
  + default dock labels, pill states.

Owed: Root wiring of chrome + host + modal
(safe-area/keyboard avoidance lives there),
studio-plan wizard sheet, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode on this
VM; balance + replica only).
