# Session 1747 (iOS) - Show HUDs in mouselook

Apple head 3d0f4720 (mirror c903 MD5 bake-hash
caller); CI there pending x3, 6038e17a Lint failure
with Appetize/Swift Lint cancelled. Android
06182b08..1090f3c9 ahead223, mostly Stitch merges;
genuine bounded contract taken: PR #3003
(277d7070) hide worn HUDs in Mouselook.

Android contract: Prefs.showHudsInMouselook key
show_huds_in_mouselook default false (HUDs hidden
in first-person), Controls switch under the
mouselook self-visibility selector
(controls_show_huds_in_mouselook_toggle), and
SharedHudControlCoordinator.canShowHuds =
rlvaCanShowHud && (cameraMode != MOUSELOOK ||
showHudsInMouselook) - RLVa @showhud=n always wins.

iOS had none of it (no key, no toggle, no gate).
Landed: catalog shell.controls.show_huds_in_
mouselook_title/summary/hidden_notice 3 keys x11
verbatim Android settings_show_huds_in_mouselook_*
+ world_hud_mouselook_hidden_notice @277d7070,
typed L10n.Shell.Controls keys + allKeys,
ShowHudsInMouselookPolicy/Store/Labels seam in
WorldRenderEngine.swift (per-field English
degradation), Controls toggle in the mouselook
visibility section (load on appear, save on
change, 48 pt, Android testTag as identifier),
3 XCTest (8-mask truth table, store default/round
trip, label degradation).

Still owed, not claimed: the render/pick gate
caller (canShowHuds has no iOS HUD-pass consumer
yet) and the hidden-notice surface. Code search
was rate-limited this session; gap verified by
direct file reads instead.

UNVERIFIED-ON-APPLE (no Xcode here; disk 53 GB
below floor, source-only).
