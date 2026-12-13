# Mirror cycle 513 — iOS leg: Android PR #390 Picture-in-Picture

Origin (read exactly via PAT gh.py, GH_LIMIT=100000): Android
PR #390 merge 671b9b4e, head 27a88e77, base 2969e570, 21 files
+770/-71. Opt-in PiP (pref `picture_in_picture_enabled`, default
off), eligibility (connected/reconnecting + World tab + setting
+ device), 16:9, chrome-free viewport, AgentPause suppression
while PiP visible, 30 FPS / 0.50-0.65x render caps, worn-HUD
pause, settings toggle `settings_pip_mode_toggle`.

Landed (iOS parameters only): `PictureInPicturePolicy.swift` +
8 XCTest. Typed connection/tab enums; explicit
`hasSampleBufferSource` eligibility gate — AVKit PiP needs an
AVPlayerLayer or AVSampleBufferDisplayLayer feed, which the
Filament Metal viewport does not yet provide, so the shell must
pass false until that pipeline lands (labelled, not faked).
System-owned PiP controls (restore/close); no custom mute
action exists on iOS. ForegroundTracker suppresses AgentPause
while PiP is visible; entry halts movement exactly once;
eligibility loss while in PiP stops PiP.

Android defects recorded, not copied: stringly-typed tab
comparison; params rebuilt on every mute toggle even when
ineligible/not in PiP; movement re-halted on every lifecycle
sync in PiP; auto-enter disarm leaves an already-running PiP up
after disconnect/tab change; source-rect hint is the full
decor view including chrome.

Credited: cycle-426 BackgroundSessionPolicy, cycle-507
DisconnectOrderingPolicy. No prior iOS PiP surface.
Catch-up: AVSampleBufferDisplayLayer feed from the Metal
viewport, AVPictureInPictureController shell wiring, settings
toggle row in GraphicsSettingsView, Appetize/Xcode proof.
UNVERIFIED-ON-APPLE (no Xcode here).
