// Mirror cycle 567 — iOS translation of Android PR #540
// (merge 7cbeceea) "Add shared state kit, live SimStats
// telemetry, and 22-screen canonical parity", remainder, at
// contract/policy level in iOS parameters: touch-first
// single-window SwiftUI scene, safe areas, strict scene
// lifecycle/background limits, iOS sandbox + entitlements —
// no Android/macOS shell code copied.
//
// Contract mirrored: shared state kit (EMPTY / LOADING /
// ERROR / OFFLINE state block, optional progress track and
// diagnostic log, primary/secondary CTAs, card-list / tree /
// detail skeletons with reduced-motion gating); live UDP
// SimStats (Low 140) telemetry throttled to at most 1 Hz
// feeding Sim FPS / Time Dilation / Ping RTT / Packet Loss
// tiles plus a copyable snapshot; Transactions All /
// Payments / Receipts sub-views with search, session
// inflow/outflow totals and itemized receipts; OfflineGrid
// account / oar / assets / cache tabs backed by a local
// account store and an .oar tar.gz codec; standalone CACHE,
// NOTICES and PROFILE routes for 22-screen parity.
//
// Origin defects NOT copied (docs/MIRROR-CYCLE-567.md):
// packetLossRatio is a lifetime ratio, skewed forever by an
// early loss burst (here: windowed counter deltas); stale
// SimStats fields are carried forward and shown as live,
// NaN progress/values pass coerceIn unclamped, and stats
// from any region are accepted (here: freshness window,
// finite sanitising, current-region match required);
// LocalGridAccountInfo exposes passwordHash to the UI and
// malformed residents.properties lines are silently deleted
// on the next write (here: hash-free summary, malformed
// lines quarantined and preserved verbatim); the regex OAR
// importer does not round-trip XML entities in names (here:
// entity decode/encode pinned as a round-trip contract).
//
// UNVERIFIED-ON-APPLE (no Xcode on this VM); Appetize owed
// (G-567-2). Live wiring is G-567-1.

import Foundation

// MARK: - Shared state kit

enum StateBlockKind: String, CaseIterable, Equatable {
    case empty, loading, error, offline, stale

    /// SF Symbol per kind (Android: Inbox / HourglassEmpty /
    /// ErrorOutline / CloudOff).
    var symbolName: String {
        switch self {
        case .empty: return "tray"
        case .loading: return "hourglass"
        case .error: return "exclamationmark.triangle"
        case .offline: return "cloud.slash"
        case .stale: return "clock.arrow.circlepath"
        }
    }

    /// VoiceOver announcement priority: error interrupts,
    /// the rest queue politely (Android LiveRegionMode).
    var announcesAssertively: Bool { self == .error }

    var accessibilityIdentifier: String {
        "linkpoint_state_block_\(rawValue)"
    }
}

enum SkeletonKind: String, CaseIterable, Equatable {
    case cardList, tree, detail
}

struct StateBlockPlan: Equatable {
    let kind: StateBlockKind
    let title: String?
    let message: String
    /// Clamped 0...1; nil when absent or non-finite. A
    /// loading block with nil progress shows the indeterminate
    /// loader instead of the icon chip.
    let progress: Double?
    let diagnosticLog: String?
    let primaryActionLabel: String?
    let secondaryActionLabel: String?
    let showsIndeterminateLoader: Bool
    /// iOS HIG minimum touch target (Android kit uses 48dp;
    /// iOS parameter is 44pt).
    let minimumCtaHeightPt: Double
    let maximumContentWidthPt: Double
    /// Shimmer is disabled under Reduce Motion or while the
    /// scene is not active (background limits).
    let shimmerEnabled: Bool
    let shimmerAlphaRange: ClosedRange<Double>
    let shimmerDurationMs: Int
}

enum SharedStateSimStatsPolicy {
    static let minimumCtaHeightPt = 44.0
    static let maximumContentWidthPt = 520.0
    static let shimmerMinAlpha = 0.32
    static let shimmerMaxAlpha = 0.78
    static let shimmerDurationMs = 1_050
    static let diagnosticLogMaxCharacters = 4_000

    /// Android `clampProgress` lets NaN through coerceIn;
    /// non-finite progress is no progress here.
    static func clampProgress(_ progress: Double?) -> Double? {
        guard let progress, progress.isFinite else { return nil }
        return min(1.0, max(0.0, progress))
    }

    enum StateBlockRejection: Equatable, Error {
        case blankMessage
        case actionLabelWithoutHandler
        case handlerWithoutActionLabel
        case secondaryWithoutPrimary
    }

    static func stateBlockPlan(
        kind: StateBlockKind,
        title: String?,
        message: String,
        progress: Double?,
        diagnosticLog: String?,
        primaryActionLabel: String?,
        hasPrimaryHandler: Bool,
        secondaryActionLabel: String?,
        hasSecondaryHandler: Bool,
        reduceMotion: Bool,
        sceneActive: Bool
    ) -> Result<StateBlockPlan, StateBlockRejection> {
        let trimmedMessage = message.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmedMessage.isEmpty else {
            return .failure(.blankMessage)
        }
        let primary = nonBlank(primaryActionLabel)
        let secondary = nonBlank(secondaryActionLabel)
        if primary != nil, !hasPrimaryHandler {
            return .failure(.actionLabelWithoutHandler)
        }
        if primary == nil, hasPrimaryHandler {
            return .failure(.handlerWithoutActionLabel)
        }
        if secondary != nil, !hasSecondaryHandler {
            return .failure(.actionLabelWithoutHandler)
        }
        if secondary == nil, hasSecondaryHandler {
            return .failure(.handlerWithoutActionLabel)
        }
        if secondary != nil, primary == nil {
            return .failure(.secondaryWithoutPrimary)
        }
        let clamped = clampProgress(progress)
        let log = nonBlank(diagnosticLog).map {
            String($0.prefix(diagnosticLogMaxCharacters))
        }
        return .success(StateBlockPlan(
            kind: kind,
            title: nonBlank(title),
            message: trimmedMessage,
            progress: clamped,
            diagnosticLog: log,
            primaryActionLabel: primary,
            secondaryActionLabel: secondary,
            showsIndeterminateLoader: kind == .loading
                && clamped == nil,
            minimumCtaHeightPt: minimumCtaHeightPt,
            maximumContentWidthPt: maximumContentWidthPt,
            shimmerEnabled: !reduceMotion && sceneActive,
            shimmerAlphaRange: shimmerMinAlpha ... shimmerMaxAlpha,
            shimmerDurationMs: shimmerDurationMs
        ))
    }

    /// Tree skeleton indent steps (Android cycles idx % 3).
    static func skeletonTreeIndentPt(rowIndex: Int) -> Double {
        let step = ((rowIndex % 3) + 3) % 3
        return Double(step) * 16.0
    }

