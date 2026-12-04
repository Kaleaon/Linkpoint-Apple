# Mirror cycle 136 — memory + texture perf (iOS)

Target: Linkpoint-Android remote main
`a3349b9aded73d654e3cf62e0141fc949ce42918` (tree `56f41e6a`,
parent `8b9d7f38`), "perf: optimize memory management and texture
sampling" (+647/−137, 20 files). Full iOS disposition in
`docs/MEMORY-TEXTURE-PERF-IOS.md`.

## What landed (code commit)

- `Linkpoint/RefractionSampler.swift` (new) — pure-Swift pin of the
  trunk `clampLinearSampler` (LINEAR min/mag, CLAMP_TO_EDGE, no
  mipmaps) + the surface-change rebind order
  (unbind → resize mono → resize left → resize right → rebind) for
  the Filament-on-Metal view to translate when it lands. Wired in
  the pbxproj as `...60255` ref / `...60256` build.
- `Linkpoint/BackgroundAssetCache.swift` — 12 MiB pending-write byte
  cap (`maxPendingWriteBytes`, trunk `MAX_PENDING_WRITE_BYTES`) with
  `pendingWriteBytes` accounting + telemetry; avatar prefetch warms
  textures at 128 px via the new `requestTextureMip` hook (trunk
  `AVATAR_PRELOAD_MIP_DIM`), never full resolution.
- `Linkpoint/SessionBridge.swift` — the prefetch hook wires to the
  existing no-op stub (base follow-up F120-B2).
- `docs/MEMORY-TEXTURE-PERF-IOS.md` (new) — per-part disposition,
  bug-report note (OOM in `pruneMediaImpls`, fixed in the same
  Android commit; iOS tracks the class as O-136-1), base follow-ups
  F136-B1/F136-B2.

## What did NOT land (recorded, not faked)

- `largeHeap` / Gradle config-cache: N/A on iOS (no large-heap
  entitlement, no Gradle).
- Tiered `trimMemory()` for meshes/materials/sounds + decoded-cache
  budgets: base-side core (F136-B1). The iOS memory-warning path
  (textures, cycle 8) is verified-already.
- The AI Studio bug-report file: Joe's report, not code — noted in
  the topic doc, not mirrored.

## Shas

- Code commit: local `cc8429d1fab583b299a8c2817d19bbb9863f4a7c` /
  remote `5ee23ac56cf5bab6af4787aa4eadf8ccc2c57a72`, tree
  `589367500804ce97ce2487e20239459c2be993b6`
- Record commit (this doc): local
  `f180932f721cc2824ee7c955d8c0146d264d8a8b` / remote
  `67dc9bddfadae898d7b137b03f4088ce9df1b473`, tree
  `166b7bc54a01527deaf31c1c172dd8bf5bf69709`
- Follow-up commit (fill shas + R45 --landed): TBD (local TBD,
  remote TBD, tree TBD)
- Parent: local `6f9c176` / remote `20eae94a` (tree `6cfb7104`)

## Verification

- R45 tree-mode: 81/0/0 (targeted run, this session — see STATE.md
  cycle-136 entry for the count)
- R45 --landed: 11/0/0 (record-tree verification this session —
  remote head tree `166b7bc5` holds the 5 code files with matching
  blob SHAs + the record doc; code/record chain verified. Full R45L
  run against the follow-up tree follows after this push.)
- No Xcode compile — Apple proof pending. OpenSim leg re-verified
  (service active, grid answering HTTP 404). Disk 66 GB free (above
  the 55 GB floor).
