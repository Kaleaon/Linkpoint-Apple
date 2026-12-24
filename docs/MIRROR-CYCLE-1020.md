# Mirror cycle 1020 (iOS)

Android `a59b5124..a471e4b1`: refuse BoM sentinel ids
in shared texture coordinator asset paths
(`SharedTextureCacheCoordinator`: ready/failed events,
hint/enqueue, dispatch, resident peek/get, residency
marks, warm-preview, failure state; media textures keep
the null-only rule).

The briefed `2cf86391..a59b5124` delta was already
landed by session 1894 (`30801899`) during this leg's
audit, so it was not duplicated. iOS has no
cache-coordinator type; its coordinator-equivalent
seams are the pool/streamer/fetcher guards from
s1894 plus, remaining unguarded, the streamer's
ready-for-GPU bounded enqueue (completion-path and
requeue callers), `requeueReadyForGpu`, and
`isVisibleTrack`. Those now fail closed on
null-or-BoM via `isNonFetchableTextureId`. Media
textures are not keyed through this queue on iOS,
so no media exception applies. Blank/invisible stay
fetchable; geometry keys keep the null-only rule.

One XCTest mirroring the Android coordinator vectors
at the iOS seams. UNVERIFIED-ON-APPLE (no Xcode).
