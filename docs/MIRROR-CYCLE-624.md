# Mirror cycle 624 (iOS leg)

Origin delta d8a038ab..2883ba3e is one Apple-internal commit (s1315):
unpack verify-deadline wiring + GridWeb orphan reconcile. Test/timing
policy only; nothing to mirror to other platforms.

Fallback Appetize layer (run 49563366397 on d8a038ab): fix stale test
needles after localization and a capability-gate test loop bug.

- ScaledSceneMetalTargetPolicyTests.testCapabilityGate looped
  (supported=!broken, broken) so its second case was the enabled
  combination yet asserted disabled. Now enumerates the three
  disabled combinations explicitly.
- ParcelAudioPolicyTests needle updated to
  L10n.Shell.Sound.parcelMediaStream (SoundSettingsView label).
- MotionAndShadowSharedControlsPolicyTests needles updated to
  motion.tick_state_value, shell.motion.own_avatar_is_never_predicted,
  and shell.spot_shadow.spot_shadow_maps_in_use (LocalizedStringKey).

UNVERIFIED-ON-APPLE (no Xcode). Remaining Appetize layers:
HttpResponseCap timeout x2, localization Text 45>35,
NavigationCoordinator:958 (macOS job), XCFramework/SwiftFormat.
