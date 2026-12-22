# Mirror cycle 900 (iOS) - typed DirectDelivery errors

Apple fdf51a5a..f8b752bc is s1741 (reactive
preloading caller wiring) with s1742 thermal/Low
Power observer wiring on top (b336df77): iOS-origin
contracts out, not re-landed. Android
c22b7714..99882ae6 ahead1 is the WorldStatusBanners
extraction refactor only, no iOS contract.

Mirrored queued Android 8a6b2179 (typed
DirectDelivery errors): catalog
shell.marketplace_listings.error_http/http_detail/
invalid_response/load_failed/missing_capability/
unsupported_grid + fallback_listing_title, 7 keys
x11 verbatim Android @8a6b2179 (pre-existing
unchanged, 77/77; %1$d -> %1$lld, %2$s -> %2$@),
typed L10n.Shell.MarketplaceListings.error* +
fallbackListingTitle + allKeys,
DirectDeliveryFailure + DirectDeliveryErrorLabels
seam in LocalizedStrings.swift (per-field English
degradation; HTTP server detail trimmed, capped at
200 chars per Android MAX_ERROR_SNIPPET_CHARS,
blank detail falls back to plain HTTP message;
templates must carry exactly their specifiers).
iOS MarketplaceSlmError still carries hardcoded
English / raw networkError prose -- mapping its
cases onto this seam in the listings sheet banner
is the owed caller, not claimed here. 3 XCTest.
UNVERIFIED-ON-APPLE (no Xcode here).
