# Session 2037 - gesture wait seconds use the active UI locale

Android cc831aae: gesture-editor composables formatted/parsed
wait seconds and sorted picker projections with the device
default locale instead of the in-app language; call sites now
pass the active locale. Android 16b0d6b9 (newest head) did the
same for the block keypad and ARC readouts - audited on iOS:
ARC already formats through AvatarComplexityNumberFormatter
with the Environment locale at every call site (summary,
health sheet, worn-attachment badge), and iOS has no
BlockKeypad or radar ARC badge host, so no iOS arm there.

iOS gesture-editor gap: the wait-seconds editable field
formatted en_US_POSIX and parsed with Double(_:), so a de_DE
user saw "1.50" and typing "1,5" silently failed; the preview
readout formatted with no locale (device locale).

This session: GestureWaitSecondsFormatter in
GestureEditorSheetView.swift - fieldText two decimals and
previewText one decimal in the Environment locale (non-finite
-> 0); parse accepts the locale decimal separator or a pasted
"." but never both (ambiguous grouping), rejects
empty/negative/non-finite. Field binding and both preview
readouts route through it. Picker-projection collation has no
iOS gesture-editor host yet (no asset picker in the sheet);
owed with that host. Preview status sentences remain
hardcoded English, as before - only the number follows the
locale. XCTest en_US/de_DE vectors.
UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
