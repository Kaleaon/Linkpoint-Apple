# Mirror cycle 649 (iOS): recoveryState bridge confirm

Follow-up to cycle 648 (43ea0755), which landed the dynamic
`ViewerSession.recoveryState` probe + pure mapper with the
catch-up "confirm vendored XCFramework exposes recoveryState;
Appetize/SwiftLint verdicts on b2725b48 + 43ea0755".

## Confirm result: pinned base does NOT expose it yet

- `linkpoint-base.rev` pins linkpoint-base
  `ecf69357d190d94d24cbc16c231bab4e18df9759`. There is no
  vendored base XCFramework in this repo; CI builds
  `linkpoint_base.xcframework` from that pin
  (`scripts/build-linkpoint-base-xcframework.sh`).
- At the pin, `ViewerSession.kt` (blob 1188ea69) contains zero
  occurrences of `recoveryState`, `retryRecovery`, or
  `RecoveryState` — only the unrelated orphan-inventory
  recovery. So the cycle-648 probe correctly no-ops today:
  no snapshot, no banner change, the cycle-646 shell
  auto-relogin feed keeps driving. Nothing is fabricated.
- Base head `4fa5741c99785fde89741d8a34b2ceb9ee607fae`
  (92 commits ahead of the pin) exposes exactly the contract
  cycle 648 mapped: `RecoveryPhase { IDLE, DETECTING,
  RECONNECTING, RECOVERED, FAILED }`,
  `SessionRecoveryState(phase, attempts, maxRetries,
  isOnline, message, activeError, canRetry)`,
  `val recoveryState: StateFlow<SessionRecoveryState>`, and
  `suspend fun retryRecovery(): Int`. No mapper change is
  needed when the pin moves.

## Why the pin is not bumped in this cycle

A 92-commit pin jump is its own chunk, not a confirm: the
XCFramework build script applies staged patches under
`set -eu` (the suspected fast-exit in the iphoneos/visionOS
Appetize steps since s1293), and bumping now would confound
the pending Appetize verdict on 43ea0755. Next chunk: bump
`linkpoint-base.rev` toward base head, re-validate every
staged patch against the new pin first, then let Appetize
prove the bridge compiles against a base that actually has
`recoveryState`.

## CI verdicts at confirm time (2026-12-15 ~23:0x CST)

- b2725b48: Swift Lint & Format 49719205486 success;
  Appetize 49719205526 cancelled (superseded by 43ea0755).
- 43ea0755: Appetize 49721266896 pending, Swift Lint &
  Format 49721266901 queued, Lint 49721266873 queued —
  verdicts still owed, carried to the next cycle.

UNVERIFIED-ON-APPLE: no Xcode on this VM; comment + doc only,
swift_balance checked.