    static func nonBlank(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - SimStats telemetry (Low 140)

    /// SimStats message identity: Low 140, Trusted, Unencoded
    /// (message_template.msg, via Android Wire.kt).
    static let simStatsMessageLowId = 140
    /// Emit throttle: at most 1 Hz.
    static let minimumTelemetryIntervalMs: Int64 = 1_000
    /// A sample older than this is stale, never shown live.
    static let telemetryFreshnessWindowMs: Int64 = 5_000

    /// Standard LLStatID indices.
    enum SimStatId {
        static let timeDilation = 0
        static let simFps = 1
        static let physicsFps = 2
        static let agentUpdates = 3
        static let frameMs = 4
        static let agents = 13
        static let activeScripts = 15
    }

    struct SimStatsPacket: Equatable {
        let regionX: UInt32
        let regionY: UInt32
        let regionFlags: UInt32
        let objectCapacity: UInt32
        /// Stat id -> value; non-finite values already dropped
        /// by the decoder contract below.
        let stats: [Int: Double]
    }

    /// Decoder contract: Region block (4 x U32) then a U8
    /// count of Stat blocks (U32 id + F32 value). Truncated
    /// trailing blocks are ignored, never a crash; non-finite
    /// values are dropped; a repeated id keeps the last value.
    /// Returns nil only when the Region block itself is short.
    static func decodeSimStats(
        regionWords: [UInt32],
        statBlocks: [(id: UInt32, value: Double)],
        declaredStatCount: Int
    ) -> SimStatsPacket? {
        guard regionWords.count >= 4 else { return nil }
        var stats: [Int: Double] = [:]
        for block in statBlocks.prefix(max(0, declaredStatCount)) {
            guard block.value.isFinite else { continue }
            stats[Int(block.id)] = block.value
        }
        return SimStatsPacket(
            regionX: regionWords[0], regionY: regionWords[1],
            regionFlags: regionWords[2],
            objectCapacity: regionWords[3], stats: stats
        )
    }

    struct CircuitCounters: Equatable {
        let sent: Int64
        let resent: Int64
        let lost: Int64
    }

    /// Windowed packet-loss ratio from counter deltas since
    /// the previous sample — not the origin's lifetime ratio,
    /// which an early burst skews for the whole session.
    /// Nil when no packets were sent in the window or the
    /// counters reset (circuit rebuilt): re-baseline instead
    /// of reporting a fabricated ratio.
    static func windowedPacketLossRatio(
        previous: CircuitCounters?,
        current: CircuitCounters
    ) -> Double? {
        guard let previous else { return nil }
        let sentDelta = current.sent - previous.sent
        let resentDelta = current.resent - previous.resent
        let lostDelta = current.lost - previous.lost
        guard sentDelta > 0, resentDelta >= 0, lostDelta >= 0
        else { return nil }
        let ratio = Double(resentDelta + lostDelta)
            / Double(sentDelta)
        return min(1.0, max(0.0, ratio))
    }

    struct SimTelemetrySnapshot: Equatable {
        let simFps: Double?
        let timeDilation: Double?
        let physicsFps: Double?
        let pingRttMs: Int64?
        let packetLossRatio: Double?
        let activeAgents: Int?
        let activeScripts: Int?
        let updatedAtMs: Int64

        func isLive(nowMs: Int64) -> Bool {
            updatedAtMs > 0
                && nowMs >= updatedAtMs
                && nowMs - updatedAtMs
                <= SharedStateSimStatsPolicy
                .telemetryFreshnessWindowMs
        }

        /// Same field order/labels as Android formatSnapshot,
        /// plus an explicit stale marker instead of presenting
        /// old numbers as live.
        func formatSnapshot(
            regionName: String?, nowMs: Int64
        ) -> String {
            let fps = simFps.map {
                String(format: "%.1f", $0)
            } ?? "—"
            let dilation = timeDilation.map {
                String(format: "%.2f", $0)
            } ?? "—"
            let ping = pingRttMs.map { "\($0) ms" } ?? "—"
            let loss = packetLossRatio.map {
                String(format: "%.1f%%",
                       min(100.0, max(0.0, $0 * 100.0)))
            } ?? "—"
            let region = SharedStateSimStatsPolicy
                .nonBlank(regionName) ?? "—"
            var text = "Region: \(region) | Sim FPS: \(fps)"
                + " | Time Dilation: \(dilation)"
                + " | Ping RTT: \(ping)"
                + " | Packet Loss: \(loss)"
            if updatedAtMs > 0, !isLive(nowMs: nowMs) {
                text += " | Stale"
            }
            return text
        }
    }

    enum TelemetryRejection: Equatable, Error {
        case throttled
        case wrongRegion
        case clockRegression
        case sceneNotActive
    }

    /// One telemetry reducer step. Rejects stats for any
    /// region other than the current one (origin accepts
    /// any), enforces the 1 Hz throttle and scene-active
    /// gating (iOS background limits: no emit while
    /// backgrounded; on foreground a fresh sample is required
    /// before anything reads live again), sanitises every
    /// value finite + range-clamped, and carries a previous
    /// field forward only while that sample is still fresh.
    static func reduceTelemetry(
        packet: SimStatsPacket,
        currentRegionX: UInt32,
        currentRegionY: UInt32,
        previous: SimTelemetrySnapshot?,
        lastEmitAtMs: Int64,
        nowMs: Int64,
        pingRttMs: Int64?,
        packetLossRatio: Double?,
        sceneActive: Bool
    ) -> Result<SimTelemetrySnapshot, TelemetryRejection> {
        guard sceneActive else { return .failure(.sceneNotActive) }
        guard packet.regionX == currentRegionX,
              packet.regionY == currentRegionY
        else { return .failure(.wrongRegion) }
        if lastEmitAtMs > 0 {
            if nowMs < lastEmitAtMs {
                return .failure(.clockRegression)
            }
            if nowMs - lastEmitAtMs
                < minimumTelemetryIntervalMs {
                return .failure(.throttled)
            }
        }
        let carry = previous.flatMap {
            $0.isLive(nowMs: nowMs) ? $0 : nil
        }
        func fps(_ id: Int, _ carried: Double?) -> Double? {
            guard let raw = packet.stats[id], raw.isFinite
            else { return carried }
            return min(1_000.0, max(0.0, raw))
        }
        func count(_ id: Int, _ carried: Int?) -> Int? {
            guard let raw = packet.stats[id], raw.isFinite
            else { return carried }
            return min(1_000_000, max(0, Int(raw)))
        }
        let dilation = packet.stats[SimStatId.timeDilation]
            .flatMap { $0.isFinite ? min(1.0, max(0.0, $0)) : nil }
            ?? carry?.timeDilation
        let ping = pingRttMs.flatMap { $0 >= 0 ? $0 : nil }
            ?? carry?.pingRttMs
        let loss = packetLossRatio.flatMap {
            $0.isFinite ? min(1.0, max(0.0, $0)) : nil
        }
        return .success(SimTelemetrySnapshot(
            simFps: fps(SimStatId.simFps, carry?.simFps),
            timeDilation: dilation,
            physicsFps: fps(
                SimStatId.physicsFps, carry?.physicsFps
            ),
            pingRttMs: ping,
            packetLossRatio: loss,
            activeAgents: count(
                SimStatId.agents, carry?.activeAgents
            ),
            activeScripts: count(
                SimStatId.activeScripts, carry?.activeScripts
            ),
            updatedAtMs: nowMs
        ))
    }

    /// Diagnostics tiles in origin order, with the one-tap
    /// copy-snapshot action; stale tiles render dimmed with
    /// the stale marker, never as live values.
    static let telemetryTileTitles = [
        "Sim FPS", "Time Dilation", "Ping RTT", "Packet Loss",
    ]
    static let copyTelemetrySnapshotTitle =
        "Copy Telemetry Snapshot"

    // MARK: - SimStats freshness presentation (cycle 578, D645/C.17)

    //
    // DESIGN_LANGUAGE Appendix C.17: a figure without its age
    // is a claim the screen cannot back. Live figures carry
    // age + named source; stale figures are labelled history,
    // show the last-update date, and never take the ok/live
    // colour. Loading/empty/error/stale are four distinct
    // state-block states (.stale above; .offline is separate).
    // iOS parameters: status is a VoiceOver-readable line, not
    // colour alone; 44pt targets; single window; safe areas.

    enum SimStatsFreshness: String, Equatable {
        case live, stale, neverReceived
    }

    /// Colour role only -- the view maps .ok to the theme ok
    /// colour and .muted to secondary; stale/never are muted
    /// by construction, so no caller can paint history green.
    enum FreshnessColourRole: String, Equatable {
        case ok, muted
    }

    struct SimStatsFreshnessPlan: Equatable {
        let freshness: SimStatsFreshness
        /// e.g. "updated 2s ago"; nil when never received.
        let ageText: String?
        /// Named source, e.g. "SimStats (Low 140)".
        let sourceLabel: String
        /// Caller-formatted last-update date; present only
        /// when stale (live shows age, never shows neither).
        let lastUpdateText: String?
        let colourRole: FreshnessColourRole
        /// True when figures are last-known history.
        let figuresAreHistory: Bool
        /// State-block kind for a figure-less presentation;
        /// nil when figures (live or stale) are shown.
        let stateBlockKind: StateBlockKind?
        let statusLine: String
        let accessibilityIdentifier: String
    }

    static let simStatsSourceLabel = "SimStats (Low 140)"
    static let circuitSourceLabel = "Circuit measurement"

    static func simStatsAgeText(ageMs: Int64) -> String {
        let seconds = max(0, ageMs) / 1_000
        if seconds < 60 { return "updated \(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "updated \(minutes)m ago" }
        return "updated \(minutes / 60)h ago"
    }

    /// Freshness plan for one snapshot. `lastUpdateText` is
    /// formatted by the caller in the user's locale/time zone
    /// (policy stays locale-free, as with receipts); a stale
    /// plan without it falls back to the age text so the
    /// last-update moment is never silently omitted.
    static func simStatsFreshnessPlan(
        snapshot: SimTelemetrySnapshot?,
        nowMs: Int64,
        sourceLabel: String = simStatsSourceLabel,
        lastUpdateText: String?
    ) -> SimStatsFreshnessPlan {
        let source = nonBlank(sourceLabel) ?? simStatsSourceLabel
        guard let snapshot, snapshot.updatedAtMs > 0 else {
            return SimStatsFreshnessPlan(
                freshness: .neverReceived, ageText: nil,
                sourceLabel: source, lastUpdateText: nil,
                colourRole: .muted, figuresAreHistory: false,
                stateBlockKind: .empty,
                statusLine: "No SimStats received yet \u{00B7} \(source)",
                accessibilityIdentifier: "simstats_freshness_never"
            )
        }
        let ageMs = max(0, nowMs - snapshot.updatedAtMs)
        let age = simStatsAgeText(ageMs: ageMs)
        if snapshot.isLive(nowMs: nowMs) {
            return SimStatsFreshnessPlan(
                freshness: .live, ageText: age,
                sourceLabel: source, lastUpdateText: nil,
                colourRole: .ok, figuresAreHistory: false,
                stateBlockKind: nil,
                statusLine: "Live \u{00B7} \(age) \u{00B7} \(source)",
                accessibilityIdentifier: "simstats_freshness_live"
            )
        }
        let lastUpdate = nonBlank(lastUpdateText) ?? age
        return SimStatsFreshnessPlan(
            freshness: .stale, ageText: age,
            sourceLabel: source, lastUpdateText: lastUpdate,
            colourRole: .muted, figuresAreHistory: true,
            stateBlockKind: .stale,
            statusLine: "Stale \u{00B7} last update \(lastUpdate)"
                + " \u{00B7} \(source) \u{00B7} figures are history",
            accessibilityIdentifier: "simstats_freshness_stale"
        )
    }

    /// Copyable snapshot with C.17 freshness: age+source when
    /// live; last-update date + history label (no live claim)
    /// when stale. Extends, never replaces, formatSnapshot.
    static func formatSnapshotWithFreshness(
        snapshot: SimTelemetrySnapshot,
        regionName: String?,
        nowMs: Int64,
        lastUpdateText: String?
    ) -> String {
        let plan = simStatsFreshnessPlan(
            snapshot: snapshot, nowMs: nowMs,
            lastUpdateText: lastUpdateText
        )
        let base = snapshot.formatSnapshot(
            regionName: regionName, nowMs: nowMs
        )
        return base + " | " + plan.statusLine
    }

    // MARK: - Transactions

    enum TransactionDirection: String, Equatable {
        case incoming, outgoing, system
    }

    enum TransactionStatus: String, Equatable {
        case pending, completed, failed
    }

    struct TransactionNotice: Equatable {
        let id: UUID
        let direction: TransactionDirection
        let status: TransactionStatus
        let amount: Int64
        let targetName: String
        let ownerName: String?
        let description: String
        let simulatorMessage: String
        let timestampMs: Int64
        let balanceAfter: Int64?
    }

    enum TransactionsTab: String, CaseIterable, Equatable {
        case all, payments, receipts

        /// Payments = outgoing only, Receipts = incoming only
        /// (TransactionsLogic; the superseded helper that put
        /// both directions under Payments is not copied).
        func includes(_ direction: TransactionDirection) -> Bool {
            switch self {
            case .all: return true
            case .payments: return direction == .outgoing
            case .receipts: return direction == .incoming
            }
        }
    }

    static let lindexBuyUrl =
        "https://secondlife.com/my/lindex/buy.php"

    static func filterTransactions(
        _ notices: [TransactionNotice],
        tab: TransactionsTab,
        query: String
    ) -> [TransactionNotice] {
        let q = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return notices.filter { notice in
            guard tab.includes(notice.direction) else {
                return false
            }
            if q.isEmpty { return true }
            let fields = [
                notice.targetName, notice.description,
                notice.simulatorMessage, notice.id.uuidString,
                notice.ownerName ?? "",
            ]
            return fields.contains {
                $0.range(of: q, options: .caseInsensitive) != nil
            }
        }
    }

    struct SessionTotals: Equatable {
        let inflow: Int64
        let outflow: Int64
    }

    /// Failed notices excluded; negative amounts contribute
    /// zero; system notices move neither total. Saturating
    /// adds so a hostile amount cannot overflow-trap.
    static func computeTotals(
        _ notices: [TransactionNotice]
    ) -> SessionTotals {
        var inflow: Int64 = 0
        var outflow: Int64 = 0
        for notice in notices where notice.status != .failed {
            let amount = max(0, notice.amount)
            switch notice.direction {
            case .incoming:
                inflow = saturatingAdd(inflow, amount)
            case .outgoing:
                outflow = saturatingAdd(outflow, amount)
            case .system:
                break
            }
        }
        return SessionTotals(inflow: inflow, outflow: outflow)
    }

    static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? Int64.max : sum
    }

    /// User-visible receipt field copy (mirror cycle 831,
    /// Android fa17743b). English defaults keep the pure
    /// formatter testable and existing callers unchanged;
    /// live receipt call sites pass `localized(in:)` in the
    /// in-app locale when they adopt labels (no fake caller).
    /// Degradation follows cycles 822/830: blank, raw-key,
    /// stray-`%`, placeholder-missing-or-duplicated, or
    /// control templates fall back to English per field, so
    /// a placeholder-less locale never drops a value (the
    /// Android `String.format` drop is not copied).
    /// Rendering is single-pass literal substitution.
    struct ReceiptLabels: Equatable {
        var transactionId = "Transaction ID: %1$@"
        var counterparty = "Counterparty: %1$@"
        var amount = "Amount: %1$@"
        var status = "Status: %1$@"
        var timestamp = "Timestamp: %1$@"
        var balanceAfter = "Balance After: %1$@"
        var details = "Details: %1$@"
        var clipLabel = "L$ Transaction Receipt"

        static let english = ReceiptLabels()

        static func localized(in locale: Locale) -> ReceiptLabels {
            resolve { $0.localized(in: locale) }
        }

        static func resolve(
            localized: (L10nKey) -> String
        ) -> ReceiptLabels {
            ReceiptLabels(
                transactionId: template(
                    localized(L10n.Transactions.receiptTransactionId),
                    key: L10n.Transactions.receiptTransactionId,
                    androidKey: "transactions_receipt_transaction_id"
                ) ?? english.transactionId,
                counterparty: template(
                    localized(L10n.Transactions.receiptCounterparty),
                    key: L10n.Transactions.receiptCounterparty,
                    androidKey: "transactions_receipt_counterparty"
                ) ?? english.counterparty,
                amount: template(
                    localized(L10n.Transactions.receiptAmount),
                    key: L10n.Transactions.receiptAmount,
                    androidKey: "transactions_receipt_amount"
                ) ?? english.amount,
                status: template(
                    localized(L10n.Transactions.receiptStatus),
                    key: L10n.Transactions.receiptStatus,
                    androidKey: "transactions_receipt_status"
                ) ?? english.status,
                timestamp: template(
                    localized(L10n.Transactions.receiptTimestamp),
                    key: L10n.Transactions.receiptTimestamp,
                    androidKey: "transactions_receipt_timestamp"
                ) ?? english.timestamp,
                balanceAfter: template(
                    localized(L10n.Transactions.receiptBalanceAfter),
                    key: L10n.Transactions.receiptBalanceAfter,
                    androidKey: "transactions_receipt_balance_after"
                ) ?? english.balanceAfter,
                details: template(
                    localized(L10n.Transactions.receiptDetails),
                    key: L10n.Transactions.receiptDetails,
                    androidKey: "transactions_receipt_details"
                ) ?? english.details,
                clipLabel: plain(
                    localized(L10n.Transactions.receiptClipLabel),
                    key: L10n.Transactions.receiptClipLabel,
                    androidKey: "transactions_receipt_clip_label"
                ) ?? english.clipLabel
            )
        }

        private static func plain(
            _ value: String, key: L10nKey, androidKey: String
        ) -> String? {
            let trimmed = value.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            guard !trimmed.isEmpty,
                  trimmed != key.rawValue,
                  trimmed != androidKey,
                  !trimmed.contains("%"),
                  !trimmed.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0)
                  })
            else { return nil }
            return trimmed
        }

        private static func template(
            _ value: String, key: L10nKey, androidKey: String
        ) -> String? {
            let normalized = value
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%1$s", with: "%1$@")
            guard !normalized.isEmpty,
                  normalized != key.rawValue,
                  normalized != androidKey,
                  normalized.components(separatedBy: "%1$@").count == 2,
                  !normalized.replacingOccurrences(
                      of: "%1$@", with: ""
                  ).contains("%"),
                  !normalized.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0)
                  })
            else { return nil }
            return normalized
        }

        /// Single-pass literal substitution: an inserted
        /// value is never rescanned, so a placeholder-shaped
        /// counterparty or detail stays literal.
        func render(_ template: String, _ value: String) -> String {
            guard let range = template.range(of: "%1$@") else {
                return template
            }
            return template.replacingCharacters(
                in: range, with: value
            )
        }
    }

    /// Itemized receipt text (origin field order); timestamp
    /// rendered by the caller in the user's locale/time zone
    /// and passed in, keeping this policy locale-free.
    static func formatReceiptText(
        _ notice: TransactionNotice,
        timestampText: String,
        labels: ReceiptLabels = .english
    ) -> String {
        let signed: String
        switch notice.direction {
        case .outgoing: signed = "-L$ \(notice.amount)"
        case .incoming: signed = "+L$ \(notice.amount)"
        case .system:
            signed = notice.amount > 0
                ? "L$ \(notice.amount)" : "L$ —"
        }
        var lines = [
            labels.render(
                labels.transactionId, notice.id.uuidString
            ),
            labels.render(
                labels.counterparty,
                nonBlank(notice.targetName) ?? "—"
            ),
            labels.render(labels.amount, signed),
            labels.render(
                labels.status,
                notice.status.rawValue.uppercased()
            ),
            labels.render(labels.timestamp, timestampText),
        ]
        if let balance = notice.balanceAfter {
            lines.append(labels.render(
                labels.balanceAfter, "L$ \(balance)"
            ))
        }
        let detail = nonBlank(notice.description)
            ?? nonBlank(notice.simulatorMessage)
        if let detail {
            lines.append(labels.render(labels.details, detail))
        }
        return lines.joined(separator: "\n")
    }

    /// Send/Buy actions require a connected session; Buy is
    /// an external-browser LindeX handoff, never an in-app
    /// purchase surface.
    static func transactionsActionsEnabled(
        connected: Bool
    ) -> (send: Bool, buyExternalHandoff: Bool) {
        (send: connected, buyExternalHandoff: connected)
    }

    // MARK: - Local grid accounts (OfflineGrid account tab)

    /// UI-facing account summary. Deliberately has NO
    /// passwordHash field: the origin data class carries the
    /// hash into the UI layer; here only whether a custom
    /// password exists crosses to the view.
    struct LocalGridAccountSummary: Equatable {
        let id: UUID
        let rootFolderId: UUID
        let firstName: String
        let lastName: String
        let hasCustomPassword: Bool
        var fullName: String { "\(firstName) \(lastName)" }
    }

    static func normalizeLocalName(
        _ input: String, fallback: String
    ) -> String {
        let stripped = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .filter { !$0.isWhitespace }
            .replacingOccurrences(of: "|", with: "_")
        return stripped.isEmpty ? fallback : stripped
    }

    static func localAccountKey(
        firstName: String, lastName: String
    ) -> String {
        "\(firstName.trimmingCharacters(in: .whitespaces).lowercased())"
            + " \(lastName.trimmingCharacters(in: .whitespaces).lowercased())"
    }

    /// Parse one residents.properties value: legacy 4-field
    /// `uuid|rootUuid|first|last` or extended 5-field with a
    /// trailing password hash. The hash is consumed here and
    /// never returned in the summary.
    static func parseLocalAccountLine(
        _ line: String
    ) -> LocalGridAccountSummary? {
        let fields = line.split(
            separator: "|", omittingEmptySubsequences: false
        )
        .map(String.init)
        guard fields.count >= 4,
              let id = UUID(uuidString: fields[0]),
              let root = UUID(uuidString: fields[1]),
              nonBlank(fields[2]) != nil,
              nonBlank(fields[3]) != nil
        else { return nil }
        return LocalGridAccountSummary(
            id: id, rootFolderId: root,
            firstName: fields[2], lastName: fields[3],
            hasCustomPassword: fields.count >= 5
                && nonBlank(fields[4]) != nil
        )
    }

    struct LocalAccountFilePlan: Equatable {
        let accounts: [LocalGridAccountSummary]
        /// Malformed lines preserved verbatim for the next
        /// write — the origin silently deletes them.
        let quarantinedLines: [String]
    }

    static func planLocalAccountFile(
        lines: [String]
    ) -> LocalAccountFilePlan {
        var accounts: [LocalGridAccountSummary] = []
        var quarantined: [String] = []
        for line in lines {
            if line.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty {
                continue
            }
            if let parsed = parseLocalAccountLine(line) {
                accounts.append(parsed)
            } else {
                quarantined.append(line)
            }
        }
        accounts.sort {
            $0.fullName.lowercased() < $1.fullName.lowercased()
        }
        return LocalAccountFilePlan(
            accounts: accounts, quarantinedLines: quarantined
        )
    }

    enum LocalAccountRejection: Equatable, Error {
        case alreadyExists
        case notFound
        case blankPassword
    }

    static func validateCreateLocalAccount(
        firstName: String, lastName: String,
        existingKeys: Set<String>
    ) -> Result<(first: String, last: String, key: String),
        LocalAccountRejection> {
        let first = normalizeLocalName(firstName, fallback: "Resident")
        let last = normalizeLocalName(lastName, fallback: "Visitor")
        let key = localAccountKey(firstName: first, lastName: last)
        guard !existingKeys.contains(key) else {
            return .failure(.alreadyExists)
        }
        return .success((first: first, last: last, key: key))
    }

    static func validateResetLocalPassword(
        firstName: String, lastName: String,
        newPassword: String,
        existingKeys: Set<String>
    ) -> Result<String, LocalAccountRejection> {
        guard nonBlank(newPassword) != nil else {
            return .failure(.blankPassword)
        }
        let key = localAccountKey(
            firstName: normalizeLocalName(
                firstName, fallback: "Resident"
            ),
            lastName: normalizeLocalName(
                lastName, fallback: "Visitor"
            )
        )
        guard existingKeys.contains(key) else {
            return .failure(.notFound)
        }
        return .success(key)
    }

    /// iOS sandbox placement: Application Support inside the
    /// app container (no shared-container entitlement needed);
    /// writes are tmp-file + rename, as in the origin.
    static let localAccountsFileName = "residents.properties"
    static let localAccountsSandboxDirectory =
        "Application Support/Linkpoint/LocalGrid"

    // MARK: - OAR codec plan (OfflineGrid oar tab)

    struct LocalScenePrim: Equatable {
        let localId: Int64
        let name: String
        let x: Double
        let y: Double
        let z: Double
        let scaleX: Double
        let scaleY: Double
        let scaleZ: Double
    }

    static let oarArchiveEntry = "archive.xml"
    static let oarMaxEntryBytes: Int64 = 64 * 1024 * 1024
    static let oarFirstImportedLocalId: Int64 = 100
    static let oarTerrainHeight = 20.0

    static func escapeXml(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Entity decode the origin regex importer lacks: without
    /// it an exported name like `Tom &amp; Jerry` reimports
    /// literally and the archive does not round-trip.
    static func decodeXmlEntities(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let tail = rest[amp...]
            guard let semi = tail.firstIndex(of: ";"),
                  tail.distance(from: tail.startIndex, to: semi)
                  <= 10
            else {
                result += "&"
                rest = rest[rest.index(after: amp)...]
                continue
            }
            let entity = String(
                tail[tail.index(after: tail.startIndex) ..< semi]
            )
            switch entity {
            case "amp": result += "&"
            case "lt": result += "<"
            case "gt": result += ">"
            case "quot": result += "\""
            case "apos": result += "'"
            default:
                if entity.hasPrefix("#x") || entity.hasPrefix("#X"),
                   let code = UInt32(
                       entity.dropFirst(2), radix: 16
                   ),
                   let scalar = UnicodeScalar(code) {
                    result += String(scalar)
                } else if entity.hasPrefix("#"),
                          let code = UInt32(entity.dropFirst()),
                          let scalar = UnicodeScalar(code) {
                    result += String(scalar)
                } else {
                    result += "&\(entity);"
                }
            }
            rest = tail[tail.index(after: semi)...]
        }
        result += rest
        return result
    }

    static func sanitizeOarFileName(_ name: String) -> String {
        let cleaned = name.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "-" || ch == "_")
                ? ch : "_"
        }
        let result = String(cleaned)
        return result.isEmpty ? "prim" : result
    }

    /// Export entry plan: archive.xml, settings/<region>.xml,
    /// then one objects/<name>_<n>_<uuid>.xml per prim. The
    /// prim name inside the XML is entity-escaped; the file
    /// name is sanitised independently, so import must read
    /// the name from XML (decoded), never from the file name.
    static func oarExportEntries(
        regionName: String,
        prims: [LocalScenePrim],
        primUuids: [UUID]
    ) -> [String] {
        var entries = [
            oarArchiveEntry,
            "settings/\(sanitizeOarFileName(regionName)).xml",
        ]
        for (index, prim) in prims.enumerated() {
            let uuid = index < primUuids.count
                ? primUuids[index].uuidString.lowercased()
                : "00000000-0000-0000-0000-000000000000"
            entries.append(
                "objects/\(sanitizeOarFileName(prim.name))"
                    + "_\(index + 1)_\(uuid).xml"
            )
        }
        return entries
    }

    enum OarEntryRejection: Equatable {
        case absolutePath
        case pathTraversal
        case entryTooLarge
        case negativeSize
    }

    /// Import entry gate: tar entry names from an untrusted
    /// archive never escape the sandbox import directory, and
    /// declared sizes are capped before any allocation.
    /// Nil means the entry may be read.
    static func validateOarEntry(
        name: String, declaredSize: Int64
    ) -> OarEntryRejection? {
        if name.hasPrefix("/") || name.hasPrefix("\\") {
            return .absolutePath
        }
        let parts = name.split(separator: "/")
        if parts.contains("..") {
            return .pathTraversal
        }
        if declaredSize < 0 {
            return .negativeSize
        }
        if declaredSize > oarMaxEntryBytes {
            return .entryTooLarge
        }
        return nil
    }

    /// Imported prim sanitising with origin clamps; non-finite
    /// or missing values fall back to region-centre defaults
    /// instead of propagating NaN into the scene.
    static func sanitizeImportedPrim(
        localId: Int64, rawName: String?,
        x: Double?, y: Double?, z: Double?,
        scaleX: Double?, scaleY: Double?, scaleZ: Double?
    ) -> LocalScenePrim {
        func clamped(
            _ value: Double?, _ range: ClosedRange<Double>,
            _ fallback: Double
        ) -> Double {
            guard let value, value.isFinite else {
                return fallback
            }
            return min(range.upperBound, max(range.lowerBound, value))
        }
        let name = rawName.map(decodeXmlEntities)
            .flatMap(nonBlank) ?? "Prim \(localId)"
        return LocalScenePrim(
            localId: localId, name: name,
            x: clamped(x, 0 ... 256, 128),
            y: clamped(y, 0 ... 256, 128),
            z: clamped(z, 0 ... 4_096, oarTerrainHeight + 1),
            scaleX: clamped(scaleX, 0.05 ... 64, 1),
            scaleY: clamped(scaleY, 0.05 ... 64, 1),
            scaleZ: clamped(scaleZ, 0.05 ... 64, 1)
        )
    }

    // MARK: - Screen parity routes

    /// Standalone More routes added for 22-screen parity,
    /// resolved exactly as Android resolveSubViewKey; unknown
    /// subscreens resolve to nil (stay on More), never a guess.
    static func resolveMoreSubViewKey(
        activeMoreSubscreen: String?
    ) -> String? {
        switch activeMoreSubscreen {
        case "INVENTORY": return "SCREEN_INVENTORY"
        case "OUTFITS": return "SCREEN_OUTFITS"
        case "GRID_SEARCH": return "SCREEN_SEARCH"
        case "AREA_SEARCH": return "SCREEN_OBJECTS"
        case "PARCEL": return "SCREEN_PARCEL"
        case "TRANSACTIONS": return "SCREEN_TRANSACTIONS"
        case "TELEPORT": return "SCREEN_TELEPORT"
        case "BLOCKED": return "SCREEN_MUTE_LIST"
        case "SETTINGS": return "SCREEN_SETTINGS"
        case "CACHE": return "SCREEN_CACHE"
        case "NOTICES": return "SCREEN_NOTICES"
        case "PROFILE": return "SCREEN_PROFILE"
        case "DIAGNOSTICS": return "SCREEN_DIAGNOSTICS"
        case "OFFLINE_GRID": return "SCREEN_OFFLINE_GRID"
        case "GRID_CONSOLE": return "SCREEN_GRID_CONSOLE"
        default: return nil
        }
    }

    enum OfflineGridTab: String, CaseIterable, Equatable {
        case account, oar, assets, cache
    }

    enum NoticesTab: String, CaseIterable, Equatable {
        case im, system
    }

    /// Cache tab: per-bucket clear plus clear-all; clear-all
    /// is destructive and requires confirmation, a single
    /// bucket clear does not. Sizes are sandbox-container
    /// bytes only (iOS entitlements: no other app's cache).
    static func cacheClearRequiresConfirmation(
        bucketCount: Int, clearAll: Bool
    ) -> Bool {
        clearAll && bucketCount > 0
    }

    /// Assets tab prim inspection is searchable by name,
    /// case-insensitive, blank query shows all.
    static func filterScenePrims(
        _ prims: [LocalScenePrim], query: String
    ) -> [LocalScenePrim] {
        let q = query.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !q.isEmpty else { return prims }
        return prims.filter {
            $0.name.range(of: q, options: .caseInsensitive) != nil
        }
    }

    /// iOS presentation parameters for the parity screens:
    /// single-window NavigationStack push (never a second
    /// window), 44pt rows, search field stays above the
    /// software keyboard, content respects safe areas.
    static let parityScreenRowHeightPt = 44.0
    static let parityScreensSingleWindow = true
    static let paritySearchAboveKeyboard = true

    // MARK: - NOTICES / PROFILE screen content (cycle 577)

    //
    // Convergence remainder of Android PR #540: cycle 567
    // landed the CACHE/NOTICES/PROFILE routes and the
    // NoticesTab cases, but not the screens' content rules
    // (MoreScreens.kt NoticesScreen/ProfileScreen). iOS
    // parameters: single-window NavigationStack push, 44pt
    // rows/chips (Android 48dp), safe areas, readable-width
    // panel cap on iPad, no second window. Origin defect not
    // copied: Android treats any stored sub-view other than
    // "im" as System and any other than "picks" as 2nd Life,
    // so a stale/unknown value silently switches screens;
    // here unknown resolves to the screen default and is
    // reported unrecognised so the caller can rewrite it.

    /// Readable-width cap for the parity panels (Android
    /// widthIn max 760dp); full width on iPhone, capped and
    /// centred on iPad within the single window.
    static let parityPanelMaxWidthPt = 760.0

    struct TabResolution<Tab: Equatable>: Equatable {
        let tab: Tab
        let recognised: Bool
    }

    enum ProfileTab: String, CaseIterable, Equatable {
        case secondLife = "2nd_life"
        case picks

        var accessibilityIdentifier: String {
            switch self {
            case .secondLife: return "profile_tab_2nd_life"
            case .picks: return "profile_tab_picks"
            }
        }
    }

    static let profileScreenIdentifier = "profile_screen"
    static let profileOpenEditorIdentifier =
        "profile_open_editor_btn"
    static let profilePicksEmptyIdentifier =
        "profile_picks_empty"
    static let noticesScreenIdentifier = "notices_screen"
    static let noticesMarkAllReadIdentifier =
        "notices_mark_all_read"
    static let noticesEmptyStateIdentifier =
        "notices_empty_state"
    static let cacheScreenIdentifier = "cache_screen"

    static func noticesTabIdentifier(
        _ tab: NoticesTab
    ) -> String {
        switch tab {
        case .im: return "notices_tab_im"
        case .system: return "notices_tab_system"
        }
    }

    /// Stored sub-view resolution: absent (nil) is the
    /// Android default and counts as recognised; a present
    /// but unknown value falls back to the same default
    /// with recognised == false, never to the other tab.
    static func resolveProfileTab(
        stored: String?
    ) -> TabResolution<ProfileTab> {
        guard let stored else {
            return TabResolution(
                tab: .secondLife, recognised: true
            )
        }
        if let tab = ProfileTab(rawValue: stored) {
            return TabResolution(tab: tab, recognised: true)
        }
        return TabResolution(
            tab: .secondLife, recognised: false
        )
    }

    static func resolveNoticesTab(
        stored: String?
    ) -> TabResolution<NoticesTab> {
        guard let stored else {
            return TabResolution(tab: .im, recognised: true)
        }
        if let tab = NoticesTab(rawValue: stored) {
            return TabResolution(tab: tab, recognised: true)
        }
        return TabResolution(tab: .im, recognised: false)
    }

    /// More-list placement of the three parity routes
    /// (Android MoreScreen sections): PROFILE under avatar
    /// creation, NOTICES under world/social, CACHE under
    /// viewer/system. Unknown route keys resolve to nil.
    enum MoreRoutePlacement: String, Equatable {
        case avatarCreation
        case worldSocial
        case viewerSystem
    }

    static func moreRoutePlacement(
        routeKey: String
    ) -> MoreRoutePlacement? {
        switch routeKey {
        case "PROFILE": return .avatarCreation
        case "NOTICES": return .worldSocial
        case "CACHE": return .viewerSystem
        default: return nil
        }
    }

    /// The standalone CACHE screen reuses the storage &
    /// cache settings items verbatim (Android
    /// storageAndCacheSettingsItems); it is not a second
    /// cache implementation.
    static let cacheScreenReusesStorageSettings = true

    // MARK: Notices content

    /// Kind partition exactly as Android: IM tab shows
    /// offers and web links; System tab shows simulator
    /// alerts, script dialogs and script permissions.
    static func noticesKinds(
        for tab: NoticesTab
    ) -> [NotificationKind] {
        switch tab {
        case .im: return [.offer, .webLink]
        case .system:
            return [
                .simulatorAlert, .scriptDialog,
                .scriptPermission,
            ]
        }
    }

    static func filterNotices(
        _ records: [NotificationRecord], tab: NoticesTab
    ) -> [NotificationRecord] {
        let kinds = noticesKinds(for: tab)
        return records.filter { kinds.contains($0.kind) }
    }

    /// Group notices render only under the System tab.
    static func groupNoticesVisible(
        tab: NoticesTab
    ) -> Bool {
        tab == .system
    }

    /// Empty state shows only when the filtered list is
    /// empty and no group notices would render beneath it.
    static func noticesShowsEmptyState(
        tab: NoticesTab, filteredCount: Int,
        groupNoticeCount: Int
    ) -> Bool {
        filteredCount <= 0
            && (tab == .im || groupNoticeCount <= 0)
    }

    static func noticesEmptyMessageKey(
        tab: NoticesTab
    ) -> String {
        switch tab {
        case .im: return "notices_empty_im"
        case .system: return "notices_empty_system"
        }
    }

    /// Mark-all-read appears when any record (either tab)
    /// is unread; tapping a row marks that record read.
    static func noticesMarkAllReadVisible(
        _ records: [NotificationRecord]
    ) -> Bool {
        records.contains { $0.status == .unread }
    }

    struct NoticeRowDisplay: Equatable {
        let title: String
        let subtitle: String?
        let body: String?
        let emphasised: Bool
    }

    static func noticeRowDisplay(
        _ record: NotificationRecord
    ) -> NoticeRowDisplay {
        NoticeRowDisplay(
            title: nonBlank(record.title) ?? "—",
            subtitle: nonBlank(record.subtitle),
            body: nonBlank(record.body),
            emphasised: record.status == .unread
        )
    }

    struct GroupNoticeSummary: Equatable {
        let id: String
        let subject: String
        let groupName: String
        let senderName: String
        let body: String

        var displaySubject: String {
            SharedStateSimStatsPolicy.nonBlank(subject)
                ?? SharedStateSimStatsPolicy.nonBlank(
                    groupName
                ) ?? "—"
        }

        var displayMeta: String {
            let group =
                SharedStateSimStatsPolicy.nonBlank(
                    groupName
                ) ?? "—"
            let sender =
                SharedStateSimStatsPolicy.nonBlank(
                    senderName
                ) ?? "—"
            return "\(group) · \(sender)"
        }

        var displayBody: String? {
            SharedStateSimStatsPolicy.nonBlank(body)
        }
    }

    // MARK: Profile content

    struct ProfileFetchPlan: Equatable {
        let requestProfile: Bool
        let requestPicks: Bool
    }

    /// Both requests fire only with a self id; a failed
    /// profile request degrades to the em-dash detail and
    /// a failed picks request to the empty state, never
    /// an error screen (Android runCatching semantics).
    static func profileFetchPlan(
        hasSelfId: Bool
    ) -> ProfileFetchPlan {
        ProfileFetchPlan(
            requestProfile: hasSelfId,
            requestPicks: hasSelfId
        )
    }

    enum ProfileContentPlan: Equatable {
        case loadingSkeleton
        case picksEmpty
        case picksList
        case secondLifeDetail
    }

    /// Loading skeleton wins over both tabs; Picks splits
    /// empty/list; 2nd Life always shows the detail card.
    static func profileContentPlan(
        tab: ProfileTab, isLoading: Bool, pickCount: Int
    ) -> ProfileContentPlan {
        if isLoading { return .loadingSkeleton }
        switch tab {
        case .picks:
            return pickCount > 0 ? .picksList : .picksEmpty
        case .secondLife:
            return .secondLifeDetail
        }
    }

    struct ProfileDisplay: Equatable {
        let bornOn: String
        let about: String
        let profileUrl: String?
        /// Display text always; openable only for http(s),
        /// so a stored javascript:/file: value can never
        /// become a tappable link at wiring time.
        let profileUrlIsOpenable: Bool
    }

    static func profileDisplay(
        bornOn: String?, about: String?,
        profileUrl: String?
    ) -> ProfileDisplay {
        let url = nonBlank(profileUrl)
        let lower = url?.lowercased() ?? ""
        return ProfileDisplay(
            bornOn: nonBlank(bornOn) ?? "—",
            about: nonBlank(about) ?? "—",
            profileUrl: url,
            profileUrlIsOpenable: lower.hasPrefix(
                "https://"
            ) || lower.hasPrefix("http://")
        )
    }

    struct PickRowDisplay: Equatable {
        let name: String
        let subtitle: String
    }

    static func pickRowDisplay(
        name: String, pickId: String
    ) -> PickRowDisplay {
        PickRowDisplay(
            name: nonBlank(name) ?? "—", subtitle: pickId
        )
    }
}

