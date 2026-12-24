// Linkpoint for iOS — unified Help & About surface.
//
// Displays app version, active 3D render engine status, copyable and
// shareable sanitized system info, GitHub support links, and direct
// navigation to Session Diagnostics and Bug Reports across both login
// and connected sessions.

import SwiftUI

struct HelpAndAboutView: View {
    let regionName: String
    var embeddedInNavigationStack: Bool = false

    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale

    @State private var showingDiagnosticsSheet = false
    @State private var showingBugReportsSheet = false
    @State private var showingReportAbuseSheet = false
    @State private var showingShareSheet = false
    @State private var copyConfirmation: String?
    @State private var replayControlsConfirmation: String?

    init(regionName: String = "", embeddedInNavigationStack: Bool = false) {
        self.regionName = regionName
        self.embeddedInNavigationStack = embeddedInNavigationStack
    }

    private static let githubRepoURL = URL(string: "https://github.com/Kaleaon/Linkpoint-Apple")
    private static let githubIssuesURL = URL(string: "https://github.com/Kaleaon/Linkpoint-Apple/issues")

    private var hidesLocationForRlva: Bool {
        RlvaUiGateDecision.decide(
            store: commerceInventoryStore.rlvaRestrictions
        ).hideLocation
    }

    /// Region as help/telemetry may show/export it: hidden
    /// under `@showloc=n` (session 1487), matching the
    /// diagnostics summary this view links to.
    private var gatedRegionName: String {
        RlvaUiGateDecision.telemetryRegionName(
            regionName,
            hideLocation: hidesLocationForRlva
        )
    }

    private var resolvedRegionLabel: String {
        gatedRegionName.isEmpty
            ? L10n.Shell.Help.notConnected.localized(in: locale)
            : gatedRegionName
    }

