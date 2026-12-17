# Session 1415 — G-689-1 banner host wiring

CI on bfe802bf / 214f6f2f was still queued at session time
(bfe802bf Appetize cancelled as superseded); no new failure
layer to land against.

Landed the G-689-1 host wiring left by mirror cycle 689:
both `ViewerNoticeBannerView` mounts (docked window root in
`LinkpointApp`, `DockedNoticesPanelHost`) now pass
`onRetry` and `onAcknowledgeToLogin`. Retry routes through
the new `SessionLifecycleStore.retryViewerNotice()`, which
uses the same verb order as the c646 recovery banner (base
retry verb first, `reconnectSession` fallback) and leaves
the notice up until reconnect clears it. Acknowledging a
session-ended alert routes through `logout()`, returning to
login; the banner then dismisses the notice.

Still owed (G-689-1 remainder): catalog label key + host
route for the inventory view action, inline transcript host,
CI/Appetize verdicts on 214f6f2f and this commit.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
