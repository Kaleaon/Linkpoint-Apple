// AvatarHealthSheetView.swift — Unified Avatar Health modal sheet
// (Firestorm parity: Stop Animations, Stop Animations & Revoke Permissions,
// Reset Skeleton & Undeform, Force Appearance Rebake, Refresh Attachments,
// plus optional automatic local skeleton reset after standing up).
//
// Excluded from SwiftPM `LinkpointCore` in `Package.swift` because it uses
// UIKit-gated accessibility modifiers (`.linkpointPoliteStatus`). Registered
// in `Linkpoint/Linkpoint.xcodeproj/project.pbxproj`.

import SwiftUI

/// Modal sheet mounted through `DockedWorldTool.avatarHealth` (`hostKind == .modalSheet`),
/// `WorldToolsMenu`, `OutfitsView`, and `SessionToolSheet.avatarHealth`.
struct AvatarHealthSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var onOpenAnimationExplorer: (() -> Void)?

    @State private var statusMessage: String?
    @State private var isRebaking = false
    @State private var isRefreshingAttachments = false
    @State private var lastSyncedAttachmentCount: Int?
    @State private var showAllComplexityAttachments = false

    private let minTouchTarget: CGFloat = 44

    private var isConnected: Bool {
        commerceInventoryStore.isConnected
    }

    private var wearablesController: WearablesController {
        commerceInventoryStore.wearablesController
    }

    private var canRebake: Bool {
        isConnected
            && !isRebaking
            && SsaShapeSaveBakePolicy.rebakeEnabled(state: commerceInventoryStore.appearanceSyncState)
    }

    private var wornAttachmentCount: Int {
        lastSyncedAttachmentCount
            ?? wearablesController.wornAttachments(in: commerceInventoryStore.inventorySnapshot).count
    }

    var body: some View {
        List {
            if !isConnected {
                Section {
                    Label(
                        L10n.Shell.AvatarHealth.offlineBanner.key,
                        systemImage: "wifi.slash"
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("avatar_health_offline_notice")
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("avatar_health_status_message")
                } header: {
                    Text(L10n.Shell.Common.status.key)
                        .linkpointFont(.caption)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            avatarComplexitySection

            Section {
                actionButton(
                    title: "Stop All Animations",
                    subtitle: "Stops active animations playing on your avatar.",
                    systemImage: "stop.circle.fill",
                    identifier: "avatar_health_stop_animations_button",
                    isDisabled: !isConnected
                ) {
                    runStopAllAnimations()
                }

                actionButton(
                    title: "Stop Animations & Revoke Permissions",
                    subtitle: "Stops animations and sends RevokePermissions and ForceScriptControlRelease.",
                    systemImage: "hand.raised.slash.fill",
                    identifier: "avatar_health_revoke_permissions_button",
                    isDisabled: false
                ) {
                    runRevokePermissions()
                }

                if let onOpenAnimationExplorer {
                    Button {
                        dismiss()
                        onOpenAnimationExplorer()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "figure.walk.motion")
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Shell.AnimationExplorer.title.key)
                                    .linkpointFont(.body)
                                Text(L10n.Shell.AnimationExplorer.openFromHealthSubtitle.key)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.Shell.AnimationExplorer.title.key)
                    .accessibilityIdentifier("avatar_health_animation_explorer_button")
                }

                actionButton(
                    title: clientAoAdapter.runtime.poseStandActive
                        ? "Stop Pose Stand"
                        : "Start Pose Stand",
                    subtitle: poseStandSubtitle,
                    systemImage: "figure.arms.open",
                    identifier: "avatar_health_pose_stand_button",
                    isDisabled: !isConnected
                ) {
                    togglePoseStand()
                }
            } header: {
                Text(L10n.Shell.AvatarHealth.animationsAndScriptsHeader.key)
                    .linkpointFont(.caption)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Button {
                    runResetSkeletonAndUndeform()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "figure.stand")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Outfits.resetSkeleton.key)
                                .linkpointFont(.body)
                            Text(L10n.Shell.AvatarHealth.skeletonResetSummary.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: minTouchTarget)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(L10n.Outfits.resetSkeleton.key)
                .accessibilityIdentifier("avatar_health_reset_skeleton_button")
            } header: {
                Text(L10n.Shell.AvatarHealth.skeletonAndUndeformHeader.key)
                    .linkpointFont(.caption)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Button {
                    Task { await runForceAppearanceRebake() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.AvatarHealth.forceAppearanceRebake.key)
                                .linkpointFont(.body)
                            Text(rebakeSubtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if isRebaking {
                            ProgressView()
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: minTouchTarget)
                    .contentShape(Rectangle())
                }
                .disabled(!canRebake)
                .accessibilityIdentifier("avatar_health_rebake_button")

                Button {
                    Task { await runRefreshAttachments() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.Shell.AvatarHealth.refreshAttachments.key)
                                .linkpointFont(.body)
                            Text(
                                L10n.Shell.AvatarHealth.refreshAttachmentsSubtitle.formatted(
                                    in: locale,
                                    values: ["count": "\(wornAttachmentCount)"]
                                )
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if isRefreshingAttachments {
                            ProgressView()
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: minTouchTarget)
                    .contentShape(Rectangle())
                }
                .disabled(!isConnected || isRefreshingAttachments)
                .accessibilityIdentifier("avatar_health_refresh_attachments_button")

                let refreshLabels = TextureRefreshLabels.localized(in: locale)
                Button {
                    runRefreshAvatarTextures()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.clockwise")
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(refreshLabels.avatarTitle)
                                .linkpointFont(.body)
                            Text(refreshLabels.avatarSubtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                    }
                    .frame(minHeight: minTouchTarget)
                    .contentShape(Rectangle())
                }
                .disabled(!isConnected)
                .accessibilityLabel(refreshLabels.avatarTitle)
                .accessibilityIdentifier("avatar_health_refresh_textures_button")
            } header: {
                Text(L10n.Shell.AvatarHealth.appearanceAndAttachmentsHeader.key)
                    .linkpointFont(.caption)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.AvatarHealth.resetSkeletonAfterStandUp.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.autoResetSkeletonAfterStandUp },
                        set: { renderingSettingsStore.setAutoResetSkeletonAfterStandUp($0) }
                    ),
                    summary: "Automatically clears local deformations when standing from scripted furniture.",
                    accessibilityIdentifier: "avatar_health_auto_reset_stand_toggle"
                )
            } header: {
                Text(L10n.Shell.AvatarHealth.preferencesHeader.key)
                    .linkpointFont(.caption)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointPoliteStatus(statusMessage)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) {
                    dismiss()
                }
                .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                .accessibilityIdentifier("avatar_health_done_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: "Avatar Health",
            showsDismissButton: false
        )
        .accessibilityIdentifier("avatar_health_sheet")
        .onAppear {
            clientAoAdapter.claimPoseStandSheet(
                .legacyClientAoPreset
            )
        }
        .onDisappear {
            clientAoAdapter.releasePoseStandSheet(
                .legacyClientAoPreset
            )
        }
    }

    private var selfComplexityReport: AvatarComplexityReport? {
        renderingSettingsStore.resolvedSelfAvatarComplexity
    }

    private var maxAvatarComplexity: Int {
        renderingSettingsStore.effectiveMaxAvatarComplexity
    }

    @ViewBuilder
    private var avatarComplexitySection: some View {
        Section {
            if let report = selfComplexityReport {
                AvatarComplexityMetricsContent(
                    report: report,
                    maxAvatarComplexity: maxAvatarComplexity,
                    containerSurface: theme.scheme.surfaceContainerLow
                )
                .padding(.vertical, 4)
                .accessibilityIdentifier("avatar_health_complexity_summary")

                if report.attachments.isEmpty {
                    Text(L10n.Shell.AvatarHealth.complexityEmpty.localized(in: locale))
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("avatar_health_complexity_empty")
                } else {
                    let visibleEntries = (showAllComplexityAttachments || report.attachments.count <= 5)
                        ? report.attachments
                        : Array(report.attachments.prefix(5))
                    ForEach(visibleEntries) { entry in
                        complexityAttachmentRow(entry: entry)
                    }
                    if report.attachments.count > 5 {
                        Button {
                            showAllComplexityAttachments.toggle()
                        } label: {
                            Text(
                                showAllComplexityAttachments
                                    ? L10n.Shell.AvatarHealth.complexityShowLess.localized(in: locale)
                                    : L10n.Shell.AvatarHealth.complexityShowAll.formatted(
                                        in: locale,
                                        values: ["count": "\(report.attachments.count)"]
                                    )
                            )
                            .linkpointFont(.subheadline, weight: .medium)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("avatar_health_complexity_toggle_all")
                    }
                }
            } else {
                Text(L10n.Shell.AvatarHealth.complexityUnavailable.localized(in: locale))
                    .linkpointFont(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("avatar_health_complexity_unavailable")
            }
        } header: {
            Text(L10n.Shell.AvatarHealth.complexityTitle.key)
                .linkpointFont(.caption)
                .accessibilityAddTraits(.isHeader)
        }
        .accessibilityIdentifier("avatar_health_complexity_section")
    }

    @ViewBuilder
    private func complexityAttachmentRow(entry: AttachmentComplexity) -> some View {
        let resolvedName = resolveComplexityAttachmentName(entry: entry)
        let pointLabel = entry.attachmentPoint > 0
            ? (OutfitActionPolicy.attachmentPoints.first { $0.id == entry.attachmentPoint }?.label ?? "")
            : ""
        let formattedScore = AvatarComplexityNumberFormatter.format(entry.score, locale: locale)
        let formattedTris = AvatarComplexityNumberFormatter.format(entry.triangleEstimate, locale: locale)
        let metricsLine: String = pointLabel.isEmpty
            ? L10n.Shell.AvatarHealth.complexityEntryMetrics.formatted(
                in: locale,
                values: ["score": formattedScore, "tris": formattedTris]
            )
            : L10n.Shell.AvatarHealth.complexityEntryPointMetrics.formatted(
                in: locale,
                values: ["point": pointLabel, "score": formattedScore, "tris": formattedTris]
            )
        let isHeavy = AvatarComplexityCalculator.isHeavyAttachment(
            score: entry.score,
            maxAvatarComplexity: maxAvatarComplexity
        )
        let canDetach = isConnected
            && wearablesController.supportsLiveWearablePackets
            && !wearablesController.isBusy
            && entry.attachItemId != nil

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(resolvedName)
                    .linkpointFont(.subheadline, weight: .medium)
                    .foregroundStyle(theme.scheme.onSurface.color)
                    .lineLimit(1)
                Text(metricsLine)
                    .linkpointFont(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(
                        isHeavy
                            ? theme.scheme.secondary.color
                            : theme.scheme.onSurfaceVariant.color
                    )
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task {
                    await detachComplexityAttachment(entry: entry, resolvedName: resolvedName)
                }
            } label: {
                Text(L10n.Shell.AvatarHealth.complexityDetach.localized(in: locale))
                    .linkpointFont(.subheadline)
                    .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)
            .disabled(!canDetach)
            .accessibilityLabel(
                L10n.Shell.AvatarHealth.complexityDetachA11y.formatted(
                    in: locale,
                    values: ["name": resolvedName]
                )
            )
            .accessibilityIdentifier("avatar_health_complexity_detach_\(entry.localId)")
        }
        .frame(minHeight: minTouchTarget)
        .accessibilityIdentifier("avatar_health_complexity_row_\(entry.localId)")
    }

    private func resolveComplexityAttachmentName(entry: AttachmentComplexity) -> String {
        if let sceneName = renderingSettingsStore.sceneStore.selfAttachment(localId: entry.localId)?.name,
           !WearableResolutionPolicy.isBlank(sceneName) {
            return sceneName
        }
        if let itemId = entry.attachItemId,
           let item = commerceInventoryStore.inventorySnapshot.findItem(id: itemId) {
            let resolved = commerceInventoryStore.inventorySnapshot.resolveLinkedItem(item)
            if !WearableResolutionPolicy.isBlank(resolved.name) {
                return resolved.name
            }
            if !WearableResolutionPolicy.isBlank(item.name) {
                return item.name
            }
        }
        if let name = entry.displayName, !WearableResolutionPolicy.isBlank(name) {
            return name
        }
        return "Object \(entry.localId)"
    }

    @MainActor
    private func detachComplexityAttachment(
        entry: AttachmentComplexity,
        resolvedName: String
    ) async {
        guard isConnected, let attachItemId = entry.attachItemId else { return }
        let ok: Bool
        if let invItem = commerceInventoryStore.inventorySnapshot.findItem(id: attachItemId) {
            ok = await wearablesController.takeOffOrDetachItem(invItem)
        } else {
            ok = await wearablesController.detachAttachment(
                itemId: attachItemId,
                displayName: resolvedName
            )
        }
        renderingSettingsStore.refreshSelfAvatarComplexityFromLiveScene()
        if ok {
            statusMessage = L10n.Shell.Outfits.itemDetached.formatted(
                in: locale,
                values: ["name": resolvedName]
            )
        } else {
            statusMessage = wearablesController.lastNotice
                ?? L10n.Shell.AvatarHealth.complexityDetachFailed.formatted(
                    in: locale,
                    values: ["name": resolvedName]
                )
        }
    }

    private var rebakeSubtitle: String {
        if !isConnected {
            return "Connect to a region to request a server appearance rebake."
        }
        if isRebaking {
            return "Requesting appearance rebake…"
        }
        if !SsaShapeSaveBakePolicy.rebakeEnabled(state: commerceInventoryStore.appearanceSyncState) {
            return "Appearance sync is currently in progress."
        }
        return "Requests a fresh server-side appearance bake."
    }

    @ViewBuilder
    private func actionButton(
        title: String,
        subtitle: String,
        systemImage: String,
        identifier: String,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .linkpointFont(.body)
                    Text(subtitle)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: minTouchTarget)
            .contentShape(Rectangle())
        }
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
    }

    private var poseStandSubtitle: String {
        if !isConnected {
            return "Connect to a region to hold a built-in fitting pose."
        }
        if clientAoAdapter.runtime.poseStandActive,
           let preset = clientAoAdapter.runtime.poseStandPreset {
            return "Holding \(preset.name). Client AO is paused until stopped."
        }
        return "Pauses Client AO, stops active animations, and holds a fitting pose on any parcel."
    }

    private func togglePoseStand() {
        guard isConnected else {
            statusMessage = "Offline — connect to a region to use Pose Stand."
            return
        }
        if clientAoAdapter.runtime.poseStandActive {
            clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
            statusMessage = "Stopped Pose Stand and restored Client AO."
        } else if clientAoAdapter.startPoseStand() {
            let presetName = clientAoAdapter.runtime.poseStandPreset?.name ?? ClientAoPoseStandPreset.defaultPreset.name
            statusMessage = "Pose Stand active (\(presetName)). Client AO paused."
        }
    }

    private func runStopAllAnimations() {
        guard isConnected else {
            statusMessage = "Offline — connect to a region to stop server animations."
            return
        }
        commerceInventoryStore.stopAllAnimations()
        statusMessage = L10n.Shell.Docked.stoppedAllAnimations.localized(in: locale)
    }

    private func runRevokePermissions() {
        switch commerceInventoryStore.stopAnimationsAndRevokePermissions() {
        case .sent:
            statusMessage = "Stopped animations, revoked script permissions, and released script controls."
        case .offline:
            statusMessage = "Offline — connect to a region to revoke script permissions and release controls."
        case .transportUnavailable(let stoppedAnimations):
            if stoppedAnimations {
                statusMessage = "Stopped active animations. Script permission revocation transport is unavailable on this session."
            } else {
                statusMessage = "Script permission revocation transport is unavailable on this session."
            }
        }
    }

    private func runResetSkeletonAndUndeform() {
        let trackedIds = renderingSettingsStore.avatarPoseCoordinator.trackedAvatarIds
        cameraDirectorStore.resetAllSelfPoserOverrides(trackedAvatarIds: trackedIds)
        renderingSettingsStore.resetSelfSkeleton()
        if isConnected {
            commerceInventoryStore.stopAllAnimations()
            statusMessage = "Reset avatar skeleton, stopped animations, and queued local re-skin."
        } else {
            statusMessage = "Reset local avatar skeleton and cleared poser overrides."
        }
    }

    @MainActor
    private func runForceAppearanceRebake() async {
        guard canRebake else { return }
        isRebaking = true
        statusMessage = "Requesting appearance rebake…"
        defer { isRebaking = false }

        let resultState = await commerceInventoryStore.requestManualRebake()
        switch resultState {
        case .succeeded(let message):
            statusMessage = message
        case .baking(let message), .uploading(let message):
            statusMessage = message
        case .failed(let message, _, _):
            statusMessage = "Appearance rebake failed: \(message)"
        case .idle:
            statusMessage = "Appearance rebake requested."
        }
    }

    @MainActor
    private func runRefreshAttachments() async {
        guard isConnected, !isRefreshingAttachments else { return }
        isRefreshingAttachments = true
        statusMessage = "Refreshing wearables and attachments…"
        defer { isRefreshingAttachments = false }

        _ = await wearablesController.requestWearablesIfNeeded()
        await wearablesController.refreshOutfitsInventory()
        let attachments = wearablesController.wornAttachments(
            in: commerceInventoryStore.inventorySnapshot
        )
        lastSyncedAttachmentCount = attachments.count
        statusMessage = "Refreshed attachments (\(attachments.count) worn)."
    }

    private func runRefreshAvatarTextures() {
        guard isConnected else { return }
        let labels = TextureRefreshLabels.localized(in: locale)
        switch commerceInventoryStore.refreshSelfAvatarTextures() {
        case .refreshed(let count):
            statusMessage = labels.status(count: count, locale: locale)
        case .noTextures:
            statusMessage = labels.noTextures
        case .assetFetchDisabled:
            statusMessage = ViewerAssetTextureError.assetFetchDisabled.errorDescription
                ?? labels.noTextures
        }
    }
}

