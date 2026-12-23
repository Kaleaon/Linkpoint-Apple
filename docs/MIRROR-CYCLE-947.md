# Mirror cycle 947 (iOS) — desktop menu-header +
# keyboard-shortcut group i18n

Apple c83b858f..11ee063e is s1803 desktop menu-item
+ dock i18n (genuine, already landed; menu-item
i18n owed from c946 is done there, not duplicated).
Android a3cf768b..6ae4c358 is one commit: localize
desktop keyboard-shortcut group titles
(`shell_desktop_shortcut_group_*` x11, `labelRes` on
DesktopShortcutSheetGroup). Mirrored here plus the
s1803-owed menu headers (`shell_desktop_menu_*` x6):
9 catalog keys x11 locales verbatim Android
strings_shell.xml @6ae4c358 (catalog 6400 -> 6409,
pre-existing parsed-identical), typed
`L10n.Shell.Desktop` keys + allKeys,
`DesktopMenuId.labelKey` consumed by the menu-bar
header Text, and `DesktopShortcutSheetGroup`
(Android order desktopMenu/buildMode/
floatersAndWindows, English `label` fallback,
`labelKey` localized title). 2 XCTest pin order,
labels and keys.

Deviation disclosed: iOS has no keyboard-shortcut
sheet consumer yet (Android resolves titles in its
system Meta+/ sheet via Context); the group model
lands so that surface resolves through `labelKey`.
Shortcut item labels remain a follow-up slice, as
on Android. CI 11ee063e pending/queued x3 at land.
UNVERIFIED-ON-APPLE (no Xcode; swift_balance +
replica only). Owed: shortcut sheet consumer +
item labels, XML import sheet, base slider sex
table, wizard rootView placement, scene
adapter/hooks, on-device.
