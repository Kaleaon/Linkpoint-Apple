# Session 1890 - sentinel gesture steps skipped at execution

CI 074713c0 Lint failure standing / Swift Lint +
Appetize pending; cec69215 Lint failure / Appetize
cancelled / Swift Lint queued. Android 083e77fe..
a830c4a5 ahead 1, genuine: fix(gesture) skip sentinel
animation/sound steps at execution. Gesture
fetch/activate already failed closed via
isSentinelGestureId (null/blank/invisible/BoM), but
executeGestureSteps live AgentAnimation/SoundTrigger
and the local preview sound callback excluded only
the null UUID.

iOS audit at 074713c0: no step-execution host exists
yet - CommerceInventoryStore.playGesture delegates to
onPlayGesture/onPlayGestureAsset handlers with the
s1872 sentinel fetch refusal in front, and nothing
iterates GestureStep kinds to send. So this lands the
pure execution-plan seam that host must consume, in
GestureAssetCodec.swift:

- GestureStepExecutionPolicy.isSentinelStepAssetId:
  Android's gesture set exactly (null/blank/invisible/
  BoM via AvatarTextureSlots). Transparent deliberately
  not refused, unlike mayFetch - pinned by test.
- mayExecute / executableSteps: sentinel animation and
  sound steps dropped, real ones and every chat/wait
  kept, order preserved.
- localPreviewSoundAssetIds: Android localOnly
  onLocalSound site, sentinel-filtered, step order.
- 1 XCTest with Android's five sentinel vectors
  (null/blank/invisible/bomHead/bomAux3) as anim+sound
  pairs plus real wave/chime, chat, wait.

Owed: the step-execution host itself (AgentAnimation/
SoundTrigger/chat/wait timing + local preview wiring
through this policy), async resolver background-task
host, bake-policy host wiring, TLS identity, companion
alt, editor-sheet wiring, macro engine, hop
deep-link/QR, deselect base-first, scene hooks,
on-device. UNVERIFIED-ON-APPLE (Linux, no Xcode).
