# Session 1544 — pbxproj id length, Outfits allKeys scope, duplicate moveGrabbedObject

CI on 57a648bb (session 1543): Lint workflows FAILURE,
Swift Lint & Format FAILURE (pre-existing), Appetize FAILURE.
Af9c5978 Appetize also FAILURE (verdict now in).

Lint root cause was not the policy ratchet (session 1543's
fix held) but the pbxproj manifest check behind it:
`McpConnectionBlockPolicy.swift` and its tests were reported
missing from the Linkpoint/LinkpointTests groups and both
Sources phases even though all eight entries are present in
project.pbxproj. The session-1542 ids `C1542A10000000001`
through `...04` are 17 characters (four-digit session number
where cycle ids like `C758A10000000001` have three digits),
and `scripts/check-pbxproj-manifest.py` only recognises
16- or 24-char hex ids, so the entries were invisible to it.
Renamed to `C1542A1000000001` through `...4` (16 chars)
everywhere; a full local replica of the manifest checker
against the tree now passes with zero errors.

Two SwiftPM compile errors from the same Appetize run fixed
in the same layer:

- `LocalizedStrings.swift`: the top-level `Outfits.allKeys`
  (outfits.* keys) listed Shell.Outfits constants
  (noMatchingWearables, noPinnedOutfits, ...) that are not
  in scope there. Removed from the top-level list; they
  remain declared under Shell.Outfits (shell.outfits.*).
- `CommerceInventoryStore.swift`: `moveGrabbedObject` was
  declared twice — an unguarded forwarder and the guarded
  version (hasActiveSession, localId > 0, offset/position
  counts, default timeSinceLastMs). Removed the unguarded
  duplicate; the guarded declaration is the one that stays.

Remaining Appetize compile layer (next sessions):
SessionLifecycleStore.connectedRegionName,
WorldRenderSceneSupport WorldBuiltMesh/PrimMeshSupply,
DiagnosticsLogBuffer.append, InventorySnapshot.rootFolderId,
missing-await sites, and the linkpoint-base XCFramework
Kotlin/Native failures (pinned base + patch stack).

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode); verified by
swift_balance, the manifest-checker replica, and readback.
