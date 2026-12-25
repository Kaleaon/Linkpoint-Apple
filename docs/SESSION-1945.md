# Session 1945 — sheet list/row uncrush policy (iOS)

CI e062836e and 7fa91ddd: all completed/failure,
standing. Android f9591620..6f3d6321 ahead 3:
5687c64f unused-import drop (no contract),
e3c45d5d teleport-rally/world-target uncrush
(taken here), 6f3d6321 hud_layout_preview_cd
total placeholder %7$d in all locales (no iOS
HUD-preview string seam yet; queued with the HUD
preview count denominator).

Android e3c45d5d: member LazyColumn
heightIn(max=360dp) became heightIn(min=72dp,
max=360dp) after the viewport measured 66dp
against the 72dp floor; world-target trailing
metadata capped at widthIn(max=180dp),
end-aligned, two lines, after uncapped intrinsic
width starved the title to 0dp at 600dp.

iOS audit at e062836e: no TeleportRally,
WorldTarget, member-list or entity-header seam
(code search 0); DesktopCameraHud appears only
as a SemanticLook mention, so its density-padding
change stays queued for a camera-HUD surface.

Landed in `Linkpoint/SheetPaneTitlePolicy.swift`:
`SheetListUncrushPolicy` — primary list floor
72pt (the compact-height min body, reused not
duplicated) and cap 360pt via clampedListHeight,
trailing metadata cap 180pt / two lines via
metadataWidth, and decision(rowWidthPt:
metadataIntrinsicPt:spacingPt:
listProposedHeightPt:) returning list height,
metadata width, title remainder and an explicit
titleStarved flag. Unknown/garbage inputs plan
for the floor/cap, never for a crush. XCTest x1
in CockpitDragDropHostTests.

Host wiring owed: teleport-rally/world-target
surfaces consult decision (list frame min/max,
metadata frame maxWidth 180 + trailing alignment
+ line limit 2), DesktopCameraHud density
padding, HUD preview count denominator + i18n
placeholder, archetype host call sites, gloss
fill host order, split canonical-geometry/
dual-pane/compact-height host, pie/group-perm/
legacy-bake/cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback. Mac
uncrush seam owed at the staged-only gate with
desktop parameters, never this copy.
