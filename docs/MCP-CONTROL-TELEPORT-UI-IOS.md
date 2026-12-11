# MCP control / teleport UI — iOS mirror, cycle 447 (STAGED)

Android `5959400e1f409846bf418f3b11eb1c38b9743f84` sub-chunk C
UI/data only, plus pulled-forward D contract credited in the brief.
A = cycle 445, B = cycle 446 (both credited, not re-mirrored);
D renderer/scene remainder + E tests not mirrored. Evidence:
`android-5959400e-commit.txt` (fresh PAT `gh.py GET`, GH_LIMIT=1000000,
STATUS 200) + full `InventoryActionLogic.kt` blob read at the commit.

## What landed in the staged piece

`McpControlTeleportUiPolicy.swift` (policy only, honestly unwired —
iOS has no MCP surface, teleport-history dropdown, or split cockpit;
no socket/background listener/foreground service implied, relay stays
foreground-only at wiring per cycle 446):

- **McpControlCenterScreen (+270/-36):** 4-scope picker in
  `McpAccessScope` order (SF Symbols shield/wifi/globe/cloud for
  Shield/Wifi/Public/Cloud), 48pt chips, `mcp_scope_<lower>` tags,
  per-scope display URL (relay/public blank placeholders
  `wss://your-relay.example.com/mcp-relay` /
  `https://your-tunnel.example.com/mcp`, running endpoint wins
  LAN/loopback, running public wins stored), status summary
  (relay appends relay state), internet banner for public/relay
  scopes (alpha 0.45), public/relay URL fields validated via
  cycle-445 `McpRelayProtocol` (labels/placeholders/supporting text/
  apply notices/tags exact), client-config snippet shape
  (websocket-relay vs url), Quick Permission Profiles.
- **TeleportHistoryDropdown (+408 new):** `formatRecentTeleportAge`
  (≤0 → "", future → Just now, m/h/d), trigger/panel/search/item
  tags, chevron 180ms/180°, enter 180+200, exit 150+180, 48pt
  targets, list max 216, empty/no-match/show-all text, clear-all /
  close visibility rules.
- **TeleportModalSheet (+209/-27):** banner enter fade 200ms /
  exit 260ms, reduced-motion = no transition + progress snap
  (220ms tween otherwise; iOS wiring uses
  `UIAccessibility.isReduceMotionEnabled`, Android reads
  ANIMATOR_DURATION_SCALE), silent-local hidden unless FAILED,
  history toggle keyed by attemptId, select collapses history,
  banner tags/alphas.
- **Root (+107/-52):** MCP pending-approval overlay suppression in
  MCP's own card (pre-login MCP_AGENT / WORLD / MORE+MCP_AGENT),
  max width 460, kill-switch source "Global App Overlay",
  case-insensitive tab/zen requests (leaving WORLD clears zen,
  zen-on forces WORLD), split cockpit ≥840 width, 0.64/0.36,
  expand button tag/label, secondary banners skip RADAR.
  iOS split = regular-width only at wiring.
- **Prefs (+46):** `mcp_access_scope` with legacy `mcp_lan_enabled`
  fallback + mirror-write (LAN/REMOTE_PUBLIC), public/relay URLs
  trimmed + 512 cap, per-grid `recent_teleports_<sanitized>`.
- **RecentTeleportCodec (+58):** pipe codec, `\`→`\\`, `|`→`\p`,
  newline stripped, 32 cap, tolerant decode (bad lines skipped,
  bad timestamp → 0, mergeRecent on decode).
- **InventoryActionLogic (+35/-3):** asset types 24/25/49/56/57
  named, full label table, link-aware label ("Notecard link"),
  wearable/attachable via effective type, primary tap follows
  resolved target (landmark/notecard/texture, else action sheet).
- **LoginScreen (+32/-3):** MCP_AGENT startup overlay, title
  "MCP Agent Server", `login_mcp_button`, back → NONE,
  case-insensitive overlay requests, DIAGNOSTICS direct flag.
- **WorldScreen (+38/-1) / MoreScreens (+18) / OutfitBomDialogs
  (+28/-19) / AutoBugReporter (+4):** world-tools subtitle/tags/
  420 max height, More null-target root rule, outfit dedupe by
  item+link-target id + summary string, `recentBreadcrumbs`
  limit 30 clamped 1...MAX.

## D contract credited (Models.kt +156/-4, pulled forward)

- `TeleportHistoryEntry` labels + `matchesQuery` (region / comma /
  slash / slurl-like), `TeleportHistoryFilter` MAX 32, same-spot
  2m (dist² ≤ 4, handle match else case-insensitive name),
  mergeRecent newest-first dedupe, token-AND filter.
- `InventoryState` link resolution: `isLink` 24/25, `findItem`,
  cycle-safe `resolveItem`/`linkTargetId`, `effectiveAssetType`
  invType fallback table (incl. 18 wearable flags&0xFF → 13/5,
  22→49, 25→56, 26→57), `resolveWearableCode` 1...16.
  Base-candidate; base untouched (U-67), shell-local policy only.

## Verification

Vectors `McpControlTeleportUiVectors.py` 178/178 PASS;
`swift_balance ([], 0)` ×2 via fixed `vectors.py` import;
12 XCTest staged. No live sockets. No Xcode — Apple proof pending,
UNVERIFIED-ON-APPLE. Disk 67 GB.

## Catch-up gaps

- G-447-1: s896 landing flag (queue …446 → 447; land 445 → 446 → 447).
- G-447-2: actual SwiftUI surfaces (control center, dropdown,
  banner, split cockpit) + host wiring/Keychain; policy unwired.
- G-447-3: XCTest/device proof; reduced-motion + regular-width
  split behaviour on hardware.
- G-447-4: base claim for TeleportHistory/InventoryState contract
  (U-67 in flight, base untouched).
- G-447-5: sub-chunks D remainder (renderer/scene) + E tests.