/// Compact Pose Stand picker sheet mounted from `WorldToolsMenu` (`.poseStand`).
/// Lets residents toggle Pose Stand on/off and switch among the 11 built-in
/// Firestorm `posestand.xml` fitting poses without rezzing an in-world prim.
struct PoseStandSheetView: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    // s1755: Android pose_stand_* preferences (c909
    // store) + localized labels (s1754 catalog).
    @State private var autoStand =
        PoseStandPreferencesStore().load().autoStand
    @State private var selectedStance =
        PoseStandPreferencesStore().load().selectedStance

    private var labels: PoseStandLabels {
        PoseStandLabels.localized(in: locale)
    }

    private let minTouchTarget: CGFloat = 44

    private var isConnected: Bool {
        commerceInventoryStore.isConnected
    }

    private var isActive: Bool {
        clientAoAdapter.runtime.poseStandActive
    }

    private var selectedPreset: ClientAoPoseStandPreset {
        clientAoAdapter.runtime.poseStandPreset ?? .defaultPreset
    }

    var body: some View {
        List {
            if !isConnected {
                Section {
                    Label(
                        L10n.Shell.AvatarHealth.offlineBanner.key,
                        systemImage: "wifi.slash"
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("pose_stand_offline_notice")
                }
            }

            if let previewStance =
                clientAoAdapter.poseStandPreviewStance {
                Section {
                    Label {
                        Text(verbatim:
                            "\(L10n.Docked.poserLocalPreviewBadge.localized(in: locale)) · \(labels.stanceLabel(previewStance))")
                    } icon: {
                        Image(systemName: "eye")
                    }
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "pose_stand_local_preview"
                    )
                }
            }

            Section {
                Button {
                    if isActive {
                        clientAoAdapter.stopPoseStand(profile: clientAoStore.profile)
                    } else {
                        clientAoAdapter.startPoseStand(preset: selectedPreset)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: isActive ? "stop.circle.fill" : "figure.arms.open")
                            .foregroundStyle(isActive ? theme.accent.color : .primary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(isActive ? labels.on : labels.off)
                                    .linkpointFont(.body)
                                if isActive {
                                    Text(labels.aoPaused)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                        .accessibilityIdentifier("pose_stand_ao_paused")
                                }
                            }
                            Text(
                                isActive
                                    ? "Holding \(selectedPreset.name). Client AO is paused."
                                    : "Pauses Client AO, stops active animations, and holds a fitting pose."
                            )
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: minTouchTarget)
                    .contentShape(Rectangle())
                }
                .disabled(
                    !PoseStandLocalPreviewPolicy
                        .toggleEnabled(
                            isConnected: isConnected,
                            hasMappedStance: selectedPreset.stance != nil,
                            isActive: isActive
                        )
                )
                .accessibilityIdentifier("pose_stand_toggle_button")
                AccessibleSwitchRow(
                    title: labels.autoStand,
                    isOn: Binding(
                        get: { autoStand },
                        set: { value in
                            autoStand = value
                            clientAoAdapter
                                .setPoseStandAutoStand(value)
                        }
                    )
                )
                .accessibilityIdentifier(
                    "pose_stand_auto_stand_toggle"
                )
            }

            Section {
                ForEach(ClientAoPoseStandPreset.catalog) { preset in
                    let isSelected = isActive
                        ? clientAoAdapter.runtime.poseStandPreset == preset
                        : preset.stance == selectedStance
                    Button {
                        if let stance = preset.stance {
                            selectedStance = stance
                            PoseStandPreferencesStore()
                                .saveSelectedStance(stance)
                        }
                        clientAoAdapter.selectPoseStandPreset(preset)
                    } label: {
                        HStack(spacing: 12) {
                            Text(preset.stance.map {
                                labels.stanceLabel($0)
                            } ?? preset.name)
                                .linkpointFont(.body)
                                .foregroundStyle(.primary)
                            Spacer(minLength: 0)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(theme.accent.color)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: minTouchTarget)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("pose_stand_preset_\(preset.firestormKey)")
                }
            } header: {
                Text(L10n.Shell.AvatarHealth.fittingPoses.key)
                    .linkpointFont(.caption)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.Shell.Common.done.key) {
                    dismiss()
                }
                .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                .accessibilityIdentifier("pose_stand_done_button")
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: labels.title,
            showsDismissButton: false
        )
        .accessibilityIdentifier("pose_stand_sheet")
        .onAppear {
            clientAoAdapter.claimPoseStandSheet(.poseStand)
        }
        .onDisappear {
            clientAoAdapter.releasePoseStandSheet(.poseStand)
        }
    }
}
