# Session 1630 - voice-participant sound-radar blips

CI: f93ff111 lint checks FAILURE (known debt), builds not yet reported at audit; 7a5c1e03 guardrails FAILURE, simulator/macOS/device/visionOS in progress; eb5b93b8 macOS + device SUCCESS, simulator FAILURE (WorldToolsAndMuteListTests:505 timing flake, see session 1629), visionOS infra FAILURE.

SoundRadarTracker.voiceGain now has its live caller. InWorldAudioEngine.soundRadarBlips takes the current VoiceParticipantRow list plus selfId: each speaking, unmuted, non-self participant is projected through the same computeSourcePose as spatial sounds, with voiceGain(level:) (Android 0.25 floor) as the input gain. Position comes from objectPositionProvider, which resolves the participant's avatar scene object by full id (an avatar object's full id is its agent id); a participant whose avatar is not in the scene gets no blip instead of a guessed azimuth. SessionBridge's spatial pose tick passes voiceStore.voiceParticipants and lifecycleStore.selfId; muted participants stay filtered by mutedIds in both the projection and the tracker.

Remaining non-baseline unwired: LibraryOutfitCopyPolicy x3 (needs the real AIS copy execution flow). Expected guardrails 1878 -> 1877, non-baseline 4 -> 3; ceiling unchanged.

UNVERIFIED-ON-APPLE (no Xcode; disk 50 GB below floor, in-memory only).
