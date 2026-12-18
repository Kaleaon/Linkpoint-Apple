# Session 1509 (iOS): alert event cue

CI on s1508's 24bfdda7: Lint 50290674269 SUCCESS,
Swift Lint & Format 50290674290 / Appetize
50290674253 FAILURE -- the pre-existing layers.

## Chunk

`alert` was one of the two remaining unwired
`UiSoundEffect` cues. Audit: alert feedback
already existed end to end --
`NotificationPresentationCoordinator` triggers it
for alert toasts, modal alerts and automatic
LoadURL popups (all DND-gated, restored history
never replays), `SessionLifecycleStore` forwards
it, and `SessionBridge.playAlertFeedback` played
native system sound 1007 (master-mute gated) plus
a warning haptic. Replace-vs-layer decision:
**replace**. Layering the synthesized `.alert`
cue over the system sound would double-sound
every alert; replacing makes iOS match the
Android cue and puts the alert under the same
UI-sounds toggle, gain and cooldown as every
other event cue.

- `UiSoundEventCuePolicy.effectForAlertFeedback`:
  `.alert` unless master-muted. The mute check
  must live here: the player gate's
  `effectiveUiOn` deliberately ignores master
  mute (mute toggle stays audible, Android
  parity), so a naive `playEffect(.alert)` would
  have sounded alerts under master mute -- a
  regression against the system-sound path.
- `playAlertFeedback` plays the policy effect
  through `UiInteractionCuePlayer.playEffect`;
  a gated-off cue (UI sounds off / zero gain /
  cooldown) stays silent with no system-sound
  fallback. The haptic half is unchanged.
- 1 XCTest (unmuted cues, master-muted silent).

`keywordAlert` audit: iOS has no keyword-alert
feature at all -- no matcher, settings, badge or
highlight surface (tree + code search: zero
keyword files; Android has KeywordAlertMatcher,
badge, style resolver, prefs and router wiring).
Wiring its cue needs that feature ported first;
it is the last unwired cue and a mirror chunk,
not a call-site chunk.

## Verification

swift_balance ([], 0) on all three edited Swift
files (vectors.py import), Python replica of the
policy decision PASS 2/2, system-sound call
asserted gone, no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode here; the XCTest
runs only on Apple CI/device.
