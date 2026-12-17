# Mirror cycle 689 - iOS leg (origin)

Origin range c386ccaa..bfe802bf is session 1414's SwiftFormat
wrapArguments sweep: one commit, whitespace-only, Apple-internal
CI conformance. Nothing cross-platform to mirror. CI on
bfe802bf was still queued at cycle start (Lint 49952234137,
Swift Lint & Format 49952234116, Appetize 49952234238 pending).

This leg advances G-688-1 (LocalizedMessage action callbacks /
explicit OK-to-login dismissal):

- `LocalizedMessageAction.acknowledgeToLogin`: session-ended
  keys now carry an explicit acknowledgement action instead of
  `.none`.
- `LocalizedMessageBannerControls`: pure controls policy for
  the mounted banner. Retry (`common.retry`) keeps the notice
  until reconnect clears it; view dismisses the banner while
  the offer stays actionable in inventory, but has no catalog
  label key yet so the banner invents no copy for it; a
  session-ended alert gets exactly one explicit acknowledgement
  control, never acknowledgement plus a duplicate dismiss;
  transcript and unmapped notices stay dismiss-only until a
  transcript host adopts them.
- `ViewerNoticeBannerView`: optional host hooks `onRetry` and
  `onAcknowledgeToLogin` (existing mounts compile unchanged).
  Retry renders only when a host supplies the handler; the
  acknowledgement fires the host's return-to-login hook before
  dismissing the notice. 44 pt touch targets throughout.
- Three XCTest vectors pin the controls table.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

Catch-up G-689-1: host wiring for onRetry/onAcknowledgeToLogin
at the ConnectedView/DockedSessionHost mounts, a catalog label
key + host route for the inventory view action, the inline
transcript host, and CI/Appetize verdicts on bfe802bf and this
head.
