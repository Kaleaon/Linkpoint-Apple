# Session 1414 - SwiftFormat wrapArguments sweep (G-685-2)

CI on c386ccaa (mirror cycle 688) and 4a64c8fb (session 1412) was
still queued at session start (Lint 49948398106 / Swift Lint &
Format 49948398101 / Appetize 49948398083 pending on c386ccaa; the
4a64c8fb Appetize run cancelled, lints queued) - no new failure
layer, SwiftFormat proof and SwiftLint strict still owed.

This session lands the last G-685-2 slice: the four files whose
only SwiftFormat violations in the a4d5180d failure log (run
49935372159) were wrapArguments (plus the SheetView indent and
FindOriginal MARK singles in the same files):

- Linkpoint/InventorySharePickerSheetView.swift (10 wrapArguments
  + 1 indent)
- Linkpoint/InventoryFindOriginalPolicy.swift (3 wrapArguments
  + blankLinesAroundMark)
- LinkpointTests/InventoryFindOriginalPolicyTests.swift
  (33 wrapArguments)
- LinkpointTests/InventorySharePickerPolicyTests.swift
  (22 wrapArguments)

Each flagged call is collapsed to a single line (the session 1397
pattern; SwiftLint line_length is disabled and .swiftformat sets
--wraparguments preserve, so single-line calls are conformant).
The change is whitespace-only: token streams are identical before
and after (asserted in the landing script), swift_balance is
clean on all four files. Apple-internal CI conformance, nothing
to mirror. UNVERIFIED-ON-APPLE (Linux sandbox).

Next: CI/Appetize verdicts on this head - SwiftFormat past the
full 20-file a4d5180d layer, then SwiftLint strict as the next
gate; voice-surface factory rewire; G-688-1/G-682-1/G-678-1/
G-679-1 catch-ups remain.
