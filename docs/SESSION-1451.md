# Session 1451 -- G-698-1 retained-chat strip + sheet

CI verdicts first: cb9a08cf (session 1450) Lint
50077663611 + Swift Lint & Format 50077663606 SUCCESS;
Appetize 50077663494 still in progress at session start.
a7d88ece (session 1449) Appetize 50075219563 FAILURE
final -- the known Appetize layers, no new sole error.

Chunk: the retained-chat strip queued since cycle 698/710.
The login disconnect banner passed `hasRetainedChat:
false`, so an ordinary drop never offered the chat from
before it, and `resetForLogout` cleared the live entries
with nothing retained. Android keeps live local/IM/group
lines across the drop (`hasRetainedLiveChat`,
`PostDisconnectChatSheet`), ignores stored history, and
clears on dismiss/account switch.

- Policy: `RetainedChatLine` / `RetainedChatSnapshot` +
  `retainedChatSnapshot(lines:)` -- chronological across
  local/IM/group, blank lines dropped, same-timestamp
  ties by channel then entry id, newest 500 kept (shell
  cap; the persisted chat log keeps the full record).
  Identity carries the channel, since entry ids repeat
  across channels.
- Store: `SocialChatStore.captureRetainedChatSnapshot()`
  runs at the top of `resetForLogout`, before the entries
  clear, mapping only non-history local/group lines (IM
  under the same `!SWIFT_PACKAGE` gate as its storage).
  An empty capture clears any older snapshot, so a later
  disconnect never resurrects an earlier one.
  `clearRetainedChat()` drops it with the notice.
- Host: LoginView passes the real retained state into
  `disconnectBannerActions` (kicked stays acknowledge-only
  with no strip, per cycle 710), shows a localized
  View-chat strip (`login_disconnect_view_chat`, matching
  Android's test tag) under the banner, and opens a
  read-only chronological sheet -- no composer;
  reconnecting is the way back in. Dismiss/acknowledge
  clears the snapshot with the notice.
- Localization: 1 new `session.disconnect.view_chat` key
  x 11 locales (xcstrings 3386 -> 3387) + typed
  `L10n.Session` accessor; coreKeys 394 -> 395. Channel
  tags in the sheet (Local/IM/Group) are literals for
  now, like the chat-log history empty states.

Catch-up: account-switch clear (Android clears retained
chat when the login name changes to a different resident;
here the snapshot survives until dismiss/next capture,
but only ever renders beside its own notice), localized
channel tags, bridge feeding of the disconnect notice
itself (no production caller of
`recordUnexpectedDisconnectNotice` yet -- the banner
seam predates this session), on-device VoiceOver check.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, a Python replica of the
snapshot ordering, xcstrings JSON + locale-parity
asserts, and CI on the landed head. Next: Appetize
verdict cb9a08cf + this head, G-702-1 texture/landmark,
G-693-1 renderer host, G-689-1 inline transcript,
G-694-1 staged-file deletion host, G-701-1
BuyLand/SellLand, burst #1546, on-device Face ID.
