# Session 1806 — XML import sheet title/banner labels

Android e939374d..2da8dc4e (ahead 106, Stitch train:
IBL sampler units, protected-folder pruning, inventory
clipboard projection, offline inventory snapshot, theme
catalog localization; no smaller iOS contract taken).
CI c50dfe7a pending x3; 4bbc08aa cancelled x3.

Landed the c949-owed title/banner localization wiring:
catalog keys shell.outfits.appearance_xml_import_
preview_title / _no_modify_notice / _sex_change_to_male /
_sex_change_to_female / _no_changes and their typed
L10n.Shell.Outfits keys already existed x11 — only the
sheet hardcoded English paraphrases ("Import Shape XML",
"Applying changes this shape to male.", ...).
AppearanceXmlLabels now exposes previewTitle /
noModifyNotice / sexChangeNotice(toMale:) / noChanges
via the existing plain() degradation (blank, raw-key,
placeholder or control values fall back to the English
floor, verbatim Android strings_settings.xml @2da8dc4e),
and ShapeXmlImportPreviewSheet consumes them for its
navigation title, no-modify banner, sex-change banner
and empty-state text. Resolver stays identity ({ $0 })
like the sheet's counts/apply labels, so the English
floor shows until catalog resolution is wired at the
call site — disclosed, not faked.

Owed: file picker + codec parse + apply-to-draft caller,
catalog resolver wiring, hover signed-metres diff,
base slider sex table population, wizard rootView
placement, scene adapter/hooks, on-device.
UNVERIFIED-ON-APPLE (no Xcode; swift_balance + replica).
