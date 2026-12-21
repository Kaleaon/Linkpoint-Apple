# Session 1689 - Gestures quick-play sheet mount

Apple head unchanged fb74c3d5 (mirror c855 Mini-Map
mount); CI fb74c3d5/fa67f05e Swift Lint + ShellCheck
failure class, Appetize pending/cancelled. Android
eb3506e4..31c40108 is one verify-fix commit (gestures
modifier order, plurals ignores, test pins) with no
iOS contract.

Landed the queued quick-play sheet behind the s1688
labels: WorldGesturesQuickPlayView (active + inventory
sections, play, activate/deactivate, Open Gestures
manager presenting GesturesView) is now what the
world host gestures sheet presents, matching Android
WorldGesturesSheet. The gestures-enabled master
toggle persists under Android's gestures_enabled key
(default on); while off the muted banner shows and
sheet playback is disabled. Row/section decisions are
the pure WorldGesturesQuickPlayPolicy with XCTest
coverage. Chat-trigger suppression on mute is not
wired to SocialChatStore yet, and manager playback is
not gated; both disclosed, not faked.

UNVERIFIED-ON-APPLE (no Xcode here).
