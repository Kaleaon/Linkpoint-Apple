# Mirror cycle 572 (iOS) — localized-context principle + AO docked

Newest Android landing `ae322363d1b71fad3138933037cc43464ea3dea4`
(from `16c066df`) identified from primary source: PR #283
Dependabot `actions/cache` 6.1.0 — 3 workflow files, +6/−6,
CI-only, non-substantive. Per the cycle brief this leg falls
back to the queued #572 principle / AO docked alignment.

Origin: Android PR #572, merge
`d0c46e0410ce51bb6c9bcf0bf19e33079b3b552c` (35 files,
+2310/−209): `LocalizedContextProvider` (per-app locale
resolution for every Context, empty stored tags = follow
system, API 33+ delegates to LocaleManager),
`LocaleRefreshCoordinator` (notification channels, foreground
notifications, Glance widget, Quick Settings tiles refreshed
on language change, each step failure-isolated), shell/social
strings extracted to localised XML across 9 locales.

iOS translation (`Linkpoint/LocalizedContextPolicy.swift`,
contract slice): canonical BCP 47 tag handling, typed
follow-system vs explicit selection, stored → system →
development resolution chain with typed source, exact /
language+script / unique-language matching, RTL flag, refresh
owed only on an actual resolved-tag change, ordered
system-surface refresh plan in iOS parameters (notification
categories/content, WidgetKit timelines, Live Activities, App
Shortcuts; UI-bound steps defer until the scene is active
under strict background limits, failures recorded not
swallowed), placeholder-signature and plural validation for
extracted strings, shell/social string-key catalogues.

AO alignment (owed since cycle 569, reconciled cycle 570):
Android head classifies AO as `DOCKED_VIEWPORT`; iOS
`DockedWorldTool.ao` moves from `.modalSheet` to
`.dockedViewport` (no scrim, viewport stays interactive),
with its XCTest updated. The #531 PR body's modal claim was
stale and is not copied.

Defects not copied: garbage tags accepted then silently
dropped by LocaleList (validated + reported here); duplicate
tags surviving normalisation; unmatched stored tag falling
through with no signal (typed fallback; zh-Hant never
collapses to zh-Hans); refresh failures swallowed by
runCatching; every surface refreshed even when the language
did not change; unchecked format placeholders across locales.

UNVERIFIED-ON-APPLE: no Xcode here; swift_balance + python
replica only. Catch-ups: G-572-1 live wiring (AppleLanguages /
UserDefaults persistence, environment locale + layout-direction
injection, notification-category re-registration, WidgetKit /
Live Activity / App Shortcuts refresh, string catalog values
for the 9 locales); G-572-2 Xcode/Appetize verdict.
