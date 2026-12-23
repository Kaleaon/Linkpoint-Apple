# Session 1803 — desktop menu + dock i18n

Mirrored Android bacca81e (31 desktop menu item
labels) and a3cf768b (12 dock labels + 12 content
descriptions, the only Android commit since
bacca81e): 55 new catalog keys
`shell.desktop.menu_item_*` / `shell.desktop.dock_*`
x11 locales, values verbatim from Android
strings_shell.xml @a3cf768b (catalog 6345 -> 6400,
pre-existing entries parsed-identical), typed
`L10n.Shell.Desktop` keys + allKeys.

`DesktopMenuItemSpec.labelKey` (defaulted nil) is
set on the 31 static items; View floater titles
stay dynamic and separators nil, matching Android
`labelRes` shape. Deviation disclosed: iOS `label`
keeps English fallback text where Android empties
it (existing iOS consumers/tests read it); the menu
view prefers `labelKey`. `DesktopDockButtonId`
gained `labelKey`/`contentDescriptionKey`; taskbar
text + accessibility label resolve through them,
English `label`/`contentDescription` kept as
fallback. 2 XCTest pin id -> key maps.

CI c83b858f Lint completed/failure (standing
class), Swift Lint/Appetize queued; 980cc07a all
completed failure/cancelled. Base 4ff6978b CI
pending, Lint failure. UNVERIFIED-ON-APPLE (no
Xcode; swift_balance + replica only). Owed: menu
header labels (File/Edit/... still English in
DesktopMenuId.label — Android shell_desktop_menu_*
exists, next chunk), scene adapter/hooks, XML
import sheet, wizard rootView placement, on-device.
