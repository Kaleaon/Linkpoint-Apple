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
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale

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

    private var snapshot: StreamingSnapshot? { renderingSettingsStore.streamingSnapshot }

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
        Form {
                Section {
                    // The U-60 gate line (spec §3.2): the header
                    // reads the gate state from the snapshot, never
                    // inferred from the zeros. While the gate is on
                    // the pending rows show "—" — the queue is
                    // suppressed, not empty.
                    if socialChatStore.textModePreferences.noAssetFetch {
                        Text(L10n.Shell.Streaming.assetFetchingOffTextMode.key)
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
                    LabeledContent(L10n.Shell.Streaming.texturesPending.key) {
                        Text(countText(gateSuppressed(snapshot?.texturesPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.texturesPending)))
                    }
                    LabeledContent(L10n.Shell.Streaming.meshesPending.key) {
                        Text(countText(gateSuppressed(snapshot?.meshesPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.meshesPending)))
                    }
                    LabeledContent(L10n.Shell.Streaming.materialsPending.key) {
                        Text(countText(gateSuppressed(snapshot?.materialsPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.materialsPending)))
                    }
                    LabeledContent(L10n.Shell.Streaming.sculptsPending.key) {
                        Text(countText(gateSuppressed(snapshot?.sculptsPending)))
                            .accessibilityLabel(spokenCount(gateSuppressed(snapshot?.sculptsPending)))
                    }
                    LabeledContent(L10n.Shell.Streaming.bytesDownloadedThisSession.key) {
                        Text(countText(snapshot?.bytesDownloadedSession))
                            .accessibilityLabel(spokenCount(snapshot?.bytesDownloadedSession))
                    }
                    LabeledContent(L10n.Shell.Streaming.highestPriorityWaiting.key) {
                        Text(topWaitingText)
                            .accessibilityLabel(topWaitingText == "—" ? "None" : topWaitingText)
                    }
                    LabeledContent(L10n.Shell.Streaming.frameBudget.key) {
                        Text(budgetText)
                    }
                    LabeledContent(L10n.Shell.Streaming.onDemandInFlight.key) {
                        Text(onDemandText)
                            .accessibilityLabel(onDemandText == "—" ? "Not measured yet" : onDemandText)
                    }
                } header: {
                    Text(L10n.Shell.Streaming.assetStreaming.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // Diagnostics · 5020, card [NET-03-STRM], 1 s poll timer (D-U69-3);
                    // in M2 textures and sculpts read 0 (K-U69-1), meshes and materials live.
                    Text(LocalizedStringKey("streaming.status.footer"))
                        .linkpointFont(.footnote)
                }
                Section {
                    // Settings NETWORK pointer (spec §9): no new
                    // rows, no new control — one sentence on the
                    // bandwidth row's honest line.
                    LabeledContent(L10n.Shell.Streaming.maximumBandwidth.key) {
                        Text(L10n.Shell.Common.disabled.key)
                            .foregroundStyle(.secondary)
                    }
                    // Bandwidth-adaptation claim pending (spec §5.3).
                    Text(LocalizedStringKey("streaming.network.bandwidth_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    LabeledContent(L10n.Shell.Streaming.diskCacheCapacity.key) {
                        Text(L10n.Shell.Streaming.displayedBudget.key)
                            .foregroundStyle(.secondary)
                    }
                    Text(LocalizedStringKey("streaming.network.cache_budget_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Streaming.network.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // Settings · 4030 NETWORK — unchanged in M2 until adaptation claim lands.
                    Text(LocalizedStringKey("streaming.network.footer"))
                        .linkpointFont(.footnote)
                }
                Section {
                    // Cache screen pointer (spec §9): pointer
                    // only, no row change — the rows themselves
                    // stay NOT CONNECTED until their fetchers are
                    // wired (U-69 surface, spec §3).
                    Text(LocalizedStringKey("streaming.cache.status_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    // Persistent cache store landed in mirror cycle 75
                    // (StreamingCache.swift — DiskByteCache + AssetCacheManager,
                    // per-account Caches root, LRU eviction); fetchers not wired yet.
                    Text(LocalizedStringKey("streaming.cache.store_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("CACHE")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // Cache · 5010 — store is live; fetch paths are the next claim.
                    Text(LocalizedStringKey("streaming.cache.footer"))
                        .linkpointFont(.footnote)
                }
                Section {
                    // On-demand (spec §4): contract-only in M2.
                    // No drag handle, no "fetch now" button — the
                    // entry points need the M3 3D view. The honest
                    // -limit sentence is carried verbatim, so the
                    // M3 drag hint and tooltip inherit it unchanged.
                    Text(LocalizedStringKey("streaming.ondemand.limit_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text(LocalizedStringKey("streaming.ondemand.availability_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    // Mesh/material on-demand is a follow-up (O-U69-3).
                    Text(LocalizedStringKey("streaming.ondemand.scope_note"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Streaming.onDemandFetch.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // M3 streaming pill over 3D viewport bottom edge -> Diagnostics · 5020.
                    Text(LocalizedStringKey("streaming.ondemand.footer"))
                        .linkpointFont(.footnote)
                }
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.Streaming.streamingCapabilities.key)
                            .linkpointFont(.headline)
                            .linkpointHeading(.h3)
                        Text(LocalizedStringKey("streaming.capabilities.summary"))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        // Per-frame pump shares one tick with U-68 motion extrapolation
                        // beside lp_motion_tick() once both base halves land.
                        Text("\(L10n.Shell.Streaming.capabilitiesTickPrefix.localized(in: locale)) \(renderingSettingsStore.streamingTickStateLabel). \(L10n.Shell.Streaming.capabilitiesTickDetail.localized(in: locale))")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L10n.Shell.Streaming.capabilities.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    // §8 C-ABI proposals (lp_streaming_json, lp_streaming_capabilities_json,
                    // lp_streaming_fetch_now, lp_streaming_tick; freeze firm 152, proposed max 163;
                    // sibling cycle-28 agent linux-seed header draft).
                    Text(LocalizedStringKey("streaming.capabilities.footer"))
                        .linkpointFont(.footnote)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointSheetChrome(
                title: "Asset Streaming",
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    /// Pending counts while the U-60 gate is on: nil ("—") —
    /// the queue is suppressed, not empty (spec §3.2).
    private func gateSuppressed(_ value: Int?) -> Int? {
        socialChatStore.textModePreferences.noAssetFetch ? nil : value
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
            // Frame-budget pump arrives with the priority queue (U-69 base claim).
            return L10n.Shell.Streaming.budgetUnavailable.localized(in: locale)
        }
        return "\(budget) ms · \(snapshot.budgetOverrunsSession) overruns"
    }

    /// On-demand row (spec §3.1): NOT CONNECTED until
    /// on-demand lands — "—" + the cap. In-flight / cap once
    /// live.
    private var onDemandText: String {
        guard let snapshot else { return "—" }
        guard snapshot.onDemandInFlight > 0 || snapshot.onDemandCap > 0 else {
            // On-demand fetch arrives with the M3 entry points.
            return L10n.Shell.Streaming.onDemandUnavailable.localized(in: locale)
        }
        return "\(snapshot.onDemandInFlight) / \(snapshot.onDemandCap)"
    }
}