// MARK: - Live SimStats Telemetry Coordinator (G-567-1)

/// Stateful pure-Swift coordinator that decodes `SimStats (Low 140)` packets,
/// computes windowed circuit packet loss deltas, enforces current-region match,
/// 1 Hz emit throttling, and `sceneActive` gating via `SharedStateSimStatsPolicy`.
struct SimStatsTelemetryCoordinator: Equatable {
    private(set) var currentRegionX: UInt32?
    private(set) var currentRegionY: UInt32?
    private(set) var lastCircuitCounters: SharedStateSimStatsPolicy.CircuitCounters?
    private(set) var lastEmitAtMs: Int64 = 0
    private(set) var latestSnapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot?
    private(set) var latestPingRttMs: Int64?

    static func regionCoordinates(fromHandle handle: Int64) -> (regionX: UInt32, regionY: UInt32) {
        let bits = UInt64(bitPattern: handle)
        let regionX = UInt32(truncatingIfNeeded: bits >> 32)
        let regionY = UInt32(truncatingIfNeeded: bits & 0xFFFF_FFFF)
        return (regionX, regionY)
    }

    /// Updates the current region coordinates. When moving to a different region,
    /// immediately clears prior region telemetry and re-baselines packet counters.
    @discardableResult
    mutating func setCurrentRegion(regionX: UInt32, regionY: UInt32) -> Bool {
        let changed = currentRegionX != regionX || currentRegionY != regionY
        if changed {
            clearTelemetry()
        }
        currentRegionX = regionX
        currentRegionY = regionY
        return changed
    }

