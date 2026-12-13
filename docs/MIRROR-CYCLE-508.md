# Mirror cycle 508 — iOS leg

Android PR #331 (CI/tooling only) skipped; first substantive
unmirrored target is PR #391 (merge 38a8ddb0, feature 53b1c766):
ASTC 4x4 / ETC2 hardware texture compression pipeline.

Landed: `TextureCompressionPolicy.swift` — exact format table
(cache tags, wire ids 0-3, 16/16/8-byte 4x4 blocks), profile
selection (ASTC both > ETC2_RGB8+EAC, partial EAC/EAC and
RGB8/RGBA8, uncompressed fallback), mip/pyramid byte math,
byte-identical LPTC v1 compressed disk-cache codec, and a
validated block-compressor seam; 10 XCTest; pbxproj C508.

iOS translation: support is an injected probe for the
Filament/Metal layer; nothing asserts ETC2 availability on
Apple GPUs. Prior credit: TextureEviction.swift victim/level
accounting. Defects not copied: encode accepting level sizes
its decoder rejects, blind trust of compressor output,
wrapping byte math, unknown flag bits silently ignored.

UNVERIFIED-ON-APPLE (no Xcode); Appetize owed. Catch-up: native
compressor, fetcher/disk-cache + Filament upload wiring
(base/renderer-owned, U-67), remaining queue #389/#385/#329/
#345/#363/#374/#358/#375/#362/#384 (#352 tooling).
