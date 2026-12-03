# Mirror cycle 81 — iOS leg: PR #7 + 1440e2c4 trio

**Target:** Android merge PR #7 (`ccfab4bf29f1f5ef7c60a421c876864b9e5deb2d`,
"Fix map tile grid semantics, radar spatial summary, and logo 200%
font scaling & reduced motion", 7 files) + the `1440e2c4` trio
(Theme.kt / ThemedToolChrome.kt / ThemeAndLayoutTest.kt), in the
trunk at `9caf359c`.

**Shas:** code remote `e61a7bf8904b8ece78e0b0ef2caf96615d495eea` (local
`acab366a0cdcf0c8b2ccea6826122c740f99765e`, tree
`660dccc5b1f463021eb3a19296fbdccd025b5bc6`, parent `1b98471e`)
→ record remote `da6cc001d9cb46dbc7dcba3c3a471e6e51e4e621` (local
`3dc7bbc5e53a402780a3081caf776a6ad62e1925`, tree
`4e6d3a17951861fd73705ef084110ec72ac5d07f`) → follow-up remote TBD
(local TBD, tree TBD). Remote Apple head was `1b98471e` (cycle-80
follow-up) at leg start; re-read fresh immediately before pushing.

## What landed

**Trio (Theme.swift):**
- `statusToken` surf2 pass in `buildLinkpointExtraColors` — ok/warn/
  info/badge enforced to 3.0 chrome against bg, surf, AND the
  elevated panel container surf2 (`surfaceContainerHigh`), sequential
  exactly as Android's `statusToken` (ensureMinContrastAgainstBoth
  over bg/surf, then ensureMinContrast over surf2). Cycle 80 recorded
  iOS as bg/surf-only; that gap is now closed.
- `onColorFor` — `LinkpointAccent` enum + `LinkpointTheme.onColor(for:)`
  mapping secondary→onSecondary, tertiary→onTertiary, error→onError,
  ok→onOk, warn→onWarn, info→onInfo, badge→onBadge, primary/custom→
  onPrimary. The sole existing onPrimary call site (AppearanceViews
  checkmark over primary) is already the matched case — no call-site
  fix was owed.
- No palette token values changed (the trio is builder-side, not
  token-side). V4 raw values stand: aero pri vs bg 2.11, solarpunk
  pri vs bg 2.49 (raw, below 3.0 — the builder lifts them).

**PR #7 a11y (NEW Linkpoint/MapRadarLogoAccessibility.swift, wired
in pbxproj as `...60155` build / `...60156` ref):**
- Map tile grid: `MapGridAccessibility` (verbatim strings, 5×5,
  centre "YOU" badge) + `MapTileGridView` (LazyVGrid, 5 fixed
  columns; tiles individually VoiceOver-hidden, the grid ONE
  image-role stop with the grid description; centre-tile reticle +
  YOU badge). No tile images invented — tiles render from a
  caller-supplied fill (theme surfaceContainerLow by default); real
  map-tile images arrive with the MapTiles port (O-U79-4).
- Radar spatial summary: `RadarAccessibility` (verbatim strings and
  math — 8-point compass, nearest + distance + bearing, never a
  bearing without a known self position) + `summarizeMinimap`
  adapter (avatar kinds only — ping pins / waypoint flag filtered
  out). Wired into the live surface: MinimapView's canvas
  accessibility label appends the summary.
- Logo lockup: `LinkpointLogoSpec` (verbatim strings, lockup font
  sizes from container width WITHOUT dividing by any scale factor,
  WCAG 4.5:1 lockup colours vs bg/surf) + `LinkpointLogoLockupView`
  (SwiftUI Text nodes, `@ScaledMetric` — grows with Dynamic Type,
  no fixed height, no clipping at 200%). LoginView's brand block
  uses the lockup colours + Full-variant semantics ("Linkpoint,
  SecondLife Communicator" as one image-role stop); the version line
  stays a separate text stop.
- Crystal defaults + semantics: `CrystalLoaderDefaults` ("Loading",
  static convergence 1.0), `LinkpointCrystalDefaults` ("Linkpoint
  crystal logo"), `TeleportCrystalHeroDefaults` ("Teleport transition
  progress"), `crystalImageSemantics` view modifier. Reduced motion
  is `UIAccessibility.isReduceMotion` (the iOS equivalent of
  Android's animatorDurationScale == 0). The crystal mark itself is
  NOT drawn on iOS yet (no CrystalGeometry port) — defaults +
  semantics only, honestly labelled.
- Friends/Radar rows: Android added role = Role.Button to clickable
  resident rows. SwiftUI Button already exposes the button trait —
  verified-already, no iOS change owed.

## Verification

Cycle-81 iOS vectors (`vectors.py`, fixed name, R9 added on top of
the cycle-78 R1–R6 regression + cycle-80 R7–R8): tree-mode **197/0/1
ALL PASS** (1 pending = R7.iosNoStatusToken, superseded by R9) /
landed-mode **193/1/2 at follow-up time** (the 1 failure is
R4.gitCleanExceptStaged — this doc's own uncommitted edit, cleared
by the follow-up commit; 2 pending = superseded R7 pin + follow-up
tree, which the post-push re-run closes; final count in STATE.md
session 480). R9 covers: PR #7 merge file list (+/− counts,
live API), trio reference blobs, Python mirrors of every pure
function (map description ×3, tiles 25/centre/corners, compass
12 cases, radar 6 vectors, lockup sizes/scaling/gates/descriptions),
source pins (LazyVGrid, hidden tiles, YOU badge, no fontScale
division, @ScaledMetric Text nodes, isReduceMotion, crystal
defaults, avatar-only radar adapter, both wirings), trio pins
(statusToken, onColorFor mapping ×8, no token drift, onPrimary
matched-only), lockup contrast across all 240 combinations ≥4.45,
V4 matrix (status vs surfaceContainerHigh ≥2.95, chip 90% pairings
≥2.95, translucent-surface text ≥4.45, secondary/tertiary ≥2.95,
void accents vs black ≥2.95), pbxproj wiring, balance scan.
No Xcode compile — Apple proof pending.

## Still open

- First Xcode build / Simulator / device login (standing).
- MapTileGridView has no host yet (no tile source on iOS; O-U79-4
  tile-host decision) — the grid is the tile surface for when the
  MapTiles port lands, not a fake fetch.
- Crystal mark drawing (CrystalGeometry port) — gates + semantics
  landed, the drawing itself is follow-up.
- iOS U-51 + cycle-51–64 + cycle-67 + cycle-69 staged pieces
  landing in order (PhotoTools/Poser untouched by this leg).
- Renderer remainder (Filament world view replacing ConnectedView);
  O-SD-1/O-SD-2; O-MS-1/O-MS-2; Vercel ingest deploy; F383.2 base
  half; U-67 IN PROGRESS.
