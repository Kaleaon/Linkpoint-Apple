# Session 1936 - Cold-start cue replay (iOS)

CI 47b2c6d7 + a4434ec9 all completed/failure
(standing). Android 7f0ea40d..1bd3792f ahead 1:
SkinSlider `lp` declaration compile fix, no iOS
contract. Taken owed audio c1b33db6.

Android c1b33db6 makes the audio policy cache
observer-owned (backgrounding no longer
invalidates it; stopObserving clears it) and adds
bounded cold-start cue replay: a cue refused only
because the policy cache is cold is deferred in a
single slot when foreground, audible, no voice,
nothing higher than media in focus
(canDeferWhilePolicyCold), then replayed once the
cache warms inside 350 ms unless voice/ringtone
focus activated meanwhile (monotonic revision).
Newer cues replace; immediate play cancels;
non-bypass stop keeps only bypass-DND effects.

iOS audit @47b2c6d7: no policy-cache / cold-start
seam (search 0). Landed in UiInteractionCuePolicy.swift:
UiAudioColdStartCuePolicy (350 ms window, 0.001
min volume, exact canDefer gate, observer-owned
invalidation decision) + ColdStartCueSlot<Payload>
(schedule/replace, resolve replay-once / focus
cancel / expiry / still-waiting, cancel token
parity, cancelUnlessBypass), XCTest x3.

Owed, not invented: iOS has no system-audio
policy-cache observer, focus-revision source, or
deferred-cue host timer -- wiring those into
UiInteractionCuePlayer / UiSoundPlayer is the
host chunk. Top-bar bevels fc961073 still owed.
UNVERIFIED-ON-APPLE. Mirror catch-up: mac
cold-start-cue seam owed at gate, staged-only.
