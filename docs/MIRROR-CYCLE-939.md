# Mirror cycle 939 (iOS)

Bubble host record feed + mute purge, completing
the c937 settings / s1792 @recvchat / c938 buffer /
s1793 projector chain:

- SocialChatStore emits each newly seen live
  local-chat row once via onLiveLocalChatEntry
  (mute-filtered, non-history, non-system, speaker
  id required; id watermark survives full-list
  republication and resets on a restarted stream),
  and fires onMuteFiltersReapplied after mute
  filter reapplications and grid mute reconciles.
- WorldViewportHostView wires both callbacks on
  appear (cleared on disappear): rows map to
  OverheadChatUtterance (object IM anchors as
  object, local as avatar) recorded on the current
  engine; purge drops bubbles from muted
  speakers/owners (resident store + server
  resident/object mute entries).
- WorldRenderEngine gains purgeMutedOverheadChat
  (no-op default; base engine forwards to the c938
  buffer and notes the HUD overlay changed).
- SessionBridge now passes the wire chatType into
  LocalChatEntry; omitting it defaulted every row
  to say, flattening whisper/shout bubble ranges.

Owed: ownerId / llSay-object source provenance is
not carried by LocalChatEntry (base emission), so
object-owner purge and object local-chat anchoring
wait on that; wizard coordinator closures, scene
adapter/hooks, on-device. UNVERIFIED-ON-APPLE
(no Xcode).
