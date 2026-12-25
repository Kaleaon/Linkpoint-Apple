# Mirror cycle 1065 (iOS) — live mixer slider touch wrapper

Android wave43 `a9360ba4` (`SoundScreen.kt`,
`LiveSpatialMixerSection`): the `live_mixer_slider_<sourceKey>`
test tag moved from the themed slider onto a wrapper `Box`
(`heightIn(min = 48.dp)`, centre alignment); the slider keeps
`fillMaxWidth`, its own 48 dp minimum height, and the
content/state descriptions. s1955 took the wave43 toast-border
arm and queued this one.

iOS audit at `fc4ba507`: no live-mixer slider seam
(code search `live_mixer` = 0). Landed
`LiveMixerSliderTouchPolicy` in `SoundAudioSettings.swift`:
wrapper carries the identifier + 48 pt minimum height, slider
centred inside with its own 48 pt minimum, label/value
semantics on the inner slider only. Blank source key yields a
nil identifier (Android's bare `live_mixer_slider_` tag
flagged, not copied); keys are trimmed.

Owed: host call site applying the plan in the spatial mixer
row, gain-percent readout wiring, on-device proof.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
