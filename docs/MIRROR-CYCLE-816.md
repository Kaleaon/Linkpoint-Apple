# Mirror cycle 816 (iOS leg)

Android fda2e712..e2a1a1ba (2): 744f3da9 ellipsis/cache +
bug-report plurals queued; taken e2a1a1ba PiP TalkBack
announcement. Apple head 594f5276 at land (s1638 plural
fix); staged by the c816 leg under the s1638 lock, landed
session 1639.

Landed: `PictureInPictureAnnouncementLabels` (english /
localized / announcement with blank+raw-key degrade) +
`PictureInPictureAnnouncementTracker` (initial observation
silent, exactly once per flip, reset on teardown) appended
to PictureInPicturePolicy.swift; typed
`L10n.Shell.Pip.announcementEntered/Exited` + allKeys +
Shell.allKeys; catalog `shell.pip.announcement_*` +2 keys
x11 verbatim Android (4760 -> 4762, pre-existing unchanged,
sorted); WorldViewportHostView observes Session transitions
(initial silent on appear, polite VoiceOver post via
LinkpointAccessibilityAnnouncer at the didStop transition,
reset on disappear, labels in the in-app locale at
transition time); 6 XCTest.

Note: `Session.didStart()` still has no live caller (no
sample-buffer source yet, eligibility gate unchanged), so
the entered announcement fires when that feed lands and
didStart is wired; the exited path is live via
syncPictureInPictureEligibility. No fake caller added.

Catch-up: 744f3da9 plurals/ellipsis; Traveller fallback
(no iOS surface); capture-dialog/mic slices; cache-status
16/20 remainder; local-region 3; on-device.

UNVERIFIED-ON-APPLE (no Xcode here).
