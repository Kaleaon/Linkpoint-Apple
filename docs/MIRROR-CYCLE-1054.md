# Mirror cycle 1054 (iOS) - top-bar host wiring

Origin: Apple df0cc426..c89a8fdd ahead 2 (s1938
group-owned permission masks a5900c58, s1939 stale
legacy-bake commit guard c89a8fdd; iOS is origin,
contract already landed, group-perm/legacy-bake host
wiring still owed). Android 284e3f42..0a5ef750 ahead 3
is wave-24 guardrail density-token spacing, ellipsis
and roborazzi/test churn only - no bounded iOS
contract, nothing duplicated.

Taken instead the queued top-bar host wiring
(Android fc961073 policy landed c1052 as
topBarButtonBevelState, no host view existed):
TopBarButtonHostPlan (skeuomorph draws bevel rim
instead of explicit border, never both; retro and
themed chrome keep explicit border, no rim) plus
ThemedTopBarIconButton, a touch single-window host
(48 pt target, selected trait mirrors
selectedOrChecked, zero-distance drag press sampling
per WorldMovementPad precedent, layout key and
cornerSmall from the live theme pack, focusable
button style retained). Voice-live / master-mute
call sites adopt this host next; no macOS chrome
copied. XCTest host-plan rows. UNVERIFIED-ON-APPLE.

Mirror catch-up: macOS top-bar host + group-perm /
legacy-bake guard seams owed at the mac gate; pie
host/tint builders and cold-start host still queued
(no iOS pie host view exists yet).
