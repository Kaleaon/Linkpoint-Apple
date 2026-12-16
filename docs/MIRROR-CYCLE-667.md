# Mirror cycle 667 — iOS leg

Origin: Android `57b49fe2..228613a3` (3 commits, PR #1083,
core `f7185b45` "Fix drawer close, mute, and control UI audio
cues", 9 files). Genuine shell surface, not CI-only.

## What Android changed

- Drawer close: Phototools / Places / QuickPrefs pass
  `playCloseSound = false` so closing emits exactly one
  `DRAWER_CLOSE` and zero `BUTTON_TAP` (the container already
  plays the close cue; the close button added a tap on top).
- Master mute is an inverted toggle cue (`invertAudioCue` /
  `performToggle(!nextMuted)`): muting emits the falling
  `TOGGLE_OFF`, unmuting the rising `TOGGLE_ON`, in both
  QuickPrefs and SoundScreen.
- Missing cues added: notification bell + drawer settings
  `BUTTON_TAP`, do-not-disturb toggle, notification filter
  `SELECTION_TICK` only when the filter actually changes,
  post-disconnect `TAB_SWITCH` only when changing tab, zen
  toggle on/off.
- QuickPrefs gains the UI interaction-cues switch
  (`uiInteractionSoundsOn`, default on), enabled only while
  `effectiveUiOn`. `AudioSettings` at `228613a3`:
  `effectiveUiOn = uiSoundsOn` (master mute deliberately does
  not silence UI cues) and
  `effectiveUiInteractionOn = effectiveUiOn &&
  uiInteractionSoundsOn`.

## iOS translation (own parameters)

iOS had no UI-sound toggles and no cue vocabulary at
`b41367ab`. This leg lands the decision layer in iOS
parameters (touch, single-window, safe areas unchanged; no
macOS code, nothing copied from the mac shell):

- `SoundAudioSettings` gains `uiSoundsOn` /
  `uiInteractionSoundsOn` (default on, persisted, clamped
  round-trip) plus `effectiveUiOn` /
  `effectiveUiInteractionOn` with Android's exact gate
  semantics. New init parameters are trailing and defaulted,
  so existing callers are untouched.
- New pure-Foundation `UiInteractionCuePolicy` +
  `UiInteractionCue` vocabulary: master gate, QuickPrefs row
  enablement, toggle/inverted-toggle, master-mute,
  selection-only-on-change, tab-only-on-change, and the
  drawer-close invariant (exactly one `.drawerClose`, zero
  `.buttonTap`, whichever layer owns playback).
- XCTest coverage for every rule above; pbxproj C667
  entries; reachability allowlist + policy baseline entries
  (zero app caller until wiring).

Honest line: policy + settings model only. The SwiftUI call
sites (notification bell, drawer close buttons, quick-prefs
rows, zen toggle) and an AVAudio cue player are the wiring
follow-up — not claimed here. UNVERIFIED-ON-APPLE (no Xcode
on this VM); Appetize/CI verdict owed on the landed commit.

## G-666-1 Appetize finals

`7847567a` Appetize run 49808392785 is final FAILURE:
iphoneos job 153459829870 SUCCESS, simulator 153459829886
FAILURE (sole check-policy-reachability, fixed by s1384
`b41367ab`), visionOS known non-blocking, and macOS job
153459829885 FAILURE — past the c666 macro/animesh/focus/
driver layer, now the predicted dispatcher remainder:
`SessionBridge` `applyFilterLog` / `applyScriptDialogs` /
`applyImChatEntries` missing on `SocialChatStore`, plus
`LinkpointApp` `AppContentDispatcherView` / `.chat`
unresolved on macOS. That layer is s1385's stated chunk;
this leg did not race it. `383032b1` Appetize 49810672325
queued and `b41367ab` runs pending at leg time.
