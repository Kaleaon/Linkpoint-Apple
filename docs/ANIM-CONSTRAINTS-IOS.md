# .anim joint constraints — iOS parity spec (mirror cycle 175)

Target: Linkpoint-Android trunk commit `e62cc9fb`
("feat(core): .anim joint constraints — POINT/PLANE solver, player
collection, rig FK apply (Phase 1)", parent `d8dc1da7`,
committed 2026-12-04T21:16:47Z): the `.anim` joint-constraint
consumer the Phase 1 depth re-audit (run 24) recorded as
parsed-but-unconsumed. `AnimConstraint` was decoded and carried
on `KeyframeAnim` with zero references outside `AnimDecoder.kt`;
this commit gives it a solver (`AnimConstraints.kt`), collects it
in `AnimationPlayer.evaluate` (`BlendedPose.constraints`), applies
it in `AvatarRig.computePose` (solve after the first FK pass,
re-run FK with solved rotations/positions), and treats
constraints-only poses as non-null in `AvatarRenderer`.

Trunk source, SHA-verified by recomputing the git blob hash of
the fetched content (all 5 recomputed SHAs match the contents-API
SHAs for the commit):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---:|
| `core/.../scene/AnimConstraints.kt` | `f1e912a8…` | 17,548 | +332 new |
| `core/.../scene/AnimationPlayer.kt` | `7581e381…` | 8,442 | +9/−0 |
| `core/.../scene/AvatarRig.kt` | `2fa5a99e…` | 45,298 | +61/−25 |
| `app/.../world/AvatarRenderer.kt` | `38ceadc9…` | 25,484 | +3/−1 |
| `core/.../AnimConstraintsTest.kt` | `cbee768f…` | 14,664 | +324 new |

iOS landing: `Linkpoint/AnimConstraints.swift` (new, 655 lines —
`AnimConstraints` solver, `AnimConstraint` record,
`AnimJointDef` + the 157-joint `AnimRigJoints` table,
`AnimBlendedPose` seam, `CameraQuat.inverse()`) +
`LinkpointTests/AnimConstraintsTests.swift` (new, 286 lines — 11
tests) + pbxproj ids `…6026D` (AnimConstraints FileReference) /
`…6026E` (BuildFile, app Sources) / `…6026F`
(AnimConstraintsTests FileReference) / `…60270` (BuildFile, test
Sources). No `.anim` player or rig exists on iOS yet (no
AnimDecoder / AnimationPlayer / AvatarRig — O-SL-2); the solver
and its seam land first, the player and rig land on them.

## F175 — findings (trunk rule, pinned from the fetched blobs)

