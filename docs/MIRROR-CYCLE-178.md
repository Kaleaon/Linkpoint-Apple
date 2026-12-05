# Mirror cycle 178 (iOS): geometry and rendering parity (Android PR #21)

## Status: LANDED — geometry rules translated to iOS parameters, on Apple main (remote sha below)

Mirror cycle 178 iOS leg. Lock: Apple loop session 665 carries a
completion line (~13:02 CST) — the lock did not apply. Appetize run
142 is in flight on the `init(truncating:)` head `b0968763`; its
verdict is the next loop session's read, not this leg's. This leg
pushed its own commit while run 142 was in flight, which will
trigger a new Appetize run on the new head — the run-142 verdict
still belongs to the head it ran on; the new run's verdict is the
next loop session's read.

Code commit: local `b0c69ce187a1de8e6fafa019df9c0613121fe49a` → remote
`910aac7cd7b2a32bcb1e7e66169f7fb68212a59a` (tree
`7d6f0957e12788358b1c0664a805a0dca0a5b206`, parent `b0968763`,
verified §6). Record-fill commit: this record updated to name
the code commit's remote shas; the fill commit's own shas are in
the repo log and in the coordinator's cycle record.

## 1. Target (verified, not taken on trust)

Android PR #21 "Fix geometry and rendering parity gaps" (Aurora
Viewer comparison), merge `81ff505b` (parents `98b61e9e` +
`7b8b9b7e`), authored 2026-12-05, CI #76 + Publish #95 both
SUCCESS, shipped as v2.0.0.95. Verified by reading both branch
commits via `gh.py` (`e278af37` + `7b8b9b7e`, GH_LIMIT=1000000):
9 files, +154/−21. The s460 water-track audit (Android goal
`hidden_files/s460-pr21-water-audit.md`, read-only) finds NO
water impact: no `Water*` file touched; the flexi recompute is
compatible with the water surface normal-z > 0.5 rule.

What it changes on Android:
- `PrimVolume.kt` +21/−10: circle2 path, radiusOffset, skew/shear,
  cut-sphere caps.
- `DynamicPrimEffects.kt` +37/−1: flexible-prim normals recomputed
  from deformed triangles.
- `AvatarRig.kt` +4/−4: unknown-joint skinning fallback retains
  the inverse-bind transform.
- `Objects.kt` +1/−1: `pathCurve` 0x30 documented as alternating
  circle2.
- `GlesShaderLibrary.kt` +18/−5 (+4/−4 fix-up): inverse-transpose
  normal transforms in the GLES 2/3 shaders.
- Tests: `PrimVolumeTest` +28 (+3/−2 fix-up), `RiggedMeshTest`
  +26, `ViewerParityTest` +7, `GlesEngineTest` +12.

## 2. iOS translation (what landed)

iOS had NO `PrimVolume` / flexi / `MeshSkinner` equivalent — the
geometry lived only in the water-prim path (`WaterPrimRender`,
box/cylinder meshes). This leg creates the iOS geometry module;
it is a translation to iOS parameters, never a copy, and never
macOS shell code (different parameters rule). Five files, all
pure Swift, all auto-discovered by the `LinkpointCore` SPM
target (no `Package.swift` change needed):

- `Linkpoint/PrimVolume.swift` (new, ~630 lines) — the full
  `PrimVolume.kt` port at `81ff505b`: `PrimParams` (all fields,
  `pathCurve` 0x30 = alternating circle2), `PrimMesh` with
  `bounds()` + `triangulated()`, and the builder (profile loops,
  path steps, assembly, caps). PR #21 rules: circle2 alternating
  ±0.5 Z offsets; circular-path `radiusOffset` / `skew` /
  `shearX`/`shearY`; strict `closedRing`; end caps on cut
  half-circle (sphere) profiles. `MeshFace` is reused from
  `MeshAssetDiagnostics.swift`, not redefined. Normals come from
  `GeometryNormals.recomputedNormals`.
- `Linkpoint/DynamicPrimEffects.swift` (new) — `FlexibleParams`
  (16-byte `PARAMS_FLEXIBLE` parse + `deformFace` with the PR #21
  normal recompute). `TextureAnimParams`, `LegacyMaterialBridge`
  and `ExtendedMeshFlags` from the same Android file are NOT
  ported — PR #21 touched only the flexi path; those ride their
  own cycles.
