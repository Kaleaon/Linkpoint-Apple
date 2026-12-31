// McpControlCenterView.swift — Native SwiftUI MCP Control Center, top-HUD
// emergency kill-switch chip, and interactive tool-approval sheet.
//
// Follows `McpControlCenterPolicy` (`McpControlTeleportUiPolicy.swift`),
// adopts Linkpoint theme/typography tokens, and uses `AccessibleSwitchRow`
// for WCAG-compliant toggles across iOS, macOS, and visionOS.

import SwiftUI
#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

// MARK: - Top-HUD Emergency Kill Switch Chip

struct McpKillSwitchChipView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let killSwitchEngaged: Bool
    var pendingCount: Int = 0
    let onTap: () -> Void

    private var labels: McpHudLabels {
        .localized(in: locale)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: killSwitchEngaged ? "hand.raised.slash.fill" : "hand.raised.fill")
                    .linkpointFont(.caption)
                Text(
                    labels.chipLabel(
                        killSwitchEngaged: killSwitchEngaged,
                        pendingCount: pendingCount
                    )
                )
                .linkpointFont(.caption)
                .fontWeight(.semibold)
            }
            .foregroundStyle(theme.scheme.onError.color)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(
                theme.scheme.error.color,
                in: Capsule()
            )
        }
        .buttonStyle(.linkpointFocusableCapsule)
        .accessibilityLabel(
            labels.chipDescription(
                killSwitchEngaged: killSwitchEngaged
            )
        )
        .accessibilityIdentifier("world_mcp_kill_switch_chip")
    }
}

// MARK: - Interactive Tool Approval Sheet

struct McpApprovalSheetView: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.locale) private var locale

    let approval: McpPendingToolApproval
    let onApproveOnce: () -> Void
    let onApproveSession: () -> Void
    let onDeny: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(L10n.Shell.Mcp.toolApprovalRequired.key, systemImage: "exclamationmark.shield.fill")
                .linkpointFont(.headline)
                .foregroundStyle(theme.scheme.primary.color)
                .linkpointHeading(.h1)

            VStack(alignment: .leading, spacing: 6) {
                Text(
                    L10n.Shell.Mcp.toolLabel.formatted(
                        in: locale,
                        values: ["tool": approval.toolName]
                    )
                )
                .linkpointMonospacedFont(.subheadline)
                Text(
                    L10n.Shell.Mcp.clientLabel.formatted(
                        in: locale,
                        values: ["client": approval.clientName]
                    )
                )
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
                Text(
                    L10n.Shell.Mcp.argumentsLabel.formatted(
                        in: locale,
                        values: ["arguments": approval.argumentsSummary]
                    )
                )
                .linkpointMonospacedFont(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .linkpointCardSurface()

            HStack(spacing: 10) {
                Button(L10n.Shell.Notifications.deny.key, role: .destructive, action: onDeny)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mcp_approval_deny_button")

                Button(L10n.Shell.Mcp.allowOnce.key, action: onApproveOnce)
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mcp_approval_once_button")

                Button(L10n.Shell.Mcp.allowSession.key, action: onApproveSession)
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mcp_approval_session_button")
            }

            Spacer()
        }
        .padding(16)
        .linkpointSheetChrome(
            verbatimTitle: "Approve MCP Action",
            showsDismissButton: false
        )
        .accessibilityIdentifier("mcp_approval_sheet")
    }
}

// MARK: - MCP Control Center View

struct McpControlCenterView: View {
    @Environment(McpBridgeCoordinator.self) private var coordinator
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var embeddedInNavigationStack: Bool = false

    @State private var publicUrlDraft = ""
    @State private var relayUrlDraft = ""
    @State private var noticeMessage: String?
    @State private var showFullToken = false
    @State private var pendingDestructiveAction: PendingDestructiveAction?

    private var publicFieldState: McpControlCenterPolicy.UrlFieldState {
        McpControlCenterPolicy.publicFieldState(
            input: publicUrlDraft, port: coordinator.port,
            labels: .localized(in: locale)
        )
    }

