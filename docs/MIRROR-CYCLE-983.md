# Mirror cycle 983 (iOS): guarded-host canDismiss feed

Target (a): Android 478297ef..bce15fdb ahead 9
(desktop bars surface pipeline, Places icon
guardrails, PR-triage, icon migration) -- no iOS
contract. Apple e6528160..06d6e899 ahead 2 is
iOS-origin (s1849 HTTPS-only GitHub domains,
s1850 swipe/backdrop attribution landing the c982
stage) -- verified genuine, not duplicated.
SwiftUI `Menu` exposes no presentation/dismissal
signal, so menu close hosts cannot be wired
honestly yet; instead this lands s1850's owed
guarded-host feed.

- `linkpointSheetCanDismiss` environment (default
  true) + `View.linkpointSheetCanDismiss(_:)`
  helper in SheetChromeModifier.swift. Hosts pass
  the negation of their
  `interactiveDismissDisabled` predicate OUTSIDE
  `linkpointSheetChrome` in the modifier chain.
- SheetChromeModifier seeds
  `closeAudio.canDismiss` on appear and reads the
  environment fresh on disappear, so a guard
  raised mid-presentation silences swipe/backdrop
  attribution (that disappearance cannot be a
  user swipe); refusals still do not consume the
  slot.
- Wired hosts: Appearance theme studio
  (unsaved edits), LSL editor (dirty/compiling),
  Shape studio (sync/unsaved, env after chrome),
  Snapshot preview (`state.canDismiss`).
- Owed: notecard editor + parcel edit guards
  (chrome outermost/staged -- feed placement
  needs their chain audited), nested/programmatic
  marker plumbing, menu close hosts (no SwiftUI
  signal), inventory undo intake, deselect
  verb+signal (base first), scene adapter hooks,
  hop-tour, on-device.
- 2 XCTest (default + guarded silence/lift).

UNVERIFIED-ON-APPLE (no Xcode here).

Mirror out: macOS guarded window-close canDismiss
feed owed at the mac gate, in macOS parameters
(window close guard, no swipe/safe-area).
