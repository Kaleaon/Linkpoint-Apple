# Mirror cycle 951 (iOS) — XML import picker/apply

Apple 4cf23918..9b90280c is s1808 shape-XML export
(iOS-origin, verified-already). Android
4da7d291..89daba00 is two LinkpointIcons migrations,
no iOS contract. This cycle advances the owed
picker/apply leg instead.

- ShapeStudioSheet: toolbar Shape XML menu (shape slot
  only, disabled while syncing/saving, 44 pt target),
  `.fileImporter` for `.xml` (single file, security-
  scoped, 512 KiB pre-check), codec parse via
  ShapeXmlCodec.importXml, preview via
  buildImportDiffPreview into the c949
  ShapeXmlImportPreviewSheet, errors via
  AppearanceXmlLabels.errorText (English floor until
  resolver wiring), apply via
  filterImportedParamsByCategories +
  applyingImportedParams + draft withSliderNormalized,
  recorded through recordAndApplyEdit (undo + live
  preview), hover Z refreshed.
- xmlImportSliders populates spec.sex from the catalog
  sexTaggedShapeSliders (female 507/508/684, male
  105/650/678), so preview/filter sex rules are live
  instead of inert on canonicalSliders' nil sex.
- BodyShapeEditorPolicy.idxMale 31 -> 55: iOS
  currentParams is catalog-indexed (Gender paramIndex
  55, UnifiedShapeEditorPolicy.idxMale 55,
  sliderBinding writes byte 55); 31 was Android's
  IDX_MALE in its own wire table and read the wrong
  byte in the iOS editor array. Existing preview tests
  re-fixtured 31 -> 55. Catalog-vs-wire index audit
  still owed (several catalog indices differ from
  Android wire indices; not silently "fixed" here).
- Menu/alert labels are English floor until xcstrings
  keys land. Export share/save caller, catalog
  resolver wiring, hover signed-metres, wizard
  rootView, scene adapter/hooks, on-device still owed.

UNVERIFIED-ON-APPLE (no Xcode; swift_balance + replica).
Mirror out: macOS picker/apply at its gate, in mac
parameters (not this sheet).
