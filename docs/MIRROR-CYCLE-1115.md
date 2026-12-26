# Mirror cycle 1115 (iOS) - Press card-stack spacing

Android 212c0ad5..5dfa0885 ahead 199; s2021 badge
(0cb5ef2e) and s2022 dotted focus halo (89a30eac)
already landed iOS-side, not duplicated. Taken:
dcf175cf, ResolvedLook.compactCardStackSpacing /
sectionCardStackSpacing. iOS audit at 89a30eac:
compactCardStackSpacing search 0; DensityTokenPolicy
(s2011/s2012) had the tokens and generic
cardStackSpacingPt but no Press arm.

Landed in SheetPaneTitlePolicy.swift beside the
density producer, iOS parameters (key-keyed over the
21 canonical packs, aliases resolve, unknown/nil/
blank nil -- never a guessed spacing):

- Press: flush 0 for both compact and section card
  stacks (quiet card, zero gap), with or without
  compact-density forcing.
- Every other pack preserves its caller token,
  including zero-gap rule_rail (compact 4, section
  12) -- only Press is flush in these stacks.
- Tier numbers pinned: compact 4/12, standard 6/16,
  comfortable 8/20, Swiss override section 24.
- 3 XCTest over all 21 packs x compact-density
  on/off, rule_rail/alias, tiers, unknown.

Owed: host wiring (gestures list, link-manager
picker, marketplace listings equivalents), tab host
for the s2021 badge, transcript/chat-bar/estate/
material hosts, on-device. UNVERIFIED-ON-APPLE
(no Xcode in sandbox; balance + replica + CI only).
