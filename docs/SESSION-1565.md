# Session 1565 — manifest audit scans LinkpointTestContracts

CI on 118d9c2e (s1564): Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE. The s1564 McpBridge
fix held for most of the cluster: McpBridgeRuntimeTests dropped
from 20 assert lines / 7 tests to 5 asserts / 3 tests
(kill-switch dispatch count, one relay assert, world-build gate
x3). macOS/iOS-device/visionOS jobs still fail on the base
XCFramework Kotlin/Native layer. Simulator runtime failures
otherwise unchanged, including the Index-out-of-range crash.

This chunk: BuildManifestIntegrityPolicyTests
.testRepositoryProjectManifestAudit (3 assert lines). The five
test-contract policies (CanonicalCatalogOrderPolicy,
DesignTokenContractPolicy, LitShaderContractPolicy,
SourceScrapingRatchetPolicy, SubChunkETestPolicy) live in
LinkpointTestContracts/ and compile into the test target via
../LinkpointTestContracts pbxproj file references, but the audit
only scanned Linkpoint/ and LinkpointTests/ on disk — so it
reported all five as referenced-but-missing-on-disk and as
unexpected in the test Sources phase.

Fix (test only): scan LinkpointTestContracts/ as part of the
test disk sources (guarded like the other two directories).
Python replica of the audit over the live tree + pbxproj:
before = exactly the five files in both failure sets; after =
referenced-missing, app-phase, and test-phase diffs all empty.

Expected next: manifest audit clears; remaining runtime
failures are McpBridge 5, localization ratchets, Notecard
crash+2, EEP/ExtEnvironment, GroupInfo 2, sound 2, Filament 3,
accessibility audits, and singletons, plus base XCFramework.
UNVERIFIED-ON-APPLE (no Xcode in sandbox; simulator owed).
