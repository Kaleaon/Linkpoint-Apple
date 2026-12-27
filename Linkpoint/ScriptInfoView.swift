// ScriptInfoView.swift — Parcel and worn-attachment script memory and URL
// resource inspector backed by `LandResources` and `AttachmentResources`.

import SwiftUI

/// Script Info surface reachable from the Diagnostics hub, showing parcel and
/// worn-attachment script memory and URL budgets with on-demand refresh.
struct ScriptInfoView: View {
    var embeddedInNavigationStack: Bool = false

    @Environment(ScriptDebugStore.self) private var scriptDebugStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        Group {
            if embeddedInNavigationStack {
                infoBody
                    .linkpointSheetChrome(
                        title: L10n.Shell.ScriptDebug.infoTitle,
                        embeddedInNavigationStack: true,
                        showsDismissButton: false
                    )
            } else {
                infoBody
                    .linkpointSheetChrome(
                        title: L10n.Shell.ScriptDebug.infoTitle,
                        embeddedInNavigationStack: false,
                        showsDismissButton: false
                    )
                    .presentationDetents([.medium, .large])
            }
        }
        .task {
            if scriptDebugStore.scriptInfo == nil {
                await scriptDebugStore.refreshScriptInfo()
            }
        }
    }

    private var infoBody: some View {
        List {
            if !scriptDebugStore.capabilities.scriptResourceInfo {
                Section {
                    // Session 2082: ThemedInline
                    // adoption, script-info capability-
                    // unavailable warning (first of four
                    // ScriptInfoView sites, one per
                    // slice). Warning keeps its assertive
                    // announcement via the adoption
                    // plan override, no bottom action;
                    // incumbent default font .footnote
                    // made explicit (host default is
                    // .subheadline); identifier kept.
                    let capabilityPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .warning,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            L10n.Shell.ScriptDebug.infoUnavailableBanner.localized(in: locale),
                        tone: capabilityPlan.tone,
                        announcementOverride:
                            capabilityPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("script_info_capability_unavailable_banner")
                }
            }

            if let errorMessage = scriptDebugStore.scriptInfoError, !errorMessage.isEmpty {
                Section {
                    // Session 2083: ThemedInline
                    // adoption, script-info error
                    // banner (second of four
                    // ScriptInfoView sites, one per
                    // slice). Error keeps its assertive
                    // announcement via the adoption
                    // plan, no bottom action;
                    // incumbent default font .footnote
                    // made explicit (host default is
                    // .subheadline); identifier kept.
                    let errorPlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .error,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: errorMessage,
                        tone: errorPlan.tone,
                        announcementOverride:
                            errorPlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("script_info_error_banner")
                }
            }

            Section {
                if scriptDebugStore.isLoadingScriptInfo {
                    AccessibleLoadingRow(
                        L10n.Shell.ScriptDebug.loadingInfo.localized(in: locale)
                    )
                    .accessibilityIdentifier("script_info_loading_row")
                } else {
                    Button {
                        Task {
                            await scriptDebugStore.refreshScriptInfo()
                        }
                    } label: {
                        Label(L10n.Shell.ScriptDebug.refreshAction.key, systemImage: "arrow.clockwise")
                            .linkpointFont(.body)
                            .frame(maxWidth: .infinity, minHeight: AccessibleControlsDefaults.minControlRowHeight, alignment: .leading)
                    }
                    .accessibilityIdentifier("script_info_refresh_button")
                }
            }

            parcelSection
            attachmentsSection
        }
        .linkpointFormSurface()
    }

    private var gatedParcelName: String? {
        guard let rawName = scriptDebugStore.scriptInfo?.parcelName, !rawName.isEmpty else {
            return nil
        }
        return RlvaUiGateDecision.displayLocationName(
            rawName,
            store: commerceInventoryStore.rlvaRestrictions,
            fallback: L10n.Shell.ScriptDebug.parcelSection.localized(in: locale)
        )
    }

    private var parcelSection: some View {
        Section(gatedParcelName ?? L10n.Shell.ScriptDebug.parcelSection.localized(in: locale)) {
            if let parcel = scriptDebugStore.scriptInfo?.parcel, parcel.available {
                budgetRows(for: parcel, prefix: "parcel")
                objectRows(parcel.objects)
            } else {
                // Mirror cycle 1157: ThemedInline
                // adoption, script-info parcel-
                // unavailable warning (third of four
                // ScriptInfoView sites, one per
                // slice). Warning keeps its assertive
                // announcement via the adoption
                // plan override, no bottom action;
                // incumbent default font .footnote
                // made explicit (host default is
                // .subheadline); identifier kept.
                let parcelPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message:
                        L10n.Shell.ScriptDebug.landResourcesUnavailable.localized(in: locale),
                    tone: parcelPlan.tone,
                    announcementOverride:
                        parcelPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("script_info_parcel_unavailable_banner")
            }
        }
    }

    private var attachmentsSection: some View {
        Section(L10n.Shell.ScriptDebug.attachmentsSection.key) {
            if let attachments = scriptDebugStore.scriptInfo?.attachments, attachments.available {
                budgetRows(for: attachments, prefix: "attachments")
                objectRows(attachments.objects)
            } else {
                // Session 2084: ThemedInline
                // adoption, script-info attachments-
                // unavailable warning (last of four
                // ScriptInfoView sites, one per
                // slice). Warning keeps its assertive
                // announcement via the adoption
                // plan override, no bottom action;
                // incumbent default font .footnote
                // made explicit (host default is
                // .subheadline); identifier kept.
                let attachmentsPlan =
                    ThemedInlineStatusBannerPolicy
                    .adoptionPlan(
                        for: .warning,
                        hasBottomAction: false)
                ThemedInlineStatusBanner(
                    message:
                        L10n.Shell.ScriptDebug.attachmentResourcesUnavailable.localized(in: locale),
                    tone: attachmentsPlan.tone,
                    announcementOverride:
                        attachmentsPlan
                        .announcementOverride,
                    font: .footnote
                )
                .accessibilityIdentifier("script_info_attachments_unavailable_banner")
            }
        }
    }

    @ViewBuilder
    private func budgetRows(for budget: ScriptResourceBudget, prefix: String) -> some View {
        HStack {
            Text(L10n.Shell.ScriptDebug.memoryLabel.key)
                .linkpointFont(.body)
            Spacer()
            Text(
                "\(ScriptResourceBudget.formatMemoryBytes(budget.usedMemoryBytes)) / \(ScriptResourceBudget.formatMemoryBytes(budget.totalMemoryBytes))"
            )
            .linkpointMonospacedFont(.subheadline)
            .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("script_info_\(prefix)_memory_row")

        HStack {
            Text(L10n.Shell.ScriptDebug.urlsLabel.key)
                .linkpointFont(.body)
            Spacer()
            Text("\(budget.usedUrls) / \(budget.totalUrls)")
                .linkpointMonospacedFont(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("script_info_\(prefix)_urls_row")
    }

    @ViewBuilder
    private func objectRows(_ objects: [ScriptResourceObjectItem]) -> some View {
        if objects.isEmpty {
            Text(L10n.Shell.ScriptDebug.noScriptedObjects.key)
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
        } else {
            ForEach(objects) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .linkpointFont(.subheadline)
                        if let location = item.location, !location.isEmpty {
                            Text(location)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ScriptResourceBudget.formatMemoryBytes(item.memoryBytes))
                            .linkpointMonospacedFont(.caption)
                            .foregroundStyle(.primary)
                        if item.urlCount > 0 {
                            Text(
                                L10n.format(
                                    L10n.Shell.ScriptDebug.urlCountBadge,
                                    locale: locale,
                                    values: ["count": "\(item.urlCount)"]
                                )
                            )
                            .linkpointMonospacedFont(.caption2)
                            .foregroundStyle(theme.scheme.primary.color)
                        }
                    }
                }
            }
        }
    }
}
