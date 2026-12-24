# Mirror cycle 1015 (iOS) - async offline asset resolver seam

Origin verified: Apple `93428090..cec69215` ahead 1 /
behind 0 is s1889 only - explicit appearance save
preempts a started legacy bake (cancel pending +
cancel-and-await running, Android `c3c21b5d`), policy +
tests, no host wiring. Not duplicated here.

## Chunk

Queued parity (c1014 owed): async studio resolver
peek/collect host seam. Audit at `cec69215`: no
`collectPending` / `peekMesh` seam existed; only the
c1014 sentinel material resolution. Android contract
is `BuildStudioAsyncAssetResolver` at `3735bf31`.

## Landed (Linkpoint-Apple only)

In `BuildStudioAssetPickerPolicy`:

- `isSentinelAssetId`: null/invisible/BoM. Blank is
  deliberately excluded - Android refuses blank only
  as a base material, so blank mesh/sculpt ids are
  still peeked/collected.
- `peekBaseMaterial` (project-bundled wins over
  resolved, sentinel/blank nil without consulting the
  project provider), `peekMesh`, `peekSculpt` - pure
  in-memory, no disk I/O.
- `collectPendingAsyncAssets`: avatars/non-prims
  skipped, sentinel/blank materials and sentinel
  mesh/sculpt never queued, project materials
  resident, resolved/attempted not re-queued,
  first-seen order, duplicates collapsed, sculpt
  kind routes mesh vs sculpt vs none.
- `claimPendingAsyncAssets`: nil when empty (no task
  launched), otherwise marks attempted before the
  host launches off-main-actor work - no double-queue.
- `AsyncResolverState.clearMisses` (no persistent
  negative caching) / `clearAll`, and
  `ResolvedAssetsSummary.anyResolved` gating the
  main-actor hop.
- 2 XCTest cases with Android's BoM/invisible vectors
  verbatim, blank-kept mesh, project precedence,
  claim/clear/resolved lifecycle, kind routing.

iOS parameters: pure Sendable policy state for the
touch/single-window Build Studio sheet; the host
still owes the actual background task (project bytes
first, then grid cache, decode off the main actor,
publish on it), safe areas/lifecycle unchanged, no
entitlement widening.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
