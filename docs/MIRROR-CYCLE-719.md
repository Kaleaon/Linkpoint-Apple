# Mirror cycle 719 (iOS) - Shape Studio close guard

Origin: Apple 6486d58c..7eac7e3f is s1461/s1462 trap
hardening, already iOS. Android 41a8f836..ffd685ee:
86662729 is test/CI only; ffd685ee bounds the three Body
Shape Studio loaders beside the interactive slider list
(single <4.5 s cycle, WCAG 2.2 SC 2.2.2) and makes the
sheet close guard read live sync/dirty state, refusing
to close while a sync is active.

iOS residue, fixed here rather than copied: SwiftUI state
is already live at tap time, but `requestClose` had no
sync-active block and swipe-dismiss was disabled only by
unsaved changes, so the sheet could leave mid-upload/
bake; and the shared SSA banner's system spinner ran
unbounded beside the sliders (and in Outfits, its other
host).

Fix in iOS parameters: pure `closeDecision` /
`interactiveDismissDisabled` / `syncIndicatorPhase`
policy (4.5 s bound, Reduce Motion settles immediately,
NaN elapsed spins, infinity settles) in
`BodyShapeEditorPolicy`, hosted in `ShapeStudioSheet` -
Done and swipe-dismiss share the guard, the banner
spinner settles to a static hourglass glyph while the
status text and polite announcement carry on unchanged.
One XCTest covers the decision/phase tables.

Verified: swift_balance via vectors.py import, python
replica x11, exact anchors, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
