# Session 1931 - themed control state tokens

Android 4c747669: SkinSwitchIndicator,
SkinCheckboxIndicator, SkinRadioIndicator, the
skin slider, and SharedCachePurgeActionRow
resolved ThemedControlStateTokens directly
without LocalHighContrastEnabled, so disabled
alpha and contrast floors stayed standard in
high-contrast mode; all five now route through
rememberThemedControlStateTokens().

iOS audit @0bda9bcb: no ThemedControlStateTokens
type (code search 0); AccessibleSwitchRow /
CheckboxRow / RadioRow / LabeledSlider use native
dimming and .secondary with no shared disabled
alpha or floor table, and none reads the
linkpointHighContrast environment.

Landed ThemedControlStateTokens in Theme.swift:
disabled alpha 0.45 standard / 0.65 high
contrast, text floor 4.5 / 7.0, chrome floor
3.0 / 4.5, disabled border floor 2.0 / 4.5,
disabled content floor 3.0 / 4.5, state-layer
overlay alphas 0.10 / 0.16 / 0.20, the five
rerouted surfaces named, and the routing rule
resolve(theme OR environment). XCTest x3.

Host wiring queued: apply alpha/floors in the
five iOS rows (switch/checkbox/radio/slider/
cache-purge) without double-dimming native
controls. Audio c1b33db6 still owed.
UNVERIFIED-ON-APPLE (no Xcode here).
