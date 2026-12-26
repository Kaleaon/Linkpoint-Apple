# Mirror cycle 1109 (iOS) - URLError arm + invariant formatting

Android 93baec5f..10fd2b2e ahead3: dae747f5 particle-owner chip
redundant `active` arg removal (iOS particle-owner chip host still
owed; ChipSemantics already separates checked from styling, no iOS
change), merge 58b62cf4, 10fd2b2e estate/material errors through
toUserFacingError + Locale.ROOT hex/UV formatting.

s2016 landed 68fc54e1 mid-leg with the raw-message classifier
(category order/arms, messageKey, resolve, Error extension) - not
duplicated. This cycle lands its owed arms in the same files:
UserFacingErrorClassifier.category(urlErrorCode:) / messageKey
(urlErrorCode:) (timedOut, notConnectedToInternet, host/connect/
DNS/TLS -> offline, cancelled -> nil surface-nothing, unmapped ->
fallback), materialFallbackKey save/load guard, and
MaterialInvariantFormat POSIX hexColor/uvNumber. XCTest added.

Origin defects flagged, not copied: Android material save errors
reuse the load-failed string; UV formatting accepts unbounded
decimals and non-finite "NaN"/"Infinity" that do not parse back.
iOS refuses conflated save key, clamps decimals 0...6, formats
non-finite as zero.

Owed: estate/material host call-site migration + catalog entries
for core_error_* keys, logTag diagnostic logging, outfits/terrain/
particle-chip hosts, on-device. UNVERIFIED-ON-APPLE (no Xcode;
CI/Appetize owed). Mac URLError/invariant seam owed at gate.
