# Session 1995 (iOS)

Android 33abd6b1..d7074bcc (ahead 1): gesture hydration
re-drive — fetch claims are keyed by item while
loaded merges require the exact item+asset, so
deactivating and reactivating a gesture with a newer
asset while an older fetch held the claim left the new
entry unloaded forever. On fetch completion (batch and
single-activate arms) Android re-drives one load for
the currently active asset when it differs from the
asset just fetched; same-asset completion never
re-drives, so a failed fetch cannot loop.

iOS audit @f074e89f: the stale-merge half already
exists (`GestureLoadedMetadataPolicy`, session 1527),
but there is no per-item fetch claim or active-entry
loaded flag — activation rides `onSetGestureActive`
and metadata is keyed by item only. The contract lands
as the decision seam `GestureFetchRedrivePolicy` in
`GestureAssetCodec.swift`: first active entry for the
item that is unloaded, carries a different asset than
the one just fetched, and is not a sentinel (Android
`isSentinelGestureId`, the same set as
`GestureStepExecutionPolicy.isSentinelStepAssetId`),
unless another fetch already holds the item claim.
The caller claims before launching and releases before
re-deciding on completion, so a further replacement
mid-flight chains exactly once more. Six XCTest cases
mirror the Android regression shape (newer asset
redrives, same asset never, loaded/deactivated owes
nothing, sentinels never, held claim blocks,
first-match + chain termination).

CI f074e89f and 17a67116: all three workflows
completed/failure (standing).

UNVERIFIED-ON-APPLE: no Xcode on the Linux VM.
Catch-up: session-bridge host wiring when iOS gains
per-item fetch claims / active-entry loaded state
(claim, launch, release, re-decide on both batch and
single-activate completions), ce06d5f7 soft-key
translation, fileExporter failure arms, on-device.
