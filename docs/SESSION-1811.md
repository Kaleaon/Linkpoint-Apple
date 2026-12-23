# Session 1811 (iOS) - keepalive reconnect-backoff schedule

Android d32692ca (queued s1810) extends
BackgroundKeepaliveScheduler: deadline-matched wakeups
while AutoReconnectState.Scheduled, reschedule on
mode/delay change, immediate cancel on foreground /
offline / logout / non-scheduled phases, and immediate
AgentPause when a backgrounded auto-reconnect (or a
preserved reconnect snapshot) connects. Android delta
since 51ddcbb7 is one icons-migration commit
(f0a568e3, allowlist 215->211; no iOS contract).

iOS translation, honestly bounded: iOS has no
AlarmManager one-shot wakeup and claims no
UIBackgroundModes, so this lands the pure decision
layer in BackgroundGraceReconnectPolicy for the finite
background-task grace window / any future BGTask seam
to consume. It does not claim the OS wakes a suspended
app at the deadline, and no live timer is wired this
session (disclosed catch-up).

- resolveScheduleTarget: stopped/offline/foreground/
  loggingOut -> nil; scheduled backoff (delay clamped
  >= 0) wins over keepalive even disconnected+unpaused;
  connected/reconnecting + agent-paused -> keepalive at
  Android's 25,000 ms BACKGROUND_IDLE interval.
- keepaliveSyncAction: arm / reschedule (mode change
  reschedules even at equal delay) / keep / cancel /
  none; active heartbeat blocks arm+reschedule, not
  cancel -- Android sync() verbatim.
- immediateBackgroundPause: backgrounded +
  (auto-reconnect or snapshot) pauses at once;
  foreground never; ordinary backgrounded first
  connect keeps its grace-timer path.

Tests: 3 XCTest. swift_balance + replica.
UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: wire target into grace-window expiry /
reconnect loop, preview-sheet resolver, hover
signed-metres, wizard rootView, scene adapter/hooks,
on-device.
Mirror out: macOS schedule policy at its gate (no
44pt/safe-area params; NSBackgroundActivityScheduler
is the mac seam, not this grace window).