    @discardableResult
    mutating func setCurrentRegion(handle: Int64) -> Bool {
        let coords = Self.regionCoordinates(fromHandle: handle)
        return setCurrentRegion(regionX: coords.regionX, regionY: coords.regionY)
    }

    mutating func updateCircuitMetrics(
        pingRttMs: Int64? = nil,
        counters: SharedStateSimStatsPolicy.CircuitCounters? = nil
    ) {
        if let pingRttMs, pingRttMs >= 0 {
            latestPingRttMs = pingRttMs
        }
        if let counters {
            if lastCircuitCounters == nil {
                lastCircuitCounters = counters
            }
        }
    }

    mutating func clearTelemetry() {
        lastCircuitCounters = nil
        lastEmitAtMs = 0
        latestSnapshot = nil
        latestPingRttMs = nil
    }

    mutating func resetForLogout() {
        currentRegionX = nil
        currentRegionY = nil
        clearTelemetry()
    }

    /// Decodes a `SimStats (Low 140)` packet and reduces it into the latest
    /// `SimTelemetrySnapshot`. Returns `nil` when the region block is short or
    /// no current region is active.
    mutating func ingestPacket(
        regionWords: [UInt32],
        statBlocks: [(id: UInt32, value: Double)],
        declaredStatCount: Int,
        pingRttMs: Int64? = nil,
        circuitCounters: SharedStateSimStatsPolicy.CircuitCounters? = nil,
        nowMs: Int64,
        sceneActive: Bool
    ) -> Result<
        SharedStateSimStatsPolicy.SimTelemetrySnapshot,
        SharedStateSimStatsPolicy.TelemetryRejection
    >? {
        guard let packet = SharedStateSimStatsPolicy.decodeSimStats(
            regionWords: regionWords,
            statBlocks: statBlocks,
            declaredStatCount: declaredStatCount
        ) else {
            return nil
        }
        return ingestDecodedPacket(
            packet,
            pingRttMs: pingRttMs,
            circuitCounters: circuitCounters,
            nowMs: nowMs,
            sceneActive: sceneActive
        )
    }

