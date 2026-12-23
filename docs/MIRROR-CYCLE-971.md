# Mirror cycle 971 (iOS) - memory-warning unused-texture eviction

Apple origin delta 0fa48ddd..00b74484 (sessions 1834/1835:
upload-driver residency accounting, per-tick residency
frame, flush-gated admission) verified already landed, not
duplicated. Android 382f0c5d..7231cd02 ahead 80 (Stitch
train; memory-trim hooks among them) - no separate iOS
contract taken beyond the owed trigger below.

Owed item landed: the memory-warning unused-eviction
trigger (owed since cycle 968/969, named in session
1835's next list). Before this, the app-level
`UIApplication.didReceiveMemoryWarningNotification`
handler only trimmed shared-media / grid-web caches, and
`WorldTextureUploadDriver.evictUnusedTextures` had no
production caller: resident GPU textures were never
evicted under memory pressure.

Now the Filament engine (iOS parameters: UIKit lifecycle
signal, single-window) observes the notification on the
main queue from init, removes the observer in `tearDown`,
and on warning evicts resident textures not resolved this
frame through the cycle-968/969 flush gate (bridge
`flushAndWait`, surface-destroy timeout budget). A flush
timeout destroys nothing and preserves accounting for the
next warning; textures resolved this frame are protected.
Evicted ids rebind to the white placeholder and destroy,
same as admission evictions, and re-upload from the CPU
pool on the next resolve. One XCTest pins used-texture
protection, timeout deferral, and the no-victims no-flush
rule at the driver seam the handler drives.

Still owed, not faked: Metal (non-Filament) driver frame /
memory-warning wiring; requeue-on-evict re-resolve;
deselect verb/signal; local-texture promotion; on-device
proof. UNVERIFIED-ON-APPLE (no Xcode); CI pending.
Mirror catch-up: mac memory-pressure eviction trigger
(DispatchSource, mac parameters) at the mac gate.
