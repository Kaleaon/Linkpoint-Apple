# Session 1887 — MCP LAN bind/TLS fail-closed

No Android delta since `227e8608`; CI `b185be93`
Lint failure standing, Appetize pending, Swift Lint
queued. Took the owed LAN TLS pinning audit.

## Audit

Android `McpLocalServer` (at `227e8608`): never
wildcard; LOOPBACK / REMOTE_PUBLIC / INTERNET_RELAY
bind loopback only; LAN binds strictly the private
RFC-1918 Wi-Fi IPv4 it advertises, over TLS
(ephemeral self-signed cert, SHA-256 fingerprint
surfaced for client pinning, `McpSelfSignedTls`);
plaintext HTTP loopback only
(`useTls = requireTls || !isLoopback`); health
reports `tlsEnabled`; endpoint URL is https when
TLS is on.

iOS was the opposite on LAN: `advertisedAndBind`
bound `0.0.0.0` for LAN and REMOTE_PUBLIC, and
`NWListener(using:on:)` ignores `bindAddress`
anyway (all interfaces, plaintext http, bearer
token on the wire). No TLS identity or pinning.

## Landed (fail closed, no fake TLS)

- `McpLocalServerPolicy.validateBindAddress`
  (Android refusal messages verbatim),
  `isLoopbackBindAddress` (127/8 canonical, ::1,
  localhost), `isWildcardBindAddress`,
  `requiresTls`; `mcpUrl(tlsEnabled:)` https form;
  `healthFields(tlsEnabled:)`.
- `advertisedAndBind`: LAN binds exactly the
  advertised private address; REMOTE_PUBLIC binds
  loopback (tunnel forwards there).
- `McpLocalHttpServer.start` validates first and
  refuses a non-loopback plaintext bind
  (`tlsRequiredForNonLoopback`) until the iOS TLS
  identity lands; loopback binds strictly via
  `requiredLocalEndpoint` + loopback interface.
- `McpHttpServerConfig.endpointUrl` advertises
  https when TLS is required for the bind.
- Tests: Session1887McpBindTlsTests (4) +
  AppShell bind expectation updated.

## Owed

iOS TLS server identity (SecIdentity /
NWProtocolTLSOptions, ephemeral self-signed,
SAN = bound IP, colon SHA-256 fingerprint in UI
for pinning, TLS 1.2/1.3 only) so LAN mode can
start again over https; companion alt session and
async studio resolver audits; editor-sheet
wiring; macro engine; hop deep-link/QR; deselect
base-first; scene hooks; on-device.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).
