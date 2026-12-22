# Session 1758 (iOS) -- GridCapabilityProfile session wiring

Apple head 620d189c (c912 legacy Pose sheet owner
arbitration) unchanged at start; CI Lint
completed/failure (standing class), Appetize + Swift
Lint queued; d1f49cf6 Lint failure, Swift Lint +
Appetize cancelled. Android 54c6f8e3..69416e71
ahead2 is WorldDragAndStylusState extraction +
compile fix only, no iOS contract taken, none faked.

Chunk: GridCapabilityProfile (s1753) had no session
caller -- only its definition and tests.
SessionLifecycleStore now exposes a live computed
gridCapabilityProfile derived from the state the
store already holds: GridPlatform.detect(gridKey:
lastGridKey, loginUrl: lastCustomGridUrl,
isCustomGrid:) plus the endpoint-filtered
sessionCapabilities. Computed, never stored, so
applyCapabilities, forgetGoneCapability, and
resetForLogout are reflected immediately with no
stale copy to invalidate. Key-first detection covers
agni/aditi/osgrid/kitely/local; a custom grid falls
through to its stored login URL host per s1752.

Honest gaps, disclosed: the store holds no seed
capability URL, OpenSimExtras, or SimulatorFeatures
dictionary, so those profile inputs stay at their
empty defaults -- export/BakesOnMesh feature flags
cannot light up from this wiring yet, and PBR keeps
Android absent-feature parity (only an explicit
Boolean false disables). Seed fetch, separator/
generation guard, server limits, and SLua targets
remain owed; no consumer behaviour changed.

4 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
Catch-up: local-preview surface, seed/extras/features
feed into the profile, typed core-failure mappers,
Pip-Boy own cycle, host wire-index/bake-dispatch,
scene adapter/hooks, client-AO TYPING override bind,
on-device.
