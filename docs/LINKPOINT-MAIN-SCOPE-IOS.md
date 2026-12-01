# linkpointMainScope() adoption — iOS parity spec

**Status: ADOPTED — verified on remote main `b61d32ca` (mirror cycle 42,
2026-12-01).** No Xcode compile yet — Apple proof pending, as everywhere on
iOS. This doc is the parity spec for the adoption; the code itself landed
earlier (see Provenance).

## What the helper is

Base `src/commonMain/kotlin/app/linkpoint/core/ShellScope.kt`
(remote base `f251ca87`, blob `0b726470`, 609 bytes), verbatim:

```kotlin
package app.linkpoint.core

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope

/**
 * The session scope for shells that cannot construct one themselves.
 *
 * The Apple shell (Swift) has no way to build a [CoroutineScope]:
 * kotlinx.coroutines' `MainScope()` factory is not re-exported
 * through this framework's generated header (only types the core's
 * own public API references are), so the core hands shells a scope
 * here. Android/Windows shells running Kotlin call `MainScope()`
 * directly and do not need this.
 */
fun linkpointMainScope(): CoroutineScope = MainScope()
```

## Call site

`Linkpoint/SessionBridge.swift`, `finishLogin(grid:name:start:result:)`
(:1063) — the **only** `ViewerSession(` construction site in the tree:

```swift
// Swift gets no Kotlin default arguments and kotlinx's
// MainScope() factory is not re-exported through the header,
// so every parameter is passed explicitly: the scope comes
// from the core's linkpointMainScope() helper, and the
// circuit factory / clock / timeouts mirror the core's own
// constructor defaults (ViewerSession.kt, Circuit.to).
let session = ViewerSession(
    http: http,
    scope: ShellScopeKt.linkpointMainScope(),
    circuitFactory: { scope, host, port in ... },
    clock: { KotlinLong(value: Int64(Date().timeIntervalSince1970 * 1_000)) },
    handshakeTimeoutMs: 30_000,
    silenceTimeoutMs: 60_000,
    watchdogIntervalMs: 5_000
)
```

- **One fresh scope per ViewerSession**: the call is inline in the ctor
  argument; no stored/shared/static scope exists. Every login builds a
  new scope; every logout drops it with the session.
- **Ctor position**: `scope` is the 2nd param (`http`, `scope`, …),
  matching base `ViewerSession.kt:97-105`.

## Provenance

The adoption did **not** land as its own commit. The Apple loop's
first-compile-fixes track introduced it (present at `87cdc9e2`, round 4,
and `349b18e4`, round 5), and mirror cycle 40's 3-way merge carried it
into `edae06f` / remote `b61d32ca` inside the E-7 sun-shadows squash.
That is why the cycle-41 close still listed the adoption as the cycle-42
target: it arrived inside another landing's history, never as a separate
landing commit. Verified by mirror cycle 42 (iOS leg, vectors 30/30) and
independently by Apple loop session 398 (vectors 53/53) — same finding.

## Lifecycle

| Moment | What happens |
|---|---|
| Login | Fresh scope from `linkpointMainScope()` per `ViewerSession` |
| Connected | Core launches all session work in it (`agentUpdateLoop`, `watchdog`, circuit collectors, caps job, director ticker, fetchers) |
| Connect failure | `self.session = nil` — scope dropped with the session (SessionBridge.swift:1111) |
| Logout | `session.logout { … self.session = nil … }` — scope dropped with the session (SessionBridge.swift:1269) |
| Background | **Nothing**: the session is not torn down on backgrounding; no `UIBackgroundModes` in Info.plist |

**O-MS-1 (OPEN — the scope is never explicitly cancelled).** Neither the
shell nor the core ever calls `scope.cancel()`. What keeps it from leaking
live work is the core's `teardown()` (ViewerSession.kt:5096-5115, reached
from `logout()` :5087): it cancels `jobs`, `directorTicker`,
`chatHistoryRefreshJobs`, `capsJob`, `circuitJobs` — every job the session
launched in the scope. After logout the scope is a childless `MainScope()`
job: inert, unreachable once the shell drops the session reference. This
matches Android: the trunk's `ViewerHost.scope` is
`CoroutineScope(SupervisorJob() + Dispatchers.Default)`, app-lifetime and
likewise never cancelled. Whether iOS should retain a scope handle and
cancel it on logout needs a core/shell decision — cancelling the passed-in
scope in core `teardown()` would be wrong for Android/Windows, whose
scopes outlive the session — so it is recorded open here, not wired.

**O-MS-2 (OPEN — background/suspend).** Single-window lifecycle, strict
background limits: today the scope is not cancelled when the app
backgrounds (recorded behaviour, not a gap claim). The first device run
decides whether a background-cancel is wanted. No new lifecycle behaviour
is invented here.

**Dispatcher note.** `MainScope()` is `SupervisorJob() + Dispatchers.Main`,
so iOS session coroutines run on the Main dispatcher (Kotlin/Native main
queue); Android runs its session on `Dispatchers.Default`. That is what
the helper returns — the shell does not choose it. Do not "fix" it.

## Interop pins — TODO(first-Xcode-build)

- **`ShellScopeKt` spelling: UNCONFIRMED.** It is the expected
  Kotlin/Native spelling for a top-level `fun linkpointMainScope()` in
  package `app.linkpoint.core` (file `ShellScope.kt` → `ShellScopeKt`),
  and it is what the loop's first-compile-fixes track landed — but no
  generated-header dump pins it: no `-Swift.h` file exists in the tree
  and no Appetize header-dump evidence mentions `ShellScope`. **The
  first Xcode build must confirm `ShellScopeKt.linkpointMainScope()`
  against the built framework's generated header.** Do not "correct" the
  spelling from first principles; the built header decides.
- Framework module name `linkpoint_base` (SessionBridge.swift:337 banner,
  :368-371 TODO) and the suspend → completion-handler pins are unchanged
  by this adoption.
