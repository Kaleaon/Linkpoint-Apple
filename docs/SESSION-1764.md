# Session 1764 - sheet chrome caller wiring

CI: 66762ec5 (c917) Lint completed/failure, Swift
Lint + Appetize in progress; 9cf03185 (s1763) all
three completed/failure, standing class. Android
b4fcafab..98db7e43 ahead 1: BuildStudioCreateTab
extraction refactor only, no iOS contract.

Chunk: the c917 SheetChromeAdaptationPolicy had no
caller (verified by direct read; code search index
still shows 0 for the new symbols). SheetChromeModifier
now consumes it for every modal sheet / docked panel
using the shared chrome:

- plan from theme.layout.semanticLook; active =
  modal presentation (override ?? environment) and
  not embedded in a navigation stack, so docked
  panels read SYS and modal sheets read LCARS on
  sweep-desk packs (lcars/win95; cyberpunk chamfer
  excluded per c917).
- Elbow badge renders as a top safe-area inset bar
  at the plan header height (44 pt touch floor),
  primary capsule, onPrimary label, plan leading
  padding and title letter spacing, identifier
  sheet_elbow_badge. Non-sweep packs render no inset.
- Dismiss button label takes the plan action size
  (44 pt floor), pill fill on sweep-desk vs outlined
  rounded rect otherwise, plan border width, and
  foreground alpha from actionButtonAlpha(primary
  over surface) so translucent chrome still meets
  WCAG AA. Dismiss behaviour, placement, pane title
  and presentation contexts are unchanged.

3 XCTest (active mapping, canonical-look gating).
Per-palette desktopAdaptation tables and the
studio-plan wizard caller remain owed.
UNVERIFIED-ON-APPLE (Linux VM, no Xcode).
