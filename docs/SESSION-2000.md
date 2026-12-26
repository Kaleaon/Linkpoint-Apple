# Session 2000 - chat composer chrome collapses below 680

CI e04fde87 + 285ee6dc: all completed/failure standing
(Appetize skipped). Android cdf361c4..15db9287 ahead 1:
chat composer chrome collapses below 680 dp (Press
412 dp input was squeezed to 27 dp because the adaptive
bar only collapsed below the 400 dp default), plus
Phototools pinned-footer spacing listSpacing ->
compactSpacing.

Taken: the 680 breakpoint. iOS audit at e04fde87:
WorldChatBar always showed history + range pill +
channel badge + input (no minimum width) + send inside
maxWidth 680 — the same squeeze class, no compact
verdict anywhere (code-search AdaptiveComposer 0).

Landed:

- `AdaptiveComposerPolicy` in WorldChatBarGeometry.swift:
  Android defaults verbatim (400 threshold, 1.3 font
  scale, 160 min input) + chatComposer 680 breakpoint;
  `isCompactSpace` / `chatComposerIsCompact` pure
  verdicts, non-finite never collapses.
- WorldChatBar host: measured row width (background
  GeometryReader) + shell `linkpointTextScale`; channel
  badge (decorative, accessibility-hidden) yields when
  compact; input gains the 160 pt minimum width. Range
  toggle stays inline — iOS has no overflow host for it
  yet, flagged, not invented.
- XCTest: 412/679/680/1024, unmeasured 0, default 400
  strict-below, font-scale 1.25/1.3/1.5, NaN.

Not taken: Phototools footer compactSpacing — no iOS
Phototools drawer host and no compactSpacing token yet;
queued with the drawer host. Dynamic Type on top of the
shell scale is not counted in the font-scale arm.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
