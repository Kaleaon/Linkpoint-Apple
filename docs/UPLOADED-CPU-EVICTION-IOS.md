# UPLOADED-CPU-EVICTION-IOS — Mirror cycle 442 (iOS leg, STAGED)

2026-12-11 ~02:53 CST. Android PR60
`0cb897023a3392d11f330dcbca6a900cabd64475` (parents cd40b9cb +
f3e0a05f, 12 files +807/-156): evict uploaded CPU copies, stage
top-down flips via textureStagingPool. All app-shell renderer,
zero core/base; base untouched (U-67). Overlaps NOT re-mirrored:
e258-B VRAM clamp (427), PR77 preload (435), PR58 upload
isolation (439).

Staged: `UploadedCpuEvictionPolicy.swift` (exact constants/logic
in header), `UploadedCpuEvictionPolicyTests.swift` (8 XCTest),
`UploadedCpuEvictionVectors.py`, pinned Android commit evidence.

iOS translation: Filament/Metal only — no GLES, no backend swap.
Pin = explicit retain-for-re-upload pin, identical depth
semantics. Existing iOS `SharedRenderResourcePool.swift` /
`SharedTextureStreamer.swift` have none of this (grep verified);
policy honestly unwired, no Metal surface faked.

Catch-up:
- G-442-1 s896 landing flag (queue …441 -> 442), Joe's go-ahead.
- G-442-2 wire into iOS pool/streamer + Filament/Metal upload
  callback slab recycle; retire any permanent top-down slab.
- G-442-3 XCTest/device proof (no Xcode — Apple proof pending).
- G-442-4 Android stale `t.uploadImage(buf)` hunk not mirrored;
  PR58/cycle-439 owns upload path.
