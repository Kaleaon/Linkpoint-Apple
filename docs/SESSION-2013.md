# Session 2013 - places/outfits/scriptDebug dock

CI 13c0a8d9 + d181ad12: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
4f80484a..8ac415b3 ahead 7: merge/style churn plus
d8ca1e84 semantics fixes (HUD drag-surface semantics
hoist; ParcelBudget xray/beacon toggles gain
`checked`). iOS has no ParcelBudget inspector or HUD
2D cluster host (code search 0/0), so no iOS contract
was taken from that delta; the checked-toggle
semantics are noted for when those hosts land.

Chunk: the cycle-1107-owed remainder of Android's
pinned DOCKED_VIEWPORT set (4f80484a
DesktopMousePipelineTest: QUICK_PREFS, AO, PHOTOTOOLS,
EEP_EDITOR, POSER, PLACES, BODY_SHAPE, OUTFITS,
ANIMATION_EXPLORER, BUILD_STUDIO, TERRAIN_SCULPT,
SCRIPT_DEBUG; camera controls a separate flag there).

Landed, classification only, iOS parameters (touch,
single-window, safe areas, scene lifecycle):

- `DockedWorldTool.places` / `.outfits` /
  `.scriptDebug` cases, `hostKind == .dockedViewport`,
  no scrim, preview live, overlay gate open.
- Exact docked-set pin updated: 13 docked (Android's
  twelve + cameraControls), 5 modal, 18 total,
  disjoint + exhaustive (existing pin).
- XCTest: all three dock with compact host plan
  (288pt, interactive, no scrim) + set counts.

Not claimed / owed: docked-host mounting and
tool-menu wiring for the three (OutfitsView and
ScriptDebugConsoleView exist unmounted in this host;
no iOS places host view yet), terrain host/menu
wiring, particle-owner chip host, phototools
drawer/chat-banner token consumers, minimap/
top-banner/keypad hosts, on-device.
UNVERIFIED-ON-APPLE (no Xcode here; CI/Appetize owed).
Mac places/outfits/script-debug docked seam owed at
gate, staged-only.
