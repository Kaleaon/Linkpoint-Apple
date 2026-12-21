# Mirror cycle 889 (iOS)

Apple ec928ee2..19d819f2 is session 1726 shape-sync/rebake
fallback i18n (iOS-origin contract out). Android
ca3ef8e6..3b1279c4 is Gradle verification-metadata refresh
plus a verbatim refactor extraction (Root overlay policies /
World scroll consumption, no behaviour change) — no new iOS
shell contract, nothing duplicated.

Queue head taken: Android 6566fcfa 42-key Tier-1 translation
fill audit. All 42 keys were absent from the iOS catalog
except Cancel, which already exists generically. This cycle
lands the 15 thermal-protection summaries x11 verbatim
(catalog 6198 -> 6213), typed L10n.Graphics.thermal* keys,
and ThermalProtectionLabels beside ThermalHeadroomPolicy.
The Sun/Moon shadow summary stays queued: Android names
OpenGL ES, iOS renders Filament on Metal. Remaining queue:
appearance-XML 25 keys, unpack_not_owner, Sun/Moon Metal
wording, TrustedGridDomains (c882 stage), visibility
setting, SharedMedia, grief-guard.

Seam only: no graphics row renders a paused summary yet, so
no caller is claimed. UNVERIFIED-ON-APPLE (no Xcode here).
