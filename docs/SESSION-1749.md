# Session 1749 (iOS) - HUD mouselook hidden notice

Apple head a18001a0 (mirror cycle 905 HUD gate caller);
CI for a18001a0 and fb29e3fd: Lint, Appetize and Swift
Lint all completed/failure. Android 5d3590f7..84228e29
ahead 301 at session start, mostly Stitch merges; no
new bounded iOS contract taken (head kept moving under
Stitch churn during the session).

s1747 landed the Show HUDs in mouselook toggle, policy
and labels (including world_hud_mouselook_hidden_notice
x11) and c905 wired the render gate, but the hidden
notice itself had no surface. Android PR #3003 shows it
in the worn-HUD panel (WorldWornHudSheets:
hiddenByMouselook = rlvaCanShowHuds && mouselook &&
!showHudsInMouselook) and blocks HUD selection while
canShowHuds is false.

iOS parity, in the surface iOS actually has: the HUD
chip menu in WorldBottomEndCluster. The host's
syncHudMouselookSuppression now also feeds
WorldBottomEndState.mouselookHudHidden (equality
guarded); the notice shows in the menu only when
mouselook suppresses worn HUDs and RLVa is not the
reason they are hidden (RLVa keeps its own notice and
hides the chip entirely), using the s1747 localized
hiddenNotice copy. While the notice is visible the
Show All / per-HUD / bring-to-front / None selection
items are disabled (Android canShowHuds gating); the
resident Hide/Show HUDs toggle stays enabled. The HUD
scale row also hides while mouselook suppresses the
HUDs it would scale. Durable displayed/show-all state
is never mutated, so exiting mouselook restores
exactly what was shown. 3 XCTest (8-mask notice/
selection truth table, scale row, notice copy).

Still owed: typing producer composer/session caller,
Pose Stand e3a4ba89, host wire-index/bake-dispatch,
scene adapter/hooks, TrustedGridDomains consumers,
on-device proof.

UNVERIFIED-ON-APPLE (no Xcode here; disk 53 GB below
floor, source-only).
