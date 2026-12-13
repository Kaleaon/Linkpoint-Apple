# Mirror cycle 540 — iOS leg (PR #329 texture slot registry / BoM baking)

Origin: Android PR #329 "Unify avatar texture slot registry with
on-demand BoM legacy baking" (merge 7041e78b, head f06b32f0, base
9173f6b6, 6f +639/-85), read exactly via gh.py. Fall-through
PR #341 not needed.

Apple head before this leg: 99642b1f = Apple-loop s1195
record-fill (docs only, cycle-539 Appetize SUCCESS, parent
142c1a19) — identified, not duplicated; this leg lands on top.

Credited prior iOS coverage: AvatarTextureSlots /
AvatarAppearanceResolver (baked TE slots, BoM sentinels,
IMG_INVISIBLE, isUnsetTexture), AppearanceBakeCasPolicy
(cycle 536), UnifiedShapeEditorPolicy (cycle 531; cycle 538
closed #379 against it). Genuine gap: no wearable-slot registry,
no 11-channel layer table, no on-demand BoM decision.

Landed: `AvatarTextureSlotRegistryPolicy` (294) + 12 XCTest
(169) + pbxproj C540 + this doc. Semantics: 34 wearable slots +
11 baked slots cover ETextureIndex 0...44 exactly once; editor
grouping derives from the registry (stale pre-#329 indices —
socks 13, universal 33...43 — corrected, pinned); 11 baked
channels with contributor composite order, per-slot alpha-mask
flags, BoM-only leftArm/leftLeg/aux1-3 (universal-only,
transparent base); hasSkirt via valid universal skirt texture;
BoM-only channels resolve IMG_INVISIBLE with no bake/upload
when no valid universal texture or no collected inputs; bake
hash prefix v2. iOS translation: pure value-type policy for the
single-window touch shell — host owns the safe-area editor
sheet, scenePhase (background holds dispatch for the cycle-536
activation flush), fetching/parsing, compositing, upload, and
entitlements. No Android/macOS shell copied.

Origin defects recorded, not copied: invisible textures counted
as collected composite inputs when another slot was valid (here
invisible never composites); hasValidTextureForLayer re-fetches
per channel through a shared cache whose key falls back to
itemId (host wiring must keep one parse cache per bake pass);
textureSlots derived list silently drops the hair kind from the
head channel (its slot bakes hair) — pinned as landed semantics.

Catch-up: G-540-1 live wiring (editor sheet rows from registry,
legacy bake dispatch/composite/upload, face resolution).
G-540-2 CLOSED: landed aa1904f75d07da412a42479790b47b0ef9fa0c42,
Appetize run 49140656881 completed/SUCCESS (steps 1-16; step 8
SwiftPM, step 12 zip, step 14 LinkpointTests, steps 15/16 upload)
— cycle-540 iOS slice compile+simulator-test verified. Policy
only, on-device proof still owed.
