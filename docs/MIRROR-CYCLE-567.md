# Mirror cycle 567 — iOS leg

Target: Android PR #540 remainder (merge `7cbeceea`) "Add shared
state kit, live SimStats telemetry, and 22-screen canonical
parity", translated to iOS parameters only (touch, single-window
SwiftUI scene, safe areas, scene lifecycle/background limits, iOS
sandbox/entitlements — not macOS, no shell code copied).

## Contract mirrored (policy level)

- Shared state kit: `StateBlockKind` empty/loading/error/offline
  with SF Symbol per kind, assertive VoiceOver only for error,
  `linkpoint_state_block_<kind>` identifiers, optional clamped
  progress (indeterminate loader when loading without progress),
  capped diagnostic log, primary/secondary CTA pairing rules,
  44pt iOS touch target (Android 48dp), 520pt max content width,
  shimmer 0.32–0.78 alpha / 1050ms gated by Reduce Motion and
  scene-active, card-list/tree/detail skeletons (tree indent
  cycles 0/16/32pt).
- SimStats telemetry: Low 140 identity, LLStatID table
  (0 dilation, 1 sim FPS, 2 physics FPS, 3 agent updates,
  4 frame ms, 13 agents, 15 active scripts), decoder contract
  (Region 4×U32 + U8 count of U32/F32 stat blocks, truncated
  tail ignored, non-finite dropped, last duplicate wins),
  1 Hz emit throttle, diagnostics tile order (Sim FPS / Time
  Dilation / Ping RTT / Packet Loss) + Copy Telemetry Snapshot,
  snapshot text in origin field order.
- Transactions: All/Payments(outgoing)/Receipts(incoming) tabs,
  search over counterparty/description/simulator message/id/
  owner, session inflow/outflow totals excluding failed notices,
  itemized receipt text, LindeX buy as external-browser handoff,
  send/buy gated on connected.
- OfflineGrid: account/oar/assets/cache tabs; local account
  create/reset validation, name normalisation, legacy 4-field and
  extended 5-field `residents.properties` parsing, Application
  Support sandbox placement, tmp+rename writes; OAR export entry
  plan (archive.xml, settings/<region>.xml,
  objects/<name>_<n>_<uuid>.xml), import entry gate, prim
  sanitising with origin clamps (pos 0–256, z 0–4096, scale
  0.05–64, centre/terrain defaults), searchable prim inspection,
  per-bucket vs clear-all cache confirmation.
- Parity routes: CACHE/NOTICES/PROFILE standalone More routes
  resolved exactly as Android `resolveSubViewKey` (unknown → nil),
  Notices im/system tabs, single-window push presentation, 44pt
  rows, search above keyboard.

## Origin defects not copied

- `packetLossRatio` is a lifetime ratio — an early loss burst
  skews it for the whole session. Here: windowed counter deltas
  since the previous sample; zero-sent window or counter reset
  re-baselines to nil instead of a fabricated ratio.
- Stale SimStats shown as live: previous fields carry forward
  indefinitely and `hasLiveSample` only checks `updatedAtMs > 0`.
  Here: 5s freshness window, carry-forward only while fresh,
  snapshot gains an explicit `| Stale` marker.
- NaN unclamped: `clampProgress`/`coerceIn` pass NaN through;
  negative agent/script counts and ping survive. Here: every
  value finite-checked and range-clamped, non-finite progress is
  no progress.
- Any-region stats accepted: `onSimStats` ignores the packet's
  region. Here: current-region (x, y) match required, plus
  clock-regression and scene-not-active rejections (iOS
  background limits; fresh sample required after foreground).
- LocalGrid `passwordHash` exposed to UI in the account data
  class. Here: `LocalGridAccountSummary` has no hash field, only
  `hasCustomPassword`.
- Malformed `residents.properties` lines silently deleted on the
  next write (readMap drops unparseable lines, writeMap rewrites
  only parsed ones). Here: malformed lines are quarantined and
  preserved verbatim.
- Regex OAR import does not round-trip: XML entities in prim /
  region names are never decoded, so `Tom &amp; Jerry` reimports
  literally. Here: escape/decode pinned as a round-trip contract
  (named + numeric entities), import reads the name from decoded
  XML, never the sanitised file name; tar entry names are gated
  against absolute paths / `..` traversal and declared sizes are
  capped before allocation.

Also bundled (owed since s1236, scoped s1239): the two test-module
compile fixes — conditional `canImport(LinkpointCore)`/`Linkpoint`
import in FilamentMetalHostIntegrationTests, and pattern-matching
`XrProbeResult.absent` instead of `XCTAssertEqual` in
CameraXrAndVoiceTests — so the next Appetize run verdicts past
those layers.

## Verification

swift_balance `([], 0)` on both new Swift files (vectors.py
import, targeted), python replica of the policy decisions
(progress clamp, windowed loss, throttle/region/scene gates,
freshness, totals, quarantine, entity round-trip, routes) PASS.
UNVERIFIED-ON-APPLE: no Xcode compile proof on this VM.

## Catch-ups

- G-567-1 live wiring: SwiftUI state-block/skeleton views consume
  the plan (replace bare empty/progress surfaces), base/session
  SimStats dispatch + diagnostics tiles + pasteboard copy,
  Transactions screen tabs/search/receipt sheet, OfflineGrid tab
  views with sandbox account store + document-picker OAR
  import/export, CACHE/NOTICES/PROFILE screens, localized strings.
- G-567-2 Xcode/Appetize verdict on this head.
