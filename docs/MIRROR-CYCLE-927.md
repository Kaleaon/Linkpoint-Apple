# Mirror cycle 927 (iOS) - desktop-mode gate

Apple a049a12f..cd797edb ahead 2 (s1775 desktop
chrome model ee455f24 + s1776 shell_desktop i18n
cd797edb, 5 keys x11) verified genuine, iOS-origin;
iOS already caught up on desktop labels. Android
324694a4..a968a26e ahead 1, test-ceiling fixes only,
no iOS contract. CI cd797edb Lint / Swift Lint /
Appetize all completed/failure (standing class).

Landed the s1776-owed desktop-mode gate as a pure
policy beside DesktopChromeState: isWide at
>=720pt, isDesktopMode = isWide &&
desktopFloatersEnabled (Root.kt:1330,
ShellChromePrimitives.kt:1169 @a968a26e), pref key
desktop_floaters_enabled defaulting on only in a
desktop-class environment (caller-supplied on iOS),
30s clock only while enabled. Floater workspace
eligibility kept distinct and stricter (>=1440pt,
height >=480pt) -- chrome/workspace threshold
mismatch flagged, Android behaviour kept. Book-
posture foldable deferral and Android keypad
isWide suppression not ported (no iOS equivalent).
3 XCTest.

Still owed: menu-bar/taskbar views consuming
DesktopChromeLabels + this gate, floater registry/
callbacks, Ctrl-vs-Cmd on iPad, studio-plan wizard
sheet/.pfs picker/rez coordinator, scene adapter/
hooks, on-device. UNVERIFIED-ON-APPLE (no Xcode;
balance + replica only).
