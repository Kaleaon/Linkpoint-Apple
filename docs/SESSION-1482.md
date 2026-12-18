# Session 1482 — @shownames nearby-chat host consumption

s1481 gated the radar under `@shownames=n` / `@shownametags=n`;
nearby (local) chat still rendered real sender names. This
session closes that remainder on the iOS shell:

- `RlvaUiGateDecision.chatSenderDisplayName` — pure policy:
  other residents anonymised to the caller's fallback while
  names are hidden; the signed-in resident's own lines and
  object senders keep their names (RLVa hides avatar names,
  not objects or self); empty names keep the fallback.
- `ChatScreenView` takes `hideResidentNames` as a value
  (default false), threaded through the local pane,
  transcript, and rows. The dispatcher passes the live
  `decide(store:).hideNames`, so no new environment
  requirement is imposed on other hosts.
- Gated surfaces: sender header + its VoiceOver label,
  mention banner + label, profile-sheet title (id
  resolution still uses the real name internally),
  VoiceOver announcement coalescer (anonymised at ingest,
  both sites), inline-link sender name (nil while hidden),
  and mention-completion candidates (suppressed entirely —
  completion would list the hidden names).
- Stored transcript, ids, and message text are untouched;
  lifting the lock restores names on the next render.

Not gated here (queued): 1:1 IM and group transcripts
(`SharedChatComponents`), nametags in the 3D view, and
`@showloc` telemetry/SLURL/minimap remainder.

Verification: swift_balance via vectors.py import, policy
replica, readback compare. UNVERIFIED-ON-APPLE (Linux VM,
no Xcode). iOS shell wiring of the s1481 decision; nothing
to mirror this cycle.
