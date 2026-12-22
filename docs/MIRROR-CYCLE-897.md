# Mirror cycle 897 (iOS) - grid-console severity + parcel fallbacks

Apple ea057c73..cb60faf9 is s1738 alone (mouselook
self-visibility selector, c896-owed): iOS-origin
contract out, not re-landed. CI cb60faf9 pending/
queued x3 at leg start. Android 63cda55b..3556d91a
ahead58 mostly Stitch merges/theme/CI/refactors;
genuine bounded contract d936b623 (localize
PaymentStatus, GridConsoleSeverity, parcel
fallbacks). PaymentStatus verified-already on iOS
(AppLocalization payment.status.* catalog x11),
not duplicated.

Mirrored the remainder: catalog gridconsole.
severity_info/warn/error + parcel.fallback +
parcel.fallback_with_id, 5 keys x11 verbatim
Android @3556d91a (6262->6267, pre-existing
unchanged, 55/55; %1$d -> %1$lld per catalog
convention), typed L10n.GridConsole.severity* +
L10n.Parcel.parcelFallback* + allKeys,
GridConsoleSeverityLabels + ParcelFallbackLabels
seams in LocalizedStrings.swift (per-field English
degradation; with-id template must carry exactly
one %1$lld; whitespace-only name is blank per
Android ifBlank). No grid-console/parcel-admin
call site claimed -- seam only, disclosed.
6 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
