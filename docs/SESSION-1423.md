# Session 1423 — teleport recovery sheet presentation (G-692-2)

CI on ddf59f1c (s1422): Swift Lint & Format 49977330322
SUCCESS — SwiftLint strict first green, past the SwiftFormat
indent fix; Lint 49977329990 SUCCESS — reachability cleared
by the G-692-1 call site. Appetize 49977329961 in progress
at session time; bdc437cd Appetize 49975896550 FAILURE with
all four build jobs failed (simulator/macOS/visionOS/
iphoneos), verdict on ddf59f1c still owed.

G-692-2 landed:

- Catalog: 14 keys x 11 locales — `teleport.recovery.*`
  title/reason for all five codes plus
  `teleport.region.health.*` badge labels, typed in
  `L10n.Teleport` (coreKeys 369 -> 383, count test updated).
- `TeleportRecoveryView`: icon + catalog title, target as
  dispatched, attempt label from #2, simulator reason
  verbatim or catalog reason; Retry (re-check, attempt + 1,
  retained coords) / Teleport Home / Dismiss, client-offline
  offers Reconnect to grid instead and no Home.
- Overlay host: recovery sheet takes precedence over the
  progress overlay (a blocked dispatch also fails the
  progress session); reconnect dismisses the sheet, clears
  progress, and calls `SessionLifecycleStore.reconnectSession`.
- Store: `retryTeleportRecovery` (exactly once per tap via
  the controller, attempt threaded through `teleportToRegion`
  so a re-block raises attempt + 1, coords parsed back from
  the sheet), `teleportHomeFromRecovery` (core home verb,
  no invented home-region name).
- 4 XCTest (client-offline retry/home refusal, retry
  attempt increment against held offline map data, coords
  parse).

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

Catch-up: genuine TeleportFailed raising the sheet
(transferTimeout/regionUnreachable), health badge rendering
at destination rows, docked-host recovery presentation,
Appetize verdict ddf59f1c; G-693-1 renderer host; G-689-1
inline transcript; G-694-1 staged-file deletion host.
