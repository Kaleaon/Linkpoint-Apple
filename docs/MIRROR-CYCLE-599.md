# Mirror cycle 599 — iOS leg

Origin: Android PR #773, merge `b91e7bcd` — "Enforce
canonical string sorting and split top 4 Kotlin hub
files" (115 files, +38776/-37012).

## Residue audit

- Hub-file splits (ViewerHost/MoreScreens/LoginScreen/
  Prefs), AndroidManifest duplicate-attribute removal,
  MapScreen recomposition helper swap: refactor /
  Android-only, not mirrored.
- Missing it/ru `world_planet_leave*` translations:
  iOS ships en/fr/ja only; no iOS locale to land in.
- HUD overlay pref keys (`hud_global_scale`,
  `hud_padding_*`) registered in Android's
  PrefsKeyRegistry: no iOS registry counterpart; HUD
  scale policy already exists on iOS.
- Genuine residue: deterministic canonical alphabetical
  string-catalog sorting plus a guardrail failing on
  drift. `Localizable.xcstrings` at head already holds
  1,999 keys in canonical order, but nothing enforced
  it — earlier revisions drifted when key blocks were
  appended. Gap was the guardrail, not the order.

## Landed (iOS translation)

- `Linkpoint/CanonicalCatalogOrderPolicy.swift` — pure
  contract: strict UTF-8 lexicographic order, duplicate
  and empty keys are violations, `canonicalOrder` is
  idempotent and canonical by construction, locale-code
  order reuses the same contract.
- `LinkpointTests/CanonicalCatalogOrderPolicyTests.swift`
  — sequence tests plus a raw-order scan of the shipped
  catalog asserting canonical order and uniqueness.
- pbxproj + reachability allowlist entries.

Catalog file itself unchanged (already canonical; no
reorder churn).

## Origin defects not copied

- Android `--check` passes files `--fix` would rewrite:
  fix silently drops standalone comments and normalises
  layout, check only compares adjacent names.
- Duplicate names pass Android check (equal neighbours
  are not out of order); here duplicates fail.
- Python codepoint sort with no stated contract; here
  UTF-8 order is explicit and locale-free.

## Verification / gaps

- Python replica of the policy + raw catalog scan PASS;
  swift_balance clean. No Xcode in this sandbox:
  UNVERIFIED-ON-APPLE.
- G-599-1: wire the check into local CI / pre-commit so
  drift fails before review, not only in XCTest.
- G-599-2: Xcode/Appetize verdict owed.
