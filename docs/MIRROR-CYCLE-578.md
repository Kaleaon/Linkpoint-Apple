# Mirror cycle 578 — iOS leg

Target: design->app follow-up D645 / DESIGN_LANGUAGE
Appendix C.17 (ledger row 697): shells show SimStats
age+source, stale figures with last-update date and NO
ok/live colour, loading/empty/error/stale four distinct
state-block states.

## Audit (head 800671c0)
Cycle 567 landed empty/loading/error/offline state kit and
SimStats isLive + bare "Stale" snapshot marker; cycle 577
added NOTICES/PROFILE content. Against C.17 the gaps were:
no .stale state-block kind, no age text, no named source,
no last-update date, no ok-colour rule.

## Gap filled (policy level, iOS parameters)
- StateBlockKind.stale: distinct symbol
  (clock.arrow.circlepath), identifier, polite announcement;
  offline kept separate.
- SimStatsFreshnessPlan: live (age+source, ok role),
  stale (last-update date, muted role by construction,
  figures labelled history, .stale block), neverReceived
  (empty block, muted). Missing date text falls back to
  age so last-update is never omitted.
- formatSnapshotWithFreshness extends the copyable snapshot.
- iOS: VoiceOver status line not colour alone, 44pt,
  single-window, safe areas; no macOS shell code.

## Verification
swift_balance ([],0) both Swift files (vectors.py import,
targeted); python replica of freshness decisions PASS.
UNVERIFIED-ON-APPLE (no Xcode); Appetize owed.

## Catch-ups
- G-578-1 live wiring: Diagnostics SwiftUI consumes the
  plan (TimelineView age tick while scene active, locale
  last-update formatting, muted stale tiles, state blocks);
  joins G-567-1/G-577-1.
- G-578-2 Xcode/Appetize verdict on this head.
