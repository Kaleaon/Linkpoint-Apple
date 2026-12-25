# Session 1933 - radar chrome contrast floor

CI 985f54aa Lint + Swift Lint failure standing,
Appetize queued; 645b6cc7 all failure standing.
Android 06626ec6..d7087c66 ahead12 (compressed
rails, top-bar skeuomorph bevels 90372416,
radar contrast eee58e45); taken eee58e45.
Top-bar audio/voice bevels, audio c1b33db6 and
the bevel renderer remain queued, not folded.

Android contract (eee58e45):
resolveArtDecoRadarColors and
resolveSoundRadarContrastColors accepted
highContrast but only used it for alpha/gradient
degradation, keeping the 3.0:1 chrome floor.
Radar strokes now use chromeFloor = highContrast
? WCAG_AA_TEXT (4.5) : WCAG_AA_CHROME (3.0),
matching ThemedControlStateTokens.

iOS audit at 985f54aa: no radar colour resolver
(search RadarContrast/resolveArtDecoRadar = 0);
SoundRadarPolicy.swift is tracker-only.
ColorContrast already carries wcagAAChrome 3.0,
wcagAAText 4.5 and wcagHighContrastChrome 4.5.

Landed RadarChromeContrastPolicy in
SoundRadarPolicy.swift: chromeFloor(highContrast:)
plus resolveStroke / resolveStrokeAgainstBoth /
resolveHalo pure resolvers over ColorContrast,
mirroring the Android call shapes (halo alpha is
applied by the host afterwards, as Android does).
XCTest RadarChromeContrast1933Tests x3: floor
values, mid-grey stroke untouched standard /
darkened to >=4.5 high-contrast, both+halo meet
the raised floor.

Flagged host wiring: people-radar and sound-radar
chrome hosts still owe consuming this policy
(no iOS radar chrome surface yet); no colours
invented. UNVERIFIED-ON-APPLE (no Xcode here).
