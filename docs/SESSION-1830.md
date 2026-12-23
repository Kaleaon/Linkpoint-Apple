# Session 1830 (iOS): Experience gateway cleartext route

CI 81b92365 pending x3; 198763bd Lint queued,
Appetize/Swift Lint cancelled. Android
585d9b5e..b7ee0926 ahead1 icon migration, no iOS
contract.

c966 catch-up, two defects in
`ExperienceCapabilityGateway.swift`:

- `validatedCapabilityURL` called
  `requireHttpsOrLoopback(allowLoopback:)` without
  the grid's cleartext opt-in, so Experience caps on
  an opted-in cleartext custom grid were rejected
  after `filterCapabilityUrls` kept them. Now passes
  `allowCleartext: policy.allowCleartextCaps`
  (loopback still gated on `allowsLocal`).
- `LiveExperienceCapabilityGateway` default loader
  was a raw ephemeral `URLSession` with unbounded
  `session.data` -- release ATS blocks opted-in
  cleartext there, and no response cap, redirect
  policy, or TLS opt-in applied. Now rides
  `EndpointPolicySessionHolder.boundedData` with
  the capability response cap, policy refreshed
  from the @MainActor provider before every request
  (strict placeholder in init never carries
  traffic), matching the c966 moderation gateway.

One XCTest: opted-in cleartext cap validates,
strict grid rejects it.

Still owed: other currentSession-direct cleartext
callers, deselect verb/signal, local-texture
promotion, on-device. UNVERIFIED-ON-APPLE (no
Xcode); CI pending. Mirror out: mac equivalent
at gate.
