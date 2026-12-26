# Session 2012 - Resolved-layout density host

CI 536fcb68 + 820a8ed1 Lint / Swift Lint /
Appetize all completed/failure (standing).
Android delta since 9a22c0f3 ahead 0, so this
takes the owed resolved-look host feeding the
s2011 DensityTokenPolicy producer.

Android densityTokensFor(layout,
compactDensityEnabled) (LookResolver.kt:1990,
read live at 9a22c0f3) reads
layout.densityProfile, layout.navChrome,
layout.look.gap and layout.spacingUnit. iOS
LayoutPack carries no densityProfile, its
spacingUnit drifts from canonical on most packs
(terminal 8 vs 12, frutiger_aero 10 vs 14,
polished 12 vs 14), and the skeuomorph
canonicalLook gap is 12 vs Android 8. So the
host resolves by canonical pack key from a
21-pack table transcribed verbatim from
GeneratedCanonicalLayoutPacks at 9a22c0f3
(profile / nav override / gap / spacingUnit),
aliases through the canonical alias table,
unknown/nil/blank -> nil (never a guessed
profile).

Landed: DensityTokenPolicy.layoutInputs /
tokens(forLayoutKey:compactDensityEnabled:),
LayoutPack.densityTokens(compactDensityEnabled:)
in Theme.swift, and a phototools footer
verdict(forLayoutKey:) convenience for the
drawer host. 5 XCTest: all 21 packs resolve
with the 48pt floor, Swiss/Frutiger/Terminal
overrides by pack, compact-pack gap clamp by
pack (brutalist 4, metro 2->4, zero-gap packs
keep 6, compact 8->6), compact-density forcing
+ aliases + unknown nil, LayoutPack/phototools
hosts.

Owed: aligning LayoutPack spacingUnit (and the
skeuomorph gap) with canonical - separate,
moves many hosts; phototools drawer +
chat-banner hosts consuming tokens,
minimap/top-banner/keypad hosts + large-type
flag producer, region-debug/segmented hosts,
on-device. UNVERIFIED-ON-APPLE (no Xcode).
