# Session 1866 - Hop panel host wiring

CI at probe: d21fa031 (s1865) pending x3; a0c963b3
(c995) all cancelled. Android 0d6522f0..ddad806b ahead
119 Stitch train, no bounded iOS contract taken from it.

Took the queued Places/world hop host mount slice that is
bounded without inventing a mount point: Android
PlacesDrawer wires HopItineraryPanel directly to the
controller (onStartItinerary, onExitItinerary,
onToggleStopVisited, onTeleportToStop dismissing only
when launched). iOS had HopPanelSheetView with host
closures and no dispatch. Landed HopPanelHostModel
(pure, mirroring HopHudHostModel) + HopPanelHostView
appended to DockedPanelHostViews.swift (no pbxproj):
start/exit/toggle-visited/teleport/select-stop actions
route to the landed controller verbs and return the
applied/launched verdict; selecting a tour starts it so
sheet selection and stop rows agree. The host view takes
state from the world/Places host and never claims the
controller single onStateChange slot (HopHudHostView
owns it while mounted); onTeleportLaunched is the
dismiss signal. 2 XCTest in ViewerUriParserTests.

UNVERIFIED-ON-APPLE (no Xcode); disk 52 GB below the
55 GB floor, source-only, no downloads. Still owed:
actual world/Places mount of HopHudHostView +
HopPanelHostView with controller ownership, account
binding, launch/cancel seam binding to the live teleport
store, per-locale HopPanelLabels, hop deep-link/QR,
deselect base-first, scene hooks, on-device.
