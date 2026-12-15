# Mirror cycle 601 — iOS leg

Target (primary source, gh.py): Android range
eddd26e6..bb0fb41b is exactly one commit,
bb0fb41bab144d121a49981a892f5f262bb29df3 "fix(core-test): set
Busy after connect in OfflineImTest" (parent
eddd26e63f157a4f02712bd42535b6a83c792b6e, 1 test file +11/-2).
It pins production behaviour: connect() resets presence to
ONLINE (resetPresenceState), so Busy configured before connect
never takes effect and no busy auto-reply is sent; Busy must be
re-applied after connect with the offline fetch gated until it
is applied. Historical offline IMs/lures routed while Busy must
not trigger BUSY_AUTO_RESPONSE / DENY_LURE; a live IM while
Busy still auto-replies "Currently busy". Fallback PR #776 not
needed. Direct tag lookups: v2.0.0.575 published
2026-12-14T20:14:33Z; v2.0.0.583/.584 not found — bb0fb41b
unshipped at cycle start.

Genuine iOS gap: PresenceViews/PresenceTests (status config,
messages, throttle, busy-auto-decline) and PresenceWidgetPolicy
(cycle 518) are credited, but no connect-reset ordering,
post-connect reapply, or historical-vs-live suppression existed
(no resetPresence surface at a13c99dc).

Landed: `OfflinePresenceOrderingPolicy` + 12 XCTest +
pbxproj C601 ids + reachability allowlist entry. iOS
parameters: pending reapply surfaced as a single-window
in-app banner (44pt floor), scenePhase never resets presence
(only connect/reconnect), disconnect clears effective presence
while retaining the saved preference. Defaults match credited
PresenceConfig (blank message falls back to default).

Defects not copied: Android silently drops pre-connect Busy —
here retained as pending for explicit reapply, never
auto-applied (that would defeat the reset contract).
Suppression keys off historical origin, not fetch timing;
unknown origin fails closed (deliver only).

Catch-up: G-601-1 live wiring (session connect/reapply +
offline-fetch gating + auto-action dispatch in the shell);
G-601-2 Xcode/Appetize verdict — UNVERIFIED-ON-APPLE, no
Xcode in this sandbox.
