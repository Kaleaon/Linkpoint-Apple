# Session 1731 (iOS) - TrustedGridDomains registry

CI 8e6d296e + cce19645 Lint/Swift Lint/Appetize all
completed/failure (standing). Android bb49abfd..
f7170708 is one CI refactor, no iOS contract.

Landed the c882 staged TrustedGridDomains registry
(Android core TrustedGridDomains.kt, verified live
@f7170708: lindenlab.com, secondlife.com,
secondlife.io, secondlifegrid.net, exact-or-strict-
subdomain, trim/US-fold/trailing-dot). iOS
EndpointSecurityPolicy.isTrustedGridHost covered only
lindenlab.com + secondlife.com, so cleartext parcel
media to secondlife.io / secondlifegrid.net hosts was
not denied the way Android denies it; it now routes
through the registry (tightens only). Guarded
divergences from Android kept: bracketed hosts never
trust, characters outside [a-z0-9.-] fail closed
(controls/underscore/Unicode lookalikes).

ATS parity, corrected from the c882 stage note:
Info.plist declares no NSExceptionDomains at all
(media-only arbitrary loads, scoped in code), so no
per-domain cleartext exception was added; the empty
exception set is pinned as atsExceptionDomains = []
beside the existing ATS constants. Grid-detect /
capability consumers beyond EndpointSecurityPolicy
remain queued. Staged XCTest (registry, trust,
normalization, spoofs, malformed) plus parcel-media
cleartext denial for the two newly covered domains.
UNVERIFIED-ON-APPLE (no Xcode here).
