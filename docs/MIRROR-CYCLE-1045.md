# Mirror cycle 1045 (iOS) - layer-order mutation release

s1927 landed 1ce180de (bottom-sheet top insets,
Android 480aef3f) during this leg's start; verified
as head, not duplicated. CI 1ce180de queued/in
progress. Android 57ae3a3b..6ec7858c ahead 70 merge
train (head since 6fa6975a). Taken from the queued
list: 1fb1cd49 hypergrid COF layer reconciliation.
Bulk-upload 9550d392, GLES retained f2247af9, AO
53f3391c, audio c1b33db6, unloaded fcf8348f and
pipboy ef97aa45 remain owed.

Android semantics (read live at 1fb1cd49): a
pending-token set defers COF layer reconciliation;
releaseWearableLayerOrderMutation reconciles worn
wearables with COF only when its token was present
and the set empties; reconcile itself no-ops with
no COF, an unloaded COF, or an empty COF. Hypergrid
suitcase remediation bare-removed its token in
finally, skipping the deferred reconciliation; the
fix routes it through release, matching saved-copy
equip (token only for multi-layer slots; hypergrid
always holds one).

iOS audit @1ce180de: no pendingLayerOrder /
releaseWearableLayerOrder / HypergridSuitcase /
layerOrderMutation seam (code search 0 each).
Landed LayerOrderMutationReleasePolicy appended to
AgentWearablesCofSyncPolicy.swift: token issuance
by path, defer-while-pending, final-known-token
release decision, COF reconcile guards. XCTest x4.

Host wiring queued: session token set + hypergrid
remediation host adopting release-in-finally (never
bare removal), COF planner call. UNVERIFIED-ON-APPLE
(no Xcode on this VM).
