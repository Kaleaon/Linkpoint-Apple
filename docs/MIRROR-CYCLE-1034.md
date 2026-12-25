# Mirror cycle 1034 (iOS): wearable-slot registry invariants

Android range d32ca137..ba6dc07e (ahead 82, merge train);
taken 67eb6dc7 "Pin wearable-slot registry invariants"
(test-only: 34 slots, 15 textured wearable types, unique
indices/labels, baked layers 0..10, exactly five alpha
masks). Apple origin 1075f92c..5bcc87aa verified: s1913
constrained-tier VRAM ceiling only, not duplicated.

iOS audit at 5bcc87aa: AvatarTextureSlotRegistryPolicy
already pins count 34, unique teIndex, 0...44 coverage,
ordered alpha-mask list [23, 22, 21, 24, 25], unique
labels, and every kind non-empty. Unpinned remainder:
bakedIndex range, non-blank labels, and the exact
15-kind count. Inventory New Gesture / New Settings
(0ef4e3ff) already exists in InventoryView, not taken.

Landed: testWearableSlotRegistryInvariants1034 in
AvatarTextureSlotRegistryPolicyTests (15 kinds present,
bakedIndex in 0...10, trimmed labels non-empty, alpha
mask set exact and alpha-kind only, tattoo/universal
never masks) plus the registry doc comment naming the
invariants. Touch editor-sheet grouping derives from
this registry; no UI, lifecycle, or entitlement change.
UNVERIFIED-ON-APPLE (no Xcode here).
