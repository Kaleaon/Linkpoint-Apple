# Mirror cycle 952 (iOS) - shape-XML label keys

Apple fcdbc520..8f912c7f is s1809 shape-XML export
caller (iOS-origin, verified-already); s1810
8fbe396c chamfered shapes on top. Android
89daba00..51ddcbb7: s1810 took chamfered/Stargate,
keepalive backoff queued there. This cycle closes
the c951/s1809 disclosed English-floor labels using
the shell.outfits.appearance_xml_* catalog keys
already x11 since s1729 (no new keys, no invented
translations; Android menu wording is "Import XML"/
"Export XML", so the sheet labels now match Android
verbatim instead of "Import Shape XML...").

- ShapeStudioSheet menu Import/Export labels and
  both alert titles resolve via
  L10n.Shell.Outfits.appearanceXmlImport/Export.key
  (SwiftUI locale environment).
- AppearanceXmlLabels.exportFailed gains the same
  resolved: seam as errorText (appearanceXmlExportFailed
  key, English floor on blank/raw/malformed values).
- The sheet's four import errorText calls and the
  export-failure call resolve through
  LocalizedStrings.resolve bound to the sheet locale
  instead of identity. Preview-sheet labels still use
  identity resolution (disclosed, next wiring piece);
  menu accessibility label "Shape XML" has no Android
  key and stays English floor.

Tests: 1 XCTest (floor/catalog/malformed exportFailed).
swift_balance + replica. UNVERIFIED-ON-APPLE (no Xcode).
Catch-up: preview-sheet resolver wiring, catalog-vs-wire
index audit, hover signed-metres, wizard rootView,
scene adapter/hooks, keepalive backoff, on-device.
Mirror out: macOS label keys at its gate, mac params.
