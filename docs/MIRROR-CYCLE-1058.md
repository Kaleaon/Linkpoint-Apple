# Mirror cycle 1058 — keyboard-aware quick-actions placement (iOS)

Apple e062836e..e04b5353 is s1945 alone (sheet
list/row uncrush, Android e3c45d5d) — already
landed, not duplicated. CI e04b5353: Lint, Swift
Lint & Format and Appetize all completed/failure
(standing class, not green).

Android 5687c64f..a74f31fe (ahead 20, mostly
test/snapshot/merge churn): genuine main-source
contracts are the e3c45d5d uncrush (s1945, done),
the hud_layout_preview_cd %7$d placeholder
(queued with the HUD preview denominator; no iOS
seam), Winamp tab labels always softWrap +
ellipsis, SpatialPin flow-row verticalSpacing,
and ProfileExtrasDialog moving its quick-actions
bar inside the scrollable body while the IME is
visible and pinning it below the body otherwise.
Taken here: the quick-actions placement, the
largest bounded contract. Android head had moved
to e3752767 by leg start; that delta is unaudited
and queued for c1059.

iOS audit at e04b5353: no ProfileExtras or
pinned-footer seam; QuickActions appears only in
DockedPanelHostViews. Landed in
`Linkpoint/SheetPaneTitlePolicy.swift`:
`SheetQuickActionsPlacementPolicy.decision(
keyboardVisible:keyboardHeightPt:)` returning
placement (pinnedFooter / scrollableBody),
showsInScrollableBody, showsPinnedFooter (exact
negations — one instance, never both or none)
and footerReservesSafeAreaInset (pinned only;
with the keyboard up it owns the bottom space
and the bar scrolls with the body). Unknown
keyboard state plans for no keyboard; a visible
flag with zero/NaN height is not a keyboard.
XCTest x1 in CockpitDragDropHostTests.

Host wiring owed: profile-extras surface
consults decision (single bar, placement switch
on keyboard show/hide, safe-area inset only when
pinned), Winamp tab label wrap/ellipsis,
SpatialPin flow-row vertical spacing, archetype
host call sites/presentation/look-measure,
camera-HUD padding/preview count + i18n
placeholder, split/dual-pane/compact-height/
pie/group-perm/legacy-bake/cold-start host,
on-device. UNVERIFIED-ON-APPLE (Linux, no
Xcode): swift_balance, Python replica, readback.
Mac keyboard/footer seam owed at the staged-only
gate with desktop parameters, never this copy.
