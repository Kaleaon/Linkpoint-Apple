# Mirror cycle 846 - iOS RLVa verdict source

Queued parity (c845 catch-up "RLVa verdict source (never
fake)"; Android a95f8c19 unknown-vs-zero). Apple
a5242499..b05127d1 was s1675-audited Stitch merges
(iOS-origin); s1675 landed classified/UUID clip labels
294c9b8c, not a duplicate of this chunk. Declutter-12,
side-pane rail wiring, mic, clip/classified+BuildStudio
remain queued.

RlvaRestrictionSourcePolicy (pure Foundation, iOS
parameters: per-scene/session snapshot, backgrounding ages
it, single-window touch never acts on a stale verdict):
absent/stale/malformed snapshot resolves unknown - never
disabled, never a fabricated 0 m; explicit off resolves
disabled with stale max dropped; explicit on keeps a finite
non-negative max reach, otherwise nil for the generic
downstream message. Age exactly at the freshness bound is
fresh; a non-positive/non-finite bound trusts nothing.
The c841 QuickTouch policy keeps reach/sit/message logic
downstream; wiring the real restriction snapshot into
resolve() is the follow-up - unknown must not dispatch as
allowed.

8 XCTest. UNVERIFIED-ON-APPLE (no Xcode).
