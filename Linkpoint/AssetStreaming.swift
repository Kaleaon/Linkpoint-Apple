// Linkpoint for iOS — smooth asset streaming, priority + LOD, STREAMING half (U-69, mirror cycle 28).
//
// The pure-Swift mirror of the Windows session-180 spec
// (`u69-asset-streaming-spec.md`, §§0–14) over design §14 U-69 and
// the Apple session-342 survey (`session342-u69-survey.md`,
// F342.1–F342.8). STREAMING + PRIORITY ONLY — the LOD half is NOT
// this file: its resolver, LOD Settings section and debug overlay
// already landed in mirror cycles 13/14 (`MeshLod.swift`,
// `LodPreferences.swift`, `LodSettingsView.swift`,
// `LodDebugOverlay.swift`, docs/LOD-UI-IOS.md + MESH-LOD-IOS.md)
// and are cross-referenced, never re-derived here (spec D-U69-6).
//
// THE MODEL (verbatim from the sources — do NOT "simplify" it):
// - Priority IS on-screen pixel area (F342.2): the official
//   viewer orders its texture queue by one number,
//   `mMaxVirtualSize` — "the largest virtual size of the image,
//   in pixels" (`llviewertexture.h:285-299`) — which already
//   folds distance + size together. Area scales as 1/d², so
//   distance is already inside the number; the shell never
//   computes a separate "distance priority" (spec §2, T2).
// - Boost classes break ties, never override size (spec D-U69-1,
//   T3): ON_DEMAND > AVATAR > UI > WORLD. These are shell-side
//   display labels until the landing pins the official
//   `EBoostLevel` enum — `llgltexture.h` 404'd in the survey
//   (G-U69-1 / K-U69-6); if the official enum has more members
//   the table extends, it does not re-derive.
// - The queue is a priority queue, not a FIFO (F342.1): only the
//   highest-priority request gets service time; priorities are
//   re-set live as the camera moves; requests wait near the queue
//   "where they can be cheaply reprioritized". The card therefore
//   shows a MOVING queue — counts change every poll, and that is
//   correct behaviour, not churn (spec §2).
// - Demotion is delay, never a drop (spec §2, T9, D-U69-8): a
//   demoted request still completes when its turn comes. The
//   only cancellation the design allows is an object leaving the
//   region (T16). The shell offers NO "cancel download" control.
// - On-demand jumps the queue, capped (spec §4, D-U69-2): 1
//   on-demand slot of the texture gate's 2, so the scene queue
//   always keeps ≥ 1 slot (T6). Textures only in M3 (D-U69-7);
//   a mesh/material id returns unsupported until the follow-up
//   lands (O-U69-3).
// - Discard levels are the texture LOD (F342.3, T4): halving per
//   level — 1024 → 512 is 1 level, → 256 is 2, → 128 is 3.
//   `discardFor` today caps the DECODE at 512 px AFTER the whole
//   codestream downloads (saves decode, not bandwidth — K-U69-5);
//   the fetch-side discard decision is the refinement half
//   (§5.2) and waits on the GetTexture-cap pin (G-U69-3).
// - Frame-budget pump (F342.1, spec §5.1): the official
//   `update(F32 max_time_ms)` is a main-thread pump with an
//   explicit time budget. At an 8 ms budget with 2 ms per
//   request the pump serves 4 requests per frame (T5 —
//   illustrative, not a measurement); the budget value itself
//   is the base claim's number, never hardcoded here (G-U69-10).
//   The pump shares one per-frame tick with U-68's motion
//   extrapolation (`lp_motion_tick`, F342.8).
// - The base fetchers are FIFO, priority-free, LOD-blind
//   (F342.6): `TextureFetcher` is a `Semaphore(2)` FIFO with a
//   `request(id)`-only shape and 0 instantiations in commonMain;
//   `MeshFetcher` / `MaterialFetcher` are `Semaphore(4)`,
//   `SculptFetcher` `Semaphore(2)`, all request-once with no
//   LOD parameter; `SceneStore` has no distance ordering. The
//   whole priority surface is ABSENT, not partial — zero
//   `updatePriority` / `maxVirtualSize` / `BOOST_` hits in
//   commonMain. The shell piece below is therefore the MODEL +
//   UI over a core that does not exist yet, and every seam says
//   so (`.pendingBase`), never faking a live queue.
//
// iOS parameters honoured (translation, never a copy of the
// WinUI shapes or any macOS code):
// - Touch input, single-window phone/tablet form factor: the
//   Diagnostics STREAMING card (§3), the Settings NETWORK rows
//   (§9) and the Cache screen rows (§9) live in one Asset
//   Streaming sheet from the connected view — the same
//   sheet-per-section pattern as Camera / Text Mode / LOD /
//   Voice moderation / Privacy / Motion Smoothing / Language /
//   Shadow Detail, because there is no unified Settings screen
//   in the iOS shell yet. SwiftUI, no UIKit. Safe areas / notch
//   are the sheet's own.
// - Strict app lifecycle: the card polls on the Diagnostics 1 s
//   timer (spec D-U69-3 — 0 events, no 1 Hz event flood); when
//   the app is backgrounded no poll runs and the snapshot goes
//   stale by the 10 s rule (T17), never silently held.
// - Sandbox: no file is written in M2 (spec §6) — the snapshot
//   is in-memory published state on the bridge; the persistent
//   -cache file (§5.3) is the follow-up claim's storage.
// - No background execution: the tick is a render-time call,
//   once per rendered frame, from the Filament world view when
//   it exists; when the viewport is hidden no frame is rendered
//   and no tick is needed.
//
// KOTLIN/NATIVE INTEROP — CONFIRM AT FIRST XCODE BUILD
// (UNVERIFIED-ON-APPLE): Foundation only, no bridge call in
// this file. The §8 C-ABI names (`lp_streaming_json`,
// `lp_streaming_capabilities_json`, `lp_streaming_fetch_now`,
// `lp_streaming_tick`) are PROPOSALS ONLY — nothing frozen
// (freeze firm 152; proposed max 163 on the Session 179
// counting, spec §8.4). CORRECTION (F-C28-6, this cycle): the
// header draft now CARRIES the U-69 streaming section — a
// sibling cycle-28 agent landed it in the linux-seed working
// tree (`include/linkpoint_base.h:5961+`, uncommitted) while
// this cycle was running, so the spec's §8 "0 stream hits" pin
// is stale as of this cycle. The section adds, beyond §8,
// seven pure-function declarations (`lp_streaming_virtual_size`,
// `lp_streaming_boost_rank`, `lp_streaming_discard_levels`,
// `lp_streaming_pump_requests_per_frame`,
// `lp_streaming_burst_frames`, `lp_streaming_scene_slots_kept`,
// `lp_streaming_pill_total`) plus the constants
// (`LP_STREAMING_TEXTURE_GATE_SLOTS` 2, `ON_DEMAND_CAP` 1,
// `STALE_SNAPSHOT_SECONDS` 10) and the honest-limit string —
// all proposed-only, and their arithmetic agrees with the
// Swift model below (T1–T7). Convention difference, recorded
// not fixed: the header's pure functions return -1 for invalid
// inputs (negative / NaN / cap > gate), while this file clamps
// (a virtual size is never negative here) — the shell never
// passes an invalid input, so there is no behavioural conflict.
// The header also records the session-global shape
// (`lp_streaming_tick(void)`, no session handle, like
// `lp_lod_json`) and that the actions return `LP_NOT_LINKED`
// until the export lands (the claim reconciles the spec's
// `LP_UNSUPPORTED` code name). The bridge's
// `requestStreamingTick()` / `fetchTextureNow(_:)` return
// `.pendingBase` / `.unsupported` until the base half lands.
// TODO(first-Xcode-build): pin the `lp_streaming_json`
// snapshot shape against the landed getter (flat snake_case
// keys per C7), the `StreamingSnapshot` decoding, and the
// `lp_streaming_tick()` call site in the Filament render loop
// beside `lp_motion_tick()`.
//
// NOT IN THIS CHUNK (open remainder):
// - M3 streaming pill (§7): spec-only — "STREAMING n pending"
//   over the 3D viewport's bottom edge, shown when n > 0, tap
//   navigates to Diagnostics · 5020. No 3D view exists in M2,
//   so there is no pill to attach; `streamingPillCount` below
//   is the count the pill will read, verified now (T20).
// - Discard refinement (§5.2): no "refining…" state until the
//   GetTexture-cap pin lands (G-U69-3); a texture that arrives
//   whole is shown as arrived, never as "coarse, refining".
// - Persistent cache + bandwidth adaptation (§5.3): follow-ups.
//   No rate, no ETA, no percentage anywhere (D-U69-5) — bytes
//   this session only.
// - Mesh/material on-demand (O-U69-3), boost-enum pin (G-U69-1),
//   Firestorm mechanism pin (G-U69-2), region-leave trigger
//   (O-U69-6), `animationNow()` public accessor (O-U69-5).
// - No §12 open item is decided here: the streaming base-claim
//   pre-stage (O-U69-1/O-U69-8), the U-60 gate wording follow
//   (O-U69-2), the TextureFetcher/SculptFetcher wiring (O-U69-4),
//   the pill tap target follow (O-U69-7).
//
// Test vectors: docs/ASSET-STREAMING-IOS.md §Test vectors
// (T1–T20, spec §10 goldens transliterated) —
// `cycle28-ios-u69-streaming-vectors.py`.

