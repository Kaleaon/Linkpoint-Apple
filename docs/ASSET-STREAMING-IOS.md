# Asset streaming, priority + LOD — STREAMING half — iOS shell-side piece (U-69, mirror cycle 28)

Mirror cycle 28, 2026-12-01 06:26 CST. The Windows session-180 spec
(`u69-asset-streaming-spec.md`, §§0–14) over design §14 U-69 and the
Apple session-342 survey (`session342-u69-survey.md`, F342.1–F342.8),
translated into iOS parameters — never a copy of the WinUI shapes or
any macOS code. **STREAMING + PRIORITY ONLY.** The LOD half is NOT
this piece: its resolver, LOD Settings section and debug overlay
already landed in mirror cycles 13/14 (`MeshLod.swift`,
`LodPreferences.swift`, `LodSettingsView.swift`,
`LodDebugOverlay.swift`, docs/LOD-UI-IOS.md + MESH-LOD-IOS.md) and are
cross-referenced, never re-derived (spec D-U69-6).

## What landed

- `Linkpoint/AssetStreaming.swift` (new) — the pure-Swift model:
  virtual size (T1/T2), boost classes ON_DEMAND > AVATAR > UI >
  WORLD (D-U69-1), discard levels (T4), frame-budget pump arithmetic
  (T5), on-demand cap 1 of the texture gate's 2 (T6, D-U69-2), M3
  pill count (T20), 10 s staleness (T17), the `StreamingSnapshot`
  shape mirroring the §8.1 `lp_streaming_json` proposal,
  `StreamingCapabilities` (all false — milestone-true rule),
  `OnDemandFetchResult`, `StreamingTickResult`.
- `Linkpoint/AssetStreamingView.swift` (new) — the Diagnostics
  STREAMING detail card ([NET-03-STRM], §3.1 rows in order) + the
  Settings NETWORK pointer rows + the Cache screen pointer rows
  (§9) + the contract-only on-demand section (§4), in one Asset
  Streaming sheet from the connected view.
- `Linkpoint/SessionBridge.swift` — U-69 section: published
  `streamingSnapshot` (nil before the first poll), the
  `streamingCapabilities` all-false accessor,
  `requestStreamingTick()` (`.pendingBase` seam, shared with the
  U-68 tick), `fetchTextureNow(id:)` (`.unsupported` in M2,
  U-60 gate short-circuit first), `streamingTickStateLabel`, header
  doc entry.
- `Linkpoint/LinkpointApp.swift` — "Asset streaming" button + sheet
  on the connected view.
- `project.pbxproj` — 2 files, fresh ids `...600A9`–`...600AC` above
  verified max `...600A8`.
- README status updated.

## M2 ship shape (spec §6)

- Diagnostics STREAMING card: LIVE. Counts are real; in M2 they are
  mostly 0 (textures/sculpts unwired — K-U69-1) with meshes/materials
  live. Budget + on-demand rows NOT CONNECTED with their honest lines.
- Settings NETWORK rows: UNCHANGED. Maximum Bandwidth DISABLED (G8);
  Disk Cache Capacity LIVE as a displayed budget. One streaming-pointer
  sentence on the bandwidth row's honest line (§9).
- Cache screen rows: UNCHANGED — pointer only, no row change (§9).
- On-demand: CONTRACT-ONLY. No drag handle, no "fetch now" button in
  M2. The honest-limit sentence is carried verbatim:
  "On-demand fetch jumps the queue; it cannot make the grid serve
  faster."
- No file written in M2. No shell-side priority computation in M2
  (D-U69-4). No rate, no ETA, no percentage anywhere (D-U69-5).

## Base / spec / survey surface table

Read-only re-verification against local base-seed HEAD `3062b74`
(U-65 claim, tree dirty — main session; NOT modified) and the C-ABI
header draft at
`~/workspace/linkpoint-repos-work/linux-seed/include/linkpoint_base.h`:

