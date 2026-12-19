# Session 1543 — policy ratchet fix for MCP connection block

CI on af9c5978 (session 1542): Lint workflows FAILURE,
Swift Lint & Format FAILURE (pre-existing, 673 SwiftFormat
lines repo-wide), Appetize in progress at probe.

The Lint workflows failure was new and ours: the policy
reachability ratchet counted
`McpConnectionBlockPolicy.isLocalOnlyEndpoint` as an unwired
policy symbol (1876 actual vs 1875 ceiling) because its only
caller is `build(...)` in the same policy file. Growing the
baseline is exactly what the ratchet forbids.

Fix: `isLocalOnlyEndpoint` is now `private static` — it is an
internal detail of `build(...)`, and the ratchet excludes
private declarations. The three direct test calls were
rewritten as behaviour assertions through the public `build`
API (loopback and 10.x endpoints NOT READY while running with
a token; public relay endpoint READY), so coverage of the
local-only detection is preserved, arguably strengthened: it
now pins the user-visible block, not the helper.

No behaviour change. UNVERIFIED-ON-APPLE (Linux sandbox, no
Xcode); verified by swift_balance and a Python replica of the
problem-list logic.
