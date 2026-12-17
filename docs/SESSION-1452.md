# Session 1452: layout alias wiring + SwiftFormat fix

CI on c712 `c4f5c936`: Lint 50090261366 SUCCESS; Swift Lint
& Format 50090261445 FAILURE at the SwiftFormat step, sole
error `LoginView.swift:1944` consecutiveBlankLines (the
double blank line s1451 left before
`RetainedChatSheetView`); Appetize 50090261564 FAILURE, the
same four known layers (visionOS XCFramework, simulator
localization/SwiftUI lint, iphoneos Release, macOS SwiftPM
tests) plus the CI gate. The c711/s1451 heads failed the
same SwiftFormat step. The blank line is removed here;
semantics unchanged.

Layout spacing/alias canonical check (mirror cycle 712
catch-up, Android `0b99ce42`):

- Spacing: not copied, confirmed canonical. iOS
  `spacingUnit` points differ from Android
  `spacingUnitDp` on 15 of the 17 shared packs (only
  stargate and winamp coincide), so the five Android +2 dp
  corrections — which feed Android dock/rail geometry
  derivation — do not translate mechanically to the iOS
  point scale.
- Aliases: genuine gap, now wired. Android
  `LpLayoutPackDescriptors.ALIASES` has 16 entries; iOS
  `canonicalAliases` held only the eight PR #345 forms and
  `LayoutPacks.byKey` had no alias step at all (pinned
  G-544-1), so a stored alias key such as `psp-xmb` or
  `retro_os` silently fell back to the polished default.
  The table now carries all 16 Android aliases verbatim
  (including c712's `psp-xmb` / `mac-aqua`) and `byKey`
  resolves through it before the default fallback.
  `resolveCanonicalKey` semantics are unchanged: alias
  targets that are extension packs (`psp_xmb`, `mac_aqua`)
  still have no canonical look. One XCTest pins the eight
  hyphenated aliases, every table entry resolving to a
  shipped pack, and the direct/unknown/blank/nil contract.

Verification: python replica of the alias table against
the 17 shipped iOS keys and of the spacing table (15/17
differ), `swift_balance` via vectors.py import,
exact-anchor subs, tree/commit readback. No Xcode in this
sandbox — UNVERIFIED-ON-APPLE. Catch-up: G-702-1
texture/landmark, G-693-1 renderer host, G-694-1
staged-file deletion host, G-701-1 BuyLand/SellLand, burst
#1546, on-device badge/transcript VoiceOver rows.
