# Mirror cycle 502 — iOS leg

## Recovery report

- Cycle 500 (Android PR #291): LANDED on Linkpoint-Apple main
  `c220f02f207d5580cb5285721455154d0298878d` (InventoryBatchFetchPolicy
  + 11 XCTest + pbxproj C500; swift_balance clean, PATCH 200,
  readback verified; UNVERIFIED-ON-APPLE).
- Cycle 501 (Android `9173f6b6..bfc2a50d`): NOT landed, and on
  inspection the delta is CI/tooling only (PRs #311-#313:
  workflow artifact names, OpenSim CI cache/diff, shared read-only
  JUnit reporter). No iOS product behaviour to mirror; recorded,
  not faked.

## This cycle

Newest Android delta `bfc2a50d..bca61a0a` (34 commits, 84 files)
identified independently via the PAT compare API. One bounded
slice mirrored: PR #328 (merge `56765c9a`, feature `952f4136`)
"Consume fire button touches and suppress trigger zoom during
fire".

iOS translation (`FireTriggerZoomPolicy.swift`, live-wired into
`WorldInputController.recomputeAxes`):

- `zoomDeltaWithoutRightTrigger` axis beside `zoomDelta`;
  left-trigger zoom-out and keyboard/non-R2 zoom-in survive,
  right-trigger zoom is removed.
- Binding-aware analog triggers: a trigger only zooms when
  bound to zoom; digital held zoom never double-counts analog.
- `rightTriggerPressed` (analog >= 0.55 or digital held),
  primary-fire gating (mouselook / script button capture), and
  `resolveActiveZoomRate` with HUD-zoom fallback at 0.01 epsilon.
- Fire-button touch decision: a tracked touch is consumed for
  its whole lifetime (down/move/up/cancel), 44 pt HIG floor;
  cancellation always releases.
- Held-source tracking in the controller (keyboard-held actions,
  digital gamepad buttons) so keyboard zoom-in survives while
  R2 is held — the exact case Android's heldKeyboardChords fix
  covers.

Defects not copied: unconditional trigger zoom regardless of
binding (the pre-existing iOS `rightTrigger - leftTrigger`),
digital+analog double-count, NaN/unclamped trigger values,
fire touches leaking into world handling.

Verification: swift_balance clean on both Swift files, python
mirror of the zoom vectors, PATCH + readback. No Xcode here —
UNVERIFIED-ON-APPLE, Appetize owed.

Catch-up: fire-button view + camera-loop call sites
(resolveActiveZoomRate / primaryFireActive / fireTouchDecision)
once the world view owns them; remaining `bfc2a50d..bca61a0a`
PRs (#314/#317/#318/#321-#327/#330/#333-#335/#339/#350/#357)
stay queued for later cycles; base U-67 untouched.
