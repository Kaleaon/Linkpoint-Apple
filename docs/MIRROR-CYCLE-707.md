# Mirror cycle 707 — iOS leg

Android `db400e9c..b7d4350c`: in-thread IM switcher
strip (plus a test-ceiling trim). iOS already carries
the in-thread switcher for both IM threads
(`im_thread_switcher`, G-698-1) and group threads
(`group_thread_switcher`), each hiding for a lone
entry — Android is catching up to iOS here. The
Android strip also lists conferences and honours a
chips look on the list strip; iOS has no conference
model in `SocialChatStore` and no chips look, so
neither translates. Apple `0fe9bcfd..0eed4124` is
session 1442 (SwiftFormat fixes + commerce Escape
host), own-platform, nothing to re-mirror. Session
1443 then landed the Pencil squeeze host
(`04bd367a`) while this leg identified the delta.

Landed instead: the G-702-1 remainder, Pencil
double-tap. `CockpitPencilDoubleTapHost` rides a
UIKit `UIPencilInteraction` in the background
(hit-testing off, touch/drag/VoiceOver untouched)
behind the existing unconditional
`cockpitPencilPrimaryHost()`, so the world
viewport's squeeze wiring gains double-tap with no
call-site change: double-tap opens the selected
pick's Inspect sheet, no pick or Zen is a no-op.
It fires only when the user's system double-tap
preference is `.showContextualPalette` (iOS 17.5+;
earlier preferences have no contextual case and
are never overridden), through the cycle-702
rising-edge policy. Both the legacy
`pencilInteractionDidTap` and the iOS 17.5
`didReceiveTap` delegate forms are implemented;
the system calls one per OS version.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode;
verified by swift_balance, exact anchors, and CI
on the landed head. On-device check owed: whether
`UIPencilInteraction` delivers double-tap to a
non-hit-testing background view on Pencil 2 / Pro
hardware — if not, the host is inert, never a
touch regression.
