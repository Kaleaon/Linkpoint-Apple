# Entity-qualified controls, status badges, radar markers — iOS (mirror cycle 477)

Android source: PR #182 merge `97ce9b90`, feature `87e497d6`
("feat(a11y): add inline entity-qualified controls, non-color status
badges, and geometric radar markers", 18 files +1430/−456), read in
HEAD form at `d92d55df` (delta `e8b0e834..d92d55df` also carries
#235 design-token codegen, #304 SSA shape save, #259 AISv3/COF —
not this leg's chunk; #235's palette growth is why Android HEAD
pins `Palettes.ALL` as both 56 and 62 in sibling tests, a defect
not copied: iOS still has 56 palettes × 17 packs = 952).

Credited prior iOS a11y cycles: 81 (map/radar summary + logo,
`MapRadarLogoAccessibility.swift`), 90 (accessible form controls +
live regions, `AccessibleControls.swift`, D90.1 44pt floor), plus
the heading/landmark/status-banner/filter-chip surfaces already in
that file. This leg extends those files; it does not re-land them.

## What landed

- `AccessibleControlsDefaults.formatEntityActionLabel` — spoken
  name always begins with the exact visible action label, then the
  entity ("Teleport, Maya Vance"; WCAG 2.2 SC 2.5.3 + 2.4.6).
  Wired live: `View.linkpointEntityActionLabel(action:entity:)`
  modifier and `AccessibleFilterChip(entityName:)` (visible text
  unchanged, 44pt floor already on the chip).
- `StatusBadgeTone` (5 tones, SF Symbol non-colour cue each),
  `StatusSemantics` (label/value pair = Android
  contentDescription + stateDescription), and
  `resolveStatusBadgeColors` (blend 0.35 neutral / 0.16 toned;
  text ≥ 4.5:1, icon/border ≥ 3.0:1 against surface and badge
  background; `ok`/`warn` from `theme.extra`). Unguarded so the
  952-combination sweep runs under SwiftPM `swift test`.
- `AccessibleStatusBadge` view: capsule, contrast-verified border,
  tone icon + text, one combined VoiceOver stop (label + value,
  `.isStaticText`). No call site migrated yet — surfaces adopt it
  as they touch status pills (gap G-477-1).
- Radar: `RadarMarkerKind` (friend = diamond, resident = circle,
  blocked = crossed square; blocked wins over friend),
  `RadarAccessibility.resolveMarkerKind`, `shapeLegendLabel`
  (Android legend sentence verbatim), and the friend/blocked
  breakdown suffix in `summarizeRadar` (friends exclude muted).
  `RadarAvatar.id` is optional; minimap markers carry no id, so
  the live minimap summary is unchanged until a surface supplies
  ids (gap G-477-2). Geometric marker drawing on the iOS radar
  canvas is not yet wired (gap G-477-3).

## Defects in the Android original, recorded not copied

1. Bare-suffix dedup: action "Remove Alice" + entity "ice" drops
   the qualification. iOS dedups only at a word boundary.
2. Placeholder handling: only "—" counted as a placeholder
   entity. iOS treats "—", "–", "-" alike.
3. Feature-commit radar suffix interpolated the breakdown list
   itself ("[1 friend, 1 blocked]"); HEAD fixed it with
   `joinToString` — iOS joins with ", " and pins no brackets.
4. Nearest-avatar name: the feature test asserted the summary
   mentions the nearest name; HEAD removed that (distance +
   bearing only). iOS matches HEAD — hide-names surfaces must
   not leak names through the summary.
5. Palette-count pins 56 vs 62 at Android HEAD (see above).

## Verification

`EntityStatusAccessibilityTests` (5 tests; radar test
UIKit-guarded because `MapRadarLogoAccessibility.swift` is
SwiftPM-excluded, runs in the Xcode simulator target). No
Xcode/swift on the writing VM — UNVERIFIED-ON-APPLE until the
Appetize/SwiftPM run on this head. Note the head this leg sits on
(`10c25663`) already had Appetize red on non-exhaustive
`ThemedToolChrome` switches (new NavChrome cases, #235 follow-up
owed) — not introduced or fixed by this leg.
