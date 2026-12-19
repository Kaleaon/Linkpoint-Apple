# Session 1575 (iOS)

CI verdicts: ee637d55 and b9a8272d both Lint workflows SUCCESS,
static guardrails SUCCESS, Swift Lint FAILURE (pre-existing),
Appetize FAILURE. The simulator job never ran tests on either
commit: SwiftPM test compile died at emit-module with
`VoiceOfflineIceRecoveryPolicyTests.swift:2:18: error: no such
module 'Linkpoint'` (the only compile error, repeated per file).

Root cause: mirror cycle 779 landed the c768 test file with an
unguarded `@testable import Linkpoint`. Under SwiftPM the module
is `LinkpointCore`; the app target module is `Linkpoint`. Same
class fixed in session 1567 for PeopleResidentFallbackPolicyTests
and RadarElevationPolicyTests.

Fix: conditional import guard, identical pattern. Both symbols
under test (VoiceOfflineIceRecoveryPolicy, VoiceParityCoordinator
in VoiceSessionCoordinator.swift) are in the SwiftPM core target
(neither file is in Package.swift's exclude list), so the tests
compile and run under SwiftPM instead of being skipped.

This unblocks the simulator suite (4619 tests at 84129467, 23
failures then; s1574 fixes were never exercised). Next session
reads the true failure count.

UNVERIFIED-ON-APPLE.
