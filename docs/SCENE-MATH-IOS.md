# SCENE-MATH-IOS — Mirror cycle 459 (iOS leg, landed cycle 460)

Staged 2026-12-11 ~13:35 CST; landed cycle 460
2026-12-11 on Kaleaon/Linkpoint-Apple main (parent
9e790263, tree verified equal to local parent).
Mac repo untouched. Disk 67 GB (≥55 floor).
No Xcode — Apple proof pending, UNVERIFIED-ON-APPLE.
Rewired at landing (wrappers preserved):
AuroraAtmosphere.smoothstep (identical formula),
ColladaToGltfConverter.normalizeVec3Array +
computeNormals (fallback +Y), MeshUploadEncoder.
computeNormals (fallback +Z; note: old spelling set
only z=1 leaving tiny x/y, central fallback replaces
the triple with (0,0,1) per Android contract;
Collada OOB check likewise tightened to
0..<vertexCount per Android). Remaining credited
duplicates below stay catch-up.

## Android target (exact, PAT gh.py STATUS 200)

PR #116 feature 4ea36fc33a9aefff9769a6c751c0cd491179becc
"Centralize 3D math helpers in core/scene/Math.kt",
parent abbdd3dd77388387cfc8e0e6d4cbae73919d3254,
22 files +423/-382. Math.kt +173/-1, new MathTest.kt
+171 (6 tests); 20 call-site files delete local
dot/cross/normalize/conjugate/smoothstep/composeTRS/
computeNormals copies. Raw evidence kept here:
android-commit.json, Math.kt.patch, MathTest.kt.patch.

Central contract (all mirrored in SceneMathPolicy.swift):
- Vec3.normalized(eps=1e-12, fallback=+Z), strict >.
  Call-site forms: eps 1e-6/+X (WorldRenderer,
  CameraRig, FrustumCuller, PredictiveTexturePreloader,
  WorldPicker), eps 1e-5 (Aurora +X/+Z/-Y/+Z,
  SharedSceneDiagnostics +X).
- Quat.normalized(eps=1e-6, fallback=IDENTITY);
  conjugate/inverse (-x,-y,-z,w). Sites: OpenXR,
  AnimConstraints, AvatarRig, SceneDiagnostics,
  WorldPicker.
- smoothstep(edge0,edge1,x): equal-edge guard
  x<edge0?0:1, else clamped Hermite t*t*(3-2t).
  Sites: AuroraAtmosphere, Glow.
- composeTrsMatrix x3 overloads (scalar / Vec3+Quat+
  per-axis / Vec3+Quat+uniform=1): column-major
  T*R*diag(s) into out[16], returned. Sites: Geometry,
  AvatarRig.
- normalizeVec3Array(eps=1e-12, fallback=+Z) in place,
  trailing partial triple untouched. Site: Collada
  (fallback +Y).
- computeSmoothNormals(eps=1e-12, fallback=+Z,
  fallbackNormals=nil): area-weighted, OOB triangles
  skipped, fallbackNormals normalized with length
  floored at eps, missing comps from fallback. Sites:
  AvatarBodyMesh (eps 1e-8), Collada (+Y),
  DynamicPrimEffects (fallbackNormals), LlMesh,
  MeshUploadEncoder, PrimVolume, Sculpt.

## iOS translation

SceneMathPolicy.swift: `SceneMath` namespace with
Vec3/Quat value types (dot/cross/length/normalized,
conjugate/inverse/aroundZ) + smoothstep +
composeTrsMatrix (inout out — Swift value semantics,
no Kotlin assertSame) + normalizeVec3Array (inout) +
computeSmoothNormals. Namespaced because iOS already
has CameraVec3, GlowVec3, Vec3D448,
VoiceParityPolicy.Vec3, SIMD3<Float> helpers — no new
global Vec3/Quat. iOS parameters only (pure math; no
touch/window/safe-area/lifecycle surface), Swift +
Filament Metal, base iosArm64/iosSimulatorArm64.
NOT a macOS copy.

Credited existing iOS duplicates (rewire at landing,
not re-derived): AuroraAtmosphere.smoothstep,
ColladaToGltfConverter.normalizeVec3Array/
computeNormals, MeshUploadEncoder.computeNormals
(zero->+Z spelling differs from Collada zero->+Y —
exactly the Android fallback parameter),
CameraPresets CameraVec3 dot/cross/normalized,
WorldAccessibility/PredictiveTexturePreloader SIMD
dot/cross/normalize, [Double]/[Float] normalized in
EnvironmentLight/SpotProjector/WaterFog/WaterGlint/
WaterVolumetric, DirectorSampler smoothstep(Double).

## Verification

- SceneMathVectors.py: 114/114 pass — every MathTest
  assertion mirrored scalar-wise (Vec3, Quat,
  smoothstep incl. equal-edge, TRS z90/scalar/uniform,
  normalize array, smooth normals OOB/+Y/prev), plus
  extras: strict eps boundary, trailing partial
  triple, short fallbackNormals, area weighting;
  swift_balance (fixed vectors.py import form) clean
  on both Swift files.
- SceneMathPolicyTests.swift: 6 XCTest, 1:1 MathTest.
- No compile: no Xcode/swiftc proof claimed.

## Gaps / catch-up

- Remaining rewiring owed: replace the other credited
  iOS duplicates above with SceneMath calls preserving
  each site's eps/fallback (Android map above is the
  template; iOS-only sites keep their current
  epsilon/fallback semantics — audit each, esp.
  MeshUploadEncoder +Z vs Collada +Y).
- SIMD3/[Double] sites: convert at boundary or keep
  if precision differs; do not silently downgrade
  Double paths to Float.
- pbxproj entries landed (A1B2C3D4E5F603D8-DB); Appetize/Xcode proof owed.
