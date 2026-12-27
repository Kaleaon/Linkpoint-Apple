# Mirror cycle 1138 (iOS)

Compact search/filter header folding, mirroring Android
997bee73 (`WindowPosture.kt` predicates) as
`CompactHeaderFoldPolicy` in `Theme.swift`: settings
footer folds below 420pt, search/filter header below
480pt, debug filter toggle stacks below 400pt width,
debug setting value stacks below 360pt width, all also
at effective font scale >= 1.5; non-finite scale
degrades to 1.0, negative clamps to 0, unspecified
(nil) dimension never folds on size alone.

iOS parameters: points after safe-area insets, 44pt
touch targets unchanged, VoiceOver order preserved.
Bevel shell left to the in-flight Apple session;
tonal (cycle 1137) not duplicated.

Hosts owed: settings/debug/IM-inbox list hosts consume
the verdicts. UNVERIFIED-ON-APPLE (no Xcode here; CI
pending).
