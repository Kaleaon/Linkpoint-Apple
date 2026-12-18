# Session 1539 — stale quick-reply toast suppression

CI verdicts at audit: 90c084b0 (1538 ratchet) Lint SUCCESS
(guardrails behind the policy step pass), Appetize pending;
93ffe25a (c760) Lint FAILURE (fixed by 1538), Swift pending,
Appetize cancelled.

Queued chunk was the quick-reply toast host slice (Android
7134a648 controller / 868c5647 arrival mapper / e9935c6d host).
Audit: iOS already has the host — FloatingToastItem quick-reply
cards, NotificationPresentationCoordinator enqueue/coalesce/cap,
NotificationPresentationViews reply field with pause-on-expand,
SocialChatStore arrival wiring filtering outgoing/history. The
genuine gap against Android QuickReplyToastPolicy was stale
suppression: a live arrival carrying an old timestamp (history
replay after reconnect, not in the restored-history id set)
still popped a toast.

This session wires Android's STALE_MESSAGE_MS rule into both
onLiveDirectMessage and onLiveGroupMessage:
quickReplyStaleMessageMs = 30_000 and
isStaleQuickReplyArrival(timestampMs:nowMs:) — age strictly
greater than the window suppresses, exactly-at-boundary stays
live, a future timestamp is clock skew, and a non-positive
(unknown) timestamp never suppresses. The two existing
synthetic-timestamp tests now inject clockMs so their arrivals
are live under the guard; one new XCTest covers stale DM/group,
boundary, skew, and unknown. No new file, no pbxproj or
baseline change. Remaining Android deltas queued: coalesce
fold updating body/count/expiry, protected-cap drop instead of
evicting a paused toast, 10s quick-reply TTL vs shared 6s.

Verification: swift_balance ([], 0) on both edited files via
vectors.py import, python replica of the boundary rule PASS,
readback after push. UNVERIFIED-ON-APPLE (Linux, no Xcode).
