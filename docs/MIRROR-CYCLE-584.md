# Mirror cycle 584 (iOS) — global multi-grid cache quota

Target: Android PR #677 merge
3bce7eca0055df315963410839052bc54916dd97 (head
16ebc536b80f2a7bced3d8dd32d0ddddeef2418b), newest
substantive landing in 764e98e0..3bce7eca (range also
#675/#672/#670/#668/#666/#663/#661/#660/#658/#654/#653/
#652/#651/#650, queued). Unshipped: latest release
v2.0.0.574 predates the merge. Apple head moved during
the leg (e062f174 -> 11e4729a via Stitch merges);
this cycle is based on the fresh head.

## Semantics mirrored

- Global quota evaluated on all-grids usage for
  low-disk (min-free + headroom min(minFree/6, 128 MiB)),
  high/low-water, and enforce-to-limit sweeps.
- Three-tier reclaim: inactive grids (LRM grid first,
  purgePriority bucket order downloads/sounds/streaming/
  meshes/textures/glTF, downloads_http+downloads_coil
  and sound_stage claimed, extras last, oldest first),
  then active external downloads/streaming, then active
  managed buckets only on shortfall.
- Stale inactive-grid sweep (mtime < cutoff) before
  active buckets; deletions invalidate inactive summary.
- Downloads thirds split: managed total-2*(total/3),
  http/coil total/3 with 1 MiB floor and enabled gate.
- Streaming key eviction oldest last-touch (span-less
  keys last); directory trim deferred while media plays.
- 8 MiB persisted-write sweep trigger (queued and
  synchronous writes); grid switch requests non-forced
  sweep.

## iOS parameters / defects not copied

Purgeable Caches directory (system reclaim assumed),
single window, scene-inactive sweeps defer to a
background task and never block touch. Coil clear-all
ignoring the byte target capped at remaining need;
write-sweep overshoot carried instead of discarded.
Prior credit: StreamingCache.swift /
BackgroundAssetCache.swift purgePriority + onBytesWritten
(audit: reclaimBytesTiered/allGrids/externalReclaimer/
requestSweep search 0). No macOS code or settings.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE
(no Xcode; Appetize owed).

## Catch-ups

- G-584-1 live wiring: AssetCacheManager-equivalent
  all-grids accounting, FileManager inactive-grid scan/
  delete, external reclaimers for http/streaming caches,
  downloads split in cache construction, write-trigger
  hookup, grid-switch requestSweep, background task.
- G-584-2 Xcode/Appetize verdict.
- Queued: Android #675/#672/#670/#668/#666/#663/#661/
  #660/#658/#654/#653/#652/#651/#650, PR #619 login
  draft, BoM/stream/chat/voice from 764e98e0.
