# Mirror cycle 625 — iOS leg

Origin range 3d3e1211..87da9e78 is one commit (Apple s1316 SessionModalCoordinator
test-expectation fix, 1 file +3/-4, no PR, 0 releases): test-only, verified-origin,
nothing to mirror to other shells.

Fallback (G-624-1 Appetize next layer): NavigationCoordinatorTests
testPauseClearAndBackgroundDrainInFlightPendingAndDebounce failed at the
post-resume pending-count assertion. Root cause was the test helper, not
MapTileLoader: GatedTileFetcher keyed continuations and its cancelled set by
tile key and never cleared it, so the two keys cancelled by
pauseAndCancelInFlight threw CancellationError again on the resume re-sync,
draining pending 4 -> 2. Cancellation must not be negative-cached (the loader
already guarantees this; the helper contradicted it).

Fix: per-fetch UUID token keys continuations and the cancelled-token set;
cancelledKeys remains a historical record for assertions. A re-fetch of a
previously cancelled key now suspends normally; a cancel racing ahead of
suspend still throws via the token set. Test-only change, iOS parameters
unchanged (touch/single-window/safe-area/lifecycle untouched).

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance + python replica only.
Catch-up G-625-1: Appetize verdict on this head (remaining HttpResponseCap
timeout x2, localization Text 45>35, XCFramework/SwiftFormat layers).
G-625-2: on-device proof.
