// DeveloperSettingsView.swift — Dedicated Developer Settings view
// (`MoreScreen.developerSettings`) binding directly to `RenderStatsHudPolicy`
// toggles (`show_render_stats` and `performance_monitor_enabled`).

import SwiftUI

struct DeveloperSettingsView: View {
    @Environment(\.locale) private var locale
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
