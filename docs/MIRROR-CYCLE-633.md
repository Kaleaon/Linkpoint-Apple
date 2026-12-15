# Mirror cycle 633 — iOS leg

Target: queued parity / Appetize layer (G-632-1 verdict). No new
origin landing (Apple 5604d7a0).

## Appetize verdict on 5604d7a0 (run 49625489210)

- Simulator job: sole failure is SwiftPM unit tests —
  `NavigationCoordinatorTests
  .testBackgroundSuspendsTeleportObservationAndForegroundResumesSingleLoop`
  (refresh 0 vs 1, phase `.initiating` vs `.completed`).
- visionOS / iphoneos / macOS jobs: XCFramework step (known generic
  layer, unchanged).
- SwiftFormat (run 49625489348): sole file
  `Linkpoint/HttpResponseCapPolicy.swift` — consecutiveBlankLines
  469, wrapArguments/indent 604-605.

## Fixes

1. Test timing (test-only; implementation verified correct):
   `setForegroundActive(true)` restarts the single 250 ms teleport
   observation loop, which breaks on terminal phase. The test slept
   a fixed 350 ms and demanded exactly one refresh, racing MainActor
   scheduling on the loaded runner. Now: background window widened
   past two poll intervals (600 ms, still zero refreshes), foreground
   waits for `.completed` with a 10 s deadline, asserts >= 1 refresh
   and exactly one completion notification, then asserts the refresh
   count is stable across further intervals (single loop stopped).
2. SwiftFormat: removed the extra blank line at 469 and rewrapped
   the `declaredLength` call to the canonical shape already used at
   the same file's second call site. No behaviour change.

UNVERIFIED-ON-APPLE (no Xcode here): Appetize rerun on the landing
commit is the proof for both layers. Remaining: XCFramework generic
layer, on-device proof (G-633-2).
