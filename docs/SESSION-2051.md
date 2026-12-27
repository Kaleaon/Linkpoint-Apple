# Session 2051 (iOS): Brutalist radial HUD tokens

Android 34585a59 (queued since s2050; Android head
unchanged d040b0e0, shard fix only) enforced Brutalist
tokens in the virtual joystick and radial pie menu.
iOS had none of it: the joystick focus ring is always
Circle(), there is no NavChrome.brutalist /
ChromeProfile / RadialHudStyle, and no hudOverlay
alpha tokens in ResolvedLook.

Landed BrutalistRadialHudPolicy in Theme.swift,
host-supplied verdicts in, shared decisions pinned:
either Brutalist arm (nav chrome or chrome profile)
takes the button shape for joystick capture and pie
slice focus rings (Cyberpunk octagon likewise;
Pip-Boy pie-only; Stargate/polished/glass keep the
circle); opaque HUD surface (alpha >= 1, non-finite
false as in Kotlin) forces joystick base fill and
idle knob opaque, preserving 0.80 idle / 0.88 pressed
/ 0.94 knob elsewhere; pie strokes go
opaque-calibrated under Brutalist or a non-frosted
opaque border token, frosted inactive stroke wins
over the opaque arm, legacy subtle alphas 0.28/0.16
preserved; high-contrast recalibration only when
effective HC exceeds the look's own; inactive fill
frosted-without-glass opaque, token clamped finite.

Host adoption owed: joystick capture ring + base/knob
fills, pie slice focus/strokes via
HudOverlayBorderPolicy at minAlpha 1. Mac seam owed
at the gate, staged-only. UNVERIFIED-ON-APPLE (no
Xcode on this host).