    mutating func ingestDecodedPacket(
        _ packet: SharedStateSimStatsPolicy.SimStatsPacket,
        pingRttMs: Int64? = nil,
        circuitCounters: SharedStateSimStatsPolicy.CircuitCounters? = nil,
        nowMs: Int64,
        sceneActive: Bool
    ) -> Result<
        SharedStateSimStatsPolicy.SimTelemetrySnapshot,
        SharedStateSimStatsPolicy.TelemetryRejection
    >? {
        guard let currentRegionX, let currentRegionY else {
            return nil
        }
        let effectivePing = pingRttMs ?? latestPingRttMs
        if let pingRttMs, pingRttMs >= 0 {
            latestPingRttMs = pingRttMs
        }
        let lossRatio: Double?
        if let circuitCounters {
            lossRatio = SharedStateSimStatsPolicy.windowedPacketLossRatio(
                previous: lastCircuitCounters,
                current: circuitCounters
            )
        } else {
            lossRatio = nil
        }
        let result = SharedStateSimStatsPolicy.reduceTelemetry(
            packet: packet,
            currentRegionX: currentRegionX,
            currentRegionY: currentRegionY,
            previous: latestSnapshot,
            lastEmitAtMs: lastEmitAtMs,
            nowMs: nowMs,
            pingRttMs: effectivePing,
            packetLossRatio: lossRatio,
            sceneActive: sceneActive
        )
        if case .success(let snapshot) = result {
            latestSnapshot = snapshot
            lastEmitAtMs = nowMs
            if let circuitCounters {
                lastCircuitCounters = circuitCounters
            }
        }
        return result
    }

