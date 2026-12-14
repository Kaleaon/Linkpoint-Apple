# Mirror cycle 588 (iOS) — production transport boundary

Android PR #756, merge `2ece76dcc144ac4cad7ecf70ae2a6c6865e2bf78`
(11 files): `OkHttpAisTransport` deleted from production
`AisClient.kt` and reappears as `FakeAisTransport` in core
tests; `UrlConnectionHttp` (477 lines) deleted from production
`Http.kt`, now in core `testFixtures`; `EndpointPolicy` doc
lists only live transports. Contract: one production HTTP
stack, live AIS bridges it (`HttpAisTransport`, 30 s), fake and
legacy transports compile only where tests do.

iOS audit at `0ac8bd9c`: no Fake/Mock/Stub transport files
under `Linkpoint/`. Credited: `CachingHttp` (URLSession
ephemeral + `EndpointSecurityPolicy` redirect delegate),
`EndpointSecurityPolicy`, `AisBatchCofSyncPolicy` (c480),
`LoginTransportSecurity`.

Landed: `ProductionTransportBoundaryPolicy` + 12 XCTest +
pbxproj C588 + reachability allowlist. iOS translation:
URLSession under ATS is the single production stack, no
raw-socket HTTP fallback in the app target in any build
configuration, doubles only in `LinkpointTests`, LAN grids via
the local-network privacy prompt, no network entitlement
claimed, failure retry at a 44 pt touch target inside the
presenting sheet's safe area.

Defects not copied: a fake named for a live stack
(`OkHttpAisTransport` was a closure double) — doubles must
carry honest Fake/Mock/Stub names; duplicated AIS status
mapping in fake and live bridge — one shared mapping here
(405/501 capability-unavailable, non-2xx error with bounded
Retry-After).

UNVERIFIED-ON-APPLE (no Xcode here); Appetize verdict owed.

Catch-up:
- G-588-1 live wiring: build-time manifest audit over the app
  target's transport declarations; AIS bridge consumes the
  shared outcome mapping.
- G-588-2 Xcode/Appetize verdict.
- Queued: Android #694/#695/#696, #656/#657/#659/#613/#619,
  earlier queues.
