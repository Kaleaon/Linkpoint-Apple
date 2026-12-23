# Mirror cycle 949 (iOS) — XML shape-import preview sheet

Android fa8706c4..e939374d (ahead 86, Stitch train; newest
e939374d is a LinkpointIcons migration with no iOS contract)
origin-checked; shortcut-sheet wiring already landed s1805
4bbc08aa, so this leg took the owed XML import sheet.

Landed `ShapeXmlImportSheetPolicy` (BodyShapeEditorPolicy.swift)
+ `ShapeXmlImportPreviewSheet` (ShapeStudioSheet.swift, appended
— pbxproj source set untouched) + 3 XCTest. Android
ShapeXmlImportPreviewSheet semantics: all changed categories
start selected + expanded, effective-sex diffs/count drive
Apply (enabled only when selected count > 0), no-modify and
effective sex-change banners, before/after percents.
iOS parameters: single-window touch sheet, 44 pt targets,
safe-area footer, VoiceOver disclosure labels; counts/apply/
category/disclosure reuse AppearanceXmlLabels (English floor
via identity resolver until catalog wiring).

Owed: file picker + codec parse + apply-to-draft caller,
title/banner xcstrings keys, hover signed-metres diff,
base slider sex table population, wizard rootView placement,
scene adapter/hooks, on-device. UNVERIFIED-ON-APPLE
(no Xcode; swift_balance + replica only).
