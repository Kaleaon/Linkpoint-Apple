# Session 1812 (iOS) - hover diff signed metres

CI: 3a4a06dc Lint completed/failure (standing
class), Swift Lint queued, Appetize pending;
f6d8fdc4 Lint + Swift Lint failure, Appetize
in progress. Android b4f4729d..7863bd09 ahead 58
Stitch train (ellipsis overflow, floater chrome,
phototools rail, teleport dialog extraction) - no
bounded iOS contract taken.

This session lands the c949-owed hover signed-metres
diff text. Android truth
ShapeXmlImportPreviewSheet.formatDiffSliderValue
@7863bd09: Hover (VisualParams.PARAM_ID_HOVER =
11001) renders signed metres, every other slider
percent; metres = -2 + normalized * 4 with dead
zone |m| < 0.016 -> 0.

iOS: ShapeImportSliderDiff.formattedValue(isAfter:)
+ beforeText/afterText in BodyShapeEditorPolicy,
reusing UnifiedShapeEditorPolicy.paramIdHover and
AccessibleControlsDefaults.formatSignedMeters
(en-US %+0.2f m, the existing iOS hover format;
Android formats in the device locale - disclosed,
not changed here). ShapeXmlImportPreviewSheet diff
row now renders beforeText/afterText; identifiers,
44 pt row, resolver wiring unchanged.

Tests: 3 XCTest (hover signed metres incl. bounds,
dead-zone neutral bytes 127/128 -> +0.00 m,
non-hover percent incl. clamping).
swift_balance + replica.
UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: catalog-vs-wire index audit, menu a11y
Shape XML (no Android key), wizard rootView, scene
adapter/hooks, keepalive schedule wiring, on-device.
Mirror out: macOS hover diff text at its gate.