    private var relayFieldState: McpControlCenterPolicy.UrlFieldState {
        McpControlCenterPolicy.relayFieldState(
            input: relayUrlDraft,
            relayStatusText: McpRelayStatusLabels
                .localized(in: locale)
                .text(for: coordinator.relayState.status),
            labels: .localized(in: locale)
        )
    }

    var body: some View {
        formContent
            .linkpointSheetChrome(
                verbatimTitle: McpControlCenterPolicy.title,
                embeddedInNavigationStack: embeddedInNavigationStack,
                onDismiss: { dismiss() }
            )
            .onAppear {
                publicUrlDraft = coordinator.publicEndpointUrl
                relayUrlDraft = coordinator.relayUrl
            }
            .destructiveConfirmation($pendingDestructiveAction)
    }

    private var formContent: some View {
        Form {
            statusAndEnableSection
            scopeSection
            endpointSection
            credentialsSection
            permissionProfilesSection
            killSwitchSection
            if let pending = coordinator.pendingApproval {
                pendingApprovalSection(pending)
            }
            auditLogSection
        }
        .linkpointFormSurface()
        .accessibilityIdentifier("mcp_control_center_view")
    }

    private var statusAndEnableSection: some View {
        Section {
            AccessibleSwitchRow(
                title: McpControlCenterPolicy.enableTitle,
                isOn: Binding(
                    get: { coordinator.isRunningOrStarting },
                    set: { coordinator.setServerEnabled($0) }
                ),
                accessibilityIdentifier: McpControlCenterPolicy.enableTag
            )

            Text(coordinator.statusSummary(
                labels: .localized(in: locale),
                relayLabels: .localized(in: locale)
            ))
            .linkpointFont(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("mcp_status_summary")

            Text(
                L10n.Shell.Mcp.serverIdProtocol.formatted(
                    in: locale,
                    values: [
                        "server": coordinator.serverName,
                        "protocol": McpCatalogPins.protocolVersion,
                    ]
                )
            )
            .linkpointMonospacedFont(.caption)
            .foregroundStyle(.secondary)

            if let notice = noticeMessage ?? coordinator.killSwitchNotice {
                Text(notice)
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.scheme.primary.color)
                    .accessibilityIdentifier("mcp_notice_banner")
            }
        } header: {
            Text(L10n.Shell.Mcp.bridgeStatusHeader.key)
        } footer: {
            Text(L10n.Shell.Mcp.bridgeStatusFooter.key)
                .linkpointFont(.caption)
        }
    }

