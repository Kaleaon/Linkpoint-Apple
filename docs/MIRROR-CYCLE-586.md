# Mirror cycle 586 (iOS) — locale packs / BCP-47 / parity gate

Android PR #649, merge e0ae021f (head 212ed7bc, base
cb34def5): completes all 10 non-English locale packs
across the six string catalogs, adds full Italian and
Russian packs (2,747 strings, 60 plurals; it CLDR
one/many/other, ru one/few/many/other), canonical tags
pt -> pt-BR and zh-Hans -> zh-CN with legacy persisted
tags (pt, pt_BR, zh-Hans, zh-Hans-CN) migrating instead
of resetting to English, and a CI parity gate (key /
plural / placeholder parity, 1:1 directory-to-tag,
anti-English-passthrough with audited allowlist).

iOS audit at 465d986f: AppLanguagePillPolicy (cycle 568)
and LocalizedContextPolicy (cycle 572) still carry the
9-language pt/zh-Hans catalog; no it/ru. Gap mirrored
at contract level in iOS parameters.

## Landed

- `Linkpoint/LocalePackCatalogPolicy.swift`: 11-language
  canonical catalog (en es fr de it pt-BR ru ja ko zh-CN
  ar) with pill codes, autonyms, search keywords, RTL,
  CLDR plural quantity sets, and Apple bundle
  localisations (zh-CN canonical vs zh-Hans bundle);
  typed normalisation (legacy migration, regional
  variants, zh-Hant/pt-PT unsupported); launch migration
  plan preserving unsupported choices; placeholder
  signatures; parity gate (missing/extra keys,
  placeholder mismatch, English passthrough outside
  global + per-locale allowlists, plural quantity gaps,
  unknown/missing packs).
- Tests, pbxproj, reachability allowlist, this doc.

## iOS parameters / defects not copied

Single SwiftUI scene, safe-area pill/picker, Dynamic
Type autonyms, AppleLanguages + scene reload on
migration, scene-wide RTL. Coverage declared honestly:
bundled strings still en source + fr/ja partial; it/ru
and other packs declared-only until .xcstrings land.
Not copied: primary-language collapse of zh-Hant/pt-PT,
unknown tags silently becoming system default,
directory-keyed allowlist.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE
(no Xcode; Appetize owed).

## Catch-ups

- G-586-1 live wiring: pill/picker + LocalizedContext
  adopt the 11-language catalog, launch migration
  rewrite, bundled .xcstrings packs for the 10
  non-English locales, parity gate in CI/lint.
- G-586-2 Xcode/Appetize verdict.
- Queued: Android #656/#657/#659/#613/#618/#624/#682/
  #684/#685, #619 login draft, earlier queues.
