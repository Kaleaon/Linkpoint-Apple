# Session 1994 (iOS) -- audio combined click + horizontal strip

Android delta since f9218c0a: one commit,
33abd6b1 (local-mesh SAF picker launches routed
through safeLaunch; Android document-picker
surface, no iOS contract -- iOS fileImporter
failure handling is a separate host question,
queued). CI at 6e78cbfa and 2e752300: Lint,
Swift Lint & Format and Appetize all completed
failure (standing class).

Chunk: the queued Android 955b3528 migration
(seven horizontal strips to
LinkpointHorizontalScrollStrip, script-dialog
chips to audioCombinedClickable), seam level:

- UiInteractionCuePolicy.swift:
  AudioCombinedClickablePolicy (non-blank click
  label required, long-click label required
  with a handler, invalid plan instead of
  Android's require crash; no handler drops
  label + gesture so drags are not intercepted;
  named accessibility custom action only while
  enabled; click/double-click cue + haptic
  effect, long-click cue defaulting to the
  click sound with no haptic effect; system
  long-press haptic gated by both flags),
  HorizontalScrollStripPolicy (children-inside
  environment, shared controls auto
  bring-into-view, custom focusables attach
  themselves, vertical centring; bring-into-view
  only on focus gain while placed with finite
  non-zero size), and
  ScriptDialogShortcutChipPolicy (Select /
  Run macro labels + Android string keys, chip
  and row identifiers, 48 pt min height).
- XCTest x7 in UiInteractionCuePolicyTests.swift.

Host wiring owed: SwiftUI tap/long-press/
accessibilityAction hosts consuming the plan,
horizontal ScrollView + ScrollViewReader strip
host scrolling the focused chip into view,
macro/pinned/button chip hosts, xcstrings for
the two label keys. Queued behind it: Android
ce06d5f7 soft-key translation, 33abd6b1
fileImporter failure arm, PipBoy rail host,
macro/tab/history host.
UNVERIFIED-ON-APPLE (no Xcode here).
