# Mirror cycle 706 (iOS) — RLVa share confirm feedback

Newest landings identified first: Apple
`24e656b0..a0d7bff4` is s1440 SwiftFormat conformance
+ s1441 Pencil hover reticle host — own-platform iOS
work, nothing to mirror back. Android
`b3fb4308..db400e9c` is the RLVa share re-check at
chat-drop confirm (8e98a81c + Spotless 19db4ed9) and
the open-thread IM TalkBack announcer (db400e9c).

iOS already carries both behaviours: the IM announcer
host landed in s1438 (identity-bound
`ConversationAnnouncerIdentity(kind: .im)`), and the
confirm-time RLVa re-check landed in s1439 — except
the iOS re-check silently returned, where Android
shows the reason. This cycle mirrors that feedback
half only, no duplicate announcer or re-check:

- `CockpitDragDropPolicy.rlvaShareRestrictedReason`
  carries Android's exact
  `RLVA_SHARE_RESTRICTED_REASON` text (no localized
  key exists for it in the catalog).
- `confirmShareBlockedReason(restrictions:)` returns
  that reason only when the live restrictions block
  sharing; a disabled RLVa store maps to allow-all,
  so it never blocks, and other verbs' restrictions
  never block a share confirm.
- `MessagesView.confirmPendingShare()` now sets the
  existing `shareError` alert state with the reason
  instead of returning silently; the give verb is
  still never sent under a restriction that arrived
  while the confirm alert was up.
- XCTest mirrors Android's
  `shareConfirmRlvaGateBlocksOnlyWhenEnabledAndRestricted`
  in iOS terms (blocked / unrestricted / other-verbs).

Still queued (G-702-1 remainder): texture apply on a
picked modifiable face, landmark insertion (payload
target data), Pencil squeeze primary action
(context-menu host), Xcode/VoiceOver proof.

UNVERIFIED-ON-APPLE (no Xcode here).
