# Session 1848 (iOS) -- popover close-cue hosts

CI: 7ab212cb queued x3; 54ce4b22 all completed/
failure (standing). Android a8a2514b..08fec5bb
ahead 38: inventory navigation history + bounded
mutation undo/redo (4f898232, 24 files) and Stitch
merge train -- a real feature, not a bounded chunk
for this session; queued for mirror intake. This
session advances the c981-owed menu/popover close
hosts, popover half.

- `popoverPresentationCues(wasPresented:
  isPresented:)` on ModalTransitionCloseAudioPolicy:
  opening is silent (anchor tap already sounded,
  c981) and re-arms the close slot; presented-to-
  dismissed sounds `.drawerClose` exactly once;
  disabled silent, slot unconsumed.
- `PopoverCloseAudioModifier` +
  `.popoverCloseAudio(isPresented:)` in
  SheetChromeModifier.swift, optional VoiceStore
  environment (absent = silent).
- Wired at all three `.popover` sites: Build
  Studio grid options (sheet + world viewport)
  and local-chat channel selector. All three
  close only by user action (outside tap, anchor
  toggle, in-popover dismissal), which is the
  modifier's contract: a programmatic binding
  write is indistinguishable from user dismissal,
  the same honest limit as sheet swipe/backdrop.
- 2 XCTest cases (transition grid + re-arm,
  disabled gate).

Still owed: SwiftUI Menu close hosts (no
presentation binding to observe), sheet swipe/
backdrop close cue, deselect verb+signal (base
first), scene adapter hooks, hop-tour, Android
inventory undo intake. UNVERIFIED-ON-APPLE (no
Xcode here); CI pending. Mirror out: macOS
popover/menu close audio owed at the mac gate,
in macOS parameters.
