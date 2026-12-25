# Session 1932 - HUD icon button bevel rim

Android delta since dd9c3b1a: 06626ec6, ahead 25
(merge train). Taken ce01e290 (forward active state
and suppress duplicate bevel rim on HUD icon buttons);
audio c1b33db6 and the rest of the host queue remain
owed.

Android: ThemedFilledTonalIconButton gains active /
drawBevelRim (defaults false / true) feeding
roundedTactileBevel raised = !active && !isPressed,
drawRim = drawBevelRim, enabled; ThemedHudIconButton
forwards active and drawBevelRim =
!tokens.drawExplicitBorder; movement-pad and cockpit
call sites pass drawBevelRim = !drawExplicitBorder,
strafe / always-run pass their live state as active,
and the hide button's explicit border additionally
requires recessed colours. Explicit border rule:
!(surfaceTreatment == FROSTED && glassEnabled),
recessed always true.

iOS audit at 645b6cc7: ThemedHudIconButton already
carries active/selected and an explicit border
overlay, but no bevel-rim seam existed (search:
bevelRim / TactileBevel / drawExplicitBorder /
shouldDrawHudIconButtonExplicitBorder all 0).

Landed in ThemedToolChromeGeometry:
shouldDrawHudIconButtonExplicitBorder (unknown
treatment draws, not frosted),
hudIconButtonDrawExplicitBorder (recessed wins),
hidePadButtonDrawExplicitBorder,
HudIconButtonBevelState with
hudIconButtonBevelState (rim suppressed by explicit
border) and filledTonalIconButtonBevelState
(Android defaults), XCTest x3 mirroring the Android
Robolectric assertions as pure policy.

Flagged host wiring: the iOS skeuomorph bevel
renderer and the movement-pad strafe / always-run /
hide call sites still owe consuming this state;
touch parameters unchanged, no macOS shell copied.

UNVERIFIED-ON-APPLE (no Xcode here).