    private var scopeSection: some View {
        Section(McpControlCenterPolicy.scopeHeading) {
            VStack(spacing: CGFloat(McpControlCenterPolicy.scopeChipSpacing)) {
                ForEach(McpControlCenterPolicy.scopeOrder, id: \.self) { scope in
                    let isSelected = coordinator.accessScope == scope
                    Button {
                        coordinator.setAccessScope(scope)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: McpControlCenterPolicy.scopeIconName(scope))
                                .frame(
                                    width: CGFloat(McpControlCenterPolicy.scopeIconSize),
                                    height: CGFloat(McpControlCenterPolicy.scopeIconSize)
                                )
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scope.label)
                                    .linkpointFont(.subheadline)
                                    .fontWeight(isSelected ? .semibold : .regular)
                                Text(scope.summary)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(theme.scheme.primary.color)
                            }
                        }
                        .padding(.vertical, 6)
                        .frame(minHeight: CGFloat(McpControlCenterPolicy.scopeChipMinHeight))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.linkpointFocusable)
                    .accessibilityIdentifier(McpControlCenterPolicy.scopeTag(scope))
                }
            }

            if McpControlCenterPolicy.showsInternetSecurityBanner(coordinator.accessScope) {
                Text(McpControlCenterPolicy.internetBannerText)
                    .linkpointFont(.caption)
                    .padding(CGFloat(McpControlCenterPolicy.internetBannerPadding))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        theme.scheme.primaryContainer.color.opacity(McpControlCenterPolicy.internetBannerAlpha),
                        in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                    )
                    .accessibilityIdentifier("mcp_internet_security_banner")
            }
        }
    }

    private var endpointSection: some View {
        Section(McpControlCenterPolicy.endpointHeading(coordinator.accessScope)) {
            Text(coordinator.primaryDisplayUrl)
                .linkpointMonospacedFont(.footnote)
                .textSelection(.enabled)
                .accessibilityIdentifier("mcp_primary_endpoint_url")

            Text(McpControlCenterPolicy.localLoopbackLine(coordinator.localLoopbackUrl))
                .linkpointMonospacedFont(.caption)
                .foregroundStyle(.secondary)

            if coordinator.accessScope == .remotePublic {
                VStack(alignment: .leading, spacing: 6) {
                    Text(McpControlCenterPolicy.publicFieldLabel)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    TextField(
                        McpControlCenterPolicy.publicFieldPlaceholder,
                        text: $publicUrlDraft
                    )
                    .linkpointMonospacedFont(.footnote)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    #endif
                        .accessibilityLabel(McpControlCenterPolicy.publicFieldLabel)
                        .accessibilityIdentifier(McpControlCenterPolicy.publicFieldTag)

                    Text(publicFieldState.supportingText)
                        .linkpointFont(.caption)
                        .foregroundStyle(publicFieldState.isError ? theme.scheme.error.color : .secondary)

                    Button(McpControlCenterPolicy.publicApplyTitle) {
                        coordinator.setPublicEndpointUrl(publicUrlDraft)
                        noticeMessage = McpControlCenterPolicy.publicAppliedNotice
                    }
                    .buttonStyle(.bordered)
                    .disabled(publicFieldState.isError)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(McpControlCenterPolicy.publicApplyTag)
                }
            }

            if coordinator.accessScope == .internetRelay {
                VStack(alignment: .leading, spacing: 6) {
                    Text(McpControlCenterPolicy.relayFieldLabel)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                    TextField(
                        McpControlCenterPolicy.relayFieldPlaceholder,
                        text: $relayUrlDraft
                    )
                    .linkpointMonospacedFont(.footnote)
                    .autocorrectionDisabled()
                    #if os(iOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.URL)
                    #endif
                        .accessibilityLabel(McpControlCenterPolicy.relayFieldLabel)
                        .accessibilityIdentifier(McpControlCenterPolicy.relayFieldTag)

                    Text(relayFieldState.supportingText)
                        .linkpointFont(.caption)
                        .foregroundStyle(relayFieldState.isError ? theme.scheme.error.color : .secondary)

                    Button(McpControlCenterPolicy.relayApplyTitle) {
                        coordinator.setRelayUrl(relayUrlDraft)
                        noticeMessage = McpControlCenterPolicy.relayAppliedNotice
                    }
                    .buttonStyle(.bordered)
                    .disabled(relayFieldState.isError)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(McpControlCenterPolicy.relayApplyTag)
                }
            }
        }
    }

    private var credentialsSection: some View {
        Section(L10n.Shell.Mcp.bearerTokenAndConfigHeader.key) {
            VStack(alignment: .leading, spacing: 8) {
                Text(showFullToken ? coordinator.bearerToken : coordinator.maskedBearerToken)
                    .linkpointMonospacedFont(.footnote)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("mcp_bearer_token_value")

                HStack(spacing: 10) {
                    Button(showFullToken ? "Hide" : "Reveal") {
                        showFullToken.toggle()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)

                    Button(L10n.Shell.Mcp.copyToken.key) {
                        copyToClipboard(coordinator.bearerToken)
                        noticeMessage = copiedNotice(labelKey: L10n.Shell.Mcp.clipboardLabelBearerToken)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mcp_copy_token_button")

                    Button(L10n.Shell.Mcp.rotateToken.key, role: .destructive) {
                        pendingDestructiveAction = PendingDestructiveAction.fromPolicy(.rotateMcpToken) {
                            _ = coordinator.rotateBearerToken()
                            noticeMessage = L10n.Shell.Mcp.bearerTokenRotatedNotice.localized(in: locale)
                        }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("mcp_rotate_token_button")
                }

                Button(L10n.Shell.Mcp.copyConnectionBlock.key) {
                    copyToClipboard(coordinator.connectionBlock)
                    noticeMessage = copiedNotice(labelKey: L10n.Shell.Mcp.clipboardLabelConnectionBlock)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mcp_copy_connection_block_button")

                Button(L10n.Shell.Mcp.copyClientConfigJson.key) {
                    copyToClipboard(coordinator.clientConfigSnippet)
                    noticeMessage = copiedNotice(labelKey: L10n.Shell.Mcp.clipboardLabelClientJson)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mcp_copy_config_button")
            }
        }
    }

    private var permissionProfilesSection: some View {
        Section {
            ForEach(McpControlCenterPolicy.profileOrder, id: \.self) { profile in
                let selected = coordinator.permissionProfile == profile
                Button {
                    coordinator.applyPermissionProfile(profile)
                    noticeMessage = McpControlCenterPolicy
                        .profileAppliedNotice(
                            profile,
                            labels: .localized(in: locale)
                        )
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(profile.label)
                                .linkpointFont(.subheadline)
                                .fontWeight(selected ? .semibold : .regular)
                            Text(profile.profileDescription)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(theme.scheme.primary.color)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.linkpointFocusable)
                .accessibilityIdentifier(McpControlCenterPolicy.profileTag(profile))
            }
        } header: {
            Text(McpControlCenterPolicy.profilesHeading)
        } footer: {
            Text(McpControlCenterPolicy.profilesSummary)
                .linkpointFont(.caption)
        }
    }

    private var killSwitchSection: some View {
        Section(L10n.Shell.Mcp.emergencyKillSwitchHeader.key) {
            if coordinator.killSwitchEngaged {
                Button(L10n.Shell.Mcp.resumeAgentActions.key) {
                    coordinator.resumeFromKillSwitch()
                    noticeMessage = "Agent tool execution resumed"
                }
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mcp_resume_kill_switch_button")
            } else {
                Button(L10n.Shell.Mcp.engageEmergencyKillSwitch.key, role: .destructive) {
                    coordinator.engageKillSwitch()
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityIdentifier("mcp_engage_kill_switch_button")
            }
        }
    }

    private func pendingApprovalSection(_ pending: McpPendingToolApproval) -> some View {
        Section(L10n.Shell.Mcp.pendingApprovalHeader.key) {
            VStack(alignment: .leading, spacing: 8) {
                Text(pending.toolName)
                    .linkpointMonospacedFont(.headline)
                Text("\(pending.clientName): \(pending.argumentsSummary)")
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button(L10n.Shell.Notifications.deny.key, role: .destructive) {
                        coordinator.denyPendingTool()
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)

                    Button(L10n.Shell.Mcp.allowOnce.key) {
                        coordinator.approvePendingTool(forSession: false)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)

                    Button(L10n.Shell.Mcp.allowSession.key) {
                        coordinator.approvePendingTool(forSession: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private var auditLogSection: some View {
        Section(L10n.Shell.Mcp.auditLogHeader.key) {
            if coordinator.auditLog.isEmpty {
                Text(McpControlCenterPolicy.emptyAuditText)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("mcp_audit_empty_state")
            } else {
                ForEach(coordinator.auditLog.prefix(20)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(entry.action)
                                .linkpointMonospacedFont(.caption)
                                .fontWeight(.semibold)
                            Spacer()
                            Text(entry.decision)
                                .linkpointFont(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text("\(entry.clientName) · \(entry.summary)")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    /// Mirror cycle 785 (Android bb13eebb): localized clipboard
    /// label substituted into the localized copied-notice template
    /// (`{label}`), resolved in the SwiftUI environment locale so
    /// live language switching applies on touch devices.
    private func copiedNotice(labelKey: L10nKey) -> String {
        L10n.Shell.Mcp.copiedNotice.formatted(
            in: locale,
            ["label": labelKey.localized(in: locale)]
        )
    }

    private func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
            UIPasteboard.general.string = text
        #elseif canImport(AppKit)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
