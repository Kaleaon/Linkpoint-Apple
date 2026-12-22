# Session 1777 - desktop chrome presentation seam

CI 5d1922fa Lint + Swift Lint completed/failure,
Appetize in progress; cd797edb all
completed/failure (standing class). Android
unchanged at a968a26e (delta 0/0).

Landed the menu-bar/taskbar view contract as a
pure presentation seam beside DesktopModeGate:
DesktopChromePresentation (Android
DesktopChrome.kt @a968a26e metrics 32pt menu bar
+ 40pt taskbar = 72pt chrome, 216pt dropdown,
260-340x26pt chat form, 26pt pills/CAM HUD/dock,
180pt region cap; testTags as accessibility
identifiers verbatim; nearby-chat submit trim +
placeholder-iff-exactly-empty),
DesktopTelemetryPresentation (region/maturity/
fps/balance/clock fallbacks verbatim, incl. the
maturity-without-region and untrimmed-ifBlank
quirks), DesktopFloaterPillPresentation (open
only, focused > minimized > unfocused, minimized
prefix/italic). Visibility is not re-gated: the
host sets DesktopChromeState.enabled from
DesktopModeGate and renders iff enabled. Labels
come from DesktopChromeLabels (s1776). 4 XCTest.

Still owed: SwiftUI menu-bar/taskbar views +
host wiring consuming this seam, floater
registry/callbacks, Ctrl-vs-Cmd on iPad,
studio-plan wizard sheet/.pfs picker/rez
coordinator, scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode; balance + replica
only).