import Foundation

/// Shell-side boost classes (spec D-U69-1): ON_DEMAND > AVATAR
/// > UI > WORLD. Display labels only — the base claim owns the
/// official `EBoostLevel` enum pin (G-U69-1). Boost breaks ties;
/// it never overrides virtual size (T3).
enum StreamingBoostClass: Int, Comparable, CaseIterable {
    case world = 0
    case ui = 1
    case avatar = 2
    case onDemand = 3

    static func < (lhs: StreamingBoostClass, rhs: StreamingBoostClass) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The class label as shown in the top-waiting row — never a
    /// wire value.
    var label: String {
        switch self {
        case .onDemand: return "On-demand"
        case .avatar: return "Avatar"
        case .ui: return "UI"
        case .world: return "World"
        }
    }
}

/// On-screen pixel area (spec §2, T1): a 1024×1024 texture drawn
/// at 256×256 screen px has virtual size 65,536 px. The queue's
/// ordering key — distance + size already folded in.
func streamingVirtualSize(screenWidthPx: Double, screenHeightPx: Double) -> Double {
    max(0, screenWidthPx) * max(0, screenHeightPx)
}

/// Virtual size after a distance change (spec §2, T2): area
/// scales as 1/d² — at twice the distance the same asset
/// occupies a quarter of the area. `distanceRatio` is
/// newDistance / oldDistance; 0 or negative fails safe to the
/// unchanged size (never a divide-by-zero).
func streamingVirtualSizeAtDistance(_ virtualSize: Double, distanceRatio: Double) -> Double {
    guard distanceRatio > 0 else { return virtualSize }
    return virtualSize / (distanceRatio * distanceRatio)
}

