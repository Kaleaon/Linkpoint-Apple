# FILAMENT-RENDERER-SAFETY-IOS — Mirror cycle 441 (iOS leg, STAGED)

2026-12-11. STAGED behind s896 execution-risk flag — no landing,
no push, no checkout of Kaleaon/Linkpoint-Apple (remote head
22510a82 untouched); queue behind staged-cycle440. NOT re-asked,
NOT routed around. mac-seed untouched (iOS only).

Target: Android PR70 merge
`3e699e623f843035ee60ad4f77f5d713dfa8388f` (parents 3409846b +
9fc84b79, 4 files +555/-88, PAT gh.py STATUS 200, evidence
`android-3e699e62-commit.txt`): HudRenderer +6/-4, Materials
+201/-74, WorldRenderer +30/-10, new FilamentRendererSafetyTest
+318 (9 tests). e258-B delta (cycle 427) not re-mirrored.

Staged contract (`FilamentRendererSafetyPolicy.swift` + tests +
vectors), three crash paths:
1. MaterialInstance retirement (#53/#48): active set is native
   handles (0 = null/destroyed), collected across ALL primitive
   slots of drawn + HUD + beacon renderables, beacon material
   only when not custom-filamat. Reclaim: zero-handle retired
   purged without double-destroy, unbound destroyed in batch
   (texture-binding slots stripped first, destroy re-checks
   handle), still-bound kept retired; batch fires on purge too.
2. Texture destruction (#38): rebind live slots before
   destroyTexture (dead instances skipped), replacement
   validated (destroyed = none -> white + use-flag 0), tracking
   only for non-white/non-cubemap replacements, projector
   uProjMap/uUseProjector guarded the same way; face (1 slot) and
   lit opaque/masked/skinned (4 slots each) drop destroyed
   textures before keying (key handle 0, white bind, flag 0);
   reproject needs projector + valid texture; destroy-all skips
   dead handles. WorldRenderer re-resolves 4 PBR slots via
   peekResident before instance creation.
3. Shadow cascades (#49): clamp cascades 1...4 before
   shadowCascades and split selection; splits set only when
   clamped > 1; 3-element split array is pre-existing
   FilamentRenderPolicy behaviour, pinned not re-claimed.

iOS translation: Filament Metal, iosArm64/iosSimulatorArm64
XCFramework, handles as UInt64 C++ pointers across the Swift/C++
seam (never wrapper identity), single-window touch shell
(renderer-internal, safe areas do not inset), strict lifecycle
(collect/reclaim/rebind on render thread foreground-active
before commit; background/memory-warning never destroys a bound
instance). No iOS Filament renderer wiring yet — contract +
vectors honestly unwired, no CAMetalLayer surface faked. No
Xcode — Apple proof pending. Base untouched (U-67).

Catch-up: G-441-1 s896 landing (behind 440); G-441-2 wire
collect/reclaim/rebind/valid-texture/cascade-clamp into the iOS
Filament Metal renderer + HUD/beacon equivalents; G-441-3 Xcode /
device proof; G-441-4 base untouched (U-67).
