# Session 1412 - SwiftFormat sweep (G-685-2, non-wrap slice)

Fixes the SwiftFormat findings from the a4d5180d Swift Lint & Format
failure (run 49935372159) in 12 of the 16 files remaining after
session 1410: trailingCommas (BackgroundSessionSettingsView),
blankLinesAroundMark (EditHistoryStack, VoiceStore),
modifierOrder `public nonisolated static` (EventReminder x2),
consecutiveBlankLines (InWorldAudioCache, OutfitActionPolicy),
indent via single-line where clause (InventorySharePickerPolicy),
spaceAroundOperators spaced ranges (J2kSizValidationPolicy),
blankLinesBetweenScopes (VoiceStore, LindenSpendGuardrailPolicyTests),
blankLinesAtEndOfScope (LindenSpendGuardrailPolicyTests),
sortImports (ExtEnvironmentAndParcelAdminTests,
InWorldAudioAndCodecTests), redundantThrows
(InWorldAudioAndCodecTests).

Remaining: wrapArguments in InventorySharePickerSheetView,
InventoryFindOriginalPolicy and their two test files, then
SwiftLint strict can run. UNVERIFIED-ON-APPLE (Linux sandbox;
swift_balance + exact-anchor asserts only).
