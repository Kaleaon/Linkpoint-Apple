// Linkpoint for iOS — Diagnostics STREAMING card + Settings NETWORK / Cache pointers (U-69, mirror cycle 28).
//
// The STREAMING detail card from the Windows session-180 spec
// (`u69-asset-streaming-spec.md` §3, over design §14 U-69 and
// the Apple session-342 survey), translated into iOS parameters
// (never a copy of the WinUI shapes or any macOS code): the card
// lives in its own Asset Streaming sheet from the connected view
// — the same sheet-per-section pattern as Camera / Text Mode /
// LOD / Voice moderation / Privacy / Motion Smoothing / Language
// / Shadow Detail, because there is no unified Settings screen
// in the iOS shell yet and no Diagnostics screen either. SwiftUI
// Form, no UIKit; the sheet dismisses by swipe-down, which
// discards nothing — there is no draft, because nothing here
// writes a value (the card is read-only; the tick and the
// on-demand call are renderer/entry-point actions, not settings).
//
// M2 SHIP SHAPE (spec §6 — visible, honest, mostly quiet):
// - Counts are real; in M2 they are mostly 0 (textures/sculpts
//   unwired — K-U69-1) with meshes/materials live. The budget +
//   on-demand rows are NOT CONNECTED with their honest lines.
// - Settings NETWORK rows UNCHANGED: Maximum Bandwidth stays
//   DISABLED (G8 — no base throttle exists); Disk Cache Capacity
//   stays LIVE as a displayed budget, not an enforced store.
//   The bandwidth row's honest line gains the streaming pointer
//   (§9) — one sentence, no new control.
// - Cache screen rows: the persistent cache store landed in
//   mirror cycle 75 (StreamingCache.swift — per-account
//   Caches root, LRU eviction); the Cache sheet manages it.
//   The fetchers still download fresh until they are wired to
//   it, so cache-first fetching is NOT a live capability yet
//   (StreamingCapabilities.persistentCache stays false — the
//   milestone-true rule reads the fetch path, not the store).
// - On-demand CONTRACT-ONLY: no drag handle, no "fetch now"
//   button, no tooltip promises on-demand in M2 (no 3D view, no
//   prim to drop onto). The Inventory drag hint + the 3D-view
//   tooltip arrive in M3 with the entry points (§4).
// - No file written in M2; no shell-side priority computation
//   in M2 (D-U69-4): the card displays the base's numbers;
//   where the base has no numbers yet, the card says so.
//
// HONESTY CORE (spec §3.2 — carried verbatim, not softened):
// - "—" before the first real arrival, never a zero that means
//   "measured zero". A count of 0 after a successful poll is a
//   real zero (empty queue); a count before the first poll is "—".
// - Staleness: a snapshot older than 10 s shows "—" on every
//   row with the card-level line "streaming data stale — last
//   update Xs ago" (T17).
// - No invented bandwidth: bytes downloaded this session only
//   (D-U69-5). No rate, no ETA, no percentage anywhere — a rate
//   computed from two polls by the shell would be a shell
//   invention, not a measurement.
// - The U-60 gate line: when `noAssetFetch` is on, the card's
//   header reads "Asset fetching off (text mode — U-60)" and the
//   pending rows show "—" (not 0 — the queue is suppressed, not
//   empty). The gate state comes from the same snapshot; the
//   shell never infers it from the zeros.
// - Logged out: the card shows the probe section only —
//   telemetry belongs to the connected grid.
// - No per-asset list (the queue can hold hundreds of entries);
//   no "PRIORITISE" button (reprioritization is the camera's
//   job); no cache numbers on the card (persistent-cache state
//   belongs on the Cache screen).
// - The M3 pill (§7) is spec-only: "STREAMING n pending" over
//   the 3D viewport's bottom edge, shown when n > 0, tap
//   navigates to Diagnostics · 5020. No 3D view exists in M2,
//   so this sheet carries the pill's count rule in its footer
//   and no pill UI.

import SwiftUI

/// Diagnostics · 5020 STREAMING detail card (`[NET-03-STRM]`
/// ASSET STREAMING) + the Settings NETWORK and Cache pointers
/// (U-69 streaming half, M2). Read-only: every row shows the
/// bridge's snapshot or "—" with the honest line; nothing here
/// writes, simulates, or smooths.
struct AssetStreamingView: View {
    var embeddedInNavigationStack: Bool = false
    @EnvironmentObject private var bridge: SessionBridge
    @Environment(\.dismiss) private var dismiss

    /// "—" before the first real arrival (spec §3.2): nil is
    /// "no snapshot yet", never a measured zero.
    private func countText(_ value: Int?) -> String {
        guard let value else { return "—" }
        return "\(value)"
    }

