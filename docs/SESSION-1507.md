# Session 1507 (iOS): snapshot-shutter event cue

CI on s1506's 76b9964a: Lint 50284216821 SUCCESS,
Swift Lint & Format 50284216862 / Appetize
50284216857 FAILURE; c743's 095ef509 the same
pattern (Lint 50283438254 SUCCESS, Swift
50283438252 / Appetize 50283438502 FAILURE) --
the pre-existing layers.

## Chunk

`snapshotShutter` was one of the remaining
unwired `UiSoundEffect` cues. Audit of the
capture paths:

- Every viewport capture funnels through
  `WorldViewportHostView` `.presentSnapshotPreview`
  (tools menu, shell command and the docked
  panel's `requestCaptureViewportSnapshot`
  handler all land there), plus its preview-sheet
  retake closure.
- `DockedPhotoToolsPanelHost` captures the active
  window itself only when no viewport handler is
  registered (or photo tools are unavailable),
  plus its own retake closure. The two routes are
  mutually exclusive, so wiring both cannot
  double-cue one capture.

Wiring:

- `UiSoundEventCuePolicy.effectForSnapshotCapture`:
  cues only when a frame actually came back; a
  failed capture opens the preview empty and
  stays silent. Save/upload do not re-cue;
  retake is a fresh capture and cues at its own
  site through the same decision.
- All five capture sites wired (viewport initial
  + retake, docked fallback x2 + retake); the
  docked host gains the root-injected
  `VoiceStore` environment read the other hosts
  already use for `soundAudioSettings`. Settings
  gate/cooldown stay in
  `UiInteractionCuePlayer.playEffect`.
- 1 XCTest (captured cues, failed silent).

Remaining unwired cues: inventoryUnpacked,
alert, keywordAlert.

## Verification

swift_balance ([], 0) on all four edited Swift
files (vectors.py import), Python replica of the
policy decision PASS, shutter site counts
asserted per file, no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode here; the XCTest
runs only on Apple CI/device.
