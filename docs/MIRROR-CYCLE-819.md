# Mirror cycle 819 (iOS) — Privacy Shield spoken labels landed

Newest range audit: Apple 6d3efa33..1a18c4e5 is iOS-origin
local-region work (s1641/s1642). Android badab971..c21e085e:
b6db794e timeout plurals landed s1642 (skirt test-only;
mic-progress/BoM-picker concurrency has no iOS surface);
0b4b2cfd logo and c21e085e crystal TalkBack descriptions
already localized on iOS (`shell.logo.*` incl.
crystal_loading/crystal_description/teleport_hero_description
x11, same English) — verified-already, no duplicate landed.

Advanced queued parity: landed the c818 stage. Android
0ec2935b Privacy Shield redacted spoken readout is now
`shell.privacy_shield.redacted_spoken_*` 4 keys x11 verbatim
(catalog 4764 -> 4768, other entries asserted unchanged),
typed `L10n.Shell.PrivacyShield` + aggregate allKeys, and
`PrivacyShieldRedactedSpokenLabels` in WorldAccessibility:
channel enum, English defaults byte-identical to Android,
blank/raw-key catalog results degrade to English so the
shield never speaks a key, sender, or body. iOS parameters:
single-window touch shell, VoiceOver/spoken notice resolved
in the in-app locale at speak time; no macOS parameters.
No iOS Privacy Shield/spoken seam exists yet, so no fake
call site — wiring lands with that seam. XCTest vectors
appended. UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

Catch-up: c817 plurals surfaces; Privacy Shield seam/wiring;
PiP didStart caller; cache-status remainder; Traveller
surface; mic/BoM when iOS surfaces exist; on-device.
