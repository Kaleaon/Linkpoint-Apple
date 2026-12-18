# Mirror cycle 734 (iOS)

Apple `9b4b46b0..5ffc38f4` is session 1489's localized
biometric failure-reason categories (iOS origin, nothing to
re-mirror); session 1490 then landed localized RLVa blocked
notices (`6e46a23f`) with InventoryView/MapTabView passing
their environment locale and the touch/IM hosts as the
follow-up slice. Android `31b2cb6e..e9dc65ec` is Spotless,
release-lint, and a graphics-panel decomposition — no shell
contract to mirror.

This leg takes the session-1490 remainder: every remaining
RLVa blocked-notice host now passes its environment locale,
so live language switching reaches these notices instead of
the shipped English fallback:

- `WorldViewportHostView.touchBlockedNotice` — HUD touch
  (`@showhud`/`@touchhud`) and world touch (`@touchall`).
- `MessagesView` IM thread composer — send IM (`@sendim`).
- `ChatModernisation` detached conversation sheet — send IM.
- `AppContentDispatcher` radar send-IM failure reason.

All five call sites already held `@Environment(\.locale)`;
no new keys (session 1490 catalogued all seven notices in
11 locales) and no behaviour change beyond localization.
`receiveImBlockedNotice` still has no host consumer
(policy + tests only) — left as catch-up rather than
inventing a receive surface. One XCTest extended.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica verification).