| Surface | Status | Pin |
|---|---|---|
| `TextureFetcher` gate | FIFO `Semaphore(2)`, `request(id)`-only, 0 instantiations in commonMain (K-U69-1) | `TextureData.kt:77-79`, re-read this cycle |
| `MeshFetcher` / `MaterialFetcher` gate | `Semaphore(4)`, wired in `ViewerSession` | `AssetFetcher.kt:23-25` / `:74-76`; `ViewerSession.kt:378-382` |
| `SculptFetcher` gate | `Semaphore(2)`, 0 instantiations (K-U69-1) | `AssetFetcher.kt:125` |
| Priority surface | ABSENT — 0 `updatePriority` / `maxVirtualSize` / `virtualSize` / `BOOST_` hits in commonMain | F342.6, re-verified this cycle |
| `lp_streaming_*` in header draft | PROPOSED-ONLY section landed mid-cycle (see F-C28-6): 2 getters (`lp_streaming_json`, `lp_streaming_capabilities_json`) + 2 actions (`lp_streaming_fetch_now`, `lp_streaming_tick`) + 7 pure functions + constants; nothing frozen, freeze firm 152, proposed max 163 | `linkpoint_base.h:5961+`, spec §8.4 |
| `lp_lod_json` et al. | The LOD claim's names (Session 168), NOT re-proposed here | spec §8, header `:2711` / `:2743` |
| Official viewer priority model | Priority queue by `mMaxVirtualSize`; `update(max_time_ms)` pump; boost on creation | F342.1 / F342.2 |
| Firestorm on-demand | Drag-drop / double-click, 15–30 s → under 2 s (2021); mechanism unpinned (G-U69-2) | F342.5 |
| U-60 gate seam | `noAssetFetch` — the bridge's `textModePreferences.noAssetFetch` drives the card's gate line | T10, `TextModePreferences.swift:51` |

## iOS parameters (translation, never a copy)

- Touch input, single-window phone/tablet form factor: one sheet
  from the connected view — the sheet-per-section pattern (Camera /
  Text Mode / LOD / Voice moderation / Privacy / Motion Smoothing /
  Language / Shadow Detail), because there is no unified Settings
  screen and no Diagnostics screen in the iOS shell yet. SwiftUI
  Form, no UIKit; safe areas / notch are the sheet's own.
- Strict app lifecycle: the card polls on the Diagnostics 1 s timer
  (D-U69-3, 0 events); backgrounded, no poll runs and the snapshot
  goes stale by the 10 s rule (T17), never silently held.
- Sandbox: no file written in M2; the snapshot is in-memory published
  state on the bridge.
- The M3 pill (§7) is spec-only: no 3D view exists in M2, so there is
  no pill to attach; `streamingPillCount` is the count the pill will
  read, verified now (T20).

## Test vectors

`cycle28-ios-u69-streaming-vectors.py` — T1–T20 from spec §10,
transliterated from the exact Swift logic in `AssetStreaming.swift`,
plus source pins P1–P28 (P25b–e assert the header draft's U-69
section, F-C28-6) and the cycle-25 regression set. Goldens:

- T1 virtual size: 1024×1024 at 256×256 → 65,536; 512×512 at 512×512
  → 262,144 — B completes first.
- T2 distance: ×2 distance → ×0.25 area.
- T3 boost: equal size — ON_DEMAND > AVATAR > UI > WORLD; 262,144
  world outranks 65,536 avatar (boost breaks ties, never overrides
  size).
- T4 discard: 1024→512 = 1; →256 = 2; →128 = 3; 2048→512 = 2;
  512→512 = 0.
- T5 pump: 8 ms / 2 ms → 4 per frame; 200 textures → ≥ 50 frames.
- T6 cap: gate 2, cap 1 → scene keeps ≥ 1 slot; burst of 5 → at most
  1 in flight.
- T7 mesh LOD bytes (illustrative): header 256 B + lowest LOD 4 KiB
  = 4,352 B of 512 KiB = 0.83%.
- T8 reprioritization: A 100,000 → 1,000, B rises to 90,000 — B
  overtakes, A demoted not lost.
- T9 demotion is delay; T10 U-60 gate (gate line, not zeros); T11
  off-screen virtual size 0 — lowest priority, never dropped in
  region; T12 cache-first (follow-up — no persistent cache in M2,
  the model reports nothing cached); T13 failure remembered; T14
  release after upload; T15 mesh-upgrade flip pair d=29 → 0 /
  d=28 → 1 (LOD-half cross-check, matches `lod-ui-spec.md` §11 T5);
  T16 region-leave is the only cancel; T17 staleness > 10 s → "—"
  + stale line; T18 burst 200 × 256 KiB = 50.0 MiB (illustrative);
  T19 requested vs decoded discard kept separate, decoded coarser
  than requested = mid-refinement; T20 pill count 12+5+3+0 = 20.

## Findings

- F-C28-1 — No Diagnostics screen and no unified Settings screen
  exist in the iOS tree yet, so the §3 card and the §9 pointer rows
  share one Asset Streaming sheet (the established sheet-per-section
  pattern). When a Diagnostics screen lands, the card moves there;
  the sheet is the host, not the identity.
