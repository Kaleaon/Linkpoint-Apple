# Mirror cycle 948 (iOS) — shortcut sheet consumer

Android 522437d6..b32e3039 is a 216-commit Stitch
train; its shortcut sheet item i18n (f0088906)
already landed as s1804 e15334f5 and is not
duplicated. This cycle advances the queued
consumer: DesktopShortcutSheetView appended to
DockedPanelHostViews.swift (no new file, pbxproj
untouched).

Android resolves DesktopShortcutCatalog in its
system Meta+/ sheet
(MainActivity.buildDesktopKeyboardShortcutGroups);
iOS has no such system sheet, so the translation
is a single-window SwiftUI sheet: List sections in
sections() order (9/5/12, empty omitted), group
headers and item labels via labelKey (c947/s1804),
chord display monospaced, 44pt touch rows,
safe areas via NavigationStack/List, title from
menuItemHelpShortcuts, close via common.close +
caller onClose. Read-only rows dispatch nothing;
presentation (Help > Shortcuts wiring) remains
the caller's owed slice. 2 XCTest.
UNVERIFIED-ON-APPLE (no Xcode; swift_balance +
replica only). Owed: sheet presentation wiring,
XML import sheet, base slider sex table, wizard
rootView placement, scene adapter/hooks,
on-device.
