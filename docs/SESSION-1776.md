# Session 1776 - shell_desktop i18n

CI ee455f24 + a049a12f: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
2e1429ec..324694a4 ahead 1 (InfoScreens extraction
only), no iOS contract.

Landed the s1775-owed shell_desktop labels (Android
1cd1e08b, read live at 324694a4): catalog
shell.desktop.cam_hud / floater_open /
nearby_chat_placeholder / say_button / theme_studio,
5 keys x 11 locales verbatim from Android
strings_shell.xml (6322 -> 6327, pre-existing entries
unchanged, textual append). Typed L10n.Shell.Desktop
+ allKeys. DesktopChromeLabels seam in
LocalizedStrings.swift (English verbatim incl. the
ellipsis placeholder, per-field degradation on blank/
raw-key/placeholder/control values). 3 XCTest.

Still owed: menu-bar/taskbar views consuming the seam,
desktop-mode gate equivalent, floater registry/
callbacks, Ctrl-vs-Cmd on iPad, studio-plan wizard
sheet/.pfs picker/rez coordinator, scene adapter/
hooks, on-device. UNVERIFIED-ON-APPLE (no Xcode on
this VM; balance + replica + verbatim checks only).