    private var sanitizedSystemInfoText: String {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1_000.0)
        let snapshot = renderingSettingsStore.simTelemetrySnapshot
        let lastUpdateText = snapshot.flatMap {
            formattedSimStatsLastUpdateText(updatedAtMs: $0.updatedAtMs, locale: locale)
        }
        return aboutSystemInfoExportText(
            version: installedAppVersion(),
            deviceDescription: GitHubBugReportBuilder.currentDeviceDescription(),
            rendererStatus: renderingSettingsStore.renderBackendStatus.statusLine,
            drawDistanceMeters: renderingSettingsStore.drawDistance,
            gridKey: lifecycleStore.lastGridKey,
            regionName: gatedRegionName,
            avatarPosition: hidesLocationForRlva ? nil : teleportStore.minimapSnapshot?.selfPosition,
            simTelemetry: snapshot,
            simTelemetryNowMs: nowMs,
            simTelemetryLastUpdateText: lastUpdateText,
            cacheBytesUsed: renderingSettingsStore.cacheOverview?.totalBytesUsed,
            cacheLimitMb: renderingSettingsStore.cachePreferences.totalLimitMb,
            pendingReports: lifecycleStore.diagnosticsPendingCount,
            pendingCrashes: lifecycleStore.diagnosticsCrashCount,
            platformLabel: SharedStateSimStatsPolicy.platformAppLabel()
        )
    }

    var body: some View {
        List {
            Section {
                infoRow(
                    label: L10n.Shell.Help.versionLabel.key,
                    value: installedAppVersion()
                )
                infoRow(
                    label: L10n.Shell.Help.rendererLabel.key,
                    value: renderingSettingsStore.renderBackendStatus.statusLine
                )
                infoRow(
                    label: L10n.Shell.Help.gridLabel.key,
                    value: lifecycleStore.lastGridKey
                )
                infoRow(
                    label: L10n.Shell.Help.regionLabel.key,
                    value: resolvedRegionLabel
                )
                Button {
                    PlatformBridge.copyToClipboard(sanitizedSystemInfoText)
                    copyConfirmation = L10n.Shell.Help.systemInfoCopied.localized(in: locale)
                } label: {
                    Label(L10n.Shell.Help.copySystemInfo.key, systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(L10n.Shell.Help.copySystemInfo.key)
                .accessibilityIdentifier("help_copy_system_info_button")

                Button {
                    showingShareSheet = true
                } label: {
                    Label(L10n.Shell.Help.shareSystemInfo.key, systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Help.shareSystemInfo.key)
                .accessibilityIdentifier("help_share_system_info_button")

                if let copyConfirmation {
                    Text(copyConfirmation)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("help_copy_confirmation")
                }
            } header: {
                Text(L10n.Shell.Help.aboutSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                controlsGuideRow(
                    icon: "rotate.3d",
                    title: L10n.Shell.Onboarding.controlsOrbitTitle.key,
                    detail: L10n.Shell.Onboarding.controlsOrbitDetail.key,
                    identifier: "help_controls_guide_orbit"
                )
                controlsGuideRow(
                    icon: "arrow.up.left.and.arrow.down.right",
                    title: L10n.Shell.Onboarding.controlsZoomTitle.key,
                    detail: L10n.Shell.Onboarding.controlsZoomDetail.key,
                    identifier: "help_controls_guide_zoom"
                )
                controlsGuideRow(
                    icon: "hand.tap",
                    title: L10n.Shell.Onboarding.controlsInteractTitle.key,
                    detail: L10n.Shell.Onboarding.controlsInteractDetail.key,
                    identifier: "help_controls_guide_interact"
                )
                controlsGuideRow(
                    icon: "gamecontroller",
                    title: L10n.Shell.Onboarding.controlsMoveTitle.key,
                    detail: L10n.Shell.Onboarding.controlsMoveDetail.key,
                    identifier: "help_controls_guide_move"
                )

                Button {
                    lifecycleStore.replayWorldControlsOverlay()
                    replayControlsConfirmation = L10n.Shell.Help.replayWorldControlsConfirmation.localized(in: locale)
                } label: {
                    Label(L10n.Shell.Help.replayWorldControls.key, systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(L10n.Shell.Help.replayWorldControls.key)
                .accessibilityIdentifier("help_replay_world_controls_button")

                if let replayControlsConfirmation {
                    Text(replayControlsConfirmation)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("help_replay_world_controls_confirmation")
                }
            } header: {
                Text(L10n.Shell.Help.controlsGuideSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Button {
                    showingDiagnosticsSheet = true
                } label: {
                    HStack {
                        Label(L10n.Shell.Help.openDiagnostics.key, systemImage: "waveform.path.ecg")
                        Spacer()
                        DirectionalIcon(.chevronForward)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.Help.openDiagnostics.key)
                .accessibilityIdentifier("help_open_diagnostics_button")

                Button {
                    showingBugReportsSheet = true
                } label: {
                    HStack {
                        Label(L10n.Shell.Help.openBugReports.key, systemImage: "ladybug.fill")
                        Spacer()
                        if lifecycleStore.diagnosticsPendingCount > 0 {
                            Text(verbatim: "\(lifecycleStore.diagnosticsPendingCount)")
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        DirectionalIcon(.chevronForward)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.Help.openBugReports.key)
                .accessibilityIdentifier("help_open_bug_reports_button")

                Button {
                    showingReportAbuseSheet = true
                } label: {
                    HStack {
                        Label(L10n.Shell.AbuseReport.reportAbuse.key, systemImage: "exclamationmark.shield")
                        Spacer()
                        DirectionalIcon(.chevronForward)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Shell.AbuseReport.reportAbuse.key)
                .accessibilityIdentifier("help_report_abuse_button")
            } header: {
                Text(L10n.Shell.Help.diagnosticsAndReportsSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if let issuesURL = Self.githubIssuesURL {
                    Button {
                        openURL(issuesURL)
                    } label: {
                        HStack {
                            Label(L10n.Shell.Help.reportIssueOnGithub.key, systemImage: "exclamationmark.bubble")
                            Spacer()
                            DirectionalIcon(.externalLink)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Help.reportIssueOnGithub.key)
                    .accessibilityIdentifier("help_github_issues_button")
                }

                if let repoURL = Self.githubRepoURL {
                    Button {
                        openURL(repoURL)
                    } label: {
                        HStack {
                            Label(L10n.Shell.Help.openGithubRepository.key, systemImage: "chevron.left.forwardslash.chevron.right")
                            Spacer()
                            DirectionalIcon(.externalLink)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Shell.Help.openGithubRepository.key)
                    .accessibilityIdentifier("help_github_repo_button")
                }
            } header: {
                Text(L10n.Shell.Help.supportLinksSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Text(TpvDisclosure.text)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            } header: {
                Text(L10n.Shell.Help.disclosureSection.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            lifecycleStore.refreshDiagnosticsState()
            if renderingSettingsStore.cacheOverview == nil {
                renderingSettingsStore.refreshCacheOverview()
            }
        }
        .sheet(isPresented: $showingDiagnosticsSheet) {
            DiagnosticsSummaryView(regionName: regionName)
                .linkpointScreenSurface()
        }
        .sheet(isPresented: $showingBugReportsSheet) {
            BugReportsView(
                arcSummaryProvider: {
                    renderingSettingsStore
                        .diagnosticsArcSummary()
                }
            )
            .linkpointScreenSurface()
        }
        .sheet(isPresented: $showingReportAbuseSheet) {
            let snapshot = teleportStore.minimapSnapshot
            let resolvedRegion = regionName.isEmpty ? (snapshot?.regionName ?? "") : regionName
            let coordinates = snapshot?.selfPosition.map {
                AbuseReportCoordinates(x: $0.x, y: $0.y, z: $0.z)
            }
            AbuseReportSheetView(
                prefill: AbuseReportPrefill(
                    source: .help,
                    regionName: resolvedRegion,
                    coordinates: coordinates
                )
            )
        }
        .sheet(isPresented: $showingShareSheet) {
            CrashReportShareSheet(text: sanitizedSystemInfoText)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Help.title,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
        .accessibilityIdentifier("help_and_about_view")
    }

    private func infoRow(label: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .linkpointFont(.body)
        }
        .padding(.vertical, 2)
    }

    private func controlsGuideRow(
        icon: String,
        title: LocalizedStringKey,
        detail: LocalizedStringKey,
        identifier: String
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .linkpointFont(.body, weight: .semibold)
                .foregroundStyle(.tint)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .linkpointFont(.body, weight: .semibold)
                Text(detail)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
