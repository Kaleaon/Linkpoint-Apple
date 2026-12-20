# Mirror cycle 810 (iOS) — STAGED ONLY, s1630 lock

Apple 7a5c1e03..f93ff111 (origin, s1629): guardrail deletions
(english default, slashTeleportNotStarted) + parcel-media ATS
re-check — iOS-internal, nothing to mirror in. Android
6d03a6f5..8c29a9f7 not re-audited this leg (Android leg owns
extraction); taken instead the queued c809 primary contract,
Android 6d03a6f5 AO reconnect race, still open for iOS.

iOS audit (local tree, stale vs f93ff111 — anchors to re-verify
at land time): SessionBridge has epoch guards for teleport/voice
but no session-generation guard on disconnect/grid-switch
account-state cleanup; AppLifecycleCoordinator suspension can
deliver disconnect late after foreground reconnect — exactly
the race, in iOS lifecycle parameters.

Staged SessionCleanupGenerationPolicy (pure Foundation value
type): beginConnect bumps generation; disconnect cleanup runs
only current-generation + still-disconnected at clear time;
grid-switch account clear only current-generation + not
connected; intentional scope-changing switch beginConnects
first. Stronger than Android's bare state recheck per c809
defect note. +6 XCTest (conditional LinkpointCore import,
s1623 pattern). swift_balance ([],0)x2 vectors.py import,
replica 10/10, no trailing ws.

Wiring owed at land: SessionBridge owns one policy, capture
token at disconnect/switch handler entry, gate every
account-state clear (AO profile first) on it, pbxproj entries,
guardrails unwired must not grow (wire same commit). Land c808
buy-land stage (revalidated: fragment 11 keys x11 locales)
and this stage next free cycle, order either.

Not landed: s1630 START 01:52 CST in flight, heads.py claimed
— zero push, heads.py untouched. UNVERIFIED-ON-APPLE.
Disk 50 GB below floor, no downloads.
Catch-up: clipboard-root iOS, plurals, media-search (only if
system surface), c808 land, on-device.
