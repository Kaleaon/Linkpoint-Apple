# Mirror cycle 1097 — iOS leg

Android f70d9cb0..8dfd313f is one test-only commit
(border-clamp expectation); s1997 landed its themed-surface
policy as a9be9199 mid-leg and is not duplicated. Apple
167a4de7..a7f42400 is s1996 fileExporter-cancel, origin
audited. This leg advances the queued PipBoy rail host.

## Landed

- `CompressedRailItemLayoutPolicy.pipBoyTelemetryPlacement`
  (rail / bottomBar / hidden): keyboard hides telemetry
  (existing pipBoyTelemetryVisible rule), otherwise the
  c1094 dock solver decides. Merged-header and
  single-line-header forced-dock arms are false -- iOS has
  neither host yet; they will feed this verdict.
- `PipBoyConsoleShellView` measures its safe-area-bounded
  height with GeometryReader, feeds height minus rail
  padding, the shell text scale, tab count, base gap 4 and
  divider 1.5 to the verdict. Docked: divider + stacked
  TAB/BAL/STAT cells in the rail
  (`shell_pipboy_rail_telemetry`, Android identifier).
  Bottom bar renders only on `.bottomBar`, so telemetry
  never appears twice and never vanishes except under the
  keyboard.
- XCTest placement vectors reusing the c1094 dock heights.

## Flagged / owed

- Android rail cells are POS/LINK-gauge/L$/CRT from the
  session; the iOS shell context has no position or link
  telemetry producer, so the rail shows the existing
  TAB/BAL/STAT cells instead of invented values. POS/LINK
  producer + CRT cell owed; the 168 pt budget (4 cells)
  is therefore conservative for 3 cells.
- Rail is not scrollable on iOS (Android
  ScrollableShellRail); the solver only docks when no
  scroll is required, so this cannot overflow by verdict,
  but a scrollable rail / overflow chevron is still owed.
- UNVERIFIED-ON-APPLE (no Xcode here).
