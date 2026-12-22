# Session 1752 - GridPlatform detection (iOS)

Landing the mirror cycle 908 stage. Android contract:
GridCapabilities.kt enum GridPlatform + detect()
(lines 16-65, read live @744e7981 in c908); iOS had
no GridPlatform type, only the c882 comment naming
it beside TrustedGridDomains.

Landed in Linkpoint/EndpointSecurityPolicy.swift
beside TrustedGridDomains: GridPlatform
(secondLife/opensim/local/unknown), isSecondLifeKey,
and detect(gridKey:loginUrl:simulatorFeatures:
hasGridInfoUrl:isCustomGrid:) with Android precedence
(key, loopback, trusted host, OpenSimExtras presence
incl. null value, grid-info/custom, catch-all
OPENSIM, else UNKNOWN). iOS divergences, guarded:
mock -> local, opensim-local -> opensim, custom falls
through, ASCII-only fold, trusted check routed
through TrustedGridDomains.isTrustedHost, [::1] host
compared unbracketed exactly. Key-first precedence
and the OPENSIM catch-all are preserved parity,
disclosed: detect() is classification, never host
authentication. 7 XCTest in
EndpointSecurityPolicyTests.swift.

Owed next: capability consumers one at a time (seed
cap, STUN defaults, DirectDelivery, UDP inventory
fallback, PBR, export), Pose Stand caller/UI/prefs,
typed core-failure mappers (ddbbe67c), Pip-Boy own
cycle. UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode;
disk below floor, source-only).
