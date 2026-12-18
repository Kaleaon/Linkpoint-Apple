# Session 1526 \u2014 settings-search normalize contract

Audit first: iOS already carries settings search
(`MoreHubSearch` in Linkpoint/MoreHubStyle.swift, 24-entry
catalog, MoreHubView + UnifiedSettingsHubView `.searchable`
hosts), so the c753 staged `SettingsSearchPolicy` was NOT landed
as a duplicate. The genuine gap was its normalize: broad
`.diacriticInsensitive` folding with `.current` hard-coded on
the settings path.

Landed: `MoreHubSearch.normalize` = locale lowercase + NFD +
strip U+0300...U+036F only (dakuten U+3099 stays distinct;
Android settings-search parity, c752/c753 spec), locale threaded
through normalizedTokens/matchesTokens/SettingsSearchItem
.matches/matchesSetting/filterSettings and matches(screen:),
MoreHubView passes its environment locale; other call sites
keep the `.current` default. Catalog comment corrected 23->24.
3 XCTest (diacritic strip, dakuten distinct, Turkish lowercase
+ token-AND + empty-query full catalog).

Left: catalog titles/subtitles/sectionTitles are still verbatim
English in filterSettings (matchesSetting already takes caller
strings, so a localized catalog can feed the same contract);
LinkpointApp call sites still default locale.

CI at audit: 8badfc8e/195aa1e1/afaa2cbb Lint-workflows FAILURE,
Swift/Appetize cancelled (superseded by Stitch burst; head
moved a8f3c902 -> ca0f475a -> fd215570 during audit).

Verification: audit assertions, swift_balance, python replica.
UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
