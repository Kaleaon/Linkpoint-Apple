# Session 1422 — teleport recovery host wiring + indent fix

CI on 17995ec6: Swift Lint & Format 49973879137 FAILURE at
the SwiftFormat step — one indent error,
`InWorldAudioEngine.swift:1010:1`, the s1421 `for_where`
continuation line at scope indent instead of continuation
indent. Fixed (+4). SwiftLint strict still has not run past
SwiftFormat; its green proof is owed on this head.

Lint 49973879168 FAILURE at reachability: 75 unreachable
files over the 74 ceiling, sole unallowlisted file
`Linkpoint/TeleportRecoveryPolicy.swift` (c692 policy, no
call site). G-692-1 host wiring landed in `TeleportStore`:

- `teleportRecovery` controller state on the store.
- `teleportToRegion` runs `TeleportRecoveryPolicy.precheck`
  before dispatch: client-offline and proven offline/full
  destinations raise the recovery sheet and fail the
  progress session with honest text (never a silent block);
  unknown health proceeds to the real transfer.
- Held data comes only from merged map blocks (name match,
  `isBlockOnline`, agent count, capacity never held so full
  is never claimed from map data), aged from a new
  `worldMapBlocksUpdatedAt` merge stamp against a named
  120 s freshness bound; stale/absent data is unknown.
- A newer dispatch supersedes the sheet
  (`startTeleportSession` x2 + named-region dispatch);
  `dismissTeleportRecovery()` is shell-local.
- 5 XCTest (client-offline raise, dismiss, supersede,
  absent held data, failure-reason coverage).

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).

Catch-up G-692-2: recovery sheet presentation + retry/home
dispatch (coords retention), catalog copy for
`teleport.region.health.*` / `teleport.recovery.*` keys
(absent from Localizable.xcstrings), genuine
TeleportFailed raising the sheet; G-693-1 renderer host;
G-689-1 inline transcript; SwiftLint strict + Appetize
verdicts on this head.
