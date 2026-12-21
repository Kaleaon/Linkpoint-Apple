// Linkpoint for iOS — Diagnostics summary surface (G-D1,
// mirror cycle 137, linkpoint-pc e044a841).
//
// Swift-side mirror of the PC `diagnosticsSummaryLines`
// (Main.kt): the header Diagnostics dialog's lines, re-expressed
// in iOS parameters. Everything shown is a real value read from
// the running app, and the one surface the base does not have
// yet — simulator statistics — is named NOT CONNECTED rather
// than estimated (the honest-state rule; base B3.13 owns the
// decoder).
//
// iOS translations of the PC lines:
// - Version/grid/region/queued-reports: the same values the
//   shell already publishes (installedAppVersion,
//   bridge.lastGridKey, the session's region name,
//   bridge.diagnosticsPendingCount / diagnosticsCrashCount).
// - Cache limit: the streaming cache's total limit
//   (bridge.cachePreferences.totalLimitMb) — the PC
//   `cacheTotalLimitMb` half, same number, same unit.
// - Log file: iOS has no on-disk log file — the log is the
//   in-memory DiagnosticsLogBuffer (capacity 300 lines), so
//   the line reports the buffer's line count honestly instead
//   of inventing a file name.
// - Renderer: Filament on Metal (the native shell); the
//   LWJGL/OpenGL bridge line belongs to the PC shell.
// - The surface itself is a sheet off ConnectedView's button
//   list (the same sheet-per-section pattern as Camera / Text
//   Mode / Bug reports), refreshed on every open — not a
//   desktop dialog, which iOS has no analogue for.
//
// UNVERIFIED-ON-APPLE: no Xcode exists on this VM. Shape and
// wiring were checked by careful review against SwiftUI
// documentation only.

import SwiftUI

