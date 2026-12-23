# Session 1804 — desktop shortcut sheet item i18n

Android 6ae4c358..f111e663 is a 223-commit Stitch
train; the bounded iOS contract taken is
DesktopShortcutCatalog sheetLabelRes: 26 sheet
rows (9 desktop menu / 5 build mode / 12 floaters
and windows) localize their sheet labels, falling
back to sheetLabel. This is the item-label slice
c947 disclosed as owed.

Landed: 26 catalog keys shell.desktop.shortcut_*
x11 locales verbatim Android strings_shell.xml
@f111e663 (catalog 6409 -> 6435, pre-existing
parsed-identical; en asserted equal to each
sheetLabel), typed L10n.Shell.Desktop keys +
allKeys, DesktopShortcutSheetItem.all in Android
catalog order (id/group/English label/labelKey/
chord display Ctrl-Alt-Shift + key, Sit/Stand
Alt+Shift+S), sections() in Android
buildKeyboardShortcutGroups order with empty
groups omitted, 2 XCTest.

Deviation disclosed: iOS still has no shortcut-
sheet consumer view (Android resolves in its
system Meta+/ sheet); the item model + localized
labels land so that surface resolves through
labelKey, never hardcoded text. CI dc0ed398 Lint
failure; 544a89a3 Lint+Swift Lint failure,
Appetize queued; 11ee063e all failure (standing
class). UNVERIFIED-ON-APPLE (no Xcode;
swift_balance + replica only). Owed: shortcut
sheet consumer view, XML import sheet, base
slider sex table, wizard rootView placement,
scene adapter/hooks, on-device.
