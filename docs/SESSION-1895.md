# Session 1895 - gesture session sink wiring

CI 9b5c34fe: Lint + Swift Lint failure (standing),
Appetize queued. 30801899: all three failure
(standing). Android delta since a471e4b1: none.

Queued chunk: the s1891 gesture step sinks
(`onGestureSoundTrigger` / `onGestureChat` /
local preview) were nil-dropped in SessionBridge;
only animation was wired. Android
`executeGestureSteps` chat site parses the step with
`LocalChatCommandParser` and gates on
`rlva.canSendChat(channel)` before `ChatFromViewer`;
its sound site sends `SoundTrigger` on the circuit.

Landed, iOS parameters only:

- `RlvaRestrictionStore.canSendChat(channel:)` /
  `canReceiveChat()` (Android RlvaEngine: `sendchat`
  restricts channel 0 only, explicit channels send).
- `GestureChatStepPolicy.resolveLiveChat` reusing the
  composer `LocalChatTriggerParser` (vectors match
  Android's parser: `/<int>`, `/shout`, `/whisper`,
  `/say`, plain/unknown intact on channel 0, bare
  prefixes nil; bare `/me` dropped per iOS composer
  rule, the one divergence) plus
  `localPreviewText` rendering.
- SessionBridge wires `onGestureChat` (policy + RLVA
  gate + core `sendChatLine`), `onGestureSoundTrigger`
  and `onGestureLocalSound` (gesture-channel local
  audio at the avatar position, the onPlayGesture
  audible path).

Honest gaps: the base exposes no public SoundTrigger
send, so the wire half of live gesture sound is owed
to a base API; local-preview chat has no system-line
UI seam yet and stays unwired. UNVERIFIED-ON-APPLE.
