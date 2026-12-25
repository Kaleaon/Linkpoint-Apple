# Session 1918 - parent-local prim transforms

CI a24a0395 Lint failure standing, Swift Lint and
Appetize pending; 679922a2 all three failure
standing. Android a4c32bfa..48f3f17f ahead 92
(Stitch/Dot merge train); queued slices remain
owed. Taken: 12bd6b27, parent-local prim
transforms in grid sync and drift hashing.

Android verified live: LocalScenePrimTransforms.kt
resolves a LocalScenePrim into world space by
composing parent-local transforms up the parentId
chain, capped at MAX_LOCAL_SCENE_PRIM_PARENT_DEPTH
8 hops, stopping safely on a missing parent or a
cycle; resolveLocalScenePrimWorldTransforms keys
every prim by localId. Its tests pin a rotated
linked child, the depth-8 cap, and missing-parent
/ self-cycle / 2-node-cycle fallbacks.

iOS audit at a24a0395: live SceneStore objects
already compose in worldTransformLocked, but no
pure resolver exists for offline/studio prim lists
(LocalScenePrim search hits only sim-stats policy;
resolveWorldTransform 0 hits; code search then
rate-limited, tree+fetch audit after).

Landed LocalScenePrimTransformPolicy appended to
ParentFramePolicy.swift, reusing its Vec3/Quat:
Prim/WorldTransform, maxParentDepth 8, resolve
with Android stop rules, resolveAll with
later-duplicate-wins. A degenerate rotation
resolves as identity, matching Quat.rotate's
leave-unchanged fallback, never NaN. Three XCTest
cases mirror the Android goldens. Host wiring
(grid-sync / drift-hash call sites) is owed, not
claimed. UNVERIFIED-ON-APPLE (no Xcode here).
