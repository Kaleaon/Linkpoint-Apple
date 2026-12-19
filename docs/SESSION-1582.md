# Session 1582 — base XCFramework classifiedsWaits collision

## CI verdicts on 95451d90 (session 1581)

- Lint workflows: SUCCESS. Static guardrails: SUCCESS.
- Simulator: **4646 tests, 0 failures** — the MCP approval sheet move
  cleared the last simulator failure. The simulator job still concludes
  FAILURE because its later linkpoint-base XCFramework step fails to
  compile (below), not because of tests.
- Swift Lint: FAILURE, pre-existing format debt (890 SwiftFormat errors
  across the tree).
- macOS / visionOS / unsigned iphoneos: FAILURE at the same
  linkpoint-base XCFramework Kotlin/Native compile.

## Root cause

All 22 Kotlin errors in `compileKotlinIosSimulatorArm64` trace to one
collision in the patched base tree:

- linkpoint-base itself (at the pinned rev
  `4fa5741c99785fde89741d8a34b2ceb9ee607fae` and at its current head)
  declares `classifiedsWaits` in `ViewerSession` for avatar-classifieds
  waits: `SynchronizedMap<Uuid, CompletableDeferred<Incoming.AvatarClassifieds>>`.
- The staged `docs/linkpoint-base-directory-classifieds-land.patch`,
  applied by `scripts/build-linkpoint-base-xcframework.sh`, adds a
  second `classifiedsWaits` for directory classifieds searches:
  `SynchronizedMap<Uuid, CompletableDeferred<Pair<List<ClassifiedHit>, Int>>>`.

Kotlin reports conflicting declarations for both, and every use site
becomes an overload-resolution ambiguity (valuesSnapshot / putIfAbsent /
complete unresolved against the ambiguous receiver).

## Fix

Rename the patch's map to `directoryClassifiedsWaits` (9 occurrences on
7 added lines; context lines untouched, so the patch still applies
exactly as before). Code search confirms the patch file is the only
place in this repo referencing the name, so nothing else needs the
rename. The avatar-classifieds map in base keeps its name and type.

Whether the XCFramework compile then completes or surfaces the next
layer is for the next CI run to say; this removes the only error class
in the current log.

UNVERIFIED-ON-APPLE (no Xcode / Kotlin/Native Apple target in sandbox).
