# Session 1711 - parcel stream status messages i18n

CI ea894fd6 (c875) and f65167b7 (s1710): Lint, Swift
Lint, and Appetize all completed/failure (standing
class). Android 7036f94b..25c1f4dd is 524fa281
(AutoPilot ordering / UDP socket buffers / core tests,
no iOS user-visible contract; socket work stays
excluded here) plus its merge.

Advanced the queued stream slice (Android eca4af8b,
incl. the later offline passthrough fixes, extracted
at Android head 25c1f4dd): the eleven
`world_sound_stream_*` keys absent on iOS
(resolving, reconnecting, offline/access-denied/
unavailable HTTP, blocked non-public/policy, no
playable URL, unsupported URL, error detail, status
wrapper) catalogued x11 verbatim (%1$d -> %1$lld,
%1$s -> %1$@; 6116 -> 6127, pre-existing entries
unchanged asserted), typed
`L10n.Shell.Sound.stream*` + allKeys.

`ParcelStreamMessageLabels` (ParcelAudioPolicy)
renders the templates with per-field English
degradation (blank or specifier-less templates fall
back; English byte-identical to Android). Wired:
`ParcelStreamStatusLabels.messageLabels` (default
English, existing constructions unchanged) and
Sound settings passes the in-app-locale templates;
`localizedStatusLabel` maps the controller's
non-public-endpoint and unsupported-URL blocked
reasons onto the localized generic messages (other
blocked/failed detail stays verbatim, blank keeps
could-not-play). The remaining messages
(resolving/reconnecting/HTTP/policy/no-playable/
error/status) are seam-ready: iOS has no
StreamPlayer status emitter producing them yet, so
no surface was invented. 4 XCTest
ParcelStreamMessageLabelsTests.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode.
