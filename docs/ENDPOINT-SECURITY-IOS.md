# Endpoint security (iOS) — mirror cycle 469

Android PR #296 merge `1cf86c091fa79ee770cbce799b2a791463962d47`
"Harden transport SSRF, login redirects, and HTTPS security"
(71 files) mirrored to iOS parameters. UNVERIFIED-ON-APPLE:
no Xcode/Swift toolchain on the Linux VM; Appetize verdict owed.

## Android rules extracted (exact)

- New core `EndpointPolicy` (PUBLIC_ONLY default / ALLOW_LOCAL /
  dynamic): blocks loopback 127/8 + ::1, RFC 1918, link-local
  169.254/16 + fe80::/10, CGNAT 100.64/10, ULA fc00::/7,
  site-local fec0::/10, multicast 224/4 + ff00::/8, 0/8 + ::,
  reserved 240/4, IPv4-mapped ::ffff:0:0/96. Every resolved
  address validated; connect to the validated address
  (DNS-rebinding defence via OkHttp pinning Dns).
- Strict http(s) parse: no userinfo, host required, port
  1..65535. `requireHttpsOrLoopback`: cleartext only for exact
  loopback literals (localhost / 127.0.0.1 / ::1 /
  0:0:0:0:0:0:0:1 / 10.0.2.2; prefix-spoofed domains never match).
- Redirects (OkHttp + UrlConnection, followRedirects=false):
  statuses 301/302/303/307/308, max 5, no https->http
  downgrade, no cross-scheme/cross-host POST, target policy
  re-validated, Authorization/Cookie stripped cross-host,
  303 and 301/302-on-POST rewrite to GET, body dropped.
- Login: initial URL requireHttpsOrLoopback; `indeterminate`
  next_url and get_grid_info `<login>` override validated —
  same registrable domain (multi-label public-suffix set),
  no downgrade, no private/loopback target unless initial
  already local; failure code `redirect_blocked`, no secrets.
- Caps: seed validated (allowUnresolvedHost), cap URLs failing
  policy dropped. Circuit: UDP remote address validated.
  ViewerSession sim IPs validated. ViewerHost: dynamic policy,
  ALLOW_LOCAL only for Grid.LOCAL or custom explicit-local URL.
- Cleartext: network_security_config base false; debug-only
  127.0.0.1/localhost/10.0.2.2. OSgrid/Kitely login, splash,
  grid-info http->https. Splash WebView mixed content
  NEVER_ALLOW, https-only navigation/selection.

## iOS translation

- `Linkpoint/EndpointSecurityPolicy.swift` — pure-Foundation
  policy: literal IPv4/IPv6 range classifier, parse/HTTPS
  rules, redirect hop + decision, login-redirect registrable
  domain, splash https selection, caps filtering, grid policy.
- ATS already matches the Android cleartext shape:
  `NSAllowsLocalNetworking=true`, no arbitrary loads, no
  per-host exception (Info.plist, credited — constants pinned
  in policy + test). No new entitlement.
- Wired live: `CachingHttp` takes `endpointPolicy`
  (default `.publicOnly`) and validates before cache lookup
  on GET and POST; SessionBridge OSgrid/Kitely login URLs
  upgraded to https (DEBUG opensim-local stays
  http://127.0.0.1:9000/, allowLocal territory).
- Credited, not duplicated: cycle-455 HttpResponseCapPolicy
  byte caps; prior URL validation.

## Gaps

- G-469-1: URLSession has no custom-DNS pinning; a public
  hostname resolving to a private address is not caught by
  literal validation. Needs base appleMain / Network.framework
  resolved-address validation (`isAllowed(addressBytes:)` seam
  provided).
- G-469-2: redirect decision not yet installed as a
  URLSessionTaskDelegate on live sessions (login/caps paths
  live in base); `redirectDecision` is the delegate rule.
- G-469-3: splash WKWebView navigation delegate not yet
  calling `shouldBlockSplashNavigation`; login next_url
  validation is base-owned (U-67) — shell contract provided.
- Appetize/Xcode verdict owed on the landed head.
