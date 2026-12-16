# Mirror cycle 672 — iOS leg (IK-constraint arbitration)

Origin: Android `228613a3..b18f4cb5`, PR #1105 core commit
`5172327e` "Arbitrate IK constraints by per-joint priority
and track ease weight" (`AnimConstraints.kt` +260/-19,
`AnimationPlayer.kt`, `AvatarRig.kt`, 575-line test file),
verified by GitHub API compare + file diff, not guessed.
Android moved again mid-leg to `57444d6d` (PR #1093 Places
drawer landmark management) — next cycle's candidate, not
folded into this bounded chunk.

## Contract mirrored (iOS parameters)

iOS `Linkpoint/AnimConstraints.swift` solved constraints in
list order with ease weight only — a genuine gap, now:

- `ConstraintApplication` carries `priority` (0),
  `sequenceId` (0), `trackWeight` (1) with defaults, so
  existing callers are source-compatible.
- Applications sort stably descending `(priority,
  sequenceId)`; ease weight is scaled by clamped
  `trackWeight` (non-finite = 0).
- `apply` takes keyframe claims `jointPriorities` /
  `jointWeights` by joint name (unknown names ignored,
  non-finite weights = 0).
- `availableJointWeight`: leftover after strictly
  higher-priority keyframe claims and strictly higher
  `(priority, sequenceId)` constraint claims; same-priority
  keyframe+constraint claims take the max, not the sum.
- Chain-length-0 positional constraints cap at the source
  joint's leftover; chain solves cap at the minimum
  leftover across chain joints; suppressed (<= 1e-4)
  constraints skip without touching the pose.
- `recordConstraintClaim`: higher priority replaces, same
  `(priority, sequenceId)` keeps the larger weight, else
  accumulates clamped to 1.

This is solver-core parity, platform-neutral by nature: no
touch/safe-area/lifecycle surface exists in the solver, and
none was invented. The player/rig seams that will supply
real priorities/track weights do not exist on iOS yet
(O-SL-2, as the file header already records) — defaults
preserve today's behaviour until they land.

## Verification

`swift_balance` `([], 0)` on both edited files (vectors.py
import), no trailing whitespace, Python replica of the
arbitration math PASS 6/6. Four new XCTest cases pin
track-weight scaling/non-finite suppression, higher
priority winning + suppressing lower, keyframe leftover
(and equal-priority non-suppression), and same-priority
max-not-sum + claim recording.

UNVERIFIED-ON-APPLE (no Xcode on this VM). G-671-1
finals: `965c5b24` Lint 49839017994 + Swift Lint &
Format 49839018028 SUCCESS, Appetize 49839018020
cancelled; `6f680803` Lint 49839809586 + Swift Lint &
Format 49839809897 SUCCESS, Appetize 49839809579 still
queued at leg close — its verdict plus this commit's
runs owed (G-672-1). Places drawer still does not exist
on iOS, so its cue stays queued.
