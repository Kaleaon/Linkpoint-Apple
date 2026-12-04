# Slerp .anim rotation interpolation — iOS parity spec (mirror cycle 133)

Target: Linkpoint-Android trunk commit `8b9d7f38`
("fix(core): slerp .anim rotation interpolation instead of nlerp",
parent `9ef900e7`, tree `ee81b8c8`, committed 2026-12-04T13:54:23Z):
`KeyframeAnim.sampleRotation` and `AnimationPlayer`'s blend
accumulation used normalized lerp, which is not
constant-angular-velocity like the official viewer's slerp
(`LLKeyframeMotion`). The fix adds `KeyframeAnim.slerpQuat`
(shortest arc, nlerp fallback when near-identical) and uses it
at all three call sites; `nlerpQuat` stays as the fallback only.

Trunk source, SHA-verified by recomputing the git blob hash of
the fetched content (all 3 recomputed SHAs match the commit JSON):

| Trunk file | Blob | Bytes | Delta |
|---|---|---|---:|
| `core/.../scene/AnimDecoder.kt` | `336fa52d…` | 16,610 | +40/−1 |
| `core/.../scene/AnimationPlayer.kt` | `696f625e…` | 7,091 | +2/−2 |
| `core/.../scene/AnimationSlerpTest.kt` | `91818305…` | 5,554 | +153 new |

iOS landing: `Linkpoint/AnimSlerp.swift` (new — `AnimSlerp.slerp` /
`nlerp` / `sampleRotation` / `blendRotations` on the tree's
`CameraQuat`, plus the `AnimRotKey` / `AnimBlendContribution`
seam types) + pbxproj ids `…60253` (FileReference) /
`…60254` (BuildFile). No `.anim` player exists on iOS yet (no
AnimDecoder / AnimationPlayer); `sampleRotation` +
`blendRotations` are the seam the player lands on.

## F133 — findings (trunk rule, pinned from the fetched blobs)

- F133.1 **The slerp formula, verbatim.** `theta = acos(dot`
  clamped to [−1, 1]`; `w0 = sin((1−t)·theta)/sin(theta)`;
  `w1 = sin(t·theta)/sin(theta)`; result `a·w0 + b·w1`.
  Shortest arc: negate `b` when the dot is negative (q and −q
  are the same rotation). Fallback: `dot > 1 − 1e-6` → nlerp
  (near-identical, where sin(theta) ~ 0 would divide by ~0).
  The `1 − 1e-6` threshold is pinned — do not invent another.
- F133.2 **The discriminator.** At t = 0.25 of a 90° turn about
  Z, slerp gives 22.5° (z = sin 11.25° = 0.19509, w = 0.98079)
  while nlerp gives ~21.6° (z = 0.18735). Midpoint t = 0.5
  gives 45° (z = 0.38268, w = 0.92388). Endpoints return inputs
  exactly; antipodal input takes the shortest arc (z stays
  positive); unit length preserved (1.0 ± 1e-4). The trunk's
  7 tests pin all of these; the iOS vectors R44 transliterate
  them at the trunk's 1e-3 / 1e-4 tolerances.
- F133.3 **The three call sites.** `sampleRotation` (was
  nlerpQuat) + two blend-accumulation sites in `AnimationPlayer`
  (identity→rot on the first contribution, acc→rot at
  `ratio = take / (totalApplied + take)` after). The blend loop
  spends `take = weight * remaining` (clamped to [0, remaining])
  from `remaining = 1`, stopping when `remaining <= 1e-4`;
  contributions are priority-sorted before the loop.
- F133.4 **The two nlerps differ on purpose — do NOT unify
  them.** The trunk's `nlerpQuat` returns `Quat.IDENTITY` on a
  degenerate lerp (len <= 1e-6); the Director's
  `DirectorSampler.nlerp` returns the input there. The Director
  keeps its nlerp as the pinned camera-path default (D66.11);
  this file is the .anim surface only. Nothing in this landing
  touches `DirectorSampler.swift` or `DirectorPlayback.swift`.
- F133.5 **No new quat type.** The file operates on the tree's
  `CameraQuat` (CameraPresets.swift) — the Swift mirror of core
  `Quat`. `AnimRotKey` / `AnimBlendContribution` are the seam
  types for the future .anim decoder / player, mirroring the
  trunk's `RotKey` / `JointRotContrib` shapes.
- F133.6 **The player-ease-in test maps to the blend seam.**
  The trunk's `playerEaseInBlendUsesSlerp` goes through
  `AnimationPlayer.syncActive` + `evaluate` (0.25 s into a 1 s
  ease-in: weight 0.25, blend from identity is a quarter of
  the 90° turn = 22.5°). iOS has no player yet, so R44 pins
  the same golden through `blendRotations` with weight 0.25
  directly — same arithmetic, same expected z = 0.19509.
- F133.7 **The near-identical test.** 0.01° about Z
  (`Quat(0, 0, 0.00008727, 0.99999999)`): the dot is within
  1e-6 of 1, so the nlerp fallback runs; the result stays
  finite, unit-length, and tiny (0 < z < 0.001 at t = 0.5).
  R44 checks the same through `AnimSlerp.slerp` directly.

## Verification

- Code commit: remote `36ccdeb49a734ccf6a151c75daf9347305b0344c`
  (local twin `1b5e07bfaca4c4d7c68cdf694653f2bd8b20352f`,
  tree `ef02bf73a504b45e07a2209c533ad0aa90aaa002`).
- Vectors R44 tree-mode: 58 passed / 0 failed / 0 pending.
- Vectors R44 `--landed`: TBD passed / TBD failed / TBD pending.
- No Xcode compile — Apple proof pending; no live leg claimed
  (no .anim player on iOS yet — this file is the seam it lands on).
