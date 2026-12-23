# Mirror cycle 958 (iOS): stale backoff wake + cancel phase reset

Apple delta 9a650c2e..2a065d0e is s1818's bridge init-order fix (iOS origin, already landed, not duplicated); CI on 2a065d0e Lint/Swift Lint completed/failure standing class, Appetize queued. Android 75197d69..3ac969bb (ahead 54, Stitch train) and 3ac969bb..0a3f3aa2 (collectAsState migration) carry no bounded iOS contract.

Owed backoff wake, in iOS parameters: a `.backoff` target still never logs in from the background (attempt gates defer until `.active`) and a running auto-relogin loop still owns its own sleep, so the tick leaves its target untouched rather than double-firing. What was missing was the stale case: `cancelAutoRelogin` never reset a `.scheduled`/`.attempting` phase, so cancelling/disabling mid-schedule left a backoff target nothing would meet, blocking keepalive (backoff wins in `resolveScheduleTarget`) for the whole grace window. Now cancel clears the phase and re-syncs immediately (`.exhausted` kept), and the tick driver also expires a stale backoff at its deadline when no loop is running, clearing the phase so keepalive can arm. One XCTest covers wake expiry and cancel clearing. UNVERIFIED-ON-APPLE (no Xcode here).

Catch-up: wizard rez-session supplier, scene adapter/hooks, on-device. Mirror out: mac backoff wake at gate.
