# Session 1540 — coalesce fold, protected-cap drop, compile fix

CI verdicts at audit: ce1c29b2 (1539) Lint workflows SUCCESS,
Swift Lint & Format FAILURE (SwiftFormat errors across many
pre-existing files, none in the toast files), Appetize FAILURE
— including a real SwiftPM compile error:
ParcelAudioStreamReopenPolicy.swift:22, a comment line missing
its `//` since session 1536. 90c084b0 Lint SUCCESS, Appetize
cancelled (superseded).

This session:
- Restores the missing `//` so the module compiles again.
- Coalesce fold (Android QuickReplyToastController parity):
  a coalesced arrival now updates the visible card (latest
  title/subtitle/body/timestamp), increments the new
  FloatingToastItem.messageCount, moves the card to the end,
  refreshes the coalesce window and the auto-dismiss timer
  (paused cards keep their pause). Card identity (id/target)
  is preserved so reply state and mark-read bookkeeping hold.
  The card shows a xN count when folded, and the VoiceOver
  announcement carries it too.
- Protected cap (Android droppedForProtectedCap parity):
  when every visible toast is paused (being answered), the
  new arrival's toast is dropped instead of evicting a paused
  card (previously the `?? 0` fallback evicted one anyway).
  lastToastAtByKey is now recorded only on actual presentation.

Tests: coalescing test updated for count + refreshed timer;
new fold order/expiry and protected-cap drop tests. Remaining
Android delta queued: 10s quick-reply TTL vs shared 6s, and
per-conversation (body-independent) DM/group fold keys.

Verification: swift_balance ([], 0) on all edited files via
vectors.py import, python replica PASS, readback after push.
UNVERIFIED-ON-APPLE (Linux, no Xcode).
