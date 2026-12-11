# GPU skinning — iOS mirror of Android PR #73 (bc125f74)

Mirror cycle 429, iOS leg, STAGED behind the s896 execution-risk
flag. Target read exactly from the pinned commit JSON beside
this file (`android-bc125f74-commit.json`, PAT gh.py GET,
GH_LIMIT=1000000, STATUS 200, 19 files, merge of PR #73) plus
`shouldHideTransparentFace` / `canUseOpaqueGpuSkinning` read at
the same commit via gh.py contents GET (STATUS 200). Apple proof
pending — no Xcode, UNVERIFIED-ON-APPLE. Base untouched (U-67 in
flight; core AvatarRig +109 is a base candidate, not landed
here). GLES leg is Android-only; intent translated, not copied.

## What Android PR73 did

Before: `prim_lit_skinned.mat` was opaque-only, so any rigged
face that was fullbright, alpha-blended/cutout, invisible, BoM
with alpha, or PBR MASK/BLEND forced the whole mesh onto CPU
skinning. PR73 adds two skinned material variants, rewrites the
eligibility rule, GPU-skins the system avatar body, compacts
per-face joints under backend bone caps (GLES), and eliminates
dynamic vertex-buffer churn.

New materials (both in `app/src/main/assets/materials/` and root
`materials/`, identical additions):
- `prim_lit_skinned_mask.mat` (+72): lit, masked blending,
  maskThreshold 0.5, doubleSided false, vertexDomain object,
  requires uv0/tangents/boneIndices/boneWeights; same PBR
  parameter set as lit skinned (baseColor/normal/MR/emissive
  maps + factors, glow, uvTransform/uvRotation). Serves
  alpha-cutout hair/eyelashes, BoM cutouts, PBR AlphaMode.MASK,
  hidden faces (INVISIBLE_APPEARANCE, cutoff 1.0 via
  setMaskThreshold).
- `prim_unlit_skinned.mat` (+55): unlit, transparent blending,
  depthWrite false, same requires/domain, worldNrm variable;
  uColor/uLightDir/uLightColor/uAmbientColor/uGlow/uUseTexture/
  uFullbright/uUvXform/uRotation/uTexture. Serves alpha-blended
  rigged faces and fullbright (light mixed to 1 by uFullbright).

Eligibility (`faceRequiresCpuSkinning`, exact order):
1. Hidden (shouldHideTransparentFace: invisible texture, or
   alpha <= 0.01, or non-BoM fully-transparent texture; never
   HUD, never when PBR forces OPAQUE) -> CPU only if masked
   skinned shader missing.
2. BoM: non-PBR-opaque and alpha < 0.99 -> unlit variant;
   texture alpha and not fully transparent -> masked; else lit.
   (BoM precedes fullbright — fullbright BoM without alpha
   stays lit.)
3. Fullbright -> unlit variant.
4. PBR MASK -> unlit if glow > 0 else masked; BLEND -> unlit;
   OPAQUE (or no PBR) -> unlit if alpha < 0.99 or texture has
   alpha, else lit.
CPU fallback only when the needed variant failed to compile.
Whole-mesh opaque gate unchanged: boneCount in 1...255, all
faces rigged, no face CPU-bound. System avatar body now
GPU-skinned when enabled and lit+masked materials ready
(bind-pose faces via shared pool, initial palette upload,
pose updates upload palette instead of re-skinning vertices;
entity signature xors a gpuFlag; bounds expanded like rigged
attachments; unlit-skinned faces count as blend for render
priority).

Bone cap / compaction (core AvatarRig +109, base candidate):
`compactFaceJoints(face, skinJointCount, maxBones)` remaps a
face's weighted joints (weight > 1e-6, in-range) into a
contiguous first-use-order local palette; nil when unrigged,
bad counts, short arrays, or distinct weighted joints exceed
maxBones (that face stays CPU); no weighted joints -> joint 0
alone; ignored slots remap to 0. `flattenCompactedPalette`
gathers active joints (16 column-major floats each) into a
reused scratch array when large enough. GLES caps: ES3 56,
ES2 24; Filament cap 255. Android tests pin: 28-bone face in
90-joint Bento rig compacts <= 56; 60-bone face nil at 56, ok
at 64; AvatarBodyMesh faces compact at 56 and 24; palette
scratch reuse by identity.

Cache keys: `LitSkinnedMaterialKey` gains masked + cutoff
(ofMasked factory; opaque factory pins false/0); new
`UnlitSkinnedMaterialKey` (color RGBA, glow, fullbright,
textureNative, repeat/offset/rotation, doubleSided); material
instance caches split LIT_SKINNED / LIT_SKINNED_MASKED /
UNLIT_SKINNED with matching retirement. `SharedGeometryKey.
RiggedMesh` gains maxBonesLimit (default 255) so compacted
geometry never serves a different cap.

VB churn elimination (Geometry.kt): each GpuFace owns two
persistent direct buffers alternating xor-1 per dynamic upload
(reallocated only when absent/undersized, alternation reset;
dropped on destroy) — steady-state zero allocateDirect, async
setBufferAt never races next frame's write. Dynamic packing
(stride 28 = pos12 + tangent-quat SHORT4 8 + uv8; skin stride
20 = 4 ubyte + 4 float) now encodes the tangent quaternion in
pure Kotlin, eliminating JNI SurfaceOrientation allocations.

## iOS translation

Contract-only, honestly: the iOS shell has no avatar renderer
surface yet (no RenderableManager/setBones/MeshFace in app
sources at staging), so nothing here is wired. What is staged
is the exact pure contract the shell will consume:
`GpuSkinningPolicy` — variant selection + CPU-fallback rule in
Android's decision order, hidden-face rule, 1...255 opaque
gate, per-face compaction + palette flatten with Android
semantics, the double-buffer pair allocator model (slot choice
+ allocation counting; landing backs slots with Metal/Filament
storage), and the three cache keys as Hashable structs.

Metal notes: Filament .mat sources are backend-neutral; the
two new variants compile for Metal with the same requires
(uv0/tangents/boneIndices/boneWeights) and object vertex
domain. The binding bone cap on iOS is Filament's 255 (ubyte
indices) — no ES-style 56/24 uniform cap is assumed; maxBones
stays a parameter so compaction activates unchanged if a lower
Metal cap is ever measured. RiggedGeometryKey.maxBonesLimit
therefore stays 255 on iOS. Touch/single-window/safe-area
parameters do not touch this policy; they bind at the future
avatar view layer.

## Catch-ups

- G-429-1: landing behind s896 (queue ...427->428->429).
- G-429-2: compile prim_lit_skinned_mask / prim_unlit_skinned
  for Metal (matc), verify maskThreshold + transparent
  depthWrite behaviour on device/simulator.
- G-429-3: wiring — avatar renderer surface (bind-pose upload,
  palette upload per pose revision, variant assignment per
  face, expanded bounds, blend render priority), dynamic
  buffer pair backed by real storage, pure-Swift tangent-quat
  packing; base AvatarRig compaction landing via U-67/BC queue
  supersedes the mirrored copy.
- Xcode + on-device proof (UNVERIFIED-ON-APPLE until then).
