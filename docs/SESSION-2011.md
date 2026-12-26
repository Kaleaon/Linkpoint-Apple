# Session 2011 - Density-token producer

CI 820a8ed1 Lint + Swift Lint completed/failure
(standing), Appetize in progress; a39b7c50 all
completed/failure. Android delta since 9a22c0f3
ahead 0, so this takes the owed producer both
s2010 (phototools footer) and c1106 (chat-banner
density padding) were waiting on.

Android LookResolver.densityTokensFor read live
at 9a22c0f3. Landed DensityTokenPolicy in
SheetPaneTitlePolicy.swift: full
ResolvedDensityTokens table (control/text-button/
menu/row padding, micro/compact/list spacing,
screen/card padding, section spacing, 48pt
minTouchTarget in every tier, HUD chip padding/
gap) for compact/standard/comfortable, Swiss
Grid (8/16/24 rhythm), Frutiger Aero (micro 4,
compact 8, list = pack gap, screen/card =
spacingUnit) and Bottom Terminal (micro 3,
compact 6, list = gap) overrides, compact-
density forcing the compact tier, compact-pack
positive-gap list clamp 4...6 in both Android
branches, itemSpacing = compactSpacing, and
cardStackSpacingFor (zero-gap quiet/rule stacks
keep 0). Garbage gap/spacingUnit sanitises to
the profile value. PhototoolsPinnedFooterPolicy
now consumes the producer instead of its private
compact/list copy; its verdicts are unchanged
except compact-pack gap clamp now also applies
without compact-density (Android verbatim).
3 XCTest.

Owed: resolved-look host feeding profile/nav/
gap/spacingUnit into the producer, phototools
drawer + chat-banner hosts consuming tokens,
minimap/top-banner/keypad hosts + large-type
flag producer, region-debug/segmented hosts,
on-device. UNVERIFIED-ON-APPLE (no Xcode).
