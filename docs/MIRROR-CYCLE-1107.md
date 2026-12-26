# Mirror cycle 1107 (iOS) — terrain sculpt docks

Android `9a22c0f3..4f80484a` (ahead 1, shard-0 cluster)
pins `TERRAIN_SCULPT` in the `DOCKED_VIEWPORT` set in
`DesktopMousePipelineTest`
(`dockedViewportToolsAndCamControlsReleasePointerCapture`:
QUICK_PREFS, AO, PHOTOTOOLS, EEP_EDITOR, POSER, PLACES,
BODY_SHAPE, OUTFITS, ANIMATION_EXPLORER, BUILD_STUDIO,
TERRAIN_SCULPT, SCRIPT_DEBUG; camera controls are a
separate flag on Android, a tool case on iOS).

Apple `820a8ed1..536fcb68` is the s2011
`DensityTokenPolicy` producer (iOS origin, verified
already; s2012 `d181ad12` resolved-layout host landed
on top mid-leg, disjoint files, not duplicated).

## Gap

`DockedWorldTool` had no `terrainSculpt` case at all
(code search: `terrainSculpt` only in the SheetPane
grid-lead policy), so terrain sculpting could not mount
in the docked host. The other two Android arms were not
taken: the particle-owner chip `selected = !blocked`
semantics (no iOS particle-owner chip exists; the
selected-when-unblocked polarity is also a defect not
to copy blindly into VoiceOver traits) and the
SafeListItem tag-helper test pins (Android test-only).

## Landed

- `DockedWorldTool.terrainSculpt` case, `hostKind ==
  .dockedViewport`, no scrim — live-preview tool in iOS
  parameters (touch, single-window, safe areas, scene
  lifecycle): preview stays live, overlay gate stays
  open, detents/collapse as for any docked tool.
- `dockedViewportTools` / `modalSheetTools` exact-set
  pins mirroring Android's pinned-set test, so a tool
  cannot silently drift between hosts.
- XCTest: terrain dock classification, host plan
  (compact 288pt, interactive, no scrim), exact
  docked/modal sets, disjoint + exhaustive.

## Not claimed / owed

- Android PLACES / OUTFITS / SCRIPT_DEBUG are also
  docked there and have no iOS `DockedWorldTool` cases
  yet — owed, not silently claimed by this pin (the
  iOS docked set is 10 incl. cameraControls; Android's
  is 12 plus the camera flag).
- Terrain-sculpt host view + tool-menu entry wiring,
  particle-owner chip host, on-device verification.
- UNVERIFIED-ON-APPLE (no Xcode here; CI/Appetize owed).
