# Mirror cycle 899 (iOS) - reactive preloading policy

Apple cf2b571d..601ee900 is s1739 Texture Refresh
catalog + s1740 landing the c898 AnimationExplorer
fetchMissingAnimations stage; nothing to re-land.
Android 561982c6..e722bacb ahead 239, mostly Stitch
merges/theme/CI; genuine bounded contract taken:
ReactivePreloadingPolicy (48767410) - effective
predictive preloading = saved AND not CONSTRAINED
tier AND not effective battery saver AND not
thermal protection AND not cellular data saver,
saved preference never mutated; avatar-prefetch
cap constrained 8 / default 24. iOS gated only on
Data Saver and had no constrained cap (gap
verified: code search ReactivePreloading 0).

Landed as a Bool-input seam in
PredictivePreloadOffloadPolicy.swift + 3 XCTest
(exhaustive 32-mask gate, restore, cap 8/24).
Caller wiring (RenderingSettingsStore effective
state + prefetch timer cap, tier/power/thermal
mapping) still owed, disclosed; seam only.

UNVERIFIED-ON-APPLE (no Xcode here).
