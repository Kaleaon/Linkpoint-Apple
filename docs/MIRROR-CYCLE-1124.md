# Mirror cycle 1124 (iOS) - virtual joystick axes resolve radially

Android cb9b009b (merged ae32bf16) fixed VirtualJoystickMath:
axes were resolved by per-axis deadzone crossings, so a small
45-degree diagonal just past the radial deadzone (mag 0.2121,
components 0.15 < 0.18) produced no forward, turn, or strafe.
Resolution is now radial: unit-direction components against
sin(22.5 degrees) = 0.3827 split the 8-way sectors, TURN shaping
is effectiveMag x horizRatio, and mag <= 0.001 is neutral even
with a zero deadzone (no NaN at origin).

iOS VirtualJoystickMath carried the pre-fix per-axis logic
verbatim (cycle 338). This leg ports the radial resolution with
Android's MobileDailyDriverTest vectors: small diagonals in TURN
and STRAFE, near-cardinal cleanliness, zero-deadzone origin.
The existing (50,-50) diagonal vector moves -0.39024 -> -0.33785
under radial shaping; pure-axis vectors are unchanged.

Touch parameters unchanged: 136pt pad, centre-measured
DragGesture, host owns safe-area placement.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
