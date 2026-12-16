# Mirror cycle 671 — iOS leg (queued parity)

Origin: no new cross-platform origin this cycle; this leg
took the queued Places drawer / tab cue sites left by
cycles 669-670, on top of s1390's `965c5b24`.

## G-670-1 verdicts (recorded by s1390, verified here)

`4320ec23`: Lint 49835891065 SUCCESS; Swift Lint & Format
49835891042 FAILURE (sole SwiftFormat indent,
`QuickPrefsViews.swift:354`); Appetize 49835891148
cancelled/superseded. `d9804d86` Appetize jobs failed at
the SwiftPM unit-test step on `imChatEntries` scope;
s1390 landed `965c5b24` fixing both layers. At this leg's
start the `965c5b24` runs (Lint 49839017994, Swift Lint &
Format 49839018028, Appetize 49839018020) were still
queued/pending, so their verdicts are owed (G-671-1).

## Wiring landed (iOS parameters)

- Tab cue at the sole user tab-tap entry:
  `AppContentDispatcherView.selectTab` (app-target only,
  `#if !SWIFT_PACKAGE`) plays exactly one
  `UiInteractionCuePolicy.tabCue(wasSelected:)` — one
  `.tabSwitch` on an actual change, silent on re-tapping
  the active tab, zero `.buttonTap` (667 invariant; the
  design-pack shells play no tap cue on tab buttons).
- Programmatic tab changes do not cue: host
  `selectedTab = .people` / `.more` assignments in
  `SessionShellHost` bypass `selectTab` by construction.
- Settings come from the already-injected
  `voiceStore.soundAudioSettings`; master mute never
  gates interaction cues (667/668 semantics unchanged).

Honest line: no Places drawer exists on iOS yet (no
`PlacesView` in tree; `GridSearchView` is a sheet, not
the Android Places drawer, so no drawer-close cue was
invented for it) — its cue stays queued until the drawer
exists. UNVERIFIED-ON-APPLE (no Xcode on this VM);
Appetize/SwiftLint verdicts owed on `965c5b24` and on
the landed commit (G-671-1).
