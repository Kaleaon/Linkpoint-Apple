# Mirror cycle 837 — iOS leg

Ranges: Apple 32506d3c..5f0f458c is s1665+s1666 MCP
control-center/HUD localization (iOS-origin contract
out, nothing duplicated). Android e3a9e266..97b913b3
is two commits: 980f368a MCP HUD (already mirrored
by s1666) and 97b913b3 typed MCP relay status,
localized at consumers — taken here. The c836
QuickTouchRlva stage stays queued behind this direct
delta facet.

Landed: `McpRelayStatus` typed status (off /
connecting / connected / disconnected / closedRetry /
reconnectingRetry / detail) on
`McpRelayConnectionState`, English `statusText` seam
preserved byte-identical for tests/logs/diagnostics;
typed reconnect constructors + failure detail in
`McpRelayClientPolicy` (string helpers kept for the
pinned policy tests); transport schedules typed
states; catalog `shell.mcp.relay_status_*` 6 keys x11
verbatim Android 97b913b3 (%N$s -> %N$@, %N$d ->
%N$lld, catalog 4853 -> 4859, pre-existing asserted
unchanged, sorted); typed `L10n.Shell.Mcp` keys +
allKeys; `McpRelayStatusLabels` (English defaults,
localized(in:), cycle-822/830 per-field degradation,
single-pass literal render, detail shown as-is);
live consumers localized in the in-app locale —
control-center status summary and relay URL field
supporting text. Diagnostics `mcpRelayStatus` stays
English statusText (machine surface).

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance
via vectors.py import, catalog JSON parse + sorted /
pre-existing-unchanged / placeholder-parity
assertions, anchor counts. CI verdict owed.

Catch-up: c836 QuickTouchRlva stage, minimap halos,
plurals/bg-telemetry, update-failure App-Store
adaptation, on-device proof.
