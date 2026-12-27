# Mirror cycle 1141 - iOS leg

Android ec13f6c4 bevel high-contrast arm, preview
slice: LiveDesignPreviewCard shadow elevation is
0 under high contrast for skeuomorph, stargate
and cyberpunk alike (tonal surface kept), and the
skeuomorph bevel overlay sheen/arc alphas zero
via SkeuomorphBevelEnabledPolicy.paletteAlphas
(highContrast:) (non-HC unchanged, disabled
0.38 kept). Body passes theme.highContrast, the
single iOS HC source. Touch geometry, safe areas
and card border untouched.

Newest Apple range 7091cc2c (c1140 asset-picker
fetch-state host) .. c663f015 (s2058 feedback-card
banner host) verified, not duplicated; s2059
fe8e66c3 notification-card host landed mid-leg,
distinct files, rebased onto it. Android
b4d4333a is a CI verification-metadata fix, no
iOS contract.

Owed: bevel five forwarding-site HC rim hosts
(ec13f6c4 rim >=2dp arm), picker hosts
profile/estate, on-device. UNVERIFIED-ON-APPLE.
