# Mirror cycle 1086 (iOS) — stop active UI sounds on disable/mute-to-inaudible

Android ea3dc496..f2647c26 (ahead 9, PR #5434 merge train):
genuine 5e3ef552 `LocalUiSounds.onSettingsChanged` — when a
settings change makes UI audio disabled
(`!effectiveUiOn`) or inaudible
(`effectiveUiVolume <= MIN_AUDIBLE_VOLUME` 0.001f, boundary
included), active SoundPool streams + custom tones stop and
audio focus is abandoned immediately; wired from the
settings-apply and backup-restore hosts. 1c10f550 is a pure
file-size extraction, 28886014 CI verification metadata.

iOS audit @0c9a40b1: `stopEffects()` existed (c742,
background/disconnect) but nothing called it on a settings
change, so disabling UI sounds or zeroing UI volume left a
sounding cue playing to its end.

Landed, iOS parameters only:
- `UiSoundSettingsChangePolicy` (UiInteractionCuePolicy.swift,
  core): `minAudibleVolume` 0.001 and
  `shouldStopEffects(settings:)` =
  `!effectiveUiOn || effectiveUiGain <= minAudibleVolume`.
  Master mute is not a trigger (c667: the mute cue stays
  audible); interaction-only toggle off does not stop event
  cues; non-finite volume clamps to the 0.7 default and
  never silences a cue; re-enabling restarts nothing.
- `UiInteractionCuePlayer.onSettingsChanged(settings:)`
  (app target): policy-gated `stopEffects()` — pooled event
  cues plus any sounding interaction tone, cooldown state
  preserved (c742), so re-enable cannot replay a burst.
  No audio-focus lease exists on iOS to abandon; the
  AVAudioEngine graph is stopped, not torn down.
- Host: `LinkpointApp` `.onChange(of:
  bridge.voiceStore.soundAudioSettings)` (iOS only) — one
  seam covering every VoiceStore setter
  (`setUiSoundsOn`/`setUiVolume`/…) and any wholesale
  settings restore, mirroring Android's two call sites.
  VoiceStore itself is core and cannot reference the
  app-only player, hence the app-level host.

Queued, not taken: HUD-overlay-alpha 3ccb4b4e, Zen-floaters
ba2bfc4f, tablet-inspector 102a5a7f, sheet-height e0f244df,
water-fog 9aa1b237, segmented/chip tab-border hosts,
remaining `max(borderWidth, 1)` interactive hosts (c1085),
SeeAVs, badge grouping, background-notification host,
on-device.

UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).
