// Linkpoint for iOS — 3-row Lag Meter classification policy
//
// Pure value-type policy (Foundation only, no SwiftUI/UIKit) that
// classifies Client, Network, and Server lag into Good, Warning,
// Critical, or Stale states with plain-language causes matching
// Firestorm's Lag Meter thresholds:
//   - Client:  < 15 FPS warning, < 10 FPS critical, plus thermal tiers
//   - Network: >= 5% loss or >= 300 ms ping warning;
//              >= 10% loss or >= 600 ms ping critical
//   - Server:  < 30 FPS or < 0.90 time dilation warning;
//              < 20 FPS or < 0.70 time dilation critical

import Foundation

enum LagMeterSeverity: Equatable, Sendable {
    case good
    case warning
    case critical
    case stale

    /// Explicit text status label displayed beside the indicator dot
    /// and read aloud by VoiceOver so colour is never the sole cue.
    var statusLabel: String {
        switch self {
        case .good:
            return "Good"
        case .warning:
            return "Warning"
        case .critical:
            return "Critical"
        case .stale:
            return "Stale"
        }
    }
}

struct LagMeterRow: Equatable, Sendable, Identifiable {
    let id: String
    let label: String
    let severity: LagMeterSeverity
    let cause: String
}

struct LagMeterSnapshot: Equatable, Sendable {
    let client: LagMeterRow
    let network: LagMeterRow
    let server: LagMeterRow
}

enum LagMeterPolicy {
    private static let clientWarningFps = 15
    private static let clientCriticalFps = 10

    private static let networkWarningLossRatio = 0.05
    private static let networkCriticalLossRatio = 0.10
    private static let networkWarningPingMs: Int64 = 300
    private static let networkCriticalPingMs: Int64 = 600

    private static let serverWarningFps = 30.0
    private static let serverCriticalFps = 20.0
    private static let serverWarningDilation = 0.90
    private static let serverCriticalDilation = 0.70

    static func evaluate(
        sceneDiagnostics: SceneDiagnosticsSnapshot?,
        simTelemetry: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
        nowMs: Int64,
        thermalState: ProcessInfo.ThermalState
    ) -> LagMeterSnapshot {
        LagMeterSnapshot(
            client: evaluateClient(
                sceneDiagnostics: sceneDiagnostics,
                thermalTier: ThermalHeadroomPolicy.tier(thermalState: thermalState)
            ),
            network: evaluateNetwork(simTelemetry: simTelemetry, nowMs: nowMs),
            server: evaluateServer(simTelemetry: simTelemetry, nowMs: nowMs)
        )
    }

    static func accessibilitySummary(
        snapshot: LagMeterSnapshot,
        expanded: Bool,
        localStrip: String,
        simCompact: String
    ) -> String {
        let rows = [snapshot.client, snapshot.network, snapshot.server]
        let rowSummary = rows
            .map { row in
                "\(row.label) \(row.severity.statusLabel), \(row.cause)"
            }
            .joined(separator: ". ")
        if expanded {
            return "\(rowSummary). \(localStrip). \(simCompact)"
        }
        return rowSummary
    }

    static func toggleAccessibilityHint(expanded: Bool) -> String {
        expanded
            ? "Double tap to collapse lag meter details"
            : "Double tap to expand lag causes and raw telemetry"
    }

    private static func evaluateClient(
        sceneDiagnostics: SceneDiagnosticsSnapshot?,
        thermalTier: ThermalHeadroomTier
    ) -> LagMeterRow {
        guard let sceneDiagnostics else {
            switch thermalTier {
            case .throttled:
                return LagMeterRow(
                    id: "client",
                    label: "Client",
                    severity: .critical,
                    cause: "Device thermal throttling"
                )
            case .preThrottle:
                return LagMeterRow(
                    id: "client",
                    label: "Client",
                    severity: .warning,
                    cause: "Device thermal pressure"
                )
            case .normal:
                return LagMeterRow(
                    id: "client",
                    label: "Client",
                    severity: .stale,
                    cause: "Waiting for first frame"
                )
            }
        }

        let fps = sceneDiagnostics.fps
        if thermalTier == .throttled {
            return LagMeterRow(
                id: "client",
                label: "Client",
                severity: .critical,
                cause: "Device thermal throttling"
            )
        }
        if fps < clientCriticalFps {
            return LagMeterRow(
                id: "client",
                label: "Client",
                severity: .critical,
                cause: "Very low client frame rate"
            )
        }
        if fps < clientWarningFps {
            let cause = thermalTier == .preThrottle
                ? "Device thermal pressure and low FPS"
                : "Low client frame rate"
            return LagMeterRow(
                id: "client",
                label: "Client",
                severity: .warning,
                cause: cause
            )
        }
        if thermalTier == .preThrottle {
            return LagMeterRow(
                id: "client",
                label: "Client",
                severity: .warning,
                cause: "Device thermal pressure"
            )
        }
        return LagMeterRow(
            id: "client",
            label: "Client",
            severity: .good,
            cause: "Client frame rate normal"
        )
    }

    private static func evaluateNetwork(
        simTelemetry: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
        nowMs: Int64
    ) -> LagMeterRow {
        guard let simTelemetry, simTelemetry.isLive(nowMs: nowMs) else {
            let cause = (simTelemetry?.updatedAtMs ?? 0) > 0
                ? "Network telemetry stale"
                : "No live network telemetry"
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .stale,
                cause: cause
            )
        }

