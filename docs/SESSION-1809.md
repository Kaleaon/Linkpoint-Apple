# Session 1809 (iOS) - shape-XML export caller

CI: fcdbc520 queued/pending x3; 9b90280c Lint
failure, Appetize/Swift Lint queued. Android
89daba00..8e0c7ed4 ahead206 Stitch train, no bounded
iOS contract taken; owed export caller landed instead.

Chunk: the export share/save caller owed since s1808
(exportXml) and c951 (import picker/apply).
ShapeStudioSheet Shape XML menu gains Export (English
floor label like c951 import, disclosed; shape slot
only, sync/saving disabled, 44pt menu target).
prepareXmlExport snapshots currentParams +
xmlImportSliders (sex-tagged table) + worn shape name
as archetype at tap time - Android generates at write
time, but the exporter is modal over the sheet so
params cannot change in between. .fileExporter with
ShapeXmlExportDocument (FileDocument, .xml, mirroring
SettingsBackupJSONDocument), defaultFilename from new
BodyShapeEditorPolicy.defaultExportFileName (Android
BodyShapeEditorLogic verbatim: sanitize
[A-Za-z0-9._-], collapse runs to "_", trim "_"/".",
48-char stem cap, blank -> my_shape, ensure .xml).
Write failure surfaces via new
AppearanceXmlLabels.exportFailed (s1729 English floor,
no catalog key yet) in an alert; success is silent -
the sheet has no local status seam (Android posts a
status message; disclosed deviation).

Tests: 1 XCTest, 7 filename cases. swift_balance +
python replica. UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: catalog resolver wiring, catalog-vs-wire
index audit, hover signed-metres, wizard rootView,
scene adapter/hooks, export/import xcstrings keys,
on-device.
Mirror out: macOS export caller at its gate.
