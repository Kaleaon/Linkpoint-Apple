# Mirror cycle 787 (iOS) - land c786 MeshLodStore eviction

Lock: clear (s1593 complete, heads.py free). Landed queued c786
stage, re-anchored on Apple 004edbc8: MeshLod.swift and
RenderingAndSceneTests.swift were untouched by s1591-s1593, so
the staged delta applies verbatim (+18/+20 lines).

Audit: Apple 554625d2..004edbc8 (3 ahead/0 behind) = s1591-1593
Swift compile-layer fixes - iOS origin, nothing to mirror in.
Android 45c37a6b..95c03b42 (1 ahead/0 behind): genuine
95c03b42 appearance-bake sync epoch (immediate legacy sync
supersedes an in-flight mutation's debounced schedule, so no
second empty sync fires). iOS has no live AppearanceBake
scheduler surface yet (policy/tests only, no pendingSyncNeeded
equivalent), so that contract is queued for when the scheduler
lands - not invented as dead policy here.

Taken (iOS parameters): MeshLodStore.noteTransientCapabilityFailure
evicts the download marker and all failure records for an id,
keeps decoded records, next request(id:) retries; permanent
noteFailed unchanged. +1 XCTest. Bridge wiring (SessionBridge
distinguishing transient capability errors) owed when base
exposes the error kind. Touch/single-window/safe-area/lifecycle
parameters unchanged; no macOS code copied.

Verify: swift_balance ([],0) x2 via vectors.py import, staged
delta diffed against remote 004edbc8 copies, no trailing
whitespace. UNVERIFIED-ON-APPLE (no Xcode here).

Catch-up: land c785 MCP clipboard l10n stage; appearance-bake
sync-epoch contract when iOS scheduler exists; PiP
sample-buffer; c769/c770/c774; @shownames audit; on-device.
