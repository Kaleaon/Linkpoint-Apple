# Mirror cycle 797 (iOS): cleartext parcel-stream scope

Origin audit: Apple 79524cc2..f8148eea is s1611/s1612 SwiftFormat
indent debt only (GridSearchView, McpBridgeCoordinator) — compile/
format only, no contract to mirror out. Android 76a68c84..3c8dba0b
(63 commits, mostly merges/CI): AutoBugReporter PUBLIC_ONLY
(de4434c8) already stronger on iOS (release ignores endpoint
override, loopback DEBUG-only, publicOnly HTTPS; no settings
import/backup surface); folder-link crawl guard (501a9fa2) already
present in InventoryFindOriginalPolicy; grid-splash/chat-translation
i18n and recorder-error i18n have no iOS surface to wire. Landed
the queued cleartext parcel-stream scope (Android c5d75e2c).

## Change

- `EndpointSecurityPolicy.isParcelMediaUrlAllowed` mirrors Android
  `EndpointPolicy.isParcelMediaUrlAllowed`: plain HTTP permitted
  for public non-grid hosts, cleartext to `lindenlab.com` /
  `secondlife.com` (and subdomains) denied, loopback/private
  literals blocked via `.publicOnly`.
- `ParcelStreamUrlValidation` now allows cleartext parcel audio
  streams in that scope instead of blocking every remote HTTP
  stream; grid/non-public cleartext still returns
  `.blockedCleartextAts`. Local targets still require
  `.allowLocal`.
- Info.plist gains the media-only ATS exception
  `NSAllowsArbitraryLoadsForMedia` (AVPlayer parcel streams);
  general `NSAllowsArbitraryLoads` stays absent and every
  non-media load stays strict ATS. Pinned by
  `atsAllowsArbitraryLoadsForMedia` + reachability baseline.
- Parcel media (Safari handoff) stays HTTPS-only, unchanged.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance ([],0) on all four
Swift files via vectors.py import, Info.plist parses with exactly
the two ATS exceptions, baseline JSON parses, grid-host replica
5/5, no trailing whitespace.