- F175.1 **The weight formula, verbatim, quirk included.**
  `constraintWeight` returns 0 before `easeInStart` and 0 after
  `easeOutStop` (early returns, before the formula), 1 when
  `easeOutStop == 0` (reached only at `time == 0`, since any
  `time > 0` already returned 0), else
  `min(clampRescale(time, easeInStart, easeInStop, 0, 1),
  clampRescale(time, easeOutStart, easeOutStop, 1, 0))`
  clamped to [0, 1]. `clampRescale` guards zero-span windows:
  `value >= inMin` returns `outMax`, else `outMin`. The
  easeOutStop == 0 quirk is the viewer's (`if (time >
  mEaseOutStopTime) return;` runs before the formula's
  `easeOutStop == 0 ? 1 : ...` branch) — mirrored, not fixed.
- F175.2 **The chain contract.** Chain indices are the source
  joint's ancestors: index 0 is the source joint's parent, index
  `chainLength` is the root. Segment lengths come from the
  keyframed world positions; reachability is
  `|root − target|² · 0.95 ≤ totalLength²`, applied immediately
  (the viewer smooths it over frames; the stateless cut does
  not). Shear moves each intermediate joint toward its keyframed
  position plus its fraction of the source-to-target vector;
  verlet relaxation runs at most 20 iterations with
  `JOINT_LENGTH_K = 0.7`, velocities damped ×0.7 per iteration,
  early exit when every acceleration is below `0.0005²` and at
  least 1 iteration has run. Shortest-arc fixups run root-down;
  the end joint keeps its pre-solve world orientation (its local
  rotation is recomputed from the pre-solve world rotation and
  the solved parent rotation). Partial weight (< 1) blends each
  fixup through nlerp. `forwardKinematics` is re-run after every
  fixup so the next one sees live values.
- F175.3 **`chainLength == 0` is positional only.** The source
  joint's local position offset moves by
  `source_to_target * weight`, converted into the source joint's
  parent space by the parent's inverse world rotation. (The
  viewer moves the END joint instead and only with POS usage;
  the trunk's adaptation — moving the source joint — preserves
  the source point's world delta on a rig with no parent above
  `mPelvis` and no POS-usage flags. iOS carries the trunk's
  adaptation, not the viewer's rule.)
- F175.4 **Skips.** GROUND targets, unknown constraint types
  (anything but 0 POINT / 1 PLANE), unknown source/target
  volumes, chain lengths outside 0...3, and zero-weight
  constraints are skipped without touching the pose. PLANE
  projects the target onto the plane through the keyframed
  source position whose normal points from the target joint to
  the target point; when that normal is degenerate it falls back
  to the source joint's world rotation applied to the negated
  source offset.
- F175.5 **The SessionBridge seam (three trunk touchpoints, one
  iOS type).** `AnimBlendedPose` carries the trunk's
  `BlendedPose` shape (rotations / positions /
  hasActiveKeyframeTracks / constraints). Player collection:
  `AnimationPlayer.evaluate` flatMaps each live sample's
  `anim.constraints` into `ConstraintApplication`s with the
  sample time — the iOS player's `evaluate` returns this type
  with `constraints` filled. Rig solve: `AvatarRig.computePose`
  calls `AnimConstraints.apply` between its first FK pass and
  its re-run FK — the iOS rig's `computePose` takes this type.
  Renderer non-null: `isNull` is false when rotations,
  positions, OR constraints is non-empty — a constraints-only
  animation still contributes. `SessionBridge.swift` itself is
  untouched (UIKit + linkpoint_base, excluded from SwiftPM);
  the seam is the contract, and the wiring lands with the
  player (O-SL-2).
- F175.6 **iOS-only adaptations, none behavioural.**
  `CameraQuat.inverse()` is the trunk's `Quat.inverse()`
  verbatim — the plain conjugate (rotations here are unit
  quaternions). `CameraVec3.normalized()` already matches the
  trunk's exactly (degenerate returns (0, 0, 1)). The weight < 1
  blends use `AnimSlerp.nlerp` (cycle 133) — the trunk's
  `KeyframeAnim.nlerpQuat`, already mirrored; no second nlerp.
  `AnimConstraint` is a standalone value type until the decoder
  owns it. The joint table is the trunk's `AvatarRig.JOINTS`
  verbatim (157 joints, parent-before-child, collision volumes
  included — constraints name `L_HAND` / `CHEST`, which are
  collision volumes, not bones).
- F175.7 **Test coverage.** 9 of the trunk's 12 tests are
  mirrored with the same pinned values (ease windows incl. the
  quirk, shortest-arc quarter-turn / parallel / opposite,
  chain rotation + end-orientation preservation with B at
  sqrt(2) from the target, chainLength-0 exact delta +
  parent-space conversion, unreachable, invalid-skips). The
  trunk's end-to-end rig test is adapted: no `computePose`
  exists on iOS, so the same L_HAND→CHEST chain-2 constraint
  runs over the full 157-joint table with a bind pose and a
  local FK — hand→chest 0.671 → 0.140 m, deterministic across
  runs. Two trunk tests are NOT mirrored (no iOS piece to run
  them against): the decoder round-trip (needs AnimDecoder)
  and player collection (needs AnimationPlayer) — both are
  O-SL-2 follow-ups, recorded here, not faked. Two iOS-only
  tests pin the seam: constraints-only poses are non-null, and
  the joint table is complete (157, unique names,
  parent-before-child).

## Verification (this leg)

- Trunk files fetched via the github-pat surrogate and
  blob-verified (all 5 SHAs recomputed, matching; parent
  `d8dc1da7` confirmed; Apple remote head `edf71989`, tree
  `1c2a9b5c` == local tree before writing).
- Swift files brace/paren/bracket balanced (0 imbalance,
  both files); joint table 157 = 157 against the trunk list,
  unique names, parent-before-child order verified
  programmatically.
- pbxproj referential validation: braces/parens balanced,
  both new BuildFiles resolve to defined FileReferences, both
  group children and both Sources entries present, new ids
  `…6026D`–`…60270` claimed from the live max `…6026C`.
- Numeric cross-check: a line-for-line transliteration of the
  solver (Python, float64) reproduces every pinned vector —
  root rot z = w = 0.707107, end rot z = −0.707107, end world
  rot identity, B at sqrt(2) from the target; chainLength-0
  exact (1, 0, 0) and parent-space (1, 0, 0) with final A at
  (0, 2, 0); unreachable and invalid cases empty; full-rig
  hand→chest 0.671 → 0.140, deterministic.
- NOT verified: no Swift toolchain exists on this VM (`which
  swift` / `swiftc` empty), so no compile and no test run was
  possible here. Apple proof pending: the next Appetize run
  (run 136) compiles this target and runs the 11 new tests
  (SwiftPM step 7 + Xcode simulator step 13). Disk 59 GB free,
  above the 55 GB floor; no downloads, no localhost servers
  opened (no port 18777 use — nothing to bind).
