# Mirror cycle 669 — iOS leg (origin platform)

Origin: Apple `ffed02da..d03a3008` is s1387's own fix
(ungate group snooze cluster, gate UIKit key-capture sheet
background, SwiftFormat `playMasterMute` wrap; 3 files
+34/-42) — Apple-internal CI conformance, nothing genuine
to mirror to other shells. This leg took the queued
G-668-1 wiring instead.

## G-668-1 verdicts

`ffed02da`: Lint 49820631534 SUCCESS; Swift Lint & Format
49820631979 FAILURE (sole `playMasterMute` wrap, fixed by
`d03a3008`); Appetize 49820631784 in progress at leg time —
simulator job 153516881620 FAILURE at localization lint
(c668 hardcoded "UI sounds" / "UI interaction sounds"
titles), visionOS known non-blocking, iphoneos + macOS
jobs still running, publish skipped.
`d03a3008`: Lint 49826059941 + Swift Lint & Format
49826060237 SUCCESS; Appetize 49826059938 pending at leg
time (macOS past snooze/capture layer + simulator past
localization layer are the owed proofs, G-669-1).

## Wiring landed (iOS parameters)

- Localization: the two c668 switch titles move to
  `L10n.Shell.Sound.uiSounds` / `.uiInteractionSounds`
  with en/fr/ja catalogue entries, clearing the simulator
  localization-lint failure.
- Notification bell emits gated `.buttonTap`; drawer
  close emits exactly one `.drawerClose` and zero
  `.buttonTap` (cycle 667 invariant, drawer-owned);
  drawer settings gear emits `.buttonTap`; do-not-disturb
  switch emits the toggle cue for its next state;
  notification filter emits `.selectionTick` only when
  the tab actually changes.
- Zen toggle (world viewport host, app-target only so
  `LinkpointCore` stays player-free) emits toggle-on
  entering zen, toggle-off leaving it.
- All call sites read `voiceStore.soundAudioSettings`
  from the root-injected environment; master mute never
  gates interaction cues (667/668 semantics unchanged).

Honest line: QuickPrefs / Phototools / Places drawer
close buttons and post-disconnect tab cues remain queued.
UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize
verdict owed on the landed commit (G-669-1).
