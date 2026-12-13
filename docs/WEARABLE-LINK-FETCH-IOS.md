# Wearable link fetch — iOS (mirror cycle 476)

Android PR #144 merge `51d0368108122e6f014a9bba17e584c373c2b446`
"fix(wearables): resolve shape code zero and fetch unloaded link
targets via FetchInventory2" (3 files +696/-72), read exactly via
the PAT route (`gh.py`, `GH_LIMIT=1000000`).

## Bounded chunk landed

- `Linkpoint/WearableLinkFetchPolicy.swift` — pure decision
  layer: `FetchInventory2`/`InventoryAPIv3` capability gate
  (non-blank), `needsLinkTargetFetch` (AT_LINK only, non-null
  unloaded target, invType 6/17 object/attachment links excluded,
  worn-with-real-asset suppresses), single-wear decision order
  (RLVa add gate before fetch; no cap = immediate could-not-load
  notice + `AgentWearablesRequest`, never a null-asset wear),
  post-fetch resolution check, resolved-wear RLVa layer gate
  before null-asset refusal, transmit-null-asset re-request,
  ensure-loaded rounds (max 3, visited-threaded), FetchInventory2
  batches of 50 with top-level `agent_id` and `item_id`/`owner_id`
  pairs, fetched-item merge (null-id dropped, cross-folder dedupe,
  parent re-sorted by lowercased name), folder-outfit
  fetch-then-apply with labelled estimate, outfit prefetch links
  (folder + COF on replace), replace-outfit null-asset skip rule,
  and the exact unresolved-link notices / re-request conditions.
- Guarded resolver semantics in `WearableResolutionPolicy` and the
  duplicate `InventoryLinkResolution`: shape code 0 is a body part
  (effective type 13, slot Shape — the old `code != 0` exclusion
  classified unloaded shape links as clothing); body-part asset
  with non-body/invalid code resolves Shape, clothing with
  body/invalid code (incl. flags 0) resolves Shirt; unresolved
  wearable link codes 0...16. Session resolver delegates to the
  slot resolver (worn-first, then state), one resolver only.
- `LinkpointTests/WearableLinkFetchPolicyTests.swift` (8 XCTest)
  plus updated cycle-420 expectations.

Credited, not duplicated: cycles 420-422 wearable/COF resolution,
`AgentWearablesCofSyncPolicy`, `AgentWearablesFoundationPolicy`
(`AgentWearablesRequest` Low 381), `Inventory.swift` snapshot/link
resolution, RLVa policy (gates are inputs here).

Android defects not copied: optimistic `wearItem` true before the
async fetch (`.fetchThenWear` is pending, not worn); estimated
folder-outfit count returned as if applied (labelled estimate);
`runCatching` swallowing cancellation (shell must propagate
`CancellationError`, empty only on ordinary fetch/parse failure).

iOS parameters: touch, single-window, safe-area notice sheet
(48 pt targets), strict lifecycle — re-check connected state
after any fetch before applying, as Android re-checks
CONNECTED + circuit. No macOS/Android shell code copied.

## Catch-up / queue

- G-476-1: live `SessionBridge`/`WearablesController` wiring —
  execute fetch batches (FetchInventory2 POST, InventoryAPIv3
  per-item fallback), merge into the live snapshot, send
  `AgentWearablesRequest` on the decision paths, present notices.
- G-476-2: PR #292 merge `e8b0e834` (BoM/ARC/VisualParams
  version-token caching, 10 files +868/-78) — next bounded chunk;
  renderer cache policy, Filament/Metal translation.
- G-476-3: the rest of `b1aaaf5a..e8b0e834` is a 123-commit burst
  (PRs #174 notecard/permissions, #212 OpenSim harness, #245 lint,
  #131 Gradle verification, #261 notifications, plus merge/CI
  fixups), not just #144 + #292 — coordinator to queue; nothing
  else claimed mirrored by this leg.
- G-476-4: Xcode/Appetize verdict. UNVERIFIED-ON-APPLE (no Xcode
  on this VM); base untouched (U-67).
