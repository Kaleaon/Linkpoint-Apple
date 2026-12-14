# Mirror cycle 553 (iOS) — head-tracked spatial audio

Target: Android PR #568 (merge `44ab1157ccdcfde518fc181e091afabf418ef0a9`,
head `b5963b71`, base `eb0323c8`, 14 files +1965/-61, read exactly via
gh.py GH_LIMIT=1000000): Android 13+ Spatializer + 5.1 AudioTrack
mixer, ChannelSpatialState listener-local projection, SoundScene
spatial dispatch outside the lock, `head_tracked_spatial_audio` pref
(default on), SoundScreen toggle + live status summary, stereo
fallback when unavailable/disabled/at capacity.

## Landed (iOS translation, not a copy)

- `Linkpoint/HeadTrackedSpatialAudioPolicy.swift` (new, pure Swift):
  ChannelSpatialState + listener-basis projection (verbatim math),
  5.1 VBAP gains for multichannel routes (HDMI/AirPlay), status/route/
  summary precedence re-parameterised for iOS (CMHeadphoneMotionManager
  availability + motion authorization + headphone route as probe
  inputs; AVAudioEnvironmentNode HRTFHQ is the render target), 8-voice
  admission with overflow to stereo, tick op order (play/volume ->
  spatial -> pose, outside lock), foreground/interruption lifecycle
  gate, pref key/default + toggle identifier.
- `LinkpointTests/HeadTrackedSpatialAudioPolicyTests.swift` (8 tests),
  pbxproj C553 entries.

Prior credit: VoiceParityPolicy.spatialFrame (voice spatial frame),
AvAudioSessionCoordinator (route-change observer + session category),
SoundAudioSettings (settings namespace/earsAtCamera) — not duplicated.
macOS shell code/settings not consulted or copied.

## Defects not copied

- Non-finite propagation: Android channelSpatialState/coerceIn pass
  NaN attenuation and NaN positions through; iOS sanitizes to
  zero/silence and clamps distance at 0.
- Unverifiable system claim: Android summary asserts "Spatial Audio
  is off in Android system settings"; iOS exposes no such query, so
  the summary reports motion-authorization/waiting states only.
- Hardcoded English summaries: label keys with en defaults instead.
- Voice-capacity ordering left to HashMap iteration on Android;
  admission here is deterministic (loudest, channel tie-break).

## Catch-up

- G-553-1: wire policy into iOS sound backend (AVAudioEnvironmentNode
  HRTFHQ + CMHeadphoneMotionManager probe + SoundSettingsView toggle
  bound to the pref key); no iOS in-world sound backend yet.
- G-553-2: Xcode/Appetize run — UNVERIFIED-ON-APPLE (no Xcode in the
  mirror sandbox; swift_balance + Python replica only).
