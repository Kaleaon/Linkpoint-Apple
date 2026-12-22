# Session 1775 (iOS): desktop chrome model

Android delta 98296cc4..2e1429ec (ahead 36) is
mostly merges/extractions/test fixes, but carries
one genuine feature: b9340ec0 desktop menu bar,
40dp taskbar dock, and keyboard shortcut groups
(merged 7ae8fbd2 PR #3080; 1cd1e08b translates
shell_desktop_* x11 locales and gates desktop
mode). CI a049a12f + deec874c Lint/Swift Lint/
Appetize all completed/failure (standing class).

Landed the pure model half in
SemanticLookPrimitivesPolicy.swift beside the
DesktopAdaptation tokens: DesktopMenuId (6 FMENU
menus), DesktopMenuAction (31 cases),
DesktopMenuItemSpec, DesktopFloaterEntry +
definition/panel-state seam, DesktopDockButtonId
(12 CBTN, 8 defaults), DesktopChromeState value
state, menuItems builder (file 7 / edit 7 / view
dynamic / world 10 / build 9 / help 6, labels +
shortcut labels verbatim Android), WAI-ARIA
menubar navigation reducer, and the hardware
shortcut resolver with text-input/modal gating.
5 XCTest added. Every quoted Android label/id/
shortcut string verified present verbatim.

Owed: menu-bar/taskbar SwiftUI views, Root
desktop-mode gate equivalent, shell_desktop_*
i18n labels, floater registry wiring (floaters
default empty; no panels invented), dispatch
callbacks, Ctrl-vs-Cmd presentation on iPad,
studio-plan wizard sheet/.pfs picker/rez
coordinator.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance +
python replica + verbatim-string check only;
XCTest added for CI.