/// Queue order (spec §2, T3, T8): higher virtual size first;
/// equal size breaks on boost class (ON_DEMAND > AVATAR > UI >
/// WORLD); a full tie keeps input order — the caller passes the
/// arrival index and this comparator never re-orders equal
/// entries by itself (the viewer's insertion order / Kotlin
/// stable-sort rule, same as `selectSpotShadowLights`).
/// Returns true when `a` outranks `b`.
func streamingOutranks(
    aVirtualSize: Double, aBoost: StreamingBoostClass, aIndex: Int,
    bVirtualSize: Double, bBoost: StreamingBoostClass, bIndex: Int
) -> Bool {
    if aVirtualSize != bVirtualSize { return aVirtualSize > bVirtualSize }
    if aBoost != bBoost { return aBoost > bBoost }
    return aIndex < bIndex
}

/// Discard levels between two sizes (spec §5.2, T4): halving per
/// level — 1024 → 512 is 1, → 256 is 2, → 128 is 3; 2048 → 512
/// is 2; equal sizes are 0. A target LARGER than the source is
/// 0 (never negative — a texture never refines past full
/// resolution). The halving loop counts levels, never pixels.
func streamingDiscardLevels(fromSize: Int, toSize: Int) -> Int {
    guard fromSize > 0, toSize > 0, toSize < fromSize else { return 0 }
    var levels = 0
    var size = fromSize
    while size > toSize {
        size /= 2
        levels += 1
    }
    return levels
}

/// Requests served per pump (spec §5.1, T5): floor of
/// budget / ms-per-request. At 8 ms with 2 ms per request the
/// pump serves 4 per frame (illustrative — 2 ms/request is not
/// a measurement, and the 8 ms budget is the base claim's
/// number, never hardcoded here; the shell displays `budgetMs`
/// from the snapshot, G-U69-10).
func streamingPumpRequestsPerFrame(budgetMs: Double, msPerRequest: Double) -> Int {
    guard budgetMs > 0, msPerRequest > 0 else { return 0 }
    return Int(budgetMs / msPerRequest)
}

