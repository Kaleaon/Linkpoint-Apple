# Mirror cycle 789 (iOS) - region-restart landmark fallback

Android 5cea9ecc..119df818 (1 commit): unnamed-landmark
fallback in the region-restart evacuation picker localized
as region_restart_landmark_fallback_name, 1 string x 11
locales, label = trimmed name or fallback.

iOS gap at 91fa7210: RegionRestartEvacuationControlsView
rendered landmark.label raw, so an unnamed landmark showed
a blank picker row (worse than Android's hardcoded
"Landmark"). Apple 51c76142..91fa7210 was s1597/s1598
landing the queued c785/c788 stages, nothing to mirror in.

Landed, translated to iOS parameters (touch single-window
sheet/card picker, environment locale, 48pt target
unchanged): typed L10n.Shell.RegionRestart
.landmarkFallbackName + allKeys, xcstrings
region_restart.landmark_fallback_name x 11 locales with
exact Android values, RegionRestartCountdownPolicy
.landmarkFallbackNameKey, RegionRestartEvacuationPolicy
.displayLabel(name:fallbackName:) trim-or-fallback, picker
wired through landmarkDisplayLabel in the environment
locale (favourite star prefix preserved), +3 policy
asserts, +1 key assert, +3 localized-value asserts.
UNVERIFIED-ON-APPLE (no Xcode).
