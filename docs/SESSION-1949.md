# Session 1949 — phototools compact-body unpin + segmented 48pt floor (iOS)

Android delta since 2e3da7e9 was ahead 2:
942cfccf (benchmark CI record, no iOS
contract) and f4a66a98, taken here.

f4a66a98: Roborazzi landscape 640x360 found
phototools segmented tabs at 45dp touch height
and 53 fully clipped tab-body nodes. The
default compactMinBodyHeight (72dp) measures
the whole body slot, but phototools spends it
on the segmented tab bar plus body padding, so
a ~77dp slot cleared 72 while the tab-body
scroll viewport was 0dp and chrome never
unpinned. Android passes
compactMinBodyHeight = 160dp (tab bar 48 +
spacing + body padding + usable 72dp tab
viewport) and coerces segmented item touch
height to at least 48dp in every style, not
only Pip-Boy (density minTouchTarget can be
45dp).

iOS audit at 3f6dc290: CompactHeightSheet-
ScrollPolicy carries the 72pt default and
effectiveMinBodyHeight(requested:), but no
phototools body-slot accounting and no
segmented-tab touch floor (search: Phototools
docs only, compactMinBody in this policy only).
Landed PhototoolsCompactBodyPolicy in
SheetPaneTitlePolicy.swift: 160pt compact min
body decomposed as 48 tab bar + 40 spacing/
padding overhead + 72 usable viewport (the
shared floor, reused not duplicated),
tabViewportHeightPt(bodySlot:) (77 -> 0,
160 -> 72), shouldUnpinChrome (adaptive +
bounded <480 + measured slot <160; garbage/
unmeasured never unpins on its own), and
segmentedTabTouchHeightPt with a 48pt floor
under density and explicit inputs. Origin
defect flagged, not copied: Android's
explicit-minimum branch can still land under
48dp when both values do. XCTest x1.

Host wiring owed: phototools host measures
its body slot, requests the 160pt floor /
consults shouldUnpinChrome, segmented bar
applies the touch floor; radar/entity-header/
crush/quick-actions hosts, camera-HUD padding/
HUD preview, archetype/split/dual-pane/
compact-height/pie/group-perm/legacy-bake/
cold-start host, on-device.
UNVERIFIED-ON-APPLE (Linux, no Xcode):
swift_balance, Python replica, readback.
Mac phototools compact-body seam owed at the
staged-only gate with desktop parameters,
never this copy.
