# Mirror cycle 119 — iOS leg — per-eye refraction pass (Android `e5839404`)

Target: Linkpoint-Android remote main `e5839404`
(tree `f368666b`, parent `11b5e5d2`, committed
2026-12-04T01:48:08Z = 19:48:08 CST Dec 3) —
"feat(water): per-eye refraction pass for the
stereoscopic preview". The follow-up that closes the
cycle-118 known-unverified point "stereo samples the
last mono-pass texture"; it landed on the trunk minutes
after cycle 118's head read, so cycle 118 missed it.
Trunk source (SHA-verified by recomputing the git blob hash
of the fetched content — the compare `11b5e5d2...e5839404`
is exactly 1 commit, 3 files +88/−18):
`app/.../world/RefractionPass.kt` (blob `887c04e0…`,
5,157 bytes, +8/−7),
`app/.../world/WorldRenderer.kt` (blob `5baee35d…`,
148,701 bytes, +77/−9),
`materials/water.mat` (blob `7c2c0a51…`, 27,342 bytes,
+3/−2 — comment only, no shader change).
No new unit test on the trunk for this wiring
(frame-loop wiring, compile-verified only); trunk
verification `verify-plan.sh` scoped ALL RUNS OK (176
core + 61 material tests) + WORLD COMPILE OK. Full parity
spec: `docs/WATER-REFRACTION-IOS.md` (cycle-119 section).

## Push

- Parent (cycle-118 head): `4ea540cb` (local HEAD
  `0d863f5`, tree `78a1f53d`)
- Code: `e8db6074bb1ac0b735ecb70594890f0bb7d20f07` (local
  `b53d9cc`, tree `53cc2321`)
- Record: `658f6912015066e82195b802c55eb496063d6285` (local
  `7327e66`, tree `5442eae3`)
- Follow-up: TBD (local TBD, tree TBD)

## Landed

- `Linkpoint/RefractionPerEye.swift` (NEW) — the
  per-eye contract + bind wiring: `StereoRefractionEye`
  (left/right), `StereoRefractionBinder` (the trunk's
  `WorldRenderer.bindWaterRefractionMap` as a closure),
  `StereoRefractionPasses` (owns the two eye passes,
  borrows the mono pass; `eyeViewportSize` /
  `eyeTargetSize`, `resize`, `renderEye`, `leaveStereo`,
  `monoTexture`, `isReady`, `destroy`).
- `Linkpoint/RefractionPass.swift` — header updated:
  the mono-only note now points at
  `StereoRefractionPasses`; the render doc states one
  instance serves the mono path, one per eye in the
  stereo branch, mono only for the cubemap capture.
- `Linkpoint/Linkpoint.xcodeproj/project.pbxproj` (+8)
  — the new file wired (`...60238` build / `...60239`
  ref; live max now `...60239`).
- `docs/WATER-REFRACTION-IOS.md` — cycle-119 section
  appended (F119/D119/O119, test vectors C21–C35);
  F118.10(c) + O118.4 closed by this cycle.
- `docs/RENDER-TARGET-PASS-IOS.md` — O117.5 closed
  (per-eye part): the cubemap capture deliberately has
  no per-eye pass on the trunk either.

## Findings

- F119.1 — Two more passes, same class
  (`refractionPassLeft` / `refractionPassRight`, plain
  `RefractionPass(engine, scene, camera)` sharing the
  mono pass's scene and camera; each renders from its
  eye's pose).
- F119.2 — The eye-viewport split, verbatim (left
  width/2, right width − width/2, odd pixel to the
  right; each target half its eye viewport — 375×812
  gives 93×406 left, 94×406 right; resize order mono →
  left → right).
- F119.3 — The stereo branch order, verbatim (per eye:
  viewport, lookAt, render the eye pass, bind the eye
  texture, render the main view; camera projected with
  the stereo aspect once; binds win over the ~1/s mono
  bind for that frame).
- F119.4 — Null eye texture leaves the bind alone
  (`texture?.let { ... }` — the binder is not called,
  so refraction is never switched off for that eye).
- F119.5 — Leaving stereo restores the mono texture
  immediately (no 1 s wait for the next
  syncEnvironment; the trunk passes its nullable mono
  texture straight through).
- F119.6 — The cubemap capture keeps the mono texture
  (no per-eye pass, no per-eye bind there).
- F119.7 — water.mat carries no shader change (the
  +3/−2 delta corrects the stale stereo comment only).
- F119.8 — The stereo branch guard, verbatim
  (`stereoPreviewEnabled && viewportWidth >= 2`; the
  mono branch renders the mono pass only).
- F119.9 — The brief's numbers verified correct: 3
  files +88/−18, parent exactly `11b5e5d2`, tree
  `f368666b`; all three text blobs recomputed and
  matching.

## Verification

- Vectors: tree TBD after the run (vectors.py R36, run
  before the push); `--landed` TBD after the push.
- Swift brace/paren balance: clean on every file
  touched (vectors.py R36T balance + R3 balanceAll).
- pbxproj referential validation: passed (R4, live
  max `...60239`).
- OpenSim probe: passed (grid answering HTTP 404).
- No Xcode compile — Apple proof pending.
