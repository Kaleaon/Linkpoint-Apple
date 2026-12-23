# Session 1836 - Metal residency frame + memory-warning eviction

CI: 9f243cdd (cycle 971) pending x3; 00b74484 Lint
failure standing, Appetize/Swift Lint cancelled. Android
7231cd02..4b2a1bdc ahead 170 (Stitch train: planar water
reflection, RLVA forced ground sit, icon migration, UI
reflows) - no bounded iOS contract taken; the owed queue
below was the smaller genuine chunk.

Owed item landed: Metal driver frame/memory-warning
wiring (owed since cycle 971). The Metal renderer shares
`WorldTextureUploadDriver` with Filament but never drove
its residency contract: `beginResidencyFrame` had no
Metal caller, so used-this-frame only grew and budget
eviction had no victims, and resident `MTLTexture`s were
never evicted under memory pressure.

Now the Metal display tick begins a residency frame
before pumping uploads (same position rationale as
session 1835's Filament wiring; unused-eviction still
not per-frame because resolves are rebuild-time), and
on iOS the renderer observes
`UIApplication.didReceiveMemoryWarningNotification`
(main queue, removed in `tearDown`) and evicts unused
resident textures. Metal parameters differ from
Filament's flush gate: `MTLTexture` is ARC-managed and
in-flight command buffers retain what they reference,
so dropping the driver's reference cannot destroy a
texture under the GPU -- the flush closure is trivially
satisfied, no destroy/rebind closure is needed, and
evicted ids re-upload from the CPU pool (or refetch)
on the next resolve. One XCTest pins the frame-reset
contract at the driver seam both engines drive.

Still owed, not faked: requeue-on-evict re-resolve for
bound materials (evicted ids stay white until a
rebuild re-resolves them); deselect verb/signal;
local-texture promotion; on-device proof.
UNVERIFIED-ON-APPLE (no Xcode); CI pending.
Mirror catch-up: mac memory-pressure eviction trigger
(DispatchSource, mac parameters) at the mac gate.
