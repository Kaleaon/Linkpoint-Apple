# Mirror cycle 981 (iOS) — modal sheet open cue

Android 224c8e43..200a1ee8 (ahead 3) is icon-registry
migration + compile fixes only; no iOS contract. This
cycle advances the queued modal-audio parity from
c980/s1847 (Android 733d16bd exactly-once modal close
audio): the open half.

- `ModalOpenAudioHost` + `openCues(host:)` in
  UiInteractionCuePolicy.swift: only a true modal
  sheet emits `.drawerOpen`, exactly once per
  presentation. Docked panels, embedded navigation
  stacks and menu/popover hosts (open already sounded
  at the anchor tap) stay silent and do not consume
  the open slot; disabled settings stay silent and
  do not consume it either.
- SheetChromeModifier wires it on appear (after the
  s1847 reset), resolving modal-vs-docked from the
  same override/environment/embedded inputs as the
  dismiss button and chrome-active plan, over the
  optional VoiceStore environment (absent = silent).
- 2 XCTest cases (host gate + disabled gate).

Still owed, honestly: swipe/backdrop close cue
(SwiftUI onDisappear cannot distinguish it from
programmatic removal — guessing would sound closes
nobody made) and menu/popover close-cue hosts.
UNVERIFIED-ON-APPLE (no Xcode here); CI pending.
Mirror out: macOS modal open/close audio owed at
the mac gate, in macOS parameters (window/menu-bar,
never this sheet wiring copied).
