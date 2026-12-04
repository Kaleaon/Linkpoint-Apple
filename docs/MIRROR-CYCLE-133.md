# Mirror cycle 133 — iOS record: slerp .anim rotation interpolation

Target: Linkpoint-Android trunk commit `8b9d7f38`
("fix(core): slerp .anim rotation interpolation instead of nlerp",
parent `9ef900e7`, tree `ee81b8c8`, committed 2026-12-04T13:54:23Z).
`KeyframeAnim.sampleRotation` and `AnimationPlayer`'s blend
accumulation used normalized lerp, which is not
constant-angular-velocity like the official viewer's slerp
(`LLKeyframeMotion`). The fix adds `KeyframeAnim.slerpQuat`
(shortest arc, nlerp fallback when near-identical) and uses it
at all three call sites; `nlerpQuat` stays as the fallback only.

## Landing

- Code: remote `36ccdeb49a734ccf6a151c75daf9347305b0344c`
  (local twin `1b5e07bfaca4c4d7c68cdf694653f2bd8b20352f`,
  tree `ef02bf73a504b45e07a2209c533ad0aa90aaa002` == local tree,
  parent `e6b5ab79` re-read fresh immediately before pushing,
  remote tree verified == local parent tree — gate passed in a
  separate step, no push race; ref PATCHed, no 422).
  4 files: `Linkpoint/AnimSlerp.swift` (new — `AnimSlerp.slerp` /
  `nlerp` / `sampleRotation` / `blendRotations` on the tree's
  `CameraQuat`, plus `AnimRotKey` / `AnimBlendContribution` seam
  types), `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (ids
  `…60253` FileReference / `…60254` BuildFile, next free after
  live max `…60252`), `README.md` (cycle-133 paragraph),
  `docs/ANIM-SLERP-IOS.md` (parity spec, F133.1–F133.7).
  No `.anim` player exists on iOS yet; `sampleRotation` +
  `blendRotations` are the seam the player lands on. The
  Director keeps its own nlerp (D66.11 camera-path default) —
  nothing in this landing touches `DirectorSampler.swift` or
  `DirectorPlayback.swift`.
- Record: this file, remote `27ffc46d72f4f34b71efd43dce97b79b18d572dc` (local twin `de64418458d2b6d5f4a350e3c6e100f516e19076`,
  tree `e6dc3f8fa5b3a170ab906751cc2891336cb5e249` == local tree, parent `36ccdeb4`).
- Vectors: `cycle133-ios-slerp-vectors.py` (R44)
  tree-mode **58 passed / 0 failed / 0 pending** (trunk blobs
  re-verified by recomputation, 8 recomputed goldens incl. the
  22.5°-vs-21.6° discriminator, Swift source pins, Director
  untouched, pbxproj ids, balance, tree discipline, OpenSim
  HTTP 404). R44 `--landed`: 63 passed / 0 failed / 0 pending
  (remote head + tree + record doc verified).

## Verification

- Trunk blobs SHA-verified by recomputation on every run:
  AnimDecoder.kt `336fa52d…` (16,610 bytes), AnimationPlayer.kt
  `696f625e…` (7,091 bytes), AnimationSlerpTest.kt `91818305…`
  (5,554 bytes; 7 tests) — full SHAs in the vectors script.
- No Xcode compile on this VM — Apple proof pending; no live
  leg claimed (no .anim player on iOS yet — this file is the
  seam it lands on).
- The cycle-132 tone-mapping preliminary landed first in this
  same leg (remote `25ffa5cd` code / `37cf337c` record /
  `e6b5ab79` fill; R43 tree-mode 30/0/0, `--landed` 35/0/0) —
  see `docs/MIRROR-CYCLE-132.md`.

## Still open

- O-SL-1 first Xcode build (the `AnimSlerp` enum + `CameraQuat`
  spelling against the real Swift toolchain; `acos`/`sin`/`sqrt`
  Float overloads as used by `CameraPresets.swift`).
- O-SL-2 the .anim player itself (AnimDecoder /
  AnimationPlayer landing on `sampleRotation` +
  `blendRotations`) — this file is the seam, not the player.
- O-SL-3 the `--landed` fill — CLOSED by the fill commit (this
  record's follow-up; R44 `--landed` 63/0/0).