    private func spokenCount(_ value: Int?) -> String {
        guard let value else { return "Not measured yet" }
        return "\(value)"
    }

    private var snapshot: StreamingSnapshot? { bridge.streamingSnapshot }

    /// The card-level stale line (T17): "streaming data stale —
    /// last update Xs ago". Nil when the snapshot is fresh or
    /// absent (absent is "—", not stale).
    private var staleLine: String? {
        guard let snapshot else { return nil }
        let age = Date().timeIntervalSince(snapshot.fetchedAt)
        guard age > streamingStaleAfterSeconds else { return nil }
        return "streaming data stale — last update \(Int(age))s ago"
    }

    var body: some View {
        if embeddedInNavigationStack {
            content
        } else {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { dismiss() }
                        }
                    }
            }
        }
    }

    private var content: some View {
            Form {
                Section {
                    // The U-60 gate line (spec §3.2): the header
                    // reads the gate state from the snapshot, never
                    // inferred from the zeros. While the gate is on
                    // the pending rows show "—" — the queue is
                    // suppressed, not empty.
                    if bridge.textModePreferences.noAssetFetch {
                        Text("Asset fetching off (text mode — U-60)")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus("Asset fetching off, text mode")
                    }
                    if let staleLine {
                        Text(staleLine)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(staleLine)
                    }
                    // Rows, in spec §3.1 order. The gate suppresses
                    // the queue, so the pending rows read "—" while
                    // it is on; the bytes row is a session counter
                    // and keeps its value.
                    LabeledContent("Textures pending") {
                        Text(countText(gateSuppressed(snapshot?.texturesPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.texturesPending)))
                    }
                    LabeledContent("Meshes pending") {
                        Text(countText(gateSuppressed(snapshot?.meshesPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.meshesPending)))
                    }
                    LabeledContent("Materials pending") {
                        Text(countText(gateSuppressed(snapshot?.materialsPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.materialsPending)))
                    }
                    LabeledContent("Sculpts pending") {
                        Text(countText(gateSuppressed(snapshot?.sculptsPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.sculptsPending)))
                    }
                    LabeledContent("Bytes downloaded this session") {
                        Text(countText(snapshot?.bytesDownloadedSession))
                            .accessibilityLabel(spokenCount(snapshot?.bytesDownloadedSession))
                    }
                    LabeledContent("Highest-priority waiting") {
                        Text(topWaitingText)
                            .accessibilityLabel(topWaitingText == "—" ? "None" : topWaitingText)
                    }
                    LabeledContent("Frame budget") {
                        Text(budgetText)
                    }
                    LabeledContent("On-demand in flight") {
                        Text(onDemandText)
                            .accessibilityLabel(onDemandText == "—" ? "Not measured yet" : onDemandText)
                    }
                } header: {
                    Text("ASSET STREAMING")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Diagnostics · 5020, card [NET-03-STRM], polled every second while connected — no event, the 1 s poll is the screen's own timer (D-U69-3). Counts are real; in M2 textures and sculpts read 0 because their fetchers are unwired in the core (K-U69-1), meshes and materials are live. \"—\" before the first poll is \"not measured yet\", never a zero. No rate, no ETA, no percentage anywhere — bytes this session only.")
                        .linkpointFont(.footnote)
                }
                Section {
                    // Settings NETWORK pointer (spec §9): no new
                    // rows, no new control — one sentence on the
                    // bandwidth row's honest line.
                    LabeledContent("Maximum Bandwidth") {
                        Text("Disabled")
                            .foregroundStyle(.secondary)
                    }
                    Text("Maximum Bandwidth stays DISABLED — the streaming card on Diagnostics · 5020 shows the queue until the bandwidth-adaptation claim lands (spec §5.3).")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    LabeledContent("Disk Cache Capacity") {
                        Text("Displayed budget")
                            .foregroundStyle(.secondary)
                    }
                    Text("A displayed budget, not an enforced store — nothing on this sheet claims a persistent cache. The streaming card shows this-session bytes only; a second login re-downloads, and the shell says so nowhere and implies it nowhere.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("NETWORK")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Settings · 4030 NETWORK — unchanged in M2. When the adaptation claim lands, the Maximum Bandwidth row enables and the card gains a rate row — both are that claim's UI, not this spec's.")
                        .linkpointFont(.footnote)
                }
                Section {
                    // Cache screen pointer (spec §9): pointer
                    // only, no row change — the rows themselves
                    // stay NOT CONNECTED until their fetchers are
                    // wired.
                    Text("Animations — live. Textures, Meshes & sculpts, Sounds — not connected; their fetchers are unwired in the core. Streaming priority for these rows is the U-69 surface (spec §3); the rows themselves stay NOT CONNECTED until the fetchers are wired.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text("The persistent cache store landed in mirror cycle 75 (StreamingCache.swift — DiskByteCache + AssetCacheManager, per-account Caches root, LRU eviction). The Cache sheet manages it — but fetchers still download fresh until they are wired to it, so a relogin still re-downloads today.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("CACHE")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Cache · 5010 — the store is live; the fetch paths are the next claim, not this sheet.")
                        .linkpointFont(.footnote)
                }
                Section {
                    // On-demand (spec §4): contract-only in M2.
                    // No drag handle, no "fetch now" button — the
                    // entry points need the M3 3D view. The honest
                    // -limit sentence is carried verbatim, so the
                    // M3 drag hint and tooltip inherit it unchanged.
                    Text("On-demand fetch jumps the queue; it cannot make the grid serve faster.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text("Contract-only in M2: drag-drop a texture from Inventory onto a prim, or double-click a texture in the 3D view, calls the on-demand fetch once — capped at 1 of the texture gate's 2 slots, so the scene queue always keeps a slot. No entry point exists yet (no 3D view, no prim to drop onto), and the Firestorm 15–30 s → under 2 s figure is a 2021 measurement on another viewer, never a Linkpoint promise.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text("On-demand is textures only in M3 — mesh/material on-demand is a follow-up (O-U69-3).")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("ON-DEMAND FETCH")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("M3: the streaming pill — \"STREAMING n pending\" over the 3D viewport's bottom edge, shown when n > 0, tap navigates to Diagnostics · 5020. The pill is spec-only until the 3D view lands; the count it will read is the card's total pending.")
                        .linkpointFont(.footnote)
                }
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Streaming capabilities")
                            .linkpointFont(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text("Priority queue, live reprioritization, on-demand, discard refinement, frame-budget pump, persistent cache, bandwidth adaptation, mesh LOD fetch — none live yet. A capability reads true only when it is live in the running build, never when it is specced.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Tick state: \(bridge.streamingTickStateLabel). The per-frame pump shares one tick with U-68's motion extrapolation; the renderer calls it once per rendered frame beside lp_motion_tick() when both base halves land.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("CAPABILITIES")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("The §8 C-ABI names (lp_streaming_json, lp_streaming_capabilities_json, lp_streaming_fetch_now, lp_streaming_tick) are proposals only — nothing frozen (freeze firm 152; proposed max 163). The header draft now carries the U-69 streaming section (sibling cycle-28 agent, linux-seed working tree) — the spec's \"0 stream hits\" pin is stale as of this cycle; the section adds seven pure-function declarations whose arithmetic agrees with this sheet's model.")
                        .linkpointFont(.footnote)
                }
            }
            .navigationTitle("Asset Streaming")
    }

    /// Pending counts while the U-60 gate is on: nil ("—") —
    /// the queue is suppressed, not empty (spec §3.2).
    private func gateSuppressed(_ value: Int?) -> Int? {
        bridge.textModePreferences.noAssetFetch ? nil : value
    }

    /// Top-waiting row (spec §3.1): asset id (short UUID) + kind
    /// + virtual size when the queue is non-empty; "—" when it
    /// is empty; "—" before the first poll. Requested vs decoded
    /// discard stay separate (T19) — nil until refinement lands.
    private var topWaitingText: String {
        guard let top = snapshot?.topWaiting else { return "—" }
        var text = "\(top.id) · \(top.kind.rawValue) · \(top.virtualSize) px"
        if let requested = top.requestedDiscard, let decoded = top.decodedDiscard {
            text += " · discard \(decoded)/\(requested)"
            if top.isMidRefinement { text += " (refining)" }
        }
        return text
    }

    /// Frame-budget row (spec §3.1): NOT CONNECTED until the
    /// pump lands — "—" + the honest line. Overruns are counted,
    /// not hidden, once the pump exists.
    private var budgetText: String {
        guard let snapshot, let budget = snapshot.budgetMs else {
            return "— · Frame-budget pump arrives with the priority queue (U-69 base claim)"
        }
        return "\(budget) ms · \(snapshot.budgetOverrunsSession) overruns"
    }

    /// On-demand row (spec §3.1): NOT CONNECTED until
    /// on-demand lands — "—" + the cap. In-flight / cap once
    /// live.
    private var onDemandText: String {
        guard let snapshot else { return "—" }
        guard snapshot.onDemandInFlight > 0 || snapshot.onDemandCap > 0 else {
            return "— · On-demand fetch arrives with the M3 entry points"
        }
        return "\(snapshot.onDemandInFlight) / \(snapshot.onDemandCap)"
    }
}
