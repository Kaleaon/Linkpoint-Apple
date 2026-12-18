# Mirror cycle 760 — iOS leg (LANDED)

Date: 2026-12-18 ~16:50 CST. Lock clear (s1537 complete
c7cc4d6c; c756 landed s1536, c758 landed s1537 — oldest
remaining staged item was c759). Disk 57 GB above floor.

## Deltas audited
- Apple e5c9e55c..c7cc4d6c = s1535 WorldMovementPad l10n,
  s1536 Shell.Typed fix + c756 parcel-audio reopen,
  s1537 c758 toast coalesce. iOS origin, already present.
- Android c8901e5a..5070772f (12): quick-reply toast
  controller/arrival mapper/host, MCP connection block,
  gesture-picker test race, wall-clock test waits, Publish
  metadata. Genuine iOS slices queued (quick-reply toast
  host first); none duplicated here.

## Landed: c759 TypingPeerExpiryPolicy + wiring
Android 55f6db85 parity in iOS parameters: 20 s deadline
per TYPING_START, repeat start refreshes, deadline <= now
expires, stop / non-group message forgets, null UUID never
tracked, clear forgets all. SocialChatStore holds the
value-type policy beside typingPeers (main-actor ownership,
no lock), arms one sleep-until-earliest-deadline task, and
subtracts expired peers; login/disconnect/clear cancel it.
Background suspension can delay the wake — expiry is by
absolute deadline, so it applies on foreground. 5 XCTest,
pbxproj ids C759A10000000001-04.

Verified: swift_balance ([],0) x3 via vectors.py import,
python replica 5/5 PASS, no trailing whitespace.
UNVERIFIED-ON-APPLE (no Xcode on this VM).

## Queued
Quick-reply toast host/mapper slice (Android 7134a648 /
868c5647 / e9935c6d), MCP connection block, notecard
marker-base divergence 0xF700 vs Android 0x100000 +
append/remove API (neither base cemented), on-device proof.
