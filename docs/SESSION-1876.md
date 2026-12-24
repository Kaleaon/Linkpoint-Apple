# Session 1876 (iOS)

- CI: a8fa5a0d Lint failure (standing), Swift Lint and
  Appetize pending; da0c55c3 Lint failure, Appetize
  cancelled, Swift Lint queued. Android head unchanged
  at 4e1a8ef9 since s1875 — no new contract to mirror.
- Chunk: diagnostics ARC caller feed, the catch-up
  cycle 1003 left open. Audit @a8fa5a0d: arcSummary was
  fed by no caller, so the section always showed its
  unavailable row; both LinkpointApp hosts and
  HelpAndAboutView already hold RenderingSettingsStore,
  and the login host correctly feeds nothing.
- Landed: RenderingSettingsStore.diagnosticsArcSummary()
  (latest published snapshot + resolved self report +
  effective ceiling; nil with no snapshot),
  DiagnosticsArcHostSnapshot connected gate (a
  disconnected snapshot yields nil even with a cached
  self report), BugReportsView arcSummaryProvider
  computed once on appear and on the explicit refresh
  tap only — never in body, never polled — wired from
  the settings hub, the session tool sheet, and Help &
  About. 3 XCTest Session1876DiagnosticsArcFeedTests.
- UNVERIFIED-ON-APPLE (no Xcode on this VM); disk
  below the 55 GB floor, source-only, no downloads.
