# Session 1965 (iOS)

Android 371f5883..6062776a: routine/rule studio
forms cap width at two-column widths (plus a
Spotless join in GroupsActiveTitleBanner.kt, no
iOS contract). RoutineBuilderSheet and
AutomationRuleEditorSheet are CREATIVE_STUDIO, so
at >=840dp they resolve two-column studio widths,
but their form columns stretched full width.
Android now reads the resolved adaptive sheet
spec in both sheets and caps the form column at
75% of the sheet max width when two-column (the
Persona Studio editor pattern, iOS s1963);
single-column presentations are unchanged, and
the invariant-18 single-column allowlist entry
for the file is retired.

The iOS hosts (RoutineBuilderSheet /
RuleEditorSheet in RoutinesAndRulesView.swift)
are plain Forms with linkpointSheetChrome and no
adaptive-spec seam yet, so this session lands
the pure width contract as
RoutinesStudioLayoutPolicy in
SheetPaneTitlePolicy.swift:
formWidthFraction(twoColumn:) is Android's
routinesStudioFormWidthFraction exactly (0.75
two-column, 1.0 single-column), and
formMaxWidthPt(spec:) returns 75% of a usable
two-column max width, nil single-column (the
form keeps the sheet's own width) and nil for a
garbage two-column max width rather than
inventing a cap. Both sheets consult the same
cap. Host wiring -- spec read plus
frame(maxWidth:) on each Form -- stays owed,
never faked here.

UNVERIFIED-ON-APPLE: verified by swift_balance,
a Python replica of the policy logic,
trailing-whitespace check, and readback; no
Apple compile/run in this sandbox.
