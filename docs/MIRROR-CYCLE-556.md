# Mirror cycle 556 (iOS) — D627 Appendix C.8 head-tracked spatial-audio status contract

Design→app: linkpoint-design D627 (dccbfb197, Appendix C.8), itself the
intake of Android PR #568 (merge 44ab1157). iOS c553 bb036bd5 already
landed the spatial-audio policy; this cycle fills only the D627 delta,
in iOS parameters (touch, single-window, safe areas, strict lifecycle;
CMHeadphoneMotionManager + AVAudioEnvironmentNode HRTFHQ — no Android
Spatializer copy, no macOS copy).

Delta landed in `HeadTrackedSpatialAudioPolicy` (+ tests, no new files):

- Active is a derived six-gate AND (`Status.Gate`): OS, preference,
  available (HRTFHQ environment), system-enabled (system spatial +
  motion authorization, probe-supplied — never asserted unverifiably),
  head tracker, multichannel (headphone/multichannel route).
- Route chip beside the switch: `5.1 SPATIALIZER` when active,
  `STEREO FALLBACK` otherwise.
- Every summary ends "Object sounds only — voice is not rerouted";
  voice keeps its separate WebRTC path (`voiceRerouted = false`).
- Polite atomic live region in iOS form: VoiceOver announcement
  descriptor (polite only, no assertive case), deduped on no change.
- Hot-swap crossfades (250 ms constant-power gains), voices preserved,
  never restarted.
- Summary precedence pinned: unsupported → off-earbuds-ready → off →
  active → system-off → waiting.

UNVERIFIED-ON-APPLE (no Xcode here; Appetize owed). Live wiring still
owed (G-553-1): AVAudioEnvironmentNode HRTFHQ + motion/system probes +
settings toggle with chip/announcement in the real Settings surface;
no iOS in-world sound backend yet.
