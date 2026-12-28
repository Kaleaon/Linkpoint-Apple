# Mirror cycle 1196 (iOS)

Planner reconcile wiring: `WearableResolutionPolicy
.reconciledWorn(worn:cofItems:inventory:)` groups worn
entries by slot in first-appearance order, delegates to
`WearableLayerOrderPlanner.reconcileWithCof` (c1194
planner; s2137 savedOutfitLinks and c1195 replacement
wiring precede it), and flattens in slot order.
Stackable slots stably sort by COF `@<type><layer>`
token (missing token last); non-stackable slots are
untouched; link-folder COF entries and null targets
are skipped; a later valid token overwrites an earlier
one, a later invalid description does not. The live
`wornBySlot` map is single-entry per slot, so this is
the policy seam stacked worn lists reconcile through;
no live state shape was invented.

Android delta since 894a2cef (f929ba9e): spotless
import order + tile-badge helper join, no iOS surface.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only). Next: planner planReplacement worn-order
call site, bevel per-field, picker profile/estate,
tonal call sites, on-device.