/// Frames to drain a burst (spec §5.1, T5): ceil of
/// total / per-frame. A 200-texture region-entry burst at 4 per
/// frame needs ≥ 50 frames.
func streamingFramesToDrain(totalRequests: Int, requestsPerFrame: Int) -> Int {
    guard totalRequests > 0 else { return 0 }
    guard requestsPerFrame > 0 else { return totalRequests }
    return (totalRequests + requestsPerFrame - 1) / requestsPerFrame
}

/// The texture gate's slot count (`TextureFetcher`:
/// `Semaphore(2)` — F342.6). The on-demand cap (spec §4,
/// D-U69-2) is 1 of those 2 slots, so the scene queue always
/// keeps ≥ 1 slot (T6): `sceneSlotsKept = gateSlots - 1`.
let streamingTextureGateSlots: Int = 2

/// On-demand slots (spec D-U69-2): 1 of the texture gate's 2.
/// Revisable if the base claim changes the gate size
/// (G-U69-11); the RULE (scene keeps a slot) is not revisable.
let streamingOnDemandCap: Int = 1

/// Scene-queue slots left when the on-demand cap is fully used
/// (T6): 2 − 1 = 1. A burst of 5 on-demand requests has at most
/// 1 in flight and 4 waiting on-demand — still ahead of the
/// scene queue in order, never ahead of it in concurrency.
func streamingSceneSlotsKept(gateSlots: Int = streamingTextureGateSlots, onDemandCap: Int = streamingOnDemandCap) -> Int {
    max(0, gateSlots - onDemandCap)
}

/// The M3 pill count (spec §7, T20): textures + meshes +
/// materials + sculpts pending. The pill shows only when this
/// is > 0 and the session is connected; it never shows a
/// percentage, a rate, or an ETA.
func streamingPillCount(textures: Int, meshes: Int, materials: Int, sculpts: Int) -> Int {
    max(0, textures) + max(0, meshes) + max(0, materials) + max(0, sculpts)
}

/// Staleness threshold (spec §3.2, T17): a snapshot older than
/// 10 s shows "—" on every row with the card-level stale line.
/// The 1 s poll keeps this rare; a stalled base is visible, not
/// papered over.
let streamingStaleAfterSeconds: TimeInterval = 10

/// Poll cadence (spec D-U69-3): the Diagnostics 1 s timer.
/// 0 events — no 1 Hz event flood (diagnostics D1; the U-68
/// 0-event precedent).
let streamingPollIntervalSeconds: TimeInterval = 1

/// Asset kinds in the snapshot (spec §8.1 `top_waiting.kind`).
enum StreamingAssetKind: String {
    case texture
    case mesh
    case material
    case sculpt
}

/// The top-waiting asset (spec §3.1 / §8.1): asset id (short
/// UUID) + kind + virtual size, with requested vs decoded
/// discard kept SEPARATELY (T19) — the two numbers are never
/// merged into one "quality" figure. Both discard fields are
/// nil until refinement lands (§5.2); a decoded discard coarser
/// than requested means mid-refinement, not broken.
struct StreamingTopWaiting {
    let id: String
    let kind: StreamingAssetKind
    let virtualSize: Int
    let requestedDiscard: Int?
    let decodedDiscard: Int?

    /// True while the asset is mid-refinement: decoded coarser
    /// than requested (T19). False when either field is nil —
    /// no refinement state exists to report.
    var isMidRefinement: Bool {
        guard let requested = requestedDiscard, let decoded = decodedDiscard else { return false }
        return decoded > requested
    }
}

/// The streaming snapshot (spec §8.1 `lp_streaming_json`,
/// proposed-only): flat snake_case keys, counts are queue
/// lengths, never estimates. `budgetMs` is nil until the pump
/// lands; `topWaiting` is nil when the queue is empty.
/// `fetchedAt` is shell-side (when this snapshot was read) —
/// the staleness rule (T17) runs on it, never on a base clock.
struct StreamingSnapshot {
    let texturesPending: Int
    let meshesPending: Int
    let materialsPending: Int
    let sculptsPending: Int
    let bytesDownloadedSession: Int
    let topWaiting: StreamingTopWaiting?
    let budgetMs: Int?
    let budgetOverrunsSession: Int
    let onDemandInFlight: Int
    let onDemandCap: Int
    let noAssetFetch: Bool
    let fetchedAt: Date

    /// Total pending across all four kinds — the M3 pill count
    /// (T20).
    var totalPending: Int {
        streamingPillCount(
            textures: texturesPending, meshes: meshesPending,
            materials: materialsPending, sculpts: sculptsPending
        )
    }

