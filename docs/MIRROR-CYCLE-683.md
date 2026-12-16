# Mirror cycle 683 (iOS) — LocalizedMessage descriptor

Base delta mirrored: linkpoint-base 4e6fe177..1d7b1ed6, whose
genuine user-facing contract is structured localized message
codes (`LocalizedMessage`: canonical StringKeys key + named
`{variable}` args, resolved through StringsTable in en/fr/ja,
with a protocol-jargon-free copy guard). The rest of the delta
is merge/dead-code/SoundScene-tick churn with no shell contract.
Android ba6ec021..e4f329d1 is a 303-commit PR-drain; no single
bounded shell contract outranked the base descriptor this cycle.

iOS translation (own parameters, not a copy): new pure-Swift
`Linkpoint/LocalizedMessage.swift` — `Equatable`/`Hashable`/
`Sendable` struct with `of(...)` factory, `resolve(locale:
bundle:)` through `AppLocalization` (Localizable.xcstrings,
caller Locale, never OS process locale), `rendered(template:)`
for bundle-free template rendering, and the base forbidden
jargon list as `containsProtocolJargon`. Registered in the
Xcode project (app + test targets); SwiftPM auto-discovers it.
Tests mirror the base vectors (en/fr/ja inventory-offer copy,
unknown placeholders stay literal, args never re-scanned).

Catch-up G-683-1: adopt the descriptor at iOS call sites that
still pass raw strings (voice/session error surfaces first) as
base emits codes through the XCFramework; add the new base
StringKeys entries to Localizable.xcstrings with en/fr/ja copy;
CI/Appetize verdicts on this commit. G-682-1 (spend-guardrail
settings UI, persisted L$ ledger) and G-678-1/G-679-1 remain.

UNVERIFIED-ON-APPLE (no Xcode on this VM; balance + replica
checks only).
