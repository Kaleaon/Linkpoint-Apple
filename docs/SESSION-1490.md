# Session 1490 — localized RLVa blocked notices (iOS)

2026-12-17 ~23:30 CST. Parent 5ffc38f4 (s1489 biometric
failure-reason categories). CI on parent: Lint
50231113229 SUCCESS, Swift Lint & Format 50231113191
FAILURE, Appetize 50231113149 FAILURE — the standing
pre-existing SwiftFormat / XCFramework+guardrails
pattern, nothing s1489-introduced evident.

## Audit

All seven RLVa blocked-action notices in
`RlvaUiGateDecision` (hud hidden, hud touch, world
touch, send IM, receive IM, inventory, world map)
were hardcoded English string literals returned to
hosts, so they never followed the app language even
though the surrounding surfaces localize. This is
the "localized notices" remainder carried since
cycle 732.

## Change

- `RlvaUiGateDecision` gains a `*BlockedNoticeKey`
  variant per notice returning the typed `L10nKey`
  (nil exactly where the string form returned nil;
  `@showhud` wording still wins over the HUD touch
  lock, per-HUD/per-target exceptions unchanged).
- The string forms gain `locale: Locale? = nil`:
  with a locale they resolve the catalog string in
  that locale; without one they return the exact
  English wording they shipped with, so non-UI
  callers and existing tests keep their text.
- Seven new keys `shell.rlva.*_notice` in
  `L10n.Shell.Rlva` (allKeys updated) and in
  `Localizable.xcstrings`, all 11 locales
  (ar/de/en/es/fr/it/ja/ko/pt-BR/ru/zh-Hans).
  Translations are machine-quality; native review
  is owed, same class as s1489. The `(@behaviour)`
  token stays literal in every locale.
- Hosts wired this session: `InventoryView`
  (@showinv banner) and `MapTabView` in
  `WorldMapView.swift` (@showworldmap banner) pass
  their environment locale, so both follow live
  language switching.
- 1 new XCTest (`testLocalizedBlockedNoticeKeys`):
  disabled-nil, key identity per lock, hud-hidden
  precedence, no-locale English exactness.

## Not done / catch-up

- Touch hosts (`WorldViewportHostView`) and IM
  hosts (composer, radar, direct-reply, dispatcher)
  still call the string forms without a locale and
  therefore still show English; passing their
  environment locale (or consuming the key forms)
  is the follow-up slice.
- UNVERIFIED-ON-APPLE: no Xcode on this VM; Swift
  balance + catalog parity + replica checks only.
