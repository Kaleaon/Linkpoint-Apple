# Session 1542 — MCP one copy-paste connection block

CI verdicts on 73a2b3dd (session 1541): Lint workflows success;
Swift Lint & Format failure (pre-existing); Appetize failure —
the linkpoint-base XCFramework Kotlin/Native compile still fails
on the pinned base (4fa5741c, 14 commits behind base head
4e699cf2) plus the 26-patch staged stack (`ViewerSession.kt`
conflicting declarations at 223/338, `valuesSnapshot` /
`putIfAbsent` / `complete` overload ambiguity, all three native
jobs), and the simulator job additionally shows Swift compile
errors (duplicate `moveGrabbedObject`, `Shell.Outfits` constants
referenced from the wrong `allKeys`, missing
`connectedRegionName` / `WorldBuiltMesh` / `PrimMeshSupply` /
`DiagnosticsLogBuffer.append` / `InventorySnapshot.rootFolderId`,
two missing `await`s). Those are their own chunks; this session
landed the queued MCP block instead of folding them together.

## Landed

Mirror of Android `McpConnectionBlock` (5070772f + fd29b37c;
Joe, Dec 18, 2026: "Make the connection a copy paste bit.
Nothing complicated", phone-only, internet-reachable, no PC):

- `McpConnectionBlockPolicy` builds the single paste-ready
  block: shared relay shape (`MCP connection — Linkpoint`,
  `Relay:`, `Token:`, protocol/status/rules lines) for the
  Internet WSS relay, and the Streamable HTTP shape (endpoint,
  `Authorization: Bearer`, initialize/tools/list instructions)
  otherwise.
- Honesty rules match Android: placeholder endpoint, blank
  token, stopped server, and LAN-only endpoint each produce
  `Status: NOT READY YET` naming the fix, with configured values
  still included; `clientRelayEndpoint` flips `role=app` to
  `role=client`.
- Coordinator `connectionBlock` follows the Android screen
  logic: a configured relay URL wins even before the relay
  scope is selected, with the scope step named as the NOT READY
  reason until it is; server-running requires the running state
  (not merely starting) and, for a configured relay, the relay
  scope.
- Control Center gains a localized **Copy Connection Block**
  button (`shell.mcp.copy_connection_block`, 11 locales,
  machine-quality) above Copy Client Config JSON.
- 8 XCTest mirror Android's `McpConnectionBlockTest`.

iOS divergences, stated in the block itself: the Bearer token
is persistent in Keychain (not fresh per enable), so the block
says switching MCP off stops access and Rotate Token revokes
the token. iOS has no separate relay registration token or TLS
fingerprint surface, so neither is invented.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode): verified by
swift_balance, a Python replica of the block builder, catalog
parse/parity, and readback of the pushed blobs.
