# Mirror cycle 657 (iOS): ViewerSession init params + connect closure

Origin: Android `138f00e1..b985a099` tip is the PR #1001 merge
(core concurrency-flake contract in `ViewerSession` /
`AppearanceBakeCoordinator`). The synchronized-registry contract is
base-owned on iOS; `FlowBridge` already carries the shell-side form
(NSLock exactly-once `FlowSubscription.cancel`, `@MainActor`
`FlowSubscriptionBag` drain-then-cancel, synchronous
`CancellationFlag`). Nothing Android-specific was copied.

Queued parity first: CI/Appetize verdicts on `1f2a0687` (s1369:
SwiftLint/Lint success, Appetize failure — simulator past the c656
View-import fix, iphoneos 8 base-pin-drift errors) and on its
successor `39f7a8f4` (Swift Lint & Format `49758167766` success,
Lint `49758168132` success, Appetize `49758168051` in progress at
landing, visionOS non-blocking failure, other jobs running; this
push supersedes it because the iphoneos init failure is
deterministic).

## Landed

Base pin `4fa5741c` `ViewerSession` gained
`complexityDebounceMs` / `complexityMaxWaitMs` /
`complexityDispatcher` / `networkMonitor` / `errorRecoveryManager`
parameters. Kotlin default values do not cross into Swift, and
`Dispatchers` / `BasicNetworkMonitor` are not re-exported through
the generated header (the same reason `ShellScope.linkpointMainScope`
exists). So:

- `docs/linkpoint-base-shellscope-session-params.patch` adds
  `linkpointDefaultDispatcher()`, `linkpointBasicNetworkMonitor()`,
  and `linkpointErrorRecoveryManager(networkMonitor, scope)` to
  base `ShellScope.kt`, applied by
  `scripts/build-linkpoint-base-xcframework.sh` under a marker guard
  (skipped if upstream lands the helpers).
- `SessionBridge` passes the base defaults explicitly: 250 ms
  debounce, 1 s max wait, `Dispatchers.Default`, one shared
  `BasicNetworkMonitor` instance, and
  `ErrorRecoveryManager(monitor, scope)` sharing the session scope —
  exactly the Kotlin default wiring, in iOS parameters.
- `session.connect(result:)` completion closure parameter is now
  explicitly typed `(error: Error?)`, addressing the iphoneos
  closure-inference error at the same site.

## Not fixed here

- `copyTaskInventoryToFolder(localId:itemId:folderId:)` still
  reported as no member on iphoneos (s1369) although the base
  function exists at pin `ViewerSession.kt:4688` with `Int64`
  localId matching the store closure. Cause unproven; next
  Appetize annotation set decides.
- macOS job layer (RenderingSettingsStore language/LOD members,
  TeleportProgressView type-check timeout) and the macOS shell's
  own stale 7-parameter `ViewerSession` init are mac-leg work, not
  copied here.
- UNVERIFIED-ON-APPLE: no Xcode on this VM. Next Appetize run is
  the proof (iphoneos past the init/connect layer; XCFramework
  build applying the ShellScope patch).
