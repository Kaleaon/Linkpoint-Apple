// DeveloperSettingsView.swift — Dedicated Developer Settings view
// (`MoreScreen.developerSettings`) binding directly to `RenderStatsHudPolicy`
// toggles (`show_render_stats` and `performance_monitor_enabled`).

import SwiftUI

struct DeveloperSettingsView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    var embeddedInNavigationStack: Bool = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage(RenderStatsHudPolicy.defaultsKey)
    private var showRenderStats: Bool = RenderStatsHudPolicy.defaultShowRenderStats
    @AppStorage(RenderStatsHudPolicy.performanceMonitorDefaultsKey)
    private var performanceMonitorEnabled: Bool = RenderStatsHudPolicy.defaultPerformanceMonitorEnabled

    private var activeSurface: RenderStatsHudSurface {
        RenderStatsHudSurface.resolve(
            perfMonitorEnabled: performanceMonitorEnabled,
            showRenderStats: showRenderStats
        )
    }

    private var activeSurfaceLabel: String {
        switch activeSurface {
        case .performanceMonitorOverlay:
            return "Performance Monitor Overlay"
        case .compactStrip:
            return "Compact Render Stats Strip"
        case .hidden:
            return "Hidden"
        }
    }

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                formContent
            } else {
                NavigationStack {
                    formContent
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(L10n.Shell.Common.done.key) { dismiss() }
                                    .frame(minHeight: 44)
                            }
                        }
                }
            }
        }
        .accessibilityIdentifier("developer_settings_view")
    }

    private var formContent: some View {
        Form {
            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Ui.performanceMonitorHud.localized(in: locale),
                    isOn: $performanceMonitorEnabled,
                    summary: RenderStatsHudPolicy.developerSettingsSubtitle(
                        perfMonitorEnabled: performanceMonitorEnabled
                    )
                )
                .frame(minHeight: 44)
                .accessibilityIdentifier("developer_settings_perf_monitor_toggle")

                AccessibleSwitchRow(
                    title: L10n.Shell.Ui.compactRenderStatsStrip.localized(in: locale),
                    isOn: $showRenderStats,
                    summary: RenderStatsHudPolicy.chipAccessibilityLabel(
                        statsVisible: showRenderStats
                    )
                )
                .frame(minHeight: 44)
                .accessibilityIdentifier("developer_settings_render_stats_toggle")
            } header: {
                Text(LocalizedStringKey("dev.renderer_perf_hud"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(RenderStatsHudPolicy.developerSettingsSummary(
                    perfMonitorEnabled: performanceMonitorEnabled
                ))
                .linkpointFont(.footnote)
            }

            Section {
                HStack {
                    Text(LocalizedStringKey("dev.active_world_hud"))
                    Spacer()
                    Text(activeSurfaceLabel)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("developer_settings_active_surface")

                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    let nowMs = Int64(context.date.timeIntervalSince1970 * 1_000.0)
                    let snapshot = renderingSettingsStore.simTelemetrySnapshot
                    let lastUpdateText = snapshot.flatMap {
                        formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
                    }
                    let plan = SharedStateSimStatsPolicy.simStatsFreshnessPlan(
                        snapshot: snapshot,
                        nowMs: nowMs,
                        lastUpdateText: lastUpdateText
                    )
                    let isLive = plan.colourRole == .ok
                    let statusColor = isLive ? theme.extra.ok.color : theme.extra.mutedOnSurface.color
                    let compactSummary = RenderStatsHudPolicy.compactTelemetrySummary(
                        snapshot: snapshot,
                        nowMs: nowMs
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(statusColor)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text(plan.statusLine)
                                .linkpointFont(.footnote, weight: isLive ? .semibold : .regular)
                                .foregroundStyle(statusColor)
                        }
                        Text(compactSummary)
                            .linkpointMonospacedFont(.caption)
                            .foregroundStyle(isLive ? theme.scheme.onSurface.color : theme.extra.mutedOnSurface.color)
                    }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(plan.statusLine). \(compactSummary)")
                    .accessibilityIdentifier("developer_settings_simstats_status")
                }
            } header: {
                Text(LocalizedStringKey("shell.presence.current_status"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Button(role: .destructive) {
                    showRenderStats = RenderStatsHudPolicy.defaultShowRenderStats
                    performanceMonitorEnabled = RenderStatsHudPolicy.defaultPerformanceMonitorEnabled
                } label: {
                    Text(LocalizedStringKey("dev.reset_hud_defaults"))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!showRenderStats && !performanceMonitorEnabled)
                .accessibilityIdentifier("developer_settings_reset_button")
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .navigationTitle(MoreScreen.developerSettings.label)
        .navigationBarTitleDisplayMode(.inline)
    }
}
