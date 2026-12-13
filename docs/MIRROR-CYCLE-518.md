# Mirror cycle 518 — iOS — c517 landing + Android PR #393 presence widget/controls

G-517-0 closed first: the staged cycle-517 EventQueue
backoff/watchdog policy + 9 XCTest + this cycle's predecessor
doc landed on fresh remote head (see commit message / STATE),
test import made conditional (LinkpointCore under SwiftPM,
Linkpoint under Xcode).

PR #393: merge bf74eede (head f4815721, base 671b9b4e,
19 files +4908/-3290, mostly Gradle verification metadata):
Jetpack Glance presence widget + Quick Settings voice/away
tiles over a compact SessionPresenceSnapshot with a 750 ms
push throttler (dedupe; immediate bypass for connection,
region, voice, presence-status and unread-arrival changes;
friend-count churn coalesced trailing), push-only updates
(updatePeriodMillis=0), widget model (region or Offline/—,
Online/Away/Busy badge, friends summary, unread badge
1..99+), World/Chat/People quick-launch deep links, tile
states (Voice: Offline/Voice off/Mic live/Muted; Away:
Offline/Online/Away/Busy, tap toggles Online<->Away, Busy
-> Online).

iOS slice: `PresenceWidgetPolicy` pure decision surface +
8 XCTest vectors — WidgetKit widget + iOS 18 Control Center
controls translation, App Group persistence keys,
linkpoint://widget/<destination> deep links, push-only
reload rule. Credited: MorePresenceStatus/presence chip
in-app surface. Defects not copied: persisted connected
snapshot resurrecting after process death (publishedAtMs +
15 min staleness presents Offline), wall-clock throttler
(monotonic ms, regressed clock defers). Policy-only;
widget extension/App Group/session publish wiring is
catch-up G-518-1. UNVERIFIED-ON-APPLE (no Xcode).
