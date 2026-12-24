# Session 1903 - shared morph target buffer cache

CI 776e730a Lint failure standing, Swift Lint/Appetize
queued; 83580528 Lint+Swift Lint failure, Appetize
cancelled (standing class). Android 5161f206..0210745b
ahead 7: localization semantics, NotificationDeepLink
extraction, unused-import fix - no new iOS contract.

Took the next owed morph slice (Android 1d096f19
shared Filament MorphTargetBuffer, 3d1eb6a4 GPU morph
mode consistency, acda6799 reveal overlays). iOS audit
at 776e730a: no SharedMorphTargetBufferCache / gpuMorph
/ pendingRetirement seam (search 0); MorphTargetBuffer
exists only as the vendored Filament header.

Landed `SharedMorphTargetBufferCache<Buffer: AnyObject>`
appended to AnimConstraints.swift, Android semantics
verbatim: getOrCreate allocates at most once while
cached, evict queues identity-deduped deferred
retirement (false when empty), sweepPending destroys
retired buffers absent (by identity) from the active
set newest-first and never one a live renderable
references, destroyAll tears down cached + pending
with identity dedupe. 2 XCTest translating the Android
SharedFilamentMorphTargetBufferTest cache case plus
empty-evict / dedupe / sweep-order pins.

Owed: Metal renderable wiring allocating the real
MorphTargetBuffer, GPU-morph eligibility/cap bypass
(coordinator), reveal-overlay alignment, subsurface
(01d6cc40) and post-unpack (86aa76b4) slices, water
uniform wiring, companion host/session + catalog
localization, on-device. Mac morph-cache seam owed at
gate (staged-only). UNVERIFIED-ON-APPLE (no Xcode on
this VM).
