# Mirror cycle 723 (iOS)

Origin: Apple aba67c7e..b0212fb2 is the s1470 RadarScreenModel
Int-trap hardening (iOS origin, nothing to re-mirror). Android
e1ec2cc6..9992110a is a 67-commit burst (139 files); the newest
merge (9992110a, PR #1662) enforces RLVa HUD gates
(5232f7ab + cf5b3fc4 + 5eb564ab): `canShowHud` /
`canTouchHud` in RlvaEngine, effective-visibility and touch
gating in the HUD coordinator/panel, notices.

iOS had no showhud/touchhud gate at all (search: touchhud 0
hits). This slice lands the contract in the existing
`RlvaRestrictionStore` (RlvaSharedFolderPolicy.swift), in iOS
parameters (touch input, single window):

- `canShowHud()`: false only under `@showhud=n` while enabled.
- `canTouchHud(hudObjectId:)`: false under `@showhud=n` (even
  with a `@touchhud:<uuid>=add` exception), false under
  `@touchhud=n` / `@touchall=n` unless that HUD holds a
  `@touchhud:<uuid>=add` exception; nil id probes the global
  lock for notice state; disabled RLVa always allows.
- `RlvaUiGateDecision.hudHidden` / `hudTouchLocked` (default
  false, wired in `decide`) so the shell can present the
  hidden vs touch-locked notice without re-deriving.
- XCTest mirroring the Android convention vectors: disabled,
  showhud blocks touch despite exception, lift restores,
  touchhud exception/removal, clear, touchall + exception,
  releaseObject.

Not in this slice (catch-up): host consumption — hiding worn
HUD rendering/picking and the notice in WorldViewportHostView /
WorldRenderEngine, and cancelling an active HUD grab/layout
edit on restriction change (Android SharedHudControlCoordinator
syncRlvaHudRestrictions; durable HUD visibility state must not
be mutated by @showhud=n, per 5eb564ab). Rest of the Android
burst (handoff, Poser .anim publish, LSL ergonomics, semantic
tokens, HUD contrast/safe-area, telecom, wearing-link,
texture-anim stepper, DM merge) remains catch-up, as do
G-715-1 remainder, G-702-1, G-701-1 SellLand, burst #1546.

UNVERIFIED-ON-APPLE: no Xcode here; swift_balance + Python
replica only.
