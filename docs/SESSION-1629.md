# Session 1629 — unwired-symbol wiring (3 of 7)

CI eb5b93b8: guardrails 1880>1874, 6 non-baseline; mirror c809 7a5c1e03 added ParcelStreamStatusLabels.english (1881, 7 non-baseline). Simulator eb5b93b8 sole test failure WorldToolsAndMuteListTests:505 timedOut != confirmed (timing-sensitive sync-wait; not touched here). This session:

- ParcelStreamStatusLabels.english deleted with the localizedStatusLabel default: the live SoundSettingsView caller passes locale-resolved labels and tests pass explicit labels, so the English default was dead code.
- MapSearchTeleportPolicy.slashTeleportNotStarted deleted: NavigationCoordinator already routes the not-started case through the localized slashNotice(.teleportRegionNotStarted); the English string was superseded.
- EndpointSecurityPolicy.isParcelMediaUrlAllowed now has a live non-policy caller: ParcelAudioPlayerController re-checks the media-only ATS cleartext scope at the playback gate (same http + non-local condition as ParcelStreamUrlValidation; local OpenSim exempt).

Remaining non-baseline: LibraryOutfitCopyPolicy x3 (needs the real AIS copy execution flow) and SoundRadarTracker.voiceGain (caller-side pose input; voice-participant positions not yet plumbed, so no honest live caller exists yet). Expected guardrails 1881 -> 1878, non-baseline 7 -> 4; ceiling unchanged.

UNVERIFIED-ON-APPLE (no Xcode; disk 50 GB below floor, in-memory only).
