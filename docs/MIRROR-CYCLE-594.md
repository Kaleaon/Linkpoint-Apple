# Mirror cycle 594 (iOS): scaled-scene Metal target

Origin: Android PR #662 (merge `aa60dca0`, head
`39e56524`), "feat(gles): offscreen scaled scene FBO
with bilinear composite and draw-distance scaling"
(6 files, +940/-90).

## Android contract

- `GlesRenderScaleController`: discrete scale ladder
  0.50/0.65/0.72/0.80/0.90/1.00, 0.03 hysteresis,
  500 ms resize cooldown, immediate 1.00 fallback on
  ES 2.0 or broken FBO, even scaled dimensions with a
  16 px floor, load-pressure target
  `sqrt(target/ema)` past a 1.08 pressure ratio.
- `GlesPostBloomPass`: scene FBO at scaled dimensions
  independent of the native viewport; bloom/DoF FBOs
  and sampleable depth only when bloom/DoF is active
  (Battery Saver / PiP allocate only the scene FBO);
  scaled scene without post-processing blits linearly
  to the default framebuffer and restores the native
  viewport before HUD drawing.
- `GlesWorldRenderer`: effective draw distance from
  the governor scale with a 64 m floor (user pref
  never mutated) across culling, labels, object/light
  sync, particles and preload; thermal pressure and
  GPU-overload forwarded to the frame governor; mono
  path only; telemetry reports the real applied scale.
- Graphics settings: dynamic resolution enabled on
  ES 3.0+, badged/summarized only on ES 2.0.

## iOS translation

`ScaledSceneMetalTargetPolicy` pins the same decisions
for a Metal/Filament render target composited into the
single window's drawable. HUD and touch UI stay at
native drawable size inside the safe areas with 44 pt
targets regardless of render scale. No allocation or
composite while the scene is inactive; pending scale
transitions re-evaluate on activation. Memory warning
releases auxiliary targets first, then the scene
target, falling back to native direct rendering.
Thermal caps: elevated = Balanced (draw 0.80, scale
0.90), throttling = Conserve (draw 0.60, scale 0.72).

Defects not copied: non-finite scale fails closed to
native instead of landing on 0.50; invalid/oversized
native size yields no plan instead of a fabricated
1 px target; a backwards clock stays inside cooldown;
a requested but unsupported bloom/depth attachment set
fails closed to native with a reason instead of
degrading silently while telemetry claims the path.

## Verification

UNVERIFIED-ON-APPLE (no Xcode on this VM):
`swift_balance` via the fixed `vectors.py` import form
plus a Python replica of the vectors. Live wiring
(Metal target allocation/composite in the renderer,
governor feed, settings capability, telemetry) and
Xcode/Appetize proof are catch-ups G-594-1/G-594-2.
