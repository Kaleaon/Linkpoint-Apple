# Session 1838 — requeue-on-evict re-resolve (Filament)

CI: 58f91234 pending x3; 2d8c5868 Lint failure standing,
Appetize/Swift Lint queued. Android f3a6b1d1..fb0f98ae
ahead125 Stitch train, no iOS contract taken.

Gap: Filament texture resolves are rebuild-time, not
per-frame binds (Metal re-resolves in draw). An admission
(session 1835) or memory-warning (cycle 971) eviction
rebound still-referenced records to white and nothing
re-requested the texture until the next structural
rebuild — and the CPU entry is consumed after upload, so
recovery needs a streamer re-request, not just a rebind.

Landed: `EvictedTextureRequeueQueue` (bounded FIFO,
capacity 256, deduped, oldest dropped at cap) in
WorldRenderSceneSupport; `rebindTextureReferences` now
reports whether any prim/HUD/particle/foliage record
still references the id; residency and memory-warning
evictions note referenced ids; the tick re-resolves at
most 2 per frame at `worldDistant` priority (streamer
dedupes, pooled entries re-upload, `onInstalled` rebinds
and clears the queue entry). Explicit `evictTextures` /
`evictLocalTextures` forget ids instead of resurrecting
deliberate evictions. The per-frame bound keeps a mass
eviction from becoming a refetch storm that defeats the
eviction; admission budget still gates re-uploads.

UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror out:
macOS requeue-on-evict owed at the mac gate.
