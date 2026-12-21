# Mirror cycle 864 (iOS) - startup disconnect voice-clear guard

Android 5f39b633..724393a2 = 32666c2e (startup
DISCONNECTED voice race + reconnect flush test race)
+ PR #2467 merge. iOS has no voiceContinuity store and
no startup DISCONNECTED collector clearing one
(verified absent at Apple d4b0693d), but the same bug
class existed in SessionCleanupGenerationPolicy: cold
start (generation 0, phase .disconnected) satisfied
shouldRunDisconnectCleanup, so disconnect cleanup
driven off it would clear on a state replay that was
never a session.

hasSeenNonDisconnectedPhase (init from phase, set by
beginConnect/markConnected) + DisconnectVoiceClearPlan
+ disconnectVoiceClearPlan(capturedGeneration:
willAutoReconnect:) mirror 32666c2e exactly: cold-start
replay clears nothing; a real disconnect clears the
silenced call, ringtone, and notification; voice +
parcel-audio continuity clear only when not
auto-reconnecting; stale generation clears nothing.
iOS parameters: scene-lifecycle state replay, CallKit /
notification dismissal only on a real disconnect.
4 XCTest pin cold start, real disconnect,
auto-reconnect, and stale generation.

Staged while session 1697 held the Apple lock, landed
after it completed (6dd26cc4) and head re-verified.
Host wiring of the plan into the disconnect path is
owed/disclosed (policy-level chunk, as c810 was).
UNVERIFIED-ON-APPLE (no Xcode here).
