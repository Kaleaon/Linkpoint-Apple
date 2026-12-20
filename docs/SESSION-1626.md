# Session 1626 — encapsulate internal-only policy symbols

CI: 5caa04c8 checks still queued at audit; c3a609af guardrails listed
29 unwired symbols not in baseline (1903 > 1874). Ten of them are not
dead code awaiting a caller — they are implementation details only
used inside their own policy:

- ChatLogChannelLabelPolicy.allChannelsKey / allCountKey /
  englishFallback (used by chipTitle/selectedLabel/resolve; tests now
  assert via the literal catalog keys).
- SoundRadarTracker tuning constants maxRadarBlips, oneShotDecayMs,
  loopDecayMs, voiceDecayMs, minVoiceLevel, minVisibleIntensity
  (init defaults and update/voiceGain internals). voiceGain stays
  public: it is the documented input for the pending voice-blip
  caller once participant positions are plumbed.
- EndpointSecurityPolicy.isTrustedGridHost (internal to
  isParcelMediaUrlAllowed).

Made private, so the reachability guardrail (which extracts
non-private symbols) stops counting them: expected unwired
1903 -> 1893, non-baseline 29 -> 19. Ceiling unchanged, no fake
callers. Remaining 19 need real surfaces: LandExperiences list UI
(13), LibraryOutfitCopy execution (3), EndpointSecurity
isParcelMediaUrlAllowed direct non-policy caller (1),
MapSearchTeleport slashTeleportNotStarted (1), SoundRadar voiceGain
(1, voice positions).

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode; disk 50 GB below
floor, in-memory only).
