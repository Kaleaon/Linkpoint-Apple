# Session 1564 — simulator tests run; McpBridge runtime cluster

CI on ec5e98c5 (s1563): Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — but the simulator
SwiftPM test target now COMPILES and RUNS for the first time:
~2401 executed, 25 failing tests / 42 assert lines, plus an
Index-out-of-range crash inside
NotecardEmbeddedItemsPolicyTests.testModifiedEmbeddedItemsRoundTrip.
macOS/iOS-device/visionOS jobs still fail on the base XCFramework
Kotlin/Native layer.

Largest cluster: McpBridgeRuntimeTests, 20 assert lines / 7 tests,
one root cause. setServerEnabled's server.start onReady closure
unconditionally wrapped completion in Task { @MainActor }, so a
transport that completes synchronously on the main thread (the mock;
also the real server's synchronous invalid-port/listener failures)
left runtimeStatus at .starting until a later runloop turn. Every
synchronous assertion after setServerEnabled(true) then saw
.starting instead of .running/.failed, relay start never happened
inside the assert window, and kill-switch/world-build dispatch ran
against a not-yet-running bridge.

Fix (production, McpBridgeCoordinator): the start-result handler is
now a @MainActor closure invoked synchronously via
MainActor.assumeIsolated when the callback already arrives on the
main thread, and via Task { @MainActor } only off-main — the same
pattern dispatchJsonRpcFromTransport already uses in this file.
NWListener ready/failure callbacks arrive on the server's private
queue, so real-device behaviour is unchanged. The relay
onStateChanged handler and the background-assertion expiration
handler (UIKit delivers expiration on the main queue) get the same
treatment.

Expected next: McpBridgeRuntimeTests cluster clears; remaining
runtime failures are singletons/pairs (manifest audit, localization
ratchets, Notecard crash, EEP/ExtEnvironment, GroupInfo, sound,
Filament) plus base XCFramework. UNVERIFIED-ON-APPLE (no Xcode in
sandbox; simulator owed).
