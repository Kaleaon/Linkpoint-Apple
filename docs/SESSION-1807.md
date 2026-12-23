# Session 1807 — shape-XML import codec

Android 2da8dc4e..4da7d291 (ahead 131, Stitch train:
GLES/IBL, worn-item guards, resident pass, RLVa force
removal, typing indicators, shared-media guard; no
smaller iOS contract taken). CI afc18b63 Lint failure
standing class, Swift Lint pending, Appetize queued;
c50dfe7a Appetize cancelled, Lint failure, Swift Lint
queued.

Landed the parse half owed since c946/c949: iOS had
the import preview builder (c946), preview sheet
(c949) and error labels (s1729/s1806) but no parser.
ShapeXmlCodec.importXml (String + Data) mirrors
Android ShapeXmlCodec.importXml @4da7d291: 512 KiB
cap, BOM strip, blank -> emptyInput, XXE-hardened
parse via XmlSupportPolicy.hardenedParser (DOCTYPE/
ENTITY rejected as malformed), linden_genepool
version empty-or-1.0 with first direct archetype
child, or bare archetype root, direct param children
only, unparseable/non-finite/non-table params skipped
and counted, spec-range clamping with clamped ids,
duplicate last-wins, emptyParams when nothing
survives. Parameters feed buildImportDiffPreview
directly; error cases mirror
AppearanceXmlImportError names for 1:1 caller mapping
into AppearanceXmlLabels.errorText. 3 XCTest.

Owed: file picker + apply-to-draft caller, export
half, catalog resolver wiring, hover signed-metres,
wizard rootView placement, scene adapter/hooks,
on-device. UNVERIFIED-ON-APPLE (no Xcode;
swift_balance + replica).
