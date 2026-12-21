# Session 1678 (iOS): top banner clear-span layout

Android `2d50431e` replaced the top-center banner's
viewport-centered shrink with a clear-span layout: on wide
viewports (>= 600) the banner centers within the unoccluded
span left of the minimap / trailing drawer, capped at 460,
with a symmetric-margin fallback when the clear span drops
under 200 (expanded full-width panel) so safety-critical
banners stay readable.

iOS had the banner queue and the 460 cap
(`WorldHudSlotArchitecture.bannerMaxWidth`) but no slot
geometry. This session adds `topBannerSlotLayout(...)` +
`TopBannerSlotLayout.bannerLeft(...)` mirroring the Android
contract and its test cases (600-1280 widths with a 360
drawer, compact, unoccluded, minimap-only 214 end padding,
expanded fallback). Policy only: no iOS banner call site
consumes slot geometry yet, disclosed rather than faked.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
