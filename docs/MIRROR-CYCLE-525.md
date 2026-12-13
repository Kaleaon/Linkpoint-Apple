# Mirror cycle 525 (iOS) — TextureUploadBudget nanoClock

Android PR #359 nanoClock slice f043f78e (shipped
v2.0.0.433): TextureUploadBudget gained an injectable
monotonic nanosecond clock, the texture-cache
coordinator forwards its clock into the budget, and
the coordinator test advances the fake clock past
the 4 ms time budget, defers the second texture, and
asserts admission returns after the next frame's
beginFrameBudget. Defaults 8 uploads / 4 preloads /
4 MiB / 4 ms per frame, configure clamps and
first-upload anti-starvation carried exactly.

iOS: Linkpoint/TextureUploadBudgetPolicy.swift
(TextureUploadBudget + TextureUploadFrameCoordinator
clock-forwarding seam) + 12 XCTest in
LinkpointTests/TextureUploadBudgetPolicyTests.swift.
Prior credit untouched: FilamentUploadGradingPolicy
(cycle 439), SessionBridge.noteTextureUpload. No
TextureUploadBudget existed on iOS; this is the pure
policy the Filament Metal upload queue wires to —
policy only, no live wiring claimed. iOS parameters:
DispatchTime uptime monotonic default clock, one
budget for the single-window touch shell's renderer
(confined to its render queue), safe areas do not
inset uploads, scene-inactive closes admission (no
GPU claim while backgrounded), foreground drain
before preload drain, no entitlement change, base
iosArm64/iosSimulatorArm64 frameworks untouched.

Defects recorded, not copied: (1) wall-clock wording
around a monotonic clock — monotonic nanoClock /
nowNanos naming throughout; (2) clock mixing —
coordinator owns the one nanoClock and forwards it
into the budget; (3) no monotonic guard — elapsed
clamped at 0 in every gate, frame start never
rewinds; (4) canPreload anti-starvation missing —
first upload admitted via preload too (maxPreload 0
still blocks); (5) byte-sum overflow — headroom
comparison + saturating record.

Verification: swift_balance ([], 0) x2 via vectors.py
import; python replica 15/15 PASS. UNVERIFIED-ON-APPLE
(no Xcode on this VM); Appetize owed.

Staged behind Apple session s1177's lock, then landed
by session s1178 on fresh head 28f95ab2 (API-built tree:
these 3 files + pbxproj C525 entries cloned from the
cycle-524 pair, dup-def sweep clean, PATCH ref,
parent/tree/content readback verified).

Catch-up: G-525-0 land staged slice; G-525-1 wire
budget + coordinator clock into the live Filament
Metal upload queue and scenePhase; G-525-2 Appetize
verdict.

G-525-1 done by Apple session s1180: budget +
coordinator wired into MetalWorldRenderer's live
upload pump, the sole drainReadyForGpu site
(beginFrameBudget per draw, admission before
MTLTexture creation, deferred items requeued
intact, recordUpload on success; isSceneActive
driven by pauseForBackground/resumeFromBackground).
Existing 4-per-frame drain cap kept. UNVERIFIED-ON-
APPLE; Appetize owed on the landing head.

Remote: landed on 28f95ab2 by Apple session s1178 (G-525-0).
