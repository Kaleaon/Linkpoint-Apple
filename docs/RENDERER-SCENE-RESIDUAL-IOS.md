# Renderer/scene residual — iOS (mirror cycle 448, STAGED)

Android `5959400e1f409846bf418f3b11eb1c38b9743f84` sub-chunk D
residual only. A=445, B=446, C=447 credited (TeleportHistoryEntry/
Filter MAX 32/2 m and inventory-link resolution landed in 447's
contract — not duplicated here). E (Android tests) not mirrored.
Evidence: `android-5959400e-commit.txt` (PAT route, STATUS 200,
carried from cycle 447's fresh fetch of the same commit).

## What Android changed (exact constants)

- **Models.kt residual**: `WornWearable(itemId, assetId,
  wearableType)`; `TeleportHistoryState.recentLocations` added
  beside back/forward stacks (default empty, no navigation effect).
- **Hud.kt**: per-component signed scale clamp — `|s| < 1e-4`
  becomes `-1e-4` if `s < 0` else `+1e-4` — used for both the
  local-ray division and the HUD-position rebuild; position-index
  bounds guard (`i*3 >= 0`, `+2 < size`); barycentric UV
  `w0 = 1-bu-bv` with UV-bounds guard and `(bu, bv)` coerced to
  `0...1` fallback; `depth = hudPos.x - origin.x` (ray along +x),
  nearest wins (`depth < best.depth`).
- **LlMesh.kt**: `alt_inverse_bind_matrix` drops invalid entries
  (`mapNotNull`) and is kept only when count == `names.size`
  (inverse_bind_matrix stays strict); zero-vertex faces skipped;
  whole-triangle u16 validation (all three indices `< n`, no
  filter-then-rechunk splicing); u16 normals `/65535*2-1` then
  normalized when length `> 1e-6`, else `(0,0,1)`; encoded
  normals only when bytes `>= n*6`.
- **SceneStore.kt**: visited-set BFS in `collectLinksetSubtree`
  (root seeded); orphan cleanup walks all descendant levels of a
  removed object's children, visited-guarded, `depth++ <= 8`
  (up to 9 levels), removing each from spatial index + animesh set.
- **WorldPicker.kt**: `transformProvider`/`isRiggedProvider`
  seams; rigged half-extents fixed `(1.5, 1.5, 1.8)`; avatar
  `h = scale.z` clamped `0.6...4.0`, half `(0.32, 0.38, h*0.5)`;
  rigid pad `0.65` when `|shearX|/|shearY|/|radiusOffset| > 1e-4`
  else `0.5`, half-extents floored at `0.025`; rigged
  `triScale = (1,1,1)`.
- **WorldRenderer + GlesWorldRenderer twins (mirrored once)**:
  `isRiggedMeshObject` gate (non-avatar PRIM mesh sculpt, body
  attach or animesh, decoded skin + a rigged face);
  `pickTransformForObject` (HUD attach → nil, rigged → owner
  avatar transform, rigid → bone-anchored composition, else scene
  transform); CPU skinning of pick faces via palette at owner
  height or animesh `scale.z` clamped `0.5...3`; all pick entry
  points pass both providers, generation/destroyed-guarded.
  Filament side: `mediaTextureIds` and `FACE_TO_BAKED_SLOT`
  indexed by `f.faceIndex` (not loop `i`), baked fallback
  `UPPER_BAKED`; non-HUD priority is transparent+particles when
  ANY applied face is `prim_blend`, else opaque world (restored
  when blend faces go away). GLES side: `gpuSkinningEnabled`
  joins the render hash (`h*31 + 1/0`).
- **HudRenderer.kt**: missing faces mark HUD incomplete (retry)
  unless the sculpt asset has a recorded failure (mesh cache for
  mesh sculpts, sculpt cache otherwise); appearances array sized
  `max(0, maxFaceIndex)+1` with bounds-checked slots; HUD LOD
  distance 0 (closest/highest).
- **GlesShaderLibrary.kt** (ES3 + ES2, identical): skinning
  weights normalized by `wSum` when `wSum > 1e-5`, else identity
  `mat4(1)`; joint index `int(clamp(aJoints + 0.5, 0, MAX-1))`.

## iOS translation (never a copy)

Touch tap-ray picking (no hover), single-window, safe-area insets
applied by the caller before NDC conversion, strict lifecycle
(generation guard drops pick results after backgrounding/teardown),
Filament on Metal — the GLES shader fix becomes one Metal
skinning contract (`MetalSkinningD448.metalSnippet`); there is no
GLES/Vulkan twin on iOS, so the renderer twins are mirrored once.
HUD pick math is unchanged by safe areas (HUD space is its own
overlay space; only the tap→ray mapping is inset-aware at wiring).

Honestly UNWIRED: iOS has no wired HUD-mesh pick, rigged-mesh
pick, CPU skinning, or worn-wearable surface today. This is a
contract + golden vectors, Apple proof pending (no Xcode),
UNVERIFIED-ON-APPLE.

## Catch-up at wiring

- G-448-1: wire tap pick through `WorldPickerD448` +
  `RendererPickD448` once the iOS scene/pick surface exists;
  palette/`skinFace` equivalents come from the base/iOS rig.
- G-448-2: apply `MetalSkinningD448` normalization in the actual
  Filament/Metal material (`.mat` skinning chunk), verified on
  device/Appetize — snippet here is uncompiled.
- G-448-3: `WornWearableD448.wearableTypeCode` maps to the
  existing iOS `WearableType` at wiring; `recentLocations`
  attaches to cycle 447's teleport-history state.
- G-448-4: `collectSubtree` depth cap is the existing linkset
  cap at wiring (unchanged by the Android commit, not in patch).
- G-448-5: priority enum strings map to FilamentRenderPolicy
  constants at wiring (values live in Android core, not the patch).