/// The Diagnostics sheet: live `SimStats (Low 140)` telemetry tiles,
/// C.17 freshness status line, session summary lines, and redacted
/// clipboard / share-sheet export actions.
struct DiagnosticsSummaryView: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    let regionName: String
    var embeddedInNavigationStack: Bool = false
    @State private var showingShareSheet = false
    @State private var showingJsonShareSheet = false

    private var isLocationHiddenByRlva: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideLocation
    }

    /// Region as telemetry may show/export it: hidden under
    /// `@showloc=n` (session 1487), so the summary lines, the
    /// telemetry snapshot, and their copy/share exports never
    /// carry the real region past the lock.
    private var gatedRegionName: String {
        RlvaUiGateDecision.telemetryRegionName(
            regionName,
            hideLocation: isLocationHiddenByRlva
        )
    }

    @State private var copyConfirmation: String?

    private func summaryLines(nowMs: Int64) -> [String] {
        let snapshot = renderingSettingsStore.simTelemetrySnapshot
        let lastUpdateText = snapshot.flatMap {
            formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
        }
        return diagnosticsSummaryLines(
            version: installedAppVersion(),
            gridKey: lifecycleStore.lastGridKey,
            regionName: gatedRegionName,
            pendingReports: lifecycleStore.diagnosticsPendingCount,
            pendingCrashes: lifecycleStore.diagnosticsCrashCount,
            cacheLimitMb: renderingSettingsStore.cachePreferences.totalLimitMb,
            logLineCount: DiagnosticsLog.buffer.size,
            logCapacity: DiagnosticsLogBuffer.capacity,
            simTelemetry: snapshot,
            simTelemetryNowMs: nowMs,
            simTelemetryLastUpdateText: lastUpdateText,
            platformLabel: SharedStateSimStatsPolicy.platformAppLabel()
        )
            // Mirror cycle 177 (trunk `24c0ee3d`): the active render
            // backend + detected GPU, from the live probe status —
            // the trunk's stats strip shows `[engineLabel]` first.
            + ["3D render engine: \(renderingSettingsStore.renderBackendStatus.statusLine)"]
            + (renderingSettingsStore.sceneDiagnostics.map { snap in
                [
                    "Live scene stats: \(snap.statsStrip)",
                    "Scene objects: \(snap.drawn) drawn / \(snap.objectsInRegion) in region (\(snap.culled) culled, \(snap.avatars) avatars)",
                ]
            } ?? [])
    }

    private func freshnessPlan(nowMs: Int64) -> SharedStateSimStatsPolicy.SimStatsFreshnessPlan {
        let snapshot = renderingSettingsStore.simTelemetrySnapshot
        let lastUpdateText = snapshot.flatMap {
            formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
        }
        return SharedStateSimStatsPolicy.simStatsFreshnessPlan(
            snapshot: snapshot,
            nowMs: nowMs,
            lastUpdateText: lastUpdateText
        )
    }

    private func telemetrySnapshotText(nowMs: Int64) -> String {
        let snapshot = renderingSettingsStore.simTelemetrySnapshot
        let lastUpdateText = snapshot.flatMap {
            formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
        }
        return diagnosticsTelemetrySnapshotExportText(
            snapshot: snapshot,
            regionName: gatedRegionName,
            nowMs: nowMs,
            lastUpdateText: lastUpdateText
        )
    }

    private func diagnosticsJsonText(nowMs: Int64) -> String {
        let sceneSnap = renderingSettingsStore.sceneDiagnostics ?? SceneDiagnosticsSnapshot(
            engineLabel: renderingSettingsStore.renderBackend.shortLabel,
            drawn: 0,
            objectsInRegion: 0,
            culled: 0,
            avatars: 0,
            jellyDolls: 0,
            fps: 0,
            vramUsedMb: 0,
            pipelineTelemetry: nil,
            frameTelemetry: nil
        )
        return SceneDiagnosticsFormatter.toJson(
            snapshot: sceneSnap,
            regionName: regionName,
            hideLocation: isLocationHiddenByRlva,
            timestampMs: nowMs,
            prettyPrint: true
        )
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let nowMs = Int64(context.date.timeIntervalSince1970 * 1_000.0)
            let snapshot = renderingSettingsStore.simTelemetrySnapshot
            let plan = freshnessPlan(nowMs: nowMs)
            let lines = summaryLines(nowMs: nowMs)
            let exportText = diagnosticsSummaryExportText(lines: lines)
            let telemetryText = telemetrySnapshotText(nowMs: nowMs)

            List {
                telemetrySection(snapshot: snapshot, plan: plan)

                Section {
                    ForEach(lines, id: \.self) { line in
                        Text(line)
                            .linkpointFont(.body)
                    }
                } header: {
                    Text(L10n.Shell.Diagnostics.sessionDiagnostics.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Button {
                        PlatformBridge.copyToClipboard(telemetryText)
                        copyConfirmation = L10n.Shell.Diagnostics.summaryCopied.localized(in: locale)
                    } label: {
                        Label(
                            SharedStateSimStatsPolicy.copyTelemetrySnapshotTitle,
                            systemImage: "waveform.path.ecg"
                        )
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel(SharedStateSimStatsPolicy.copyTelemetrySnapshotTitle)
                    .accessibilityIdentifier("diagnostics_copy_telemetry_snapshot_button")

                    Button {
                        PlatformBridge.copyToClipboard(exportText)
                        copyConfirmation = L10n.Shell.Diagnostics.summaryCopied.localized(in: locale)
                    } label: {
                        Label(L10n.Shell.Diagnostics.copySummary.key, systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Diagnostics.copySummary.key)
                    .accessibilityIdentifier("diagnostics_copy_summary_button")

                    Button {
                        showingShareSheet = true
                    } label: {
                        Label(L10n.Shell.Diagnostics.shareSummary.key, systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Diagnostics.shareSummary.key)
                    .accessibilityIdentifier("diagnostics_share_summary_button")

                    Button {
                        PlatformBridge.copyToClipboard(diagnosticsJsonText(nowMs: nowMs))
                        copyConfirmation = L10n.Shell.Diagnostics.jsonCopied.localized(in: locale)
                    } label: {
                        Label(L10n.Shell.Diagnostics.copyJson.key, systemImage: "curlybraces")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Diagnostics.copyJson.key)
                    .accessibilityIdentifier("diagnostics_copy_json_button")

                    Button {
                        showingJsonShareSheet = true
                    } label: {
                        Label(L10n.Shell.Diagnostics.shareJson.key, systemImage: "square.and.arrow.up.on.square")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(L10n.Shell.Diagnostics.shareJson.key)
                    .accessibilityIdentifier("diagnostics_share_json_button")

                    if let copyConfirmation {
                        Text(copyConfirmation)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("diagnostics_copy_confirmation")
                    }
                } header: {
                    Text(L10n.Shell.Diagnostics.exportActions.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointPoliteStatus("Diagnostics summary loaded, \(lines.count) items")
            .sheet(isPresented: $showingShareSheet) {
                CrashReportShareSheet(text: exportText)
            }
            .sheet(isPresented: $showingJsonShareSheet) {
                CrashReportShareSheet(text: diagnosticsJsonText(nowMs: nowMs))
            }
        }
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
            _ = renderingSettingsStore.refreshSimStatsFreshness()
        }
        .linkpointSheetChrome(
            title: L10n.Screen.diagnostics,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    @ViewBuilder
    private func telemetrySection(
        snapshot: SharedStateSimStatsPolicy.SimTelemetrySnapshot?,
        plan: SharedStateSimStatsPolicy.SimStatsFreshnessPlan
    ) -> some View {
        let isLive = plan.colourRole == .ok
        let statusColor = isLive ? theme.extra.ok.color : theme.extra.mutedOnSurface.color
        let valueColor = isLive ? theme.scheme.onSurface.color : theme.extra.mutedOnSurface.color

        let simFpsText = snapshot?.simFps.map { String(format: "%.1f", $0) } ?? "—"
        let dilationText = snapshot?.timeDilation.map { String(format: "%.2f", $0) } ?? "—"
        let pingText = snapshot?.pingRttMs.map { "\($0) ms" } ?? "—"
        let lossText = snapshot?.packetLossRatio.map {
            String(format: "%.1f%%", min(100.0, max(0.0, $0 * 100.0)))
        } ?? "—"

        Section {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                ],
                spacing: 10
            ) {
                telemetryTile(
                    titleKey: L10n.Diagnostics.simulatorFps,
                    value: simFpsText,
                    valueColor: valueColor,
                    isHistory: plan.figuresAreHistory,
                    identifier: "diagnostics_tile_sim_fps"
                )
                telemetryTile(
                    titleKey: L10n.Diagnostics.timeDilation,
                    value: dilationText,
                    valueColor: valueColor,
                    isHistory: plan.figuresAreHistory,
                    identifier: "diagnostics_tile_time_dilation"
                )
                telemetryTile(
                    titleKey: L10n.Diagnostics.pingRtt,
                    value: pingText,
                    valueColor: valueColor,
                    isHistory: plan.figuresAreHistory,
                    identifier: "diagnostics_tile_ping_rtt"
                )
                telemetryTile(
                    titleKey: L10n.Diagnostics.packetLoss,
                    value: lossText,
                    valueColor: valueColor,
                    isHistory: plan.figuresAreHistory,
                    identifier: "diagnostics_tile_packet_loss"
                )
            }
            .padding(.vertical, 4)

            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(plan.statusLine)
                    .linkpointFont(.footnote, weight: isLive ? .semibold : .regular)
                    .foregroundStyle(statusColor)
            }
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(plan.statusLine)
            .accessibilityIdentifier(plan.accessibilityIdentifier)
        } header: {
            Text(SharedStateSimStatsPolicy.simStatsSourceLabel)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func telemetryTile(
        titleKey: L10nKey,
        value: String,
        valueColor: Color,
        isHistory: Bool,
        identifier: String
    ) -> some View {
        let localizedTitle = titleKey.localized(in: locale)
        return VStack(alignment: .leading, spacing: 4) {
            Text(titleKey.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .linkpointMonospacedFont(.headline, weight: .semibold)
                .foregroundStyle(valueColor)
            if isHistory {
                Text(L10n.Shell.Diagnostics.staleBadge.key)
                    .linkpointFont(.caption2)
                    .foregroundStyle(theme.extra.mutedOnSurface.color)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(theme.scheme.surfaceContainerLow.color)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            isHistory
                ? "\(localizedTitle): \(value), Stale"
                : "\(localizedTitle): \(value)"
        )
        .accessibilityIdentifier(identifier)
    }
}