    func freshnessPlan(
        nowMs: Int64,
        lastUpdateText: String? = nil
    ) -> SharedStateSimStatsPolicy.SimStatsFreshnessPlan {
        SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: latestSnapshot,
            nowMs: nowMs,
            lastUpdateText: lastUpdateText
        )
    }
}

// MARK: - Diagnostics Summary Formatting (LinkpointCore + DiagnosticsSummaryView)

extension SharedStateSimStatsPolicy {
    /// Returns the platform-qualified product label (`"Linkpoint macOS"` on macOS,
    /// `"Linkpoint visionOS"` on visionOS, and `"Linkpoint iOS"` on iOS/fallback).
    static func platformAppLabel(platformName: String = PlatformBridge.platformName) -> String {
        switch platformName {
        case "macOS":
            return "Linkpoint macOS"
        case "visionOS":
            return "Linkpoint visionOS"
        default:
            return "Linkpoint iOS"
        }
    }
}

/// Formats a snapshot's `updatedAtMs` epoch millisecond timestamp into a locale-aware
/// time string for `SimStatsFreshnessPlan.lastUpdateText`.
func formattedSimStatsLastUpdateText(
    updatedAtMs: Int64,
    locale: Locale = .current
) -> String? {
    guard updatedAtMs > 0 else { return nil }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.dateStyle = .none
    formatter.timeStyle = .medium
    return formatter.string(
        from: Date(timeIntervalSince1970: Double(updatedAtMs) / 1_000.0)
    )
}

/// The Diagnostics surface's lines: everything shown is a real value read from
/// the running app, including live or stale `SimStats (Low 140)` telemetry.
func diagnosticsSummaryLines(
    version: String,
    gridKey: String,
    regionName: String,
    pendingReports: Int,
    pendingCrashes: Int,
    cacheLimitMb: Int,
    logLineCount: Int,
    logCapacity: Int,
    simTelemetry: SharedStateSimStatsPolicy.SimTelemetrySnapshot? = nil,
    simTelemetryNowMs: Int64 = 0,
    simTelemetryLastUpdateText: String? = nil,
    platformLabel: String = SharedStateSimStatsPolicy.platformAppLabel()
) -> [String] {
    let simStatsLine: String
    if let simTelemetry, simTelemetry.updatedAtMs > 0 {
        let formatted = SharedStateSimStatsPolicy.formatSnapshotWithFreshness(
            snapshot: simTelemetry,
            regionName: regionName,
            nowMs: simTelemetryNowMs,
            lastUpdateText: simTelemetryLastUpdateText
        )
        simStatsLine = "Simulator statistics: \(formatted)"
    } else {
        let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: nil,
            nowMs: simTelemetryNowMs,
            lastUpdateText: nil
        )
        simStatsLine = "Simulator statistics: \(plan.statusLine)"
    }
    return [
        "\(platformLabel) v\(version) — Diagnostics",
        "Grid: \(gridKey)",
        "Region: \(regionName.isEmpty ? "not connected" : regionName)",
        "Queued bug reports: \(pendingReports) (crash reports: \(pendingCrashes))",
        "Asset cache limit: \(cacheLimitMb) MB",
        "Log: in-memory buffer (\(logLineCount) / \(logCapacity) lines)",
        simStatsLine,
        "3D renderer: Filament on Metal.",
    ]
}

/// Formats the sanitized About / support diagnostics bundle copied or shared
/// from `HelpAndAboutView` across iOS, macOS, and visionOS.
func aboutSystemInfoExportText(
    version: String,
    deviceDescription: String,
    rendererStatus: String,
    drawDistanceMeters: Int,
    gridKey: String,
    regionName: String,
    avatarPosition: (x: Double, y: Double, z: Double)? = nil,
    simTelemetry: SharedStateSimStatsPolicy.SimTelemetrySnapshot? = nil,
    simTelemetryNowMs: Int64 = 0,
    simTelemetryLastUpdateText: String? = nil,
    cacheBytesUsed: Int64? = nil,
    cacheLimitMb: Int,
    pendingReports: Int,
    pendingCrashes: Int,
    platformLabel: String = SharedStateSimStatsPolicy.platformAppLabel()
) -> String {
    let trimmedRegion = regionName.trimmingCharacters(in: .whitespacesAndNewlines)
    let regionLine: String
    if trimmedRegion.isEmpty {
        regionLine = "Region: not connected"
    } else if let avatarPosition,
              avatarPosition.x.isFinite,
              avatarPosition.y.isFinite,
              avatarPosition.z.isFinite {
        let x = Int(avatarPosition.x.rounded())
        let y = Int(avatarPosition.y.rounded())
        let z = Int(avatarPosition.z.rounded())
        regionLine = "Region: \(trimmedRegion) (\(x), \(y), \(z))"
    } else {
        regionLine = "Region: \(trimmedRegion)"
    }

    let simTelemetryLine: String
    if let simTelemetry, simTelemetry.updatedAtMs > 0 {
        let formatted = SharedStateSimStatsPolicy.formatSnapshotWithFreshness(
            snapshot: simTelemetry,
            regionName: trimmedRegion,
            nowMs: simTelemetryNowMs,
            lastUpdateText: simTelemetryLastUpdateText
        )
        simTelemetryLine = "Simulator telemetry: \(formatted)"
    } else {
        let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: nil,
            nowMs: simTelemetryNowMs,
            lastUpdateText: nil
        )
        simTelemetryLine = "Simulator telemetry: \(plan.statusLine)"
    }

    let cacheLine: String
    if let cacheBytesUsed {
        cacheLine = "Asset cache: \(AssetCacheManager.formatBytes(cacheBytesUsed)) used of \(AssetCacheManager.formatMbBudget(cacheLimitMb))"
    } else {
        cacheLine = "Asset cache: limit \(AssetCacheManager.formatMbBudget(cacheLimitMb))"
    }

    let lines = [
        "\(platformLabel) v\(version)",
        "Device: \(deviceDescription)",
        "Renderer: \(rendererStatus)",
        "Draw distance: \(drawDistanceMeters) m",
        "Grid: \(gridKey)",
        regionLine,
        simTelemetryLine,
        cacheLine,
        "Queued bug reports: \(pendingReports) (crash reports: \(pendingCrashes))",
    ]
    return ReportRedactor.redact(lines.joined(separator: "\n"))
}

