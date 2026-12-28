# Mirror cycle 1197 (iOS)

Planner `planReplacement` worn-order seam, following the
c1194 planner, s2137 `savedOutfitLinks`, c1195
`resolveLinkDescription`, and c1196 `reconciledWorn`
wiring. Android call sites audited at c7ec5ebd:
`ViewerSessionWearableAssetUploadHandler` (wearable copy
save, replaced id = existing-in-slot item) and
`ViewerSessionTryOnRemediationHandler` (try-on
remediation), both pre-sync and commit-time, preserving
the replaced layer's exact stack index.

`WearableResolutionPolicy.replacementWorn(worn:newWorn:
replacedItemId:)` groups worn entries by slot in
first-appearance order, delegates to
`WearableLayerOrderPlanner.planReplacement`, and flattens
in slot order. Stackable replacement keeps the replaced
index; a non-stackable or empty slot collapses to the
single new entry; an absent/nil replaced id drops any
existing entry with the new item id and appends on top; a
slot not yet present is appended last. The live
`wornBySlot` map is single-entry per slot, so this is the
policy seam stacked worn lists replace through; no live
state shape was invented.

Android delta since f929ba9e (c7ec5ebd, ahead 5):
TriggerParameterEditor extract, voice empty-speakers
ThemedInline (c1196 parity), CI allowlist, chat top-chrome
fold at large font scale, spotless format — no new iOS
contract folded.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only). Next: bevel per-field, picker
profile/estate, tonal call sites, on-device.
