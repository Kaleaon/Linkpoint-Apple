# Mirror cycle 1021 (iOS)

Android `a471e4b1..859c4e17` (one commit): the shared
coordinator `touch()` no longer LRU-touches BoM
sentinel asset variants on unbind (media keyed by a
sentinel id still touches; removal unguarded).

iOS audit at `03daa046` (s1895 gesture sink, not
duplicated): the pool/streamer get/peek/put/queue
paths already refuse null/BoM before any LRU touch
(s1894 + c1020), and there is no public pool touch
seam. The remaining unguarded touch surface was
`GpuTextureStore` (the legacy bump-cache analogue):
`markUsed` LRU-touched and used-this-frame-protected
any resident id, and `noteUpload` admitted any id
with an LRU insert/touch.

Landed, iOS parameters only: `markUsed` and
`noteUpload` refuse null/BoM via
`SharedRenderPoolNullIdPolicy.isNonFetchableTextureId`
before any LRU/protection/accounting mutation. iOS
keys no media textures through this store, so no
media exception applies. Blank/invisible stay
resident; evict/remove/clear stay unguarded so a
legacy poisoned entry can still be cleaned up.

One XCTest (`Mirror1021BomGpuStoreTests`).
UNVERIFIED-ON-APPLE (no Xcode here; CI pending).
