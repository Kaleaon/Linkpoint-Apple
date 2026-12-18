# Mirror cycle 741 (iOS)

Target (a): Apple 0e5d1b39..05f59f38 is the iOS origin
(s1501 UI-sound host entry, s1502 RegionHandoff host wiring —
already iOS, nothing to mirror back). Android
28ecb508..0eeddf93 carries three genuine deltas: gesture
picker loading-until-first-filter (iOS has no gesture asset
picker — GesturesSheet is a list surface, no counterpart to
wire), group-chat flush trigger / Telecom mic hold (no iOS
counterpart surface), and bug-reporter init IO deferral.

Landed: the bug-reporter init-IO deferral, translated to iOS
parameters. `AutoBugReporter.init` no longer reads the
previous-run session-context file or persists synchronously;
the launch breadcrumb is ring-only (`persist: false`, the
Android `recordBreadcrumbInternal(persist = false)` shape)
and load -> persist -> auto-upload run in order on the
existing serial diagnostics IO queue.
`loadPreviousRunContextIfNeeded()` claims the load exactly
once (`PreviousRunContextLoadPolicy`); `persistSessionContext`,
the `previousRunContext` getter, and
`attachPreviousRunContext` claim it synchronously first
(load-before-overwrite / load-before-consume), and consuming
the context blocks any late deferred load from resurrecting
it. The dedicated lock is held across the file read so a
concurrent persist waits instead of overwriting mid-read.

Verification: swift_balance via vectors.py import, replica
policy checks. UNVERIFIED-ON-APPLE (no Xcode here).

Gaps: UI-sound per-event call sites + scenePhase stopAll,
l10n, G-708-1/G-702-1 remain queued; gesture-picker loading
waits on an iOS gesture editor surface.