        let loss = simTelemetry.packetLossRatio.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        }
        let ping = simTelemetry.pingRttMs.flatMap { $0 >= 0 ? $0 : nil }

        if loss == nil && ping == nil {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .stale,
                cause: "Waiting for network metrics"
            )
        }

        let lossSeverity: LagMeterSeverity
        if let loss {
            if loss >= networkCriticalLossRatio {
                lossSeverity = .critical
            } else if loss >= networkWarningLossRatio {
                lossSeverity = .warning
            } else {
                lossSeverity = .good
            }
        } else {
            lossSeverity = .good
        }

        let pingSeverity: LagMeterSeverity
        if let ping {
            if ping >= networkCriticalPingMs {
                pingSeverity = .critical
            } else if ping >= networkWarningPingMs {
                pingSeverity = .warning
            } else {
                pingSeverity = .good
            }
        } else {
            pingSeverity = .good
        }

        if lossSeverity == .critical && pingSeverity == .critical {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .critical,
                cause: "Severe packet loss and very high ping"
            )
        }
        if lossSeverity == .critical {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .critical,
                cause: "Severe packet loss"
            )
        }
        if pingSeverity == .critical {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .critical,
                cause: "Very high ping"
            )
        }
        if lossSeverity == .warning && pingSeverity == .warning {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .warning,
                cause: "High packet loss and high ping"
            )
        }
        if lossSeverity == .warning {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .warning,
                cause: "High packet loss"
            )
        }
        if pingSeverity == .warning {
            return LagMeterRow(
                id: "network",
                label: "Network",
                severity: .warning,
                cause: "High ping"
            )
        }
        return LagMeterRow(
            id: "network",
            label: "Network",
            severity: .good,
            cause: "Connection healthy"
        )
    }

    private static func evaluateServer(
        simTelemetry: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
        nowMs: Int64
    ) -> LagMeterRow {
        guard let simTelemetry, simTelemetry.isLive(nowMs: nowMs) else {
            let cause = (simTelemetry?.updatedAtMs ?? 0) > 0
                ? "Server telemetry stale"
                : "No live server telemetry"
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .stale,
                cause: cause
            )
        }

        let simFps = simTelemetry.simFps.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        }
        let dilation = simTelemetry.timeDilation.flatMap {
            $0.isFinite && $0 >= 0 ? $0 : nil
        }

        if simFps == nil && dilation == nil {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .stale,
                cause: "Waiting for region metrics"
            )
        }

        let fpsSeverity: LagMeterSeverity
        if let simFps {
            if simFps < serverCriticalFps {
                fpsSeverity = .critical
            } else if simFps < serverWarningFps {
                fpsSeverity = .warning
            } else {
                fpsSeverity = .good
            }
        } else {
            fpsSeverity = .good
        }

        let dilationSeverity: LagMeterSeverity
        if let dilation {
            if dilation < serverCriticalDilation {
                dilationSeverity = .critical
            } else if dilation < serverWarningDilation {
                dilationSeverity = .warning
            } else {
                dilationSeverity = .good
            }
        } else {
            dilationSeverity = .good
        }

        if fpsSeverity == .critical && dilationSeverity == .critical {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .critical,
                cause: "Region server overloaded"
            )
        }
        if fpsSeverity == .critical {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .critical,
                cause: "Very low region server FPS"
            )
        }
        if dilationSeverity == .critical {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .critical,
                cause: "Severe region time dilation"
            )
        }
        if fpsSeverity == .warning && dilationSeverity == .warning {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .warning,
                cause: "Busy region server"
            )
        }
        if fpsSeverity == .warning {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .warning,
                cause: "Low region server FPS"
            )
        }
        if dilationSeverity == .warning {
            return LagMeterRow(
                id: "server",
                label: "Server",
                severity: .warning,
                cause: "Region time dilation slowing"
            )
        }
        return LagMeterRow(
            id: "server",
            label: "Server",
            severity: .good,
            cause: "Region server running smoothly"
        )
    }
}

/// Horizontal placement for a discrete segmented meter
/// (session 1911, Android b390a469). Logical segment 0 is
/// the first filled slot: leftmost in LTR, rightmost in
/// RTL, so a partial fill grows from the leading edge in
/// either layout direction. Pure geometry -- the SwiftUI
/// host supplies block width/gap in points and reads the
/// layout direction from the environment; VoiceOver order
/// stays logical, only the drawn x mirrors.
enum SegmentedMeterPlacementPolicy {
    static func segmentLeft(
        logicalIndex: Int,
        segments: Int,
        blockWidth: Double,
        gap: Double,
        isRTL: Bool
    ) -> Double {
        let safeSegments = max(1, segments)
        let safeIndex = min(max(0, logicalIndex), safeSegments - 1)
        let visualIndex = isRTL ? safeSegments - 1 - safeIndex : safeIndex
        return Double(visualIndex) * (blockWidth + gap)
    }

    static func segmentLefts(
        segments: Int,
        blockWidth: Double,
        gap: Double,
        isRTL: Bool
    ) -> [Double] {
        (0..<max(1, segments)).map { index in
            segmentLeft(
                logicalIndex: index,
                segments: segments,
                blockWidth: blockWidth,
                gap: gap,
                isRTL: isRTL
            )
        }
    }
}
