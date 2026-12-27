# Session 2057 — stargate/cyberpunk preview elevation

CI b9504276 failure x3 (standing class). Android
13b350b7 is an unused-import cleanup in
ProxySettingsSheet, no iOS contract, so this session
completes the cycle-1139-owed preview elevation.

Android AppearancePicker gates the live preview
card's tonal+shadow cardElevation to the
skeuomorph/stargate/cyberpunk preview chromes,
else 0. The value is resolveCardShadowElevation:
skeuomorph BEVEL non-sharp 2 (sharp 0);
cyberpunk/stargate CHAMFER 2 under
ShadowPolicy.ELEVATED (both packs elevated in
GeneratedCanonicalLayoutPacks; cyberpunk
cornerMedium is 0 and still elevates).

LiveDesignPreviewCard.previewCardBevelPlan now
passes that elevation for all three chromes
(shadowPolicy table consulted for the chamfer
arms); only skeuomorph bevels. The c1139 test that
pinned stargate/cyberpunk at 0 is corrected, with
a new s2057 test for both chamfer arms.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Catch-up: bevel five forwarding-site hosts, tonal
direct-border hosts, remaining phone-sheet surface
adoption, mac preview-elevation seam owed at the
gate, staged-only.
