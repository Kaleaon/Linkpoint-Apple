# Mirror cycle 693 — iOS

Origin: Android f43db517..3bbd333c (56-commit burst).
Mirrored one bounded slice: 001ba9a6 "Unify transparent
highlight policy and Filament render state", translated
into the existing iOS LitBlendMaterialPolicy (which already
carries FaceShader selection, blend-path recognition, the
allowLitBlend resync gate, and transparent priority).

Landed: prim_blend_highlight is now a recognized blend
shader path (highlightTransparentShaderPath); needsResync
skips highlight faces on allowLitBlend flips (they do not
depend on it); shouldHighlightTransparentFace unifies
eligibility (disabled/HUD/mirror never, faceAlpha < 0.99
always, hidden/blend shaders yes, opaque/masked no,
fullbright MASK yes via unlit-blend routing; caller
supplies the resolved alpha kind — iOS has no AlphaResolver
in this policy, resolution stays with the renderer);
resolveEntityBlendRenderState derives hasBlend/allBlend,
priority class (opaqueWorld vs transparentAndParticles —
no numeric priority invented), and water caster ownership
(caster / nonCaster for all-blend / preserveMirrorOwnership
for mirror probes; empty path list is opaque caster).
cameraInsideShouldHide is unchanged (not part of the
Android delta). Plus 3 XCTest mirroring the Android cases.

Catch-up G-693-1: renderer host wiring (cache-check/bind
call sites, prim_blend_highlight material compile/register
for Metal, water layer-mask application); G-692-1 teleport
sheet presentation/host wiring + catalog; G-689-1 inline
transcript; Android burst remainder (HUD progressive
disclosure, media VRAM, group-notice attachment, personal
folder lookup, saved-outfit refresh, terrain PBR).
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