- F-C28-2 — Base pins re-verified live at HEAD `3062b74` (read-only):
  the `Semaphore(2)` / `(4)` / `(2)` gates, the unwired
  TextureFetcher/SculptFetcher, and the zero-hit priority surface all
  hold. `ViewerSession.kt` fetcher wiring moved to `:378-382` (the
  spec's `:376-380` at `1051e68` — the same K-U69-2 drift class).
- F-C28-3 — SUPERSEDED by F-C28-6 (below): the §8 names were
  proposals-only with 0 header hits when the spec was written;
  the header section landed during this cycle.
- F-C28-6 — Header draft gained the U-69 streaming section
  MID-CYCLE: a sibling cycle-28 agent landed it in the
  linux-seed working tree (`include/linkpoint_base.h:5961+`,
  uncommitted, with `docs/U69-ASSET-STREAMING-PARAMETERS.md` +
  `tools/streaming_harness.cpp`) while this cycle was running —
  the first grep of this cycle still showed 0 `stream` hits, the
  vectors run showed 36. The section is PROPOSED-ONLY, nothing
  frozen ("+2 getters + 1 action + 0 events — proposed-only",
  `:6139-6142`); it adds seven pure-function declarations beyond
  §8 (`lp_streaming_virtual_size`, `lp_streaming_boost_rank`,
  `lp_streaming_discard_levels`,
  `lp_streaming_pump_requests_per_frame`,
  `lp_streaming_burst_frames`, `lp_streaming_scene_slots_kept`,
  `lp_streaming_pill_total`) plus the constants (texture gate 2,
  mesh 4, sculpt 2, on-demand cap 1, stale 10 s) and the
  honest-limit string — all agreeing arithmetically with the
  Swift model (T1–T7). Two convention differences, recorded not
  fixed: the header's pure functions return -1 for invalid
  inputs (negative / NaN / cap > gate) where the Swift model
  clamps, and the actions return `LP_NOT_LINKED` until the
  export lands (the claim reconciles the spec's `LP_UNSUPPORTED`
  code name). The header also pins the session-global shape
  (`lp_streaming_tick(void)`, no session handle, like
  `lp_lod_json`). Consequence for this piece: the spec §8 "0
  stream hits" pin is stale as of this cycle; the Swift header,
  bridge header doc, view footer and this doc were corrected in
  -session to the proposed-only section, and the vectors' P25
  now asserts the section's presence instead of its absence.
- F-C28-4 — `fetchTextureNow(id:)` returns `.unsupported` when
  there is no session (contract-only in M2); the `.gateOn` branch
  precedes the session check, so the gate line is truthful even
  before login. The U-60 gate wording follows the landed option name
  when it lands (O-U69-2).
- F-C28-5 — The M3 pill has no tap target yet beyond the spec's
  Diagnostics · 5020 navigation (O-U69-7); the sheet's footer
  carries the rule so the pill inherits it unchanged.

## Open items (carried, not decided)

- O-U69-1 / O-U69-8 — Streaming base-claim pre-stage (priority
  surface, live reprioritization, `update(maxTimeMs)` pump,
  discard-as-fetch, header-first mesh fetch, persistent cache,
  bandwidth adaptation). Claim order: after the LOD base claim per
  the Session 169 pre-stage.
- O-U69-2 — U-60 gate wording follows the landed option name.
- O-U69-3 — Mesh/material on-demand (texture cap does not transfer
  by analogy — different gates).
- O-U69-4 — TextureFetcher/SculptFetcher wiring (K-U69-1).
- O-U69-5 — `animationNow()` public accessor (shared with U-58/U-68).
- O-U69-6 — Region-leave detection trigger.
- O-U69-7 — Pill tap target follows a future streaming sub-view.
- O-U69-iOS-1 — First-Xcode-build pins: `lp_streaming_json`
  snapshot decoding, `lp_streaming_tick()` call site beside
  `lp_motion_tick()`, texture-id validation for
  `lp_streaming_fetch_now`.
- O-U69-iOS-2 — Diagnostics screen: when it lands, the STREAMING
  card moves out of this sheet into it (F-C28-1); the 1 s poll
  becomes the screen's own timer.

## NOT verified (needs real Apple tooling)

No Xcode compile here; no Simulator/device login run; no live
streaming leg (no priority queue exists in the core yet — the card
shows "—" until the base half lands, never a fabricated queue);
no live on-demand leg; the pill has never rendered (no 3D view).
Apple-side status UNVERIFIED-ON-APPLE. Base-seed untouched
(read-only greps + `git log`); linkpoint-mac untouched; no macOS
code. Disk 54 GB (BELOW the 55 GB floor; no downloads — source-only).
