# Mirror cycle 995 (iOS) - hop panel presentation + sheet

Apple s1863 hop HUD host c1b04db1 + s1864 MeshLodStore
null-UUID 03e2733c verified live (CI 03e2733c pending x3
at probe); lock clear after s1864. Android
933d4696..3ca3c75c ahead 1: TextureFetcher null-UUID
fail-closed (TextureData.kt + TextureFetcherEvictTest) -
genuine iOS audit owed next chunk, not taken here (one
bounded chunk: the queued c994 hop panel).

Landed the c994 staged HopPanelPresentation (itinerary
rows, badge precedence completed > paused > active,
stop rows selected-or-active, next-actionable pending-
then-deferred, empty states, hop_panel_* identifiers,
44pt floor, host-supplied labels, no new keys/verbs)
appended to DockedPanelHostViews.swift (no pbxproj),
plus HopPanelSheetView: SwiftUI Places-sheet shell with
host-supplied state and row closures. It deliberately
does not claim the controller's single onStateChange
slot (HopHudHostView owns it while mounted); the Places/
world host mount + controller-verb dispatch + per-locale
label resolution remain owed, as do hop deep-link/QR,
deselect base-first, scene hooks, on-device.

iOS parameters only: single-window touch sheet, safe
areas host-owned, VoiceOver progress+status; no macOS
surface. UNVERIFIED-ON-APPLE (no Xcode); disk 52 GB
below the 55 GB floor, source-only, no downloads.
