# Session 1891 - gesture step-execution host

CI 410c6c72 pending x3; ba49619f Lint failure standing,
Appetize/Swift Lint queued. Android delta since
4a689822: none (head unchanged).

Chunk: the queued gesture step-execution host. Audit:
s1890 landed GestureStepExecutionPolicy but nothing
iterated steps - playGesture/playGestureAsset delegate
to unwired handlers, onStartAnimation/onStopAnimation
existed with no gesture consumer.

Landed GestureStepExecutionHost in GestureAssetCodec.swift
(Android executeGestureSteps + executeLocalGesturePreview
at 4a689822): live disconnected-entry return and
mid-gesture disconnect break, sentinel animation/sound
steps never reach sinks, started animations tracked in
start order (stop untracks, wait-for-animations waits on
the snapshot then untracks), wait capped 30 s live /
15 s local (GestureEngine.MAX_WAIT_SECONDS), cancellation
stops still-started animations when connected and
rethrows; local preview skips animation steps, trims
chat (empty dropped), always fires stop-preview. Chat
text reaches the sink raw live - channel parsing and
RLVA gating stay with the caller's chat path.

CommerceInventoryStore.executeGestureSteps wires the
host: animation steps to the existing start/stop
handlers, new onGestureSoundTrigger/onGestureChat and
local-preview handler vars (nil drops the step, no
invented send path), isConnected from hasActiveSession.
3 XCTest (live sentinel/track/wait-cap, disconnected +
cancellation stop, local preview). Session sink wiring
(AgentAnimation/SoundTrigger/ChatFromViewer senders,
preview UI) remains owed. UNVERIFIED-ON-APPLE.
