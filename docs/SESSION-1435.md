# Session 1435 — localized BoundedFlow overflow labels

CI on e55a3746 (session 1434 landing): Lint SUCCESS and
Swift Lint & Format SUCCESS — the CommerceLedgerRowKind
de-nesting and overlay-indent fixes are proven green under
SwiftFormat + SwiftLint strict. Appetize still pending at
session start. 34a1fc17 Appetize final: same four build
layers (iphoneos WorldViewportHostView:531 type-check,
visionOS XCFramework, macOS SwiftPM tests, simulator
localization/SwiftUI lint); eed7e113 Appetize in progress.

Chunk (G-698-1 remainder, localized overflow): the bounded
strip's overflow menu trigger was English in every locale.
`BoundedFlowOverflowKind` now maps each kind to a catalog
key (`shell.more.*_count`, {count} placeholder, 11 locales,
xcstrings 3370 -> 3375) with typed `L10n.Shell.More`
accessors, `label(overflowCount:locale:)` resolves via
`L10nKey.formatted`, and `BoundedFlowActionRow` passes its
environment locale. The English `label(overflowCount:)`
string table stays as the Android-verbatim policy fallback
and test vector. +1 XCTest for the key mapping.

iOS shell localization of the c698 policy; Android already
localizes its overflow strings, nothing to mirror.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
