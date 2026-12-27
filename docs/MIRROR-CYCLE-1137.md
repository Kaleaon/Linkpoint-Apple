# Mirror cycle 1137 (iOS)

Android 3005a24c centralised M3 tonal border suppression:
tonal at standard contrast is borderless on card/tile/
badge/panel surfaces and on direct controls (mute,
dropdown, inline field, command palette, texture
console, parcel audio, reader toggle, teleport history);
high contrast, non-solid caller borders, opt-outs and
viewport overlays keep their borders; expanded/listening
tonal controls signal state via secondaryContainer fill.

`TonalBorderSuppressionPolicy` in Theme.swift is that
contract in iOS parameters: pure pt policy, hosts apply
inside safe areas, 44 pt touch targets unchanged,
expanded state is touch/VoiceOver state, Increase
Contrast feeds highContrast. Host adoption owed:
surface/card hosts, dropdown/sort/search selectors,
mute/parcel/reader/teleport controls, terrain swatch
opt-out. Mac tonal-suppression seam owed at the gate,
staged-only. UNVERIFIED-ON-APPLE (no Xcode here).
