# Mirror cycle 537 — iOS leg

Target: Android PR #381 bundled `VoiceController.detachActiveSession`
slice (+27/-7 in `core/.../voice/VoiceController.kt`; PR head
`d7ea1814`, base `5486102b`, merge `3bb6ed93`), split out unmirrored
in cycle 532 (which mirrored the RemoteInput direct-reply half).
Spec derived independently from the PR #381 file diff via gh.py
(GH_LIMIT=1000000).

## Semantics mirrored

- `leaveInternal` split: synchronous detach returns the detached
  session; callers own `leave()`. `onDisconnected` detaches on the
  caller's thread immediately — only the detached session's
  `leave()` runs async (previously the whole teardown was launched
  async, leaving the dead session attached until it ran).
- Detach order: clear spatial/rejoin intent iff asked; cancel
  ICE-retry unless it is the caller (self-cancel guard), slot
  nulled either way; capture + null session/spec/channel URI;
  spatial flag off; label cleared iff clearing intent; mic
  capture/PTT/listen-only/moderator-muted off; muted recomputed
  `pttEnabled ? true : openMicMuted`; known participants cleared;
  mirror jobs cancelled + cleared; idle + empty participants
  immediately, before `leave()` completes. No session = no leave.
- `leaveInternal`: detach with caller job id, await `leave()`,
  post-leave idle/empty/label re-assert only if still detached —
  a session joined during the await is never clobbered.
- Preserve-intent disconnect keeps rejoin intent + label for
  auto-reconnect; clear-intent drops both.

## iOS translation

`Linkpoint/VoiceDetachPolicy.swift` (`VoiceDetachGate`, effects
returned for the caller to run outside the lock: fire-and-forget
on disconnect, awaited on explicit leave/logout/CallKit end) +
12 XCTest in `LinkpointTests/VoiceDetachPolicyTests.swift`,
pbxproj ids C537. Distinct from cycle 527
`VoiceControllerMirrorPolicy` (b71188f2, emission commit gate) —
this is the detach/leave-ownership half; the shared
(sessionId, generation) identity composes the two. Touch
single-window parameters: scenePhase/AVAudioSession interruption
cut PTT (cycle 527), they do not detach; safe areas do not
affect voice detach.

## Defects not copied

No origin tests; no-session detach leaving stale state/participants
(always normalised here); unconditional stale-disconnect detach
killing a reconnected session (`detach(expected:)` refusal);
mirror-job cancel hitting the caller task (excluded + reported);
`CancellationException` swallowed with all leave failures
(`.cancelled` distinguished, must propagate); post-leave reset
skipped when `leave()` throws (applied on failure too).

## Verification / gaps

swift_balance ([], 0) on both Swift files via vectors.py module
import; python replica of the gate rules PASS. Policy only,
UNVERIFIED-ON-APPLE (no Xcode on this VM). G-537-1 live wiring
into VoiceSessionCoordinator/SessionBridge (detach-before-async-
leave on disconnect, awaited leave + finishLeave, effect
execution). G-537-2 closed: Appetize run 49131241666 on 48236218 completed/SUCCESS
(SwiftPM + LinkpointTests simulator steps green) — cycle-537 iOS slice
compile+simulator-test verified.
Landed: 48236218840e98c4d4efd4b704fa8e11381a850b (parent 01979059,
tree b4852da5); record-fill docs-only.
