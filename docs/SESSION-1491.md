# Session 1491 — `@recvim=n` notice host (iOS)

CI on the parent head (`baa9051d`, cycle 734) and on
`6e46a23f` (session 1490): Lint workflows success;
Swift Lint & Format and Appetize package failure —
the pre-existing SwiftFormat / XCFramework +
guardrails pattern, nothing new introduced by either
commit evident.

## Gap

Session 1475 suppresses incoming 1:1 IMs at first
sight under `@recvim=n`, and session 1490 catalogued
the blocked-receive notice in all 11 locales, but
`receiveImBlockedNotice` had no host consumer (cycle
734 catch-up): the user saw silence with no
explanation, unlike every other RLVa lock, which
explains itself at its surface.

## Change

- `MessagesView` computes the global notice
  (`senderId: nil`, environment locale) and passes it
  to `ImConversationListView`, which shows a lock
  banner section at the top of the list while the
  lock stands (`messages_recvim_blocked_banner`).
  The global form is honest even with per-sender
  exceptions: receiving is blocked in general, and
  the exceptions are named by their absence in the
  thread form below.
- `ImThreadDetailView` and the detached conversation
  sheet compute the per-partner notice
  (`senderId: partnerId`, environment locale) and
  show a banner row above the composer
  (`im_recvim_blocked_banner` /
  `detached_im_recvim_blocked_banner`). A per-sender
  `@recvim:<uuid>=add` exception partner gets no
  banner, so the notice never claims a block that
  does not apply to that thread. Group/conference
  sessions are untouched: `@recvim` gates 1:1 IMs
  only, matching the session-1475 suppression scope.
- No suppression behaviour changes: display only.
  Emergency clear/disable remain ungated, as with
  every RLVa surface.

## Tests

`testLocalizedBlockedNoticeKeys` extended: the
receive notice with a locale resolves through the
catalog key, a per-sender exception stays nil even
with a locale passed, and the global form stays
non-nil alongside the exception.

UNVERIFIED-ON-APPLE: no Xcode on this Linux VM;
verified by Swift balance scan, a Python replica of
the notice/exception logic, and readback of the
pushed blobs. On-device VoiceOver/banner layout
proof is still owed.

## Catch-up

Bounded-stores remainder (AutoBugReporter bound,
AssetCacheManager registration, DeviceTier
constrained propagation, MobileMaterialCompiler),
tier-1 l10n audit, `@tplure` offer surface,
G-702-1, G-715-1 remainder, G-701-1 SellLand,
burst #1546, on-device.
