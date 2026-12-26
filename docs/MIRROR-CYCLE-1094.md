# Mirror cycle 1094 (iOS) - PipBoy telemetry dock

Apple 7a0835fb..be6cbc47 is s1992 only: the
fit-rail four-pass solver (SheetPaneTitlePolicy
+104 test lines, SESSION-1992). Android
1f153b9a..43fa147f is one test-only commit
(43fa147f, ShapeSaveAndBakeStatusTest settle),
no iOS contract. This leg takes the queued
888cdd06 caller the solver owed: PipBoy
telemetry dock + chrome budget
(ShellRailFitSolver.kt read live at 43fa147f;
iOS code search dockTelemetry/
PipBoyRailChromeBudget 0 at be6cbc47).

Landed in SheetPaneTitlePolicy.swift, iOS
parameters (points, single window, host feeds
safe-area-bounded measured height + effective
text scale; item count explicit, no invented
ALL_ITEMS default):

- pipBoyRailChromeBudget verbatim: PIP-OS
  label 28 pt font-scaled, telemetry 168 pt
  font-scaled + divider + 2 gaps when docked,
  merged header +48 pt compact header, extra
  divider/gap accounting per arm; base == min
  header always (pass 3 can never shrink it).
- shouldDockPipBoyTelemetryInRail: no start
  rail never docks, unmeasured (non-finite)
  height docks (Android unspecified arm),
  otherwise dock only when the docked budget
  solves at 48 pt items without scroll.
- pipBoyTelemetryDockedInRail caller arm:
  merged or single-line-collapsed header
  forces the dock; otherwise solver decides.
- 6 XCTest (budget arms, font scale, garbage,
  solver dock/scroll boundary 720/600,
  1.5x 900/850, forced arms).

Defects flagged, not copied: Android floors
gap/divider at 0 only, so NaN would poison
its budget (iOS resolves garbage to 0, as the
solver does); PipBoy header/telemetry scale
without ceil while Terminal's nav header
ceils (kept verbatim). Host wiring (PipBoy
rail host consuming the dock verdict +
budget, overflow-chevron host) still owed.
UNVERIFIED-ON-APPLE (no Xcode here).
