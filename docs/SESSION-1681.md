# Session 1681 (iOS): mic sheet binds failure/empty/retake policy

Stitch PR #501 landed `MicSoundRecorderSheetView` +
`MicPcmCaptureBuffer` (30 s cap, AVAudioEngine tap,
preview, Use Recording) after s1680, but the sheet
bypassed the cycle-847/849/1680 policy layer: capture
and playback failures showed raw
`error.localizedDescription`, a sub-0.5 s tap produced
a reviewable clip, and there was no Retake.

This session wires the sheet to that layer, strings
from `MicRecorderLabels.localized(in:)` (the s1680
`upload_mic_*` catalog): capture failure ->
`MicRecorderFailurePolicy.captureDisplayMessage`
(generic unavailable for raw AVAudio errors), playback
failure -> `playbackDisplayMessage`, stop below
`MicRecorderShellPolicy.minimumCaptureSeconds` (0.5 s)
-> localized empty-capture message and no review clip,
Retake button clears the clip, and a countdown readout
(`labels.countdownText`) shows while recording.
Baseline ratchet: capture/playback symbols removed,
ceiling 1901 -> 1899; encode stays baselined (WAV
encode here is infallible, no encode seam). Discard
confirmation on dismiss remains queued (sheet chrome
owns dismissal). Android delta since `382c0ad3` is an
86-commit PR sweep (Chat Intelligence i18n `aeaafdbe`,
Zen/HUD visibility `2679861b`, bounded tombstones
`7792cb5c`, BoM face counts `368ae107` queued).
UNVERIFIED-ON-APPLE.