    /// Staleness (T17): older than 10 s. The card shows "—" on
    /// every row with the stale line when this is true.
    func isStale(now: Date = Date()) -> Bool {
        now.timeIntervalSince(fetchedAt) > streamingStaleAfterSeconds
    }

    /// The all-zero snapshot the card shows after a successful
    /// poll of an empty queue: real zeros (empty queue), never
    /// "—" — a count of 0 after a successful poll IS a real zero
    /// (spec §3.2). The bridge never constructs this; it is the
    /// shape the base getter returns for an idle session.
    static func empty(now: Date = Date()) -> StreamingSnapshot {
        StreamingSnapshot(
            texturesPending: 0, meshesPending: 0, materialsPending: 0, sculptsPending: 0,
            bytesDownloadedSession: 0, topWaiting: nil, budgetMs: nil,
            budgetOverrunsSession: 0, onDemandInFlight: 0,
            onDemandCap: streamingOnDemandCap, noAssetFetch: false, fetchedAt: now
        )
    }
}

/// The capabilities snapshot (spec §8.1
/// `lp_streaming_capabilities_json`, proposed-only): every key
/// false until its base half lands; `meshLodFetch` flips with
/// the Session 169 base claim, not with this spec. The
/// milestone-true rule (Session 172 pattern): a key is true
/// only when the capability is live in the running build, never
/// when it is specced. `persistentCache` stays false after
/// mirror cycle 75 even though the persistent store landed:
/// the store exists, but no fetcher consumes it yet, so
/// cache-first fetching is NOT a live capability — the
/// milestone-true rule reads the fetch path, not the store.
struct StreamingCapabilities: Equatable {
    let priorityQueue: Bool
    let liveReprioritization: Bool
    let onDemand: Bool
    let discardRefinement: Bool
    let frameBudgetPump: Bool
    let persistentCache: Bool
    let bandwidthAdaptation: Bool
    let meshLodFetch: Bool

    init(
        priorityQueue: Bool = false,
        liveReprioritization: Bool = false,
        onDemand: Bool = false,
        discardRefinement: Bool = false,
        frameBudgetPump: Bool = false,
        persistentCache: Bool = false,
        bandwidthAdaptation: Bool = false,
        meshLodFetch: Bool = false
    ) {
        self.priorityQueue = priorityQueue
        self.liveReprioritization = liveReprioritization
        self.onDemand = onDemand
        self.discardRefinement = discardRefinement
        self.frameBudgetPump = frameBudgetPump
        self.persistentCache = persistentCache
        self.bandwidthAdaptation = bandwidthAdaptation
        self.meshLodFetch = meshLodFetch
    }

    /// The M2 honesty line the card shows until the first
    /// capability flips: no streaming capability is live yet.
    static let noneLive = StreamingCapabilities()
}

/// The on-demand fetch outcome (spec §4 / §8.3
/// `lp_streaming_fetch_now`, proposed-only). The call is
/// one-shot and idempotent: calling it twice for the same id
/// while it is already on-demand in flight returns success
/// with no second request. The shell never retries it on a
/// timer; a failed on-demand fetch surfaces through
/// `failure(id)` and the normal retry path.
enum OnDemandFetchResult {
    /// Queued, or already on-demand in flight (no second
    /// request made).
    case queued
    /// The base half is unlanded: contract-only in M2 (§6) —
    /// `lp_streaming_fetch_now` returns `LP_UNSUPPORTED` in M2
    /// builds. No drag handle, no "fetch now" button in M2.
    case unsupported
    /// A non-texture id until the mesh/material follow-up lands
    /// (O-U69-3); the action takes a texture id only in this spec
    /// (D-U69-7).
    case unsupportedForKind
    /// A malformed id.
    case invalidArgument
    /// The on-demand cap is full (D-U69-2) — the caller does
    /// NOT retry; the request stays a scene-queue request.
    case busy
    /// The U-60 gate is on (`noAssetFetch`): fetch suppressed,
    /// not an empty queue (T10).
    case gateOn
}

/// The per-frame pump outcome (spec §5.1): the renderer calls
/// `lp_streaming_tick()` once per rendered frame beside
/// `lp_motion_tick()` (U-68 §5) — one tick, shared, no second
/// loop, no timer, no background thread the shell starts.
enum StreamingTickResult {
    /// No session — before login.
    case noSession
    /// The base half is unlanded: no pump, no tick. The M2
    /// card's budget row stays NOT CONNECTED (§3.1).
    case pendingBase
    /// A tick ran this frame (`LP_OK`).
    case ticked
}