- `Linkpoint/GeometryNormals.swift` (new) — `transformNormal`
  (inverse-transpose via the GLSL cross-product formula, including
  the determinant-sign term that keeps normals outward under a
  mirror) + `recomputedNormals` (area-weighted, shared by the
  prim-volume builder and the flexi deformer). One deliberate
  deviation, documented in the file: where the GLSL `sign()`
  yields 0 for a singular matrix, this uses +1, so the cofactor
  direction survives instead of collapsing to a zero normal.
- `Linkpoint/MeshSkinner.swift` (new) — the PR #21
  unknown-joint fallback only: `pelvis * inverseBind[j] *
  bindShape`, as a pure function over the caller-supplied pelvis
  matrix, plus column-major `mul4`. The full palette (known
  joints via `AvatarPose.pelvisMatrix()`) is NOT ported — iOS
  has no `AvatarPose` mirror yet; that is the avatar-system
  cycle's, and this file is where its known-joint branch goes.
- `LinkpointTests/PrimVolumeTests.swift` (new, 10 tests) —
  mirrors the Android tests: circle2 alternation, radius
  offset/skew/shear, cut-sphere caps, default-box smoke,
  flexi normals (changed + unit length) + skin/indices kept,
  unknown-joint fallback (0.7 / −0.1 / pelvis[14]+0.05),
  inverse-transpose under non-uniform scale, under a mirror,
  and identity.
- `project.pbxproj` +10 refs (`…60275`–`…60284`, live max now
  `…60284`, next claim from `…60285`).

NOT copied: the GLES shaders (`GlesShaderLibrary.kt`) — they are
Android/OpenGL-specific; iOS is Metal. There is no Metal world
view yet (O116.5), so there is no shader to patch; the Metal
vertex shader MUST use `GeometryNormals.transformNormal` (not
`float3x3(model) * normal`) when that view lands — recorded in
the file header, not faked as done.

## 3. Verification

- Swift balance 0 on all 5 new/changed Swift files (vectors.py
  `swift_balance` rule, run on the working tree).
- R61i targeted tree-mode vectors run (see §6): counts in the
  record.
- No Xcode compile here — Apple proof is the Appetize run on the
  new head (verdict: next loop session's read).
- No live-socket tests; OpenSim leg re-verified (grid answering
  HTTP 404 — the expected no-route response, no restart needed).
- Disk: 59 GB free at close — above the 55 GB floor.
- s287 honoured (PR #6 never fetched). No base-seed touch (U-67
  in flight; Session 2 flag blocks base-seed ops). No WORK-QUEUE
  claim.

## 4. Water-track note

Per the s460 audit, this mirror is water-compatible: the flexi
recompute feeds deformed normals to the water-surface rule
(normal-z > 0.5), which is the correct shape; the prim-volume
changes give water-marked prims of those shapes a more faithful
mesh; the inverse-transpose rule benefits water shaders through
the same path. No `Water*` file touched in this leg either.

## 5. What remains catch-up (not this leg)

- First Xcode build of the new files (Appetize run on the new
  head — verdict pending, next loop session).
- The full `MeshSkinner.palette` (known joints via `AvatarPose`)
  — waits on the iOS `AvatarPose` mirror (avatar-system cycle).
- `TextureAnimParams` / `LegacyMaterialBridge` /
  `ExtendedMeshFlags` — own cycles, not PR #21.
- The Metal world view itself (O116.5) — this leg supplies its
  geometry + normal-transform rule; the view, the Metal shader
  patch, and live water draw still wait on the renderer leg.
- Appetize run-142 verdict (head `b0968763`) — next loop
  session's read.
- The coordinator's cycle-178 close (other four legs) — this
  record covers iOS only.

## 6. Push record

- Remote head re-read immediately before pushing (heads.py,
  `hidden_files/test-vectors/heads-cycle178-ios.txt`, exit 0):
  Apple `b0968763` (tree `b26c9cf…` == local HEAD `4e27e23`
  tree — in sync); Android `e70ddb41` (PR #22 merged — PR #21's
  `81ff505b` is its ancestor); base `f251ca87` (U-67 still in
  flight); pc `21e6984a`; mac `ddb58efd`; linux `8c0e97d3`.
- api_push created remote commit `910aac7cd7b2a32bcb1e7e66169f7fb68212a59a`
  (tree `7d6f0957e12788358b1c0664a805a0dca0a5b206` == local HEAD tree);
  patch_ref main → `910aac7c` PATCH 200; readback confirms
  sha/tree/parent (`b0968763`)/message + 7 files.
