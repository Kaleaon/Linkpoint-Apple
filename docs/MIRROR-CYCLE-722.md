# Mirror cycle 722 — iOS leg

Android e1ec2cc6 "Share one contrast-enforced cartographic
palette across map surfaces" is the newest genuine delta.
iOS already had a `MapCartographicPalette`, but its
derivation diverged: water blended sky2 toward the scrim
(0.55 light / 0.35 dark), overlay ink was checked against
water, and the badge was a translucent scrim fill.

Synced to the Android contract in `Theme.swift`, keeping
the iOS host API (`waterRGB`, `overlayInk`,
`badgeForeground`, `badgeBackground: Color`, and the
`waterChromeAccent(_:)` 3.0 chrome helper):

- `waterRGB` = blend(sky2, info, 0.35).
- New `waterChromeAccentRGB` = ensureMinContrast(onInfo,
  water, WCAG AA text).
- New `overlayScrimRGB` = scheme scrim (iOS has no
  overlayScrim/onOverlayScrim tokens; hosts apply alpha at
  use), and `overlayInk` is now checked against it.
- Badge is opaque `extra.badge` (`badgeBackgroundRGB`,
  `badgeBackground` colour) with `badgeForeground` =
  ensureMinContrast(onBadge, badge, WCAG AA text).

The all-palettes × all-layouts XCTest now pins the water
blend and all three AA-text pairs. UNVERIFIED-ON-APPLE
(no Xcode); map-canvas visual/VoiceOver proof still owed.
