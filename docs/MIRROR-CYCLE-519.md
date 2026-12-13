# Mirror cycle 519 — iOS — Android PR #392 lit transparent blend PBR materials

Staged behind Apple session 1170's lock in cycle 519
(no locked file touched), landed in cycle 520 onto
ad7cb7e33a5ed98d8ff36c59baecc9b52a06a06e (s1171 fix; head
fresh-asserted + re-read before PATCH, pbxproj C519 cloned
lines, tree/parent/content readback verified).
UNVERIFIED-ON-APPLE, Appetize owed.

PR #392: merge c4e8460f4aa1da2d3ee6bfca51ba1e86a6159d8c
(head ad872d78150ab25c9401f892b96bda847a24210f, base
4d6b9f65d89ce55e1e03776508bd6e72abe76e0c, 16 files
+709/-53), read exactly via PAT gh.py GH_LIMIT=1000000.
Adds prim_lit_blend (core) + prim_lit_skinned_blend
(optional) Filament lit transparent materials so
non-fullbright AlphaMode.BLEND faces get IBL/normal/
directional/projector/amblit/underwater-fog instead of
unlit prim_blend; LitVariant.BLEND + allowLitBlend routing,
BLEND_LIT face shader, Battery Saver / CONSERVE fallback
with resync tracking, blended cache keys (256/128 bounds),
transparency-mode parsing, TE x baseColorFactor alpha,
camera-inside + transparent-priority recognition.

iOS slice: `LitBlendMaterialPolicy` pure decision surface +
10 XCTest — litVariant/selectFaceShader exact Android
order, CPU-skinning fallback (blend-lit -> unlit skinned
GPU before CPU), allow gate (Low Power Mode = battery-saver
analogue, CONSERVE tier, thermal throttled; reason-coded,
face still draws unlit), resync, blend-path/camera-inside/
priority recognition, transparency parsing, material
descriptors, premultiplied/effective alpha, blended cache
key. Credited: GpuSkinningPolicy AlphaMode/variants/keys
(its blend->unlitSkinned superseded when allowed),
GltfPbrShadowPolicy, TextureEntry, FilamentRenderPolicy,
cycles 514-516 gate precedent. No lit-blend policy existed
(code/local grep 0). Defects not copied: silent unknown
transparency default (recognized flag + trim), non-finite
fallthrough (explicit sanitize, same outcomes), unclamped
alpha math.

Catch-up: G-519-1 live Filament Metal wiring (.mat ->
.filamat for Metal, core/optional registration, bounded
instance caches, fog/refog/trim/destroy, renderer routing +
Low Power/thermal sources); G-519-2 Appetize verdict.
Policy/settings only, no live wiring claimed.