/// Joins diagnostics summary lines and scrubs any sensitive tokens
/// via `ReportRedactor` before clipboard copy or share-sheet export.
func diagnosticsSummaryExportText(lines: [String]) -> String {
    ReportRedactor.redact(lines.joined(separator: "\n"))
}

/// Formats a standalone live/stale `SimTelemetrySnapshot` with C.17 freshness
/// and scrubs it through `ReportRedactor` for one-tap clipboard copy.
func diagnosticsTelemetrySnapshotExportText(
    snapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
    regionName: String,
    nowMs: Int64,
    lastUpdateText: String? = nil
) -> String {
    guard let snapshot, snapshot.updatedAtMs > 0 else {
        let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: nil,
            nowMs: nowMs,
            lastUpdateText: nil
        )
        return ReportRedactor.redact(plan.statusLine)
    }
    let formatted = SharedStateSimStatsPolicy.formatSnapshotWithFreshness(
        snapshot: snapshot,
        regionName: regionName,
        nowMs: nowMs,
        lastUpdateText: lastUpdateText
    )
    return ReportRedactor.redact(formatted)
}

// MARK: - Mirror cycle 832: upload decode + task-item copy errors

/// Android 7f9ab7a9 + 20c62856 localized the image-upload
/// decode errors (empty / open / decode, shown in the
/// upload parse-error notice) and the BoxUnpack
/// task-item copy result reasons (permission denied,
/// delivery unverified, not arrived) that the build
/// studio surfaces verbatim. iOS has no single
/// coordinator emitting these reasons yet (unpack
/// progress lives in CommerceInventoryStore; the
/// decode failure in AssetUploadViews is a bare
/// string), so this is the labels seam in the c831
/// ReceiptLabels shape: English defaults, `localized`
/// resolution in the in-app locale, per-field
/// degradation (blank / raw-key / stray-% /
/// placeholder-missing-or-duplicated / control fall
/// back to English, so a placeholder-less locale
/// never drops the file or item name), and
/// single-pass literal rendering (an inserted name is
/// never rescanned). Session 1660 wired the decode and
/// empty-file labels into AssetUploadViews'
/// prepareImageInspection; the open-file and copy
/// reasons still await live sites that emit them (no
/// fake caller). Session 1721 added the mesh-packaging
/// quote error (Android 9db6023b), wired at the
/// single-item fee-quote guard in AssetUploadViews. Touch / single-window
/// parameters: these are sheet/banner status strings,
/// resolved at event time in the current locale, so a
/// backgrounded-then-foregrounded app never shows a
/// stale-locale reason.
struct UploadDecodeAndTaskCopyLabels: Equatable {
    var decodeImageFile = "Could not decode image file \"%1$@\"."
    var openImageFile = "Could not open image file \"%1$@\"."
    var selectedFileEmpty = "Selected file is empty or unreadable."
    var meshPackagingIncomplete = "Mesh packaging incomplete"
    var copyDeliveryUnverified =
        "Could not verify delivery of \"%1$@\" in Inventory."
    var copyNoCopyPermission =
        "\"%1$@\" does not have copy permission."
    var copyNoPermission =
        "You do not have permission to copy \"%1$@\" from this object."
    var copyNotArrivedTimeout =
        "\"%1$@\" did not arrive in Inventory before timeout."

    static let english = UploadDecodeAndTaskCopyLabels()

    static func localized(in locale: Locale) -> UploadDecodeAndTaskCopyLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> UploadDecodeAndTaskCopyLabels {
        UploadDecodeAndTaskCopyLabels(
            decodeImageFile: template(
                localized(L10n.Shell.Upload.errorDecodeImageFile),
                key: L10n.Shell.Upload.errorDecodeImageFile,
                androidKey: "commerce_upload_error_decode_image_file"
            ) ?? english.decodeImageFile,
            openImageFile: template(
                localized(L10n.Shell.Upload.errorOpenImageFile),
                key: L10n.Shell.Upload.errorOpenImageFile,
                androidKey: "commerce_upload_error_open_image_file"
            ) ?? english.openImageFile,
            selectedFileEmpty: plain(
                localized(L10n.Shell.Upload.errorSelectedFileEmpty),
                key: L10n.Shell.Upload.errorSelectedFileEmpty,
                androidKey: "commerce_upload_error_selected_file_empty"
            ) ?? english.selectedFileEmpty,
            meshPackagingIncomplete: plain(
                localized(
                    L10n.Shell.Upload.errorMeshPackagingIncomplete
                ),
                key: L10n.Shell.Upload.errorMeshPackagingIncomplete,
                androidKey: "commerce_upload_error_mesh_packaging_incomplete"
            ) ?? english.meshPackagingIncomplete,
            copyDeliveryUnverified: template(
                localized(L10n.Shell.World.unpackCopyDeliveryUnverified),
                key: L10n.Shell.World.unpackCopyDeliveryUnverified,
                androidKey: "unpack_copy_delivery_unverified"
            ) ?? english.copyDeliveryUnverified,
            copyNoCopyPermission: template(
                localized(L10n.Shell.World.unpackCopyNoCopyPermission),
                key: L10n.Shell.World.unpackCopyNoCopyPermission,
                androidKey: "unpack_copy_no_copy_permission"
            ) ?? english.copyNoCopyPermission,
            copyNoPermission: template(
                localized(L10n.Shell.World.unpackCopyNoPermission),
                key: L10n.Shell.World.unpackCopyNoPermission,
                androidKey: "unpack_copy_no_permission"
            ) ?? english.copyNoPermission,
            copyNotArrivedTimeout: template(
                localized(L10n.Shell.World.unpackCopyNotArrivedTimeout),
                key: L10n.Shell.World.unpackCopyNotArrivedTimeout,
                androidKey: "unpack_copy_not_arrived_timeout"
            ) ?? english.copyNotArrivedTimeout
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%1$s", with: "%1$@")
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              normalized.components(separatedBy: "%1$@").count == 2,
              !normalized.replacingOccurrences(
                  of: "%1$@", with: ""
              ).contains("%"),
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return normalized
    }

    /// Single-pass literal substitution: an inserted
    /// file/item name is never rescanned, so a
    /// placeholder-shaped name stays literal.
    func render(_ template: String, _ value: String) -> String {
        template.replacingOccurrences(of: "%1$@", with: value)
    }

    func decodeImageError(fileName: String) -> String {
        render(decodeImageFile, fileName)
    }

    func openImageError(fileName: String) -> String {
        render(openImageFile, fileName)
    }

    func copyNoPermissionReason(itemName: String) -> String {
        render(copyNoPermission, itemName)
    }

    func copyNoCopyPermissionReason(itemName: String) -> String {
        render(copyNoCopyPermission, itemName)
    }

    func copyDeliveryUnverifiedReason(itemName: String) -> String {
        render(copyDeliveryUnverified, itemName)
    }

    func copyNotArrivedReason(itemName: String) -> String {
        render(copyNotArrivedTimeout, itemName)
    }
}

// MARK: - UploadDefaultAndThumbnailAssetLabels (session 1668)

/// Android 37b0f4cb: localized upload default asset
/// name/description and thumbnail upload asset
/// name/description. English defaults reproduce the
/// prior hardcoded seams byte-identically; blank,
/// raw-key, placeholder-less, or stray-% catalog
/// values degrade per-field to English (cycle-822/830
/// shape). Rendering is single-pass literal, so a
/// placeholder-shaped target name stays literal.
struct UploadDefaultAndThumbnailAssetLabels: Equatable {
    var defaultAssetName = "Uploaded Asset"
    var defaultAssetDescription = "Uploaded from Linkpoint"
    /// Template containing one %1$@ for the target name.
    var thumbnailAssetName = "%1$@ Thumbnail"
    /// Template containing one %1$@ for the target name.
    var thumbnailAssetDescription = "Thumbnail for %1$@"

    static let english = UploadDefaultAndThumbnailAssetLabels()

    static func localized(
        in locale: Locale
    ) -> UploadDefaultAndThumbnailAssetLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> UploadDefaultAndThumbnailAssetLabels {
        UploadDefaultAndThumbnailAssetLabels(
            defaultAssetName: plain(
                localized(L10n.Shell.Upload.defaultAssetName),
                key: L10n.Shell.Upload.defaultAssetName,
                androidKey: "commerce_upload_default_asset_name"
            ) ?? english.defaultAssetName,
            defaultAssetDescription: plain(
                localized(
                    L10n.Shell.Upload.defaultAssetDescription
                ),
                key: L10n.Shell.Upload.defaultAssetDescription,
                androidKey: "commerce_upload_default_asset_description"
            ) ?? english.defaultAssetDescription,
            thumbnailAssetName: template(
                localized(L10n.Shell.Thumbnail.uploadAssetName),
                key: L10n.Shell.Thumbnail.uploadAssetName,
                androidKey: "thumbnail_upload_asset_name"
            ) ?? english.thumbnailAssetName,
            thumbnailAssetDescription: template(
                localized(
                    L10n.Shell.Thumbnail.uploadAssetDescription
                ),
                key: L10n.Shell.Thumbnail.uploadAssetDescription,
                androidKey: "thumbnail_upload_asset_description"
            ) ?? english.thumbnailAssetDescription
        )
    }

