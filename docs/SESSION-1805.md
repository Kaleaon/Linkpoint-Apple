# Session 1805 — shortcut sheet presentation wiring

CI 47150a19 pending x3; e15334f5 Lint/Swift Lint
queued, Appetize cancelled. Android b32e3039..
405c122d is a 95-commit Stitch train (GLES probes,
Liquid Glass/LCARS parity, bulk inventory
permissions sheet, Rez Studio parcel-group
preflight); no smaller bounded iOS contract was
taken over the queued presentation slice.

Gap verified live: Help > Keyboard Shortcuts
dispatches .showKeyboardShortcuts (Meta+/) and
DesktopMenuActionRoutingPolicy.command returns
nil for it, so DesktopChromeRootView.route
dropped the action — the c948 sheet had no
presenter. Landed: DesktopShortcutSheetPolicy.
presentsSheet(for:) true only for
.showKeyboardShortcuts; route() intercepts it
before the router and sets showingShortcutSheet;
.sheet presents DesktopShortcutSheetView with
onClose clearing the state (swipe dismissal also
clears via the binding). Every other action
keeps its existing route; routing policy still
returns nil for shortcuts and its comment now
says where the action is answered. 2 XCTest.
UNVERIFIED-ON-APPLE (no Xcode; swift_balance +
replica only). Owed: XML import sheet, base
slider sex table, wizard rootView placement,
scene adapter/hooks, on-device.
