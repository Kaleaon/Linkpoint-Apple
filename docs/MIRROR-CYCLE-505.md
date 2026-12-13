# Mirror cycle 505 — iOS leg: DNS-rebinding pinning (Android PR #369)

Android origin, read exactly via the PAT API: PR #369
"Pin validated IP addresses in UrlConnectionHttp to
prevent DNS rebinding", merge
`8f6955cd0f75e8f5ece720ec06e4765dbd2b8dc4`, feature
`0c3739fc5d57f45308e98f9ad7516f2ad72db05a`, base
`bfc2a50d3709cd1995047a3cbf16829ca5e51e1e`, 3 files
+430/-120 (`EndpointPolicy.kt` +53/-20, `Http.kt`
+135/-100, new `UrlConnectionHttpDnsRebindingTest.kt`
+242). Android delta for the cycle:
`30a0456e81022b86c22811b4fa1567e5efea2e5d..44013776dca9b1a356f6cefb5a27e1a70d76a6e4`,
head `b90f15c10a6986251f0fd641bec52b21e57d8d7f`; only
PR #369 is this leg's bounded chunk.

## Semantics derived

- Root cause: `UrlConnectionHttp` validated via
  `EndpointPolicy.resolveAndValidate` /
  `validateRedirectHop`, discarded the address list,
  then `openConnection()` re-resolved DNS — a TTL=0
  rebinding host could pass PUBLIC_ONLY on lookup 1
  and connect to loopback/private on lookup 2.
- Fix: every hop connects a raw socket directly to the
  validated list (`Socket.connect(InetSocketAddress(
  address, port), timeoutMs)`), iterating all validated
  addresses on connect `IOException` (multi-homed
  fallback, no re-query). One resolver call per hop;
  redirect hops carry the addresses returned by
  `validateRedirectHop` into the next hop.
- `resolveAndValidate`: empty host blocked; loopback /
  IPv4-mapped literals blocked pre-resolve under
  PUBLIC_ONLY; empty answer is `UnknownHostException`;
  EVERY resolved address is validated — one disallowed
  address blocks the hop. New internal `withResolver`
  seam makes this deterministically testable.
- TLS: `createSocket(rawSocket, peerHost, port, true)`
  (SNI + auto-close) with
  `endpointIdentificationAlgorithm = "HTTPS"` —
  verification against the original hostname, not the
  pinned IP. Host header via `formatHostHeader`
  (IPv6 brackets, scheme-default port omitted).
- Preserved: MAX_REDIRECTS = 5 (301/302/303/307/308;
  blank Location is final), cross-host
  Authorization/Cookie stripping, 301/302/303
  POST-to-GET conversion, 1xx informational skipping
  (except 101, shared header-byte budget), HEAD/204/304
  empty bodies, chunked / Content-Length / close
  framing, `effectiveResponseCap`, `MAX_HEADER_BYTES`,
  caller Host/Connection/Content-Length dropped,
  Content-Length sent for body or POST/PUT/PATCH,
  cancellation via `activeSocket`.

## iOS translation

Credited: cycle-469 `EndpointSecurityPolicy`
(classifier, literal validation, `redirectDecision`,
ATS contract — its gap G-469-1 is this seam) and
cycle-455 `HttpResponseCapPolicy` (byte caps).

Landed: `Linkpoint/DnsRebindingPinPolicy.swift` +
`LinkpointTests/DnsRebindingPinPolicyTests.swift`
(11 XCTest, no sockets — resolver injected, mirroring
`withResolver`) + pbxproj C505 ids + this doc.

- `resolveAndValidate(host:)` — one injected-resolver
  call, pre-resolve literal block, empty =
  `DnsPinError.unknownHost`, every address validated
  through cycle-469, de-duplicated order-preserving.
- `plan(...)` → `PinnedHopPlan`: ordered validated
  addresses (the complete connect set), peer host,
  port, Host header, `tlsServerName` (nil for IP
  literals), `verificationHost`, path+query, sanitised
  headers, Content-Length / Content-Type decisions.
- `PinnedConnectAttempts` — fallback only on connect
  failure, never after connect, never re-resolving;
  attempts share one deadline budget.
- `redirectPlan(...)` — reuses cycle-469
  `redirectDecision`, resolves the next host once,
  strips secrets cross-host, converts 301/302 POST and
  303 (HEAD stays HEAD), blank Location = final.
- `isInformational` / `bodyKind` — 1xx (except 101)
  skipping and HEAD/204/304-empty / chunked /
  fixed-length / until-close framing.

iOS parameters: URLSession has no pinned-DNS API, so
`urlSessionCanPin == false` is pinned in code — no
URLSession path may claim this defence. The pinned
transport is Network.framework `NWConnection` to an
IP-literal endpoint from the plan, TLS server name =
`tlsServerName`, verification against
`verificationHost`. No UI surface (touch / single
window / safe areas untouched); planning is synchronous
and plans must not be cached across backgrounding; no
new entitlement (ATS + local-network prompt, cycle
469). macOS code/settings: none touched.

Android defects not copied: unsanitised caller headers
written to the raw socket (CRLF injection — now
rejected), 303 HEAD-to-GET rewrite, per-address
connect timeouts multiplying the budget, duplicate
addresses retried verbatim, SNI set for IP literals.

## Verification / catch-up

- `swift_balance` ([], 0) x2 via `vectors.py` module
  import; python mirror of host-header / classifier
  vectors PASS. No Xcode / no swift on this VM —
  UNVERIFIED-ON-APPLE, Appetize verdict owed.
- G-505-1: live pinned transport wiring —
  getaddrinfo-backed resolver + NWConnection
  IP-endpoint transport honouring `PinnedHopPlan`,
  adopted by the caps/login HTTP paths; until then
  URLSession paths remain unpinned (G-469-1 narrowed
  to wiring, not policy).
- G-505-2: Xcode/Appetize run of the new tests.
- Base (U-67) untouched; other delta PRs in
  30a0456e..44013776 are other legs/cycles.
