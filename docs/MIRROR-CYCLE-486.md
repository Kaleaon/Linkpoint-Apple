# Mirror cycle 486 (iOS) — localization restoration + guardrail

Android PR #223 "Restore localized UI strings and expand
localization unit test guardrail" (merge `47ac9a4c`, head
`0b3f86ed`, base `8741f096`; 6 files +286/-57, PAT-read).
The final diff is narrower than the PR body: `InfoScreens.kt`
only swaps the landmark-teleport key
`commerce_grid_search_teleport` → `social_info_teleport`, and
`GridSplashPanel.kt` is absent (already restored in base via
the PR's merge commits). Real delta: `ObjectBuySheet.kt` +
`UpdateGate.kt` extraction — 17 commerce strings + 1 plurals
(`commerce_object_buy_contents_count`, one/other), 20 shell
update strings, numbered positional formats incl. `%1$d%%` —
and `UiLocalizationCoverageTest` expansion: scan widened from
`viewer/ui` to the whole `viewer` tree, zero non-exempt
hardcoded `Text` literals on four core surfaces, and a
wrapper/accessibility/snackbar ratchet ceiling of 488
(reported coverage 881/900 = 97.89%, floor 95%).

Credited: cycle 457A `LocalizationCatalogPolicy` (catalog,
exempt sets, format/plurals/fallback, coverage counter) is
reused, not duplicated; U-63 `LanguagePreference` and
`Localizable.xcstrings` remain the iOS resolution path.
`ShoppingSheetsViews` / `AppUpdateViews` are the iOS
call-site analogues — rewiring them is catch-up.

iOS bounded chunk: `LocalizationRestoration486Policy.swift`
(38 exact en-source entries; contents-header and
delivery-summary key decisions; typed buy feedback; update
surface key sets with the Android install-permission keys
marked catalog-parity-only, never presented on iOS;
whole-tree coverage; zero-literal core-surface check;
wrapper/VoiceOver/alert ratchet with a caller-supplied iOS
ceiling — Android's 488 is reference, never borrowed) +
10 XCTest behaviour tests + pbxproj C486 ids. iOS
translation: single-window touch shell, String Catalog
resolution, VoiceOver labels as the accessibility surface,
App Store/TestFlight owns installation.

Defects not copied: PR-body overclaim vs final diff;
`commerce_object_buy_cancel` forking the generic cancel key
(kept for parity, flagged); raw English passthrough for
InvalidSale reason / exception messages; source-string test
fragility (regexes miss variable/concatenated/raw literals,
count comments, positional rule over-counts) — extractor
limits stated in code.

UNVERIFIED-ON-APPLE: no Xcode/swift on VM; Appetize verdict
owed. Owed: ShoppingSheets/AppUpdate call-site rewiring to
the catalog, xcstrings entries + fr/ja translation, iOS-tree
ratchet count to set a real ceiling, first-Xcode/Appetize run.
