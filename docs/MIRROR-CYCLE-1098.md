# Mirror cycle 1098 — iOS leg

Android `8dfd313f..54da1823` (26 commits, mostly merges/test
harness). Genuine delta taken: `d98fc7a6` — focusable-header
focus ring delegates to `LocalFocusRingShape` / `look.tileShape`
when no explicit shape is given (Brutalist rectangle, LCARS
inherits tileShape); the compact 4 dp shape is now an explicit
opt-out only. Terrain-sculpt tokens (`531cadf6`) have no iOS
host yet (recorded by session 1998); ellipsize/segmented arms
remain queued.

## iOS translation

- `FocusRingPolicy.headerFocusCornerRadius(layoutCornerSmall:
  explicitOverride:)` — no override delegates to the pack's
  `cornerSmall` (sharp packs Metro/Press/Winamp/Win95 get a
  rectangular ring, LCARS 12 pt); explicit finite override
  wins (`compactHeaderCornerRadius` = 4, Android's opt-out);
  non-finite override ignored, negative clamped to 0,
  non-finite layout falls back to the previous 8 pt default.
- `ThemedToolPanel.titleText` (the only iOS
  `linkpointFocusableHeader` call site) now passes that shape
  instead of the fixed 8 pt convenience default.
- XCTest: delegation across every layout pack, compact
  override, sanitisation.

The ring is an inset overlay (`strokeBorder`), so inheriting
a large tile radius cannot clip title glyphs — the concern
behind Android's old compact default does not apply here.

UNVERIFIED-ON-APPLE (no Xcode on this VM).
