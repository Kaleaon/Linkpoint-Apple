# Session 1894 - BoM sentinel texture streaming refusal

CI e9993efd + 71a2f3ca: Lint / Swift Lint / Appetize all
completed/failure (standing class). Android
3b1e7b45..a59b5124 ahead 4: Settings extraction churn
plus genuine a59b5124, refusing BoM sentinel ids in the
shared texture streaming queues (pool, streamer, cache
coordinator, fetcher peek/hasAny/failure) exactly like
the null UUID; blank/invisible stay fetchable, removal
paths stay unguarded, geometry keys keep null-only.

iOS audit at e9993efd: every pool/streamer texture guard
was null-only (`SharedRenderPoolNullIdPolicy` /
`TextureFetcherNullIdPolicy`), and the fetcher's
peek/peekMip/hasAny were unguarded, so a BoM id could be
pooled, tracked, queued, and served stale.

Landed, iOS parameters only:

- `isNonFetchableTextureId` (null or BoM) on both
  policies; texture get/peek/put/attach/request/
  prefetch/enqueue/streamState in the pool and
  request/prefetch/enqueue/streamState in the streamer
  fail closed on it. Geometry keys unchanged.
- `mayRequest`/`mayServePeek`/`mayReportState` widened
  to null-or-BoM; `ViewerAssetTextureFetchSource`
  peek/peekMip/hasAny now apply them.
- One XCTest mirroring the Android pool test vectors
  (put unstored, nothing pooled/queued/served, geometry
  key unaffected, near-null still fetchable).

No iOS cache-coordinator hint map exists to mask (the
streamer queue is the seam). UNVERIFIED-ON-APPLE.
