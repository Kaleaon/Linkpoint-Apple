# Session 1967 (iOS)

Android e2b93f2c..8aac7af5 (ahead 1): area-search
build studio caps width at two-column widths.
AreaSearchPanel hosts BuildStudioSheet in a
CREATIVE_STUDIO sheet, so at >=840dp it gets
two-column studio widths, but the embedded build
studio form stretched full width and the file was
the last entry on the invariant-18
CREATIVE_STUDIO_SINGLE_COLUMN_SHEET_ALLOWLIST
(now empty, retirement pinned in the invariant
test). Android now reads
LocalAdaptiveSheetSpec.current and caps the build
studio at 75% of the sheet width, centered, when
two-column; single-column presentations are
unchanged.

The iOS area-search host
(DockedAreaSearchPanelHost) does not embed a
build studio yet: BuildStudioSheetView is
presented only from the material-editor host
(DockedMaterialEditorPanelHost), with no
adaptive-spec read anywhere in
DockedPanelHostViews.swift. So this session lands
the pure width contract as
AreaSearchBuildStudioLayoutPolicy in
SheetPaneTitlePolicy.swift:
widthFraction(twoColumn:) is Android's
areaSearchBuildStudioWidthFraction exactly (0.75
two-column, 1.0 single-column),
isCenteredHorizontally is true in both
presentations (Android's CenterHorizontally
alignment is unconditional), and widthPt is the
fraction of the measured sheet width -- not the
spec max width, matching fillMaxWidth(fraction)
-- with a spec-reading overload. Garbage sheet
widths yield nil rather than an invented studio
size. Host wiring -- spec read plus a centered
capped frame when area search embeds the build
studio -- stays owed, never faked here.

UNVERIFIED-ON-APPLE: verified by swift_balance,
a Python replica of the policy logic,
trailing-whitespace check, and readback; no
Apple compile/run in this sandbox.
