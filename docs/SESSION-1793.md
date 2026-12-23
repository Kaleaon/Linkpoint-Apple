# Session 1793 (iOS)

Android delta since 871a483d: a3e6c500 only
(outfits appearance-editor extraction, no iOS
contract). CI 26da8af2 Lint + Swift Lint
completed/failure, Appetize queued; 1f954737
all completed/failure (standing class).

Landed the overhead chat-bubble projector +
engine/renderer feed, completing the c937
settings / s1792 @recvchat / c938 buffer chain
up to the host record call:

- WorldBillboardLabelProjector gains Android
  ProjectedWorldLabels bubble semantics:
  buildActiveChatBubble (newest two unexpired
  lines, expectObject split), chatBubbleAlpha
  (hold + min(2s, duration/3) linear fade),
  whisper 10 m / normal 20 m / shout 100 m
  range culling capped by label max distance,
  avatar anchor head + 0.22, object anchor
  half-height (0.1...4) + 0.45, alpha = fade
  x saved chatBubbleOpacity, kind .chatBubble,
  backdrop on. Object bubbles need
  showObjectChatBubbles and skip self/HUD/water.
- hasEligibleLabels takes the utterance
  snapshot so an active bubble alone keeps the
  overlay awake.
- WorldRenderEngine protocol gains
  recordOverheadChat / overheadChatSnapshot
  with no-op/empty defaults; the base engine
  owns the c938 OverheadChatBuffer and
  snapshots under effectiveNameTagSettings
  (gate-off retains). MetalHudOverlayRenderer
  passes the snapshot + epoch nowMs into
  collectAndProject.

Owed: host record feed from the local-chat
receive path (speaker/owner/object/chatType
mapping), mute purge wiring, wizard
coordinator closures, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode).
