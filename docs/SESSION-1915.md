# Session 1915: baked-channel tables

Android e34518de..72a95b9d ahead129 (Stitch merge
train); taken dd00b7ab "Pin baked-channel tables
in AvatarTextureSlots" (test-only on Android).
CI c6a9efff pending/queued x3; 93c061c7 Lint
failure standing, Appetize/Swift Lint cancelled.

iOS audit at c6a9efff: bakedIndexToSlot wire
order already pinned (testBakedIndexToSlotWireOrder)
and BoM sentinel UUIDs pinned verbatim (c950),
but BakedTextureChannel carried no label/
shortLabel (Android BOM_CHANNELS has both),
fallbackSlots had zero test references, and
bomUUIDToSlot was only spot-checked for head and
left-leg.

Landed: BakedTextureChannel.label/shortLabel
exact Android BOM_CHANNELS strings in baked
order; fallbackSlots comment naming the exact
six classic channels (shirt/pants before
bodypaint, no aux/left-limb); XCTest
testBakedChannelTables1915 pinning labels,
shortLabels (11 unique, non-blank), channel
order = bakedIndexToSlot, all eleven sentinels
resolving to their own slot, and the exact
fallback table with BoM-only slots absent.
UNVERIFIED-ON-APPLE (no Xcode here).