    /// Thumbnail upload asset name, clamped to Second
    /// Life's 63-character inventory name limit. A blank
    /// target degrades to the localized thumbnail word
    /// alone (prior English seam: "Thumbnail").
    func thumbnailName(targetName: String) -> String {
        let trimmed = targetName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let rendered = render(thumbnailAssetName, trimmed)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(rendered.prefix(63))
    }

    /// Thumbnail upload asset description, clamped to
    /// the 127-character description limit.
    func thumbnailDescription(targetName: String) -> String {
        let trimmed = targetName.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        let rendered = render(
            thumbnailAssetDescription, trimmed
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(rendered.prefix(127))
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }

    private static func template(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%1$s", with: "%1$@")
        guard !normalized.isEmpty,
              normalized != key.rawValue,
              normalized != androidKey,
              normalized.components(separatedBy: "%1$@").count == 2,
              !normalized.replacingOccurrences(
                  of: "%1$@", with: ""
              ).contains("%"),
              !normalized.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return normalized
    }

    private func render(
        _ template: String, _ value: String
    ) -> String {
        template.replacingOccurrences(of: "%1$@", with: value)
    }
}

// MARK: - InventoryClipboardPasteAndTextureClipLabels (session 1669)

/// Android aea0d9ee: localized inventory clipboard
/// paste / paste-as-link failure messages and the
/// texture-preview UUID clip label. English defaults
/// reproduce the Android literals; blank, raw-key,
/// placeholder-bearing, or control-character catalog
/// values degrade per-field to English (cycle-822/830
/// shape).
struct InventoryClipboardPasteAndTextureClipLabels: Equatable {
    var pasteFailed = "Could not paste"
    var pasteAsLinkFailed = "Could not paste as link"
    var textureUuidClipLabel = "Texture UUID"

    static let english =
        InventoryClipboardPasteAndTextureClipLabels()

    static func localized(
        in locale: Locale
    ) -> InventoryClipboardPasteAndTextureClipLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> InventoryClipboardPasteAndTextureClipLabels {
        InventoryClipboardPasteAndTextureClipLabels(
            pasteFailed: plain(
                localized(
                    L10n.Shell.InventoryExt.clipboardPasteFailed
                ),
                key: L10n.Shell.InventoryExt.clipboardPasteFailed,
                androidKey: "inventory_clipboard_paste_failed"
            ) ?? english.pasteFailed,
            pasteAsLinkFailed: plain(
                localized(
                    L10n.Shell.InventoryExt
                        .clipboardPasteAsLinkFailed
                ),
                key: L10n.Shell.InventoryExt
                    .clipboardPasteAsLinkFailed,
                androidKey: "inventory_clipboard_paste_as_link_failed"
            ) ?? english.pasteAsLinkFailed,
            textureUuidClipLabel: plain(
                localized(
                    L10n.Shell.InventoryExt.textureUuidClipLabel
                ),
                key: L10n.Shell.InventoryExt.textureUuidClipLabel,
                androidKey: "commerce_texture_uuid_clip_label"
            ) ?? english.textureUuidClipLabel
        )
    }

    /// Paste failure for display: the localized message
    /// alone when the underlying detail is blank or
    /// already that message, otherwise the localized
    /// message prefixing the detail (Android keeps the
    /// cause as the reason; iOS detail stays visible).
    func pasteFailureMessage(detail: String) -> String {
        message(pasteFailed, detail: detail)
    }

    func pasteAsLinkFailureMessage(detail: String) -> String {
        message(pasteAsLinkFailed, detail: detail)
    }

    private func message(
        _ base: String, detail: String
    ) -> String {
        let trimmed = detail.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty, trimmed != base else {
            return base
        }
        return "\(base): \(trimmed)"
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - ProfileClassifiedAndUuidClipLabels (session 1675)

/// Android 4474993e: blank classified-ad title falls
/// back to the localized default title instead of a
/// validation error, and the resident-UUID clipboard
/// entry carries a localized clip label. English
/// defaults reproduce the Android literals; blank,
/// raw-key, placeholder-bearing, or control-character
/// catalog values degrade per-field to English
/// (cycle-822/830 shape). iOS pasteboard has no clip
/// label surface, so the label rides the copy button's
/// accessibility value (texture-clip precedent, s1669).
struct ProfileClassifiedAndUuidClipLabels: Equatable {
    var classifiedDefaultTitle = "Classified Ad"
    var residentUuidClipLabel = "Resident UUID"

    static let english = ProfileClassifiedAndUuidClipLabels()

    static func localized(
        in locale: Locale
    ) -> ProfileClassifiedAndUuidClipLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> ProfileClassifiedAndUuidClipLabels {
        ProfileClassifiedAndUuidClipLabels(
            classifiedDefaultTitle: plain(
                localized(L10n.Profile.classifiedDefaultTitle),
                key: L10n.Profile.classifiedDefaultTitle,
                androidKey: "social_profile_classified_ad_default_title"
            ) ?? english.classifiedDefaultTitle,
            residentUuidClipLabel: plain(
                localized(L10n.Profile.residentUuidClipLabel),
                key: L10n.Profile.residentUuidClipLabel,
                androidKey: "social_profile_resident_uuid_clip_label"
            ) ?? english.residentUuidClipLabel
        )
    }

    /// Android trim + ifBlank: a non-blank title is
    /// kept trimmed, a blank one takes the default.
    func classifiedTitle(input: String) -> String {
        let trimmed = input.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        return trimmed.isEmpty ? classifiedDefaultTitle : trimmed
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - OarImportOpenFailureLabels (session 1722)

/// Android a91f8a9f: a selected OAR archive whose input
/// stream cannot be opened reports the localized
/// shell_dest_oar_import_open_failed instead of a
/// hardcoded English error inserted verbatim into the
/// localized import-failed notice. English default
/// reproduces the Android literal; blank, raw-key,
/// placeholder-bearing, or control-character catalog
/// values degrade to English (cycle-822/830 shape).
/// iOS has the OAR codec plan and Import OAR label but
/// no file-import surface yet, so this is the label
/// seam that surface will bind; no caller is claimed.
struct OarImportOpenFailureLabels: Equatable {
    var openFailed = "Unable to open selected OAR archive"

    static let english = OarImportOpenFailureLabels()

    static func localized(
        in locale: Locale
    ) -> OarImportOpenFailureLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> OarImportOpenFailureLabels {
        OarImportOpenFailureLabels(
            openFailed: plain(
                localized(L10n.OfflineGrid.oarImportOpenFailed),
                key: L10n.OfflineGrid.oarImportOpenFailed,
                androidKey: "shell_dest_oar_import_open_failed"
            ) ?? english.openFailed
        )
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}

// MARK: - UploadPipelineStateLabels (session 1724)

/// Upload pipeline step states (Android 9fa5864b,
/// upload_pipeline_state_* x11). Android's
/// PipelineStepPill announces done / active / pending
/// as its TalkBack state; the iOS mesh step pill has
/// only reached / not-reached, so its VoiceOver value
/// maps active -> completed, inactive -> pending
/// (English "Ready" becomes "Completed", matching
/// Android's milestone wording). The three-state
/// `state(done:active:)` keeps Android's when-order
/// (done wins) for any future in-progress surface.
/// Per-field English degradation on blank / raw-key /
/// Android-key / %-template / control-character
/// values, like the neighbouring label seams.
struct UploadPipelineStateLabels: Equatable {
    var completed = "Completed"
    var inProgress = "In progress"
    var pending = "Pending"

    static let english = UploadPipelineStateLabels()

    static func localized(
        in locale: Locale
    ) -> UploadPipelineStateLabels {
        resolve { $0.localized(in: locale) }
    }

    static func resolve(
        localized: (L10nKey) -> String
    ) -> UploadPipelineStateLabels {
        UploadPipelineStateLabels(
            completed: plain(
                localized(
                    L10n.Shell.Upload.pipelineStateCompleted
                ),
                key: L10n.Shell.Upload.pipelineStateCompleted,
                androidKey: "upload_pipeline_state_completed"
            ) ?? english.completed,
            inProgress: plain(
                localized(
                    L10n.Shell.Upload.pipelineStateInProgress
                ),
                key: L10n.Shell.Upload.pipelineStateInProgress,
                androidKey: "upload_pipeline_state_in_progress"
            ) ?? english.inProgress,
            pending: plain(
                localized(
                    L10n.Shell.Upload.pipelineStatePending
                ),
                key: L10n.Shell.Upload.pipelineStatePending,
                androidKey: "upload_pipeline_state_pending"
            ) ?? english.pending
        )
    }

    /// Android PipelineStepPill when-order: done wins
    /// over active, active over pending.
    func state(done: Bool, active: Bool) -> String {
        if done { return completed }
        if active { return inProgress }
        return pending
    }

    /// iOS mesh step pill is two-state: a reached step
    /// is completed, an unreached step is pending.
    func pillValue(active: Bool) -> String {
        active ? completed : pending
    }

    private static func plain(
        _ value: String, key: L10nKey, androidKey: String
    ) -> String? {
        let trimmed = value.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !trimmed.isEmpty,
              trimmed != key.rawValue,
              trimmed != androidKey,
              !trimmed.contains("%"),
              !trimmed.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return nil }
        return trimmed
    }
}
