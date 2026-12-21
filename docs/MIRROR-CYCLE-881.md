# Mirror cycle 881 (iOS): Auto-Pilot stop messages

Origin: Android 766da95b "feat(i18n): localize
Auto-Pilot stop system messages" (the genuine delta in
8477cc33..766da95b; the rest of that range and
766da95b..05bc7f29 are CI/guardrail merges). Apple
7c452a39..6bec252e is s1718 AO/worn/cache i18n,
contract out, not duplicated.

Android stop sites (floating chip, People hub banner,
radar banner, /stop slash) posted raw English
"Auto-Pilot stopped" and a follow stop posted
"Stopped following". They now resolve the existing
`world_chat_status_autopilot_stopped` and the new
`social_people_stopped_following` (x11).

iOS audit: the /stop slash notice already resolves the
autopilot-stopped key x11 (SlashCommandNoticePolicy),
and the radar follow toggle already posts the named
`shell.radar.stopped_following` message in the in-app
locale. The genuine gap was the single-window radar
banner: its Stop tap (44 pt touch target) stopped
Auto-Pilot silently, with no system/status message.

Landed in iOS parameters (touch, single window, safe
areas; never a macOS copy):

- Catalog `social_people_stopped_following` x11
  verbatim from Android @766da95b (6155 -> 6156 keys,
  pre-existing entries unchanged asserted).
- Typed `L10n.Shell.Radar.peopleStoppedFollowing`
  plus allKeys.
- `AutoPilotStopMessageLabels` seam in
  SlashCommandNoticePolicy.swift: both stop messages
  with per-field English degradation (blank/raw-key).
- Radar banner Stop now posts the localized
  autopilot-stopped message to the status banner in
  the in-app locale. The follow toggle keeps its
  named message; the unnamed follow label is the seam
  for stop surfaces without a resident name.
- 3 XCTest in SlashCommandNoticePolicyTests.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox).
Catch-up unchanged: visibility setting surface
(hideAll default owed c880), SharedMedia guard,
typing-AO, saved-outfit, TrustedGridDomains,
side-pane, on-device.
