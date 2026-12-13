# Mirror cycle 544 — iOS leg

Android PR #345 "Wire semantic look primitives and sync
canonical layout tokens" (merge `c13261d7`, head
`03a2ce76`, base `391adaa4`, 15 files): `ThemedCard` /
`ThemedContentColumn` consume `ResolvedLook` card, measure
and list-spacing tokens across the hub screens; the
segmented sub-view bar dispatches on `look.seg`
(FILL/PIVOT/TEXT) instead of `navChrome`; chat thread
switcher strips gate on `look.chips`; canonical tokens sync
with linkpoint-design (swiss head STACK gap 16, brutalist
seg TEXT chips off gap 4, cyberpunk gap 4, metro void
background on, `retro_os` canonical alias of `win95`;
14 canonical + 7 extension = 21 packs).

Apple head at start `927feb8c` identified before landing:
session 1199's fr/ja localization fix for cycle 543's
optional-password keys (Appetize 49151026050 step-8
failure), parent `f73171ed`. Not reverted; this cycle
lands on top of it.

## Landed

- `Linkpoint/SemanticLookPrimitivesPolicy.swift` —
  `HeadStyle` / `CardStyle` / `SegStyle` / `LayoutLook`
  (Android cases verbatim), the 14-pack canonical look
  table at `c13261d7`, alias resolution (`retro_os` ->
  `win95`, both canonical), `listSpacingFor` verbatim,
  card chrome resolution (accent bar CAP 10 / FLAT 4 on
  the leading edge, RULE top rule, QUIET bottom rule,
  SOFT/TONAL elevation 4, border rules, clickable
  >= 48 pt + button trait), content-column measure
  (press 520, centred) + spacing, segmented-bar metrics
  dispatched on seg style (hideOnLcars preserved, 48 pt
  items, PIVOT lowercase display), chip-strip gating.
- `LinkpointTests/SemanticLookPrimitivesPolicyTests.swift`
  — 9 XCTest cases.
- Xcode project entries (C544 IDs cloned from C543).

Prior iOS credit, untouched: `Theme.swift` LayoutPack
(17 packs, no look field), `ColorContrast`, cycle-510
`FocusRingPolicy`. Code search for HeadStyle / CardStyle /
LayoutLook / ThemedCard returned 0 — genuine gap. iOS
ships 10 of the 14 canonical packs plus the same 7
extension packs Android has; swiss, brutalist, skeuomorph
and cyberpunk are the missing four.

## iOS translation

Touch / single-window / safe-area parameters: 48 pt
minimum heights (above the 44 pt HIG floor, matching
Android's 48 dp), accent bar on the leading edge so RTL
flips it, reading measure inert on iPhone and centring on
iPad, VoiceOver label casing preserved under PIVOT's
lowercase display. Colour tokens stay symbolic for the
shell to map through the existing contrast machinery.

## Defects not copied

- Android pads card content by the accent-bar width even
  when the bar colour is transparent; here a hidden bar
  insets 0.
- Android hides the chat thread switcher entirely when
  `chips` is off, stranding the user; here chips-off
  falls back to a list/menu switcher.
- Unsanitised measure/spacing overrides (negative/NaN
  would collapse the column) — sanitised here.

## Verification / catch-up

Landed on main as `94889316b77f6f2e36a1799584e5a71a3ee9a098`
(parent `13002aca`, session 1200's cycle-543 record-fill).
Appetize run 49155216766 on that head completed/SUCCESS,
steps 1-16 (step 8 SwiftPM 19:46-19:49Z, step 12 zip
19:55-19:57Z, step 14 LinkpointTests 19:57-20:04Z,
steps 15/16 upload) — this slice is compile+simulator-test
verified and G-544-2 is closed. On-device proof and live
wiring (G-544-1) remain. Swift balance check and python
replica pass; pbxproj IDs unique.

Catch-up G-544-1 (live wiring): add the four missing
canonical packs + `look` field to `Theme.swift` LayoutPack,
flip metro `useVoidBackground` to true, alias step in
`LayoutPacks.byKey`, and consume this policy in the hub
screens / segmented bar / chat strips. Policy only this
cycle; no live surface claimed.
