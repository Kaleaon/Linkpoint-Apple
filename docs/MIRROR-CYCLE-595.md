# Mirror cycle 595 — iOS leg

Android PR #842 "unified HUD presentation pipeline with native SL
root transforms" (merge e9ac03e4, head 0024513a, 18f +865/-92)
mirrored contract-level into Kaleaon/Linkpoint-Apple only, in iOS
parameters (touch, single-window phone/tablet, safe areas/notch,
strict scene lifecycle). UNVERIFIED-ON-APPLE (no Xcode here);
Appetize/CI verdict owed.

## Landed

- `Linkpoint/UnifiedHudPresentationPolicy.swift` — pure policy:
  native SL HUD projection (1.0 HUD metre = full viewport height,
  user scale clamped [0.05, 10], scripted coords clamped 64 m,
  depth compressed into the 0.015 slab under the 0.02 layer step),
  one column-major matrix shared by render/pick/VoiceOver/
  hovertext, safe-area insets converted to edge padding,
  generation-bound temporary HUD suppression for snapshot capture,
  projected HUD hovertext planning (front-most first, capped,
  safe-area anchored), animated HUD texture step planning with
  per-prim material isolation keys, stereo-preview touch guard.
- `LinkpointTests/UnifiedHudPresentationPolicyTests.swift` —
  behaviour goldens for the above.
- pbxproj + reachability allowlist entries.

Credited prior iOS work, not duplicated: HudSlotCoordinatorPolicy
(c474), WorldHudSlotArchitecturePolicy, WorldAccessibility virtual
nodes, VirtualTouchJoystick. This file is the #842 delta only.

## Android defects not copied

- Negative/non-finite scripted scale handling (magnitude clamp;
  non-finite prims excluded from extents with a count, not
  collapsed to origin).
- Unclamped anchorY/anchorZ; fitScale silently ignoring extents.
- Restore inventing an active edit HUD, resurrecting detached
  HUDs when the worn set was empty/unknown conflated, and
  clobbering visibility changes made during suppression
  (generation-bound token, nil-vs-empty worn set, stale outcome).
- Hovertext from unclamped live scale/position with no cap and a
  top-edge anchor (sanitised, capped at 32, anchored above the
  prim inside the safe area).
- Build-time-only animated-member tracking (re-derived per sync,
  duplicates collapse).

## Catch-up (G-gaps)

- G1: Filament/Metal HUD pass adopts fitMatrix + texAnimSteps
  (per-prim material instance retirement on rebuild/detach).
- G2: SwiftUI hovertext overlay + VoiceOver nodes consume
  hoverLabels / the shared matrix; snapshot capture drives
  VisibilityState suppression with restore in defer, token
  invalidated on scene backgrounding.
- G3: Xcode/Appetize run of the new tests; on-device HUD
  llSetPos/llSetScale slide/minimise check against SL.
