# Session 1847 (iOS) — modal close audio (c980 landing)

CI at start: a440f5c4 and c4acb1e0 all three workflows
completed/failure (standing). Android bf77ee01..2c9ffd7c
ahead 3: icon-registry migration + compile fixes, no iOS
contract.

Landed mirror cycle 980's staged
ModalTransitionCloseAudioPolicy (Android 733d16bd modal
close audio): appended to UiInteractionCuePolicy.swift
(no pbxproj change), 6 XCTest in
UiInteractionCuePolicyTests.swift, and wired into
SheetChromeModifier's toolbar dismiss button as
`.explicitHeaderClose` — emitted once, before the
dismiss/onDismiss callback, gated by
UiInteractionCuePolicy.isEnabled over the optional
VoiceStore environment (absent store = silent, never a
crash in docked panels/previews/visionOS immersive).
Policy resets on appear so a reused sheet identity
re-arms.

Not wired, honestly owed: swipe/backdrop dismissal
(SwiftUI onDisappear cannot distinguish it from
programmatic removal), menu/popover hosts, open cue.
Sheets with their own Done button and the chrome button
hidden (e.g. QuickPrefs) keep their existing single cue.

UNVERIFIED-ON-APPLE (no Xcode here); CI pending.
Mirror out: macOS modal close audio owed at the mac gate.
