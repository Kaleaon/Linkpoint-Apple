# Mirror cycle 966 (iOS): ATS scoped cleartext route

s1828 grid TLS toggle (fcd631cc..fde9407c) verified
iOS-origin, not duplicated; s1829 decode-eviction
(198763bd) likewise. Android 877cc0cc..585d9b5e is a
121-commit Stitch merge train with no bounded iOS
contract taken.

Defect: all three capability gateways in
`CapabilityGateways.swift` still gated cap URLs with
`!allowsLocal && scheme != https`, rejecting the
cleartext custom grids s1828's persisted toggle opts
in; and the group-chat moderation gateway sent its
POST over a raw ephemeral `URLSession`, which release
ATS blocks for cleartext (no per-custom-grid ATS
exception exists, arbitrary loads refused).

- `EndpointSecurityPolicy.capabilityTransportRoute`:
  https -> ATS-safe either transport; http ->
  pinned Network.framework transport only, and only
  for this grid's cleartext opt-in or the local
  preset; strict grids and other schemes blocked.
- `isCapabilitySchemeAllowed` replaces all three
  gateway scheme gates (ViewerAsset, AgentProfile,
  ChatSessionRequest).
- Moderation gateway default loader now rides
  `EndpointPolicySessionHolder.boundedData` with the
  capability response cap, policy refreshed per call
  like AgentProfile; raw session factory removed.
- One XCTest pinning the route table.

Still owed: ExperienceCapabilityGateway raw session,
other currentSession-direct cleartext callers,
deselect verb/signal, local-texture promotion,
on-device. UNVERIFIED-ON-APPLE (no Xcode); CI pending.
