// Linkpoint for iOS — Docked panel host views and object interaction sheet.
//
// Provides lazy-constructed host views for all 13 previously unwired
// `LpLayoutModel.registry` panels plus the shared `ObjectInteractionSheetView`
// that mounts `ObjectBuySheetView` and `ContentsActionsView`.
//
// iOS parameters honoured:
// - 44–48 pt minimum touch targets on every interactive control.
// - Dynamic Type honest via `.linkpointFont(...)` and theme surfaces.
// - Honest capability-gated states wherever `linkpoint_base` bridge verbs
//   are pending (no fake purchases, task-inventory mutations, parcel edits,
//   bone poses, or material writes).

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

// MARK: - Animation Override (`animation_override`)

/// Docked host for `ClientAoSettingsView`, reading the app-level
/// `ClientAoStore` and `ClientAoSessionAdapter` from the environment
/// so `DockedSessionHost.panelBuilders(session:)` stays static and lazy.
struct DockedClientAoPanelHost: View {
    @Environment(ClientAoStore.self) private var clientAoStore
    @Environment(ClientAoSessionAdapter.self) private var clientAoAdapter
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    var body: some View {
        ClientAoSettingsView(
            store: clientAoStore,
            adapter: clientAoAdapter,
            onStopAllAnimations: {
                commerceInventoryStore.stopAllAnimations()
            }
        )
        .linkpointNonModalPanelFocus(
            panelId: "docked_animation_override",
            focusKey: "animation_override"
        )
    }
}

// MARK: - Resident Profile (`profile`)

/// Docked host for `ResidentProfileSheet`. Shows the active
/// `socialChatStore.profileTarget` when set, otherwise the signed-in
/// resident's own profile.
struct DockedResidentProfilePanelHost: View {
    let session: ConnectedSession
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    private var resolvedTarget: ResidentProfileTarget? {
        if let active = socialChatStore.profileTarget {
            return active
        }
        if let selfId = lifecycleStore.selfId {
            return socialChatStore.resolvedProfileTarget(
                id: selfId,
                fallbackName: lifecycleStore.signedInDisplayName ?? session.displayName
            )
        }
        if let parsed = UUID(uuidString: session.agentId) {
            return socialChatStore.resolvedProfileTarget(
                id: parsed,
                fallbackName: session.displayName
            )
        }
        return nil
    }

    var body: some View {
        if let target = resolvedTarget {
            ResidentProfileSheet(target: target)
        } else {
            List {
                Section {
                    Text(L10n.Shell.Docked.selectResidentProfileHint.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Docked.residentProfile.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointSheetChrome(
                title: L10n.Shell.Docked.profileTitle,
                presentationContext: .dockedPanel
            )
        }
    }
}

// MARK: - Notices (`notices`)

/// Docked host for `ViewerNoticeBannerView`, historical group notice summaries,
/// full notice cards, and a permission-gated notice composer.
struct DockedNoticesPanelHost: View {
    /// Inventory route for the offer view action, supplied by
    /// the panel builders (G-689-1); nil hides the control.
    var onViewInventory: ((ViewerNoticeItem) -> Void)?
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale

    @State private var showNoticeComposer = false

    private var mergedNotices: [GroupNoticeListItem] {
        socialChatStore.mergedNotices(for: nil)
    }

    private var isLoadingNotices: Bool {
        !socialChatStore.loadingNoticeListGroupIds.isEmpty
    }

    private var canComposeAnyNotice: Bool {
        !socialChatStore.authorizedNoticeGroups.isEmpty
    }

    var body: some View {
        List {
            Section {
                if lifecycleStore.viewerNotices.isEmpty {
                    Text(L10n.Shell.Docked.noViewerAlerts.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ViewerNoticeBannerView(
                        onRetry: { _ in lifecycleStore.retryViewerNotice() },
                        onAcknowledgeToLogin: { _ in lifecycleStore.logout() },
                        onViewInventory: onViewInventory
                    )
                }
            } header: {
                Text(L10n.Shell.Docked.viewerNotices.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                HStack(spacing: 8) {
                    Button {
                        socialChatStore.refreshGroupChat()
                    } label: {
                        Label(L10n.Shell.Groups.refreshNotices.key, systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .disabled(isLoadingNotices || !lifecycleStore.hasLiveSession)
                    .accessibilityIdentifier("docked_notices_refresh_button")

                    if canComposeAnyNotice {
                        Button {
                            showNoticeComposer = true
                        } label: {
                            Label(L10n.Shell.Groups.newNotice.key, systemImage: "square.and.pencil")
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                        .disabled(!lifecycleStore.hasLiveSession)
                        .accessibilityIdentifier("docked_notices_new_notice_button")
                    }

                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)

                if !lifecycleStore.hasLiveSession {
                    AccessibleStatusBanner(
                        L10n.Shell.Docked.disconnected.localized(in: locale),
                        role: .warning
                    )
                    .accessibilityIdentifier("docked_notices_offline_banner")
                } else if let status = socialChatStore.globalNoticeStatus {
                    AccessibleStatusBanner(
                        status.message,
                        role: status.isError ? .error : .status
                    )
                    .accessibilityIdentifier("docked_notices_status_banner")
                }

                if isLoadingNotices {
                    AccessibleLoadingRow(
                        L10n.Shell.Groups.loadingNotices.localized(in: locale),
                        font: .footnote
                    )
                    .accessibilityIdentifier("docked_notices_loading")
                }

                if !canComposeAnyNotice && !socialChatStore.groupMemberships.isEmpty {
                    Text(L10n.Shell.Groups.noticesReadOnlyHint.key)
                        .linkpointFont(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("docked_notices_readonly_hint")
                }

                if mergedNotices.isEmpty && !isLoadingNotices {
                    Text(L10n.Shell.Docked.noGroupNoticesYet.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("docked_notices_empty")
                } else {
                    ForEach(mergedNotices) { item in
                        switch item {
                        case .full(let notice):
                            GroupNoticeCardView(notice: notice, showGroupName: true)
                                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                                .listRowBackground(Color.clear)
                        case .summary(let summary):
                            GroupNoticeSummaryRowView(
                                summary: summary,
                                showGroupName: true,
                                minTouchHeight: 44,
                                isLoading: socialChatStore.loadingNoticeDetailIds.contains(summary.id)
                            ) {
                                socialChatStore.requestGroupNoticeDetail(
                                    noticeId: summary.id,
                                    groupId: summary.groupId
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                            .listRowBackground(Color.clear)
                        }
                    }
                }
            } header: {
                Text(L10n.Shell.Docked.groupNotices.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            if lifecycleStore.hasLiveSession && socialChatStore.groupNoticeSummariesByGroup.isEmpty {
                socialChatStore.refreshGroupChat()
            }
        }
        .sheet(isPresented: $showNoticeComposer) {
            GroupNoticeComposerSheetView(
                initialGroupId: socialChatStore.authorizedNoticeGroups.first?.id,
                lockedGroupName: socialChatStore.authorizedNoticeGroups.count == 1
                    ? socialChatStore.authorizedNoticeGroups.first?.name
                    : nil
            )
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.noticesTitle,
            presentationContext: .dockedPanel
        )
        .linkpointNonModalPanelFocus(
            panelId: "docked_notices",
            focusKey: "notices:\(mergedNotices.count)"
        )
        .linkpointTransitionPoliteStatus(socialChatStore.globalNoticeStatus?.message ?? "")
    }
}

// MARK: - Teleport (`teleport`)

/// Docked host for `TeleportProgressView` and quick teleport controls.
struct DockedTeleportPanelHost: View {
    let session: ConnectedSession
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @State private var statusMessage: String?

    var body: some View {
        if let activeTeleport = navigationCoordinator.teleportSession {
            TeleportProgressView(
                session: activeTeleport,
                isConnected: lifecycleStore.hasLiveSession,
                onRetry: {
                    navigationCoordinator.retryTeleport()
                },
                onCancel: {
                    navigationCoordinator.cancelTeleport()
                },
                onDismiss: {
                    navigationCoordinator.cancelTeleport()
                }
            )
        } else {
            List {
                Section {
                    // @showloc=n hides the region name here
                    // (session 1481); teleport actions and
                    // session state are unaffected.
                    LabeledContent(
                        L10n.Shell.Docked.currentRegion.key,
                        value: RlvaUiGateDecision.displayLocationName(
                            teleportStore.minimapSnapshot?.regionName
                                ?? session.regionName,
                            store: commerceInventoryStore.rlvaRestrictions,
                            fallback: L10n.Shell.Docked.unknown
                                .localized(in: locale)
                        )
                    )
                    LabeledContent(
                        L10n.Shell.Docked.session.key,
                        value: lifecycleStore.hasLiveSession
                            ? L10n.Shell.Docked.connected.localized(in: locale)
                            : L10n.Shell.Docked.disconnected.localized(in: locale)
                    )
                } header: {
                    Text(L10n.Shell.Docked.teleportStatus.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Button(L10n.Shell.Docked.teleportHomeA11y.key) {
                        navigationCoordinator.teleportHome()
                        statusMessage = lifecycleStore.hasLiveSession
                            ? L10n.Shell.Docked.teleportingToHome.localized(in: locale)
                            : L10n.Shell.Docked.teleportHomeRequiresSession.localized(in: locale)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .disabled(!lifecycleStore.hasLiveSession)

                    HStack(spacing: 12) {
                        Button(L10n.Shell.Docked.back.key) {
                            navigationCoordinator.teleportBack()
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(!navigationCoordinator.canGoBack || !lifecycleStore.hasLiveSession)

                        Button(L10n.Shell.Docked.forward.key) {
                            navigationCoordinator.teleportForward()
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .disabled(!navigationCoordinator.canGoForward || !lifecycleStore.hasLiveSession)
                    }
                } header: {
                    Text(L10n.Shell.Docked.quickActions.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(L10n.Shell.Docked.teleportProgressFooter.key)
                        .linkpointFont(.footnote)
                }

                if let statusMessage {
                    Section {
                        Text(statusMessage)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .linkpointPoliteStatus(statusMessage)
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointSheetChrome(
                title: L10n.Shell.Docked.teleport,
                presentationContext: .dockedPanel
            )
        }
    }
}

// MARK: - Objects (`objects`) & Shared Object Interaction Sheet

/// Shared object interaction sheet mounting `ObjectBuySheetView` and
/// `ContentsActionsView`, reachable from the `objects` docked panel,
/// `MoreScreen.objects` / `MoreScreen.areaSearch`, and `TextModeView`.
struct ObjectInteractionSheetView: View {
    let object: TextModeObject
    var onOpenSharedMedia: ((ObjectMediaSnapshot) -> Void)?
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var metadata: WorldObjectMetadata?
    @State private var taskItems: [ShoppingTaskItem]?
    @State private var copyBusy = false
    @State private var showingBuySheet = false
    @State private var showingSpendGuardrails = false
    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var paymentTarget: PaymentTarget?
    @State private var saleMetadata: ObjectSaleMetadata?
    @State private var loadingMetadata = false
    @State private var contentsStatusMessage: String?
    @State private var actionFeedback: String?
    @State private var pendingRemoveItem: ShoppingTaskItem?
    @State private var showingDeleteConfirm = false
    @State private var abuseReportPrefill: AbuseReportPrefill?
    @State private var objectMediaSnapshot: ObjectMediaSnapshot?
    @State private var presentedSharedMedia: ObjectMediaSnapshot?
    @State private var editingScriptTarget: LSLEditorTarget?
    @State private var showingAddInventoryPicker = false
    @State private var readingContainedNotecard: ShoppingTaskItem?
    @State private var containedNotecardBody: String?
    @State private var containedNotecardLoading = false
    @State private var containedNotecardError: String?
    @State private var muteBusy = false

    private var effectiveMetadata: WorldObjectMetadata {
        metadata
            ?? commerceInventoryStore.objectPropertiesByLocalId[object.localId]
            ?? object.worldMetadata
    }

    private var objectProperties: ObjectPropertiesSnapshot? {
        commerceInventoryStore.objectProperties(localId: object.localId)
    }

    private var objectUUID: UUID? {
        guard let fullId = object.fullId else { return nil }
        return UUID(uuidString: fullId)
    }

    private var resolvedObjectMedia: ObjectMediaSnapshot? {
        if let objectMediaSnapshot {
            return objectMediaSnapshot
        }
        guard let objectUUID else { return nil }
        return commerceInventoryStore.objectMedia(for: objectUUID)
    }

    private var objectTitle: String {
        let resolved = saleMetadata?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !resolved.isEmpty {
            return resolved
        }
        if let name = objectProperties?.name, !name.isEmpty {
            return name
        }
        return effectiveMetadata.displayName
    }

    private var capabilities: LinkpointBaseCapabilities {
        commerceInventoryStore.baseCapabilities
    }

    private var canPreviewPurchase: Bool {
        commerceInventoryStore.canPreviewObjectPurchase
    }

    private var canMutateContents: Bool {
        commerceInventoryStore.canMutateTaskInventory
    }

    private var pendingCapabilityBanner: String? {
        switch (canPreviewPurchase, canMutateContents) {
        case (false, false):
            return "Purchase Preview and Contents editing are not available in this build yet."
        case (false, true):
            return PendingBaseObjectCommerceGateway.pendingBaseNotice
        case (true, false):
            return PendingBaseTaskInventoryGateway.pendingBaseNotice
        case (true, true):
            return nil
        }
    }

    private var canCopyContents: Bool {
        capabilities.taskInventoryCopy || capabilities.taskInventory
    }

    private var canRemoveContents: Bool {
        capabilities.taskInventoryRemove || capabilities.taskInventory
    }

    private var canInsertContents: Bool {
        capabilities.taskInventoryInsert || capabilities.taskInventory
    }

    private var canCreateObjectScript: Bool {
        capabilities.taskInventoryInsert || capabilities.scriptCompile || capabilities.taskInventory
    }

    private var contentsCapabilityNotice: String? {
        guard canMutateContents else { return nil }
        var missing: [String] = []
        if !canInsertContents { missing.append("adding items") }
        if !canRemoveContents { missing.append("removing items") }
        guard !missing.isEmpty else { return nil }
        return "This build does not support \(missing.joined(separator: " or ")) in object contents yet."
    }

    private var liveTaskInventoryItems: [ShoppingTaskItem] {
        guard canMutateContents else { return [] }
        return commerceInventoryStore.taskInventoryContents(localId: object.localId) ?? []
    }

    private func handleTaskInventoryResult(_ result: TaskInventoryActionResult) {
        switch result {
        case .succeeded(let message), .pendingBase(let message), .failed(let message):
            contentsStatusMessage = message
        case .noSession:
            contentsStatusMessage = "Not connected to grid."
        }
    }

    private var resolvedSaleType: Int {
        if let saleMetadata {
            return saleMetadata.saleType
        }
        if let properties = objectProperties {
            return properties.saleType
        }
        return effectiveMetadata.isForSale ? effectiveMetadata.saleType : 0
    }

    private var resolvedSaleTypeLabel: String {
        ObjectBuySheetLogic.saleTypeLabel(for: resolvedSaleType)
    }

    private var resolvedSalePrice: Int {
        if let saleMetadata {
            return saleMetadata.salePrice
        }
        if let properties = objectProperties {
            return properties.salePrice
        }
        return effectiveMetadata.salePrice
    }

    private var resolvedIsForSale: Bool {
        ObjectBuySheetLogic.isForSale(saleType: resolvedSaleType)
    }

    private var resolvedDescriptionText: String {
        let liveDescription = saleMetadata?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !liveDescription.isEmpty {
            return liveDescription
        }
        if !effectiveMetadata.descriptionText.isEmpty {
            return effectiveMetadata.descriptionText
        }
        return objectProperties?.description ?? ""
    }

    private var resolvedOwnerId: UUID? {
        saleMetadata?.ownerId ?? objectProperties?.ownerId ?? effectiveMetadata.ownerId
    }

    private var resolvedBaseMask: Int64 {
        if let saleMetadata {
            return saleMetadata.baseMask
        }
        if let properties = objectProperties {
            return properties.baseMask
        }
        return effectiveMetadata.baseMask
    }

    private var resolvedOwnerMask: Int64 {
        if let saleMetadata {
            return saleMetadata.ownerMask
        }
        if let properties = objectProperties {
            return properties.ownerMask
        }
        return effectiveMetadata.ownerMask
    }

    private var resolvedEveryoneMask: Int64 {
        if let saleMetadata {
            return saleMetadata.everyoneMask
        }
        if let properties = objectProperties {
            return properties.everyoneMask
        }
        return effectiveMetadata.everyoneMask
    }

    private var takeEligibility: ObjectTakePolicy.Eligibility {
        ObjectTakePolicy.evaluate(
            isAvatar: object.isAvatar,
            hasActiveSession: commerceInventoryStore.hasActiveSession,
            capabilities: capabilities,
            selfId: commerceInventoryStore.selfId,
            ownerId: resolvedOwnerId,
            baseMask: resolvedBaseMask,
            ownerMask: resolvedOwnerMask,
            everyoneMask: resolvedEveryoneMask
        )
    }

    private var resolvedOwnerLabel: String? {
        if let objectUUID {
            let target = PaymentTarget.objectTarget(
                id: objectUUID,
                name: objectTitle,
                localId: object.localId,
                knownOwnerId: saleMetadata?.ownerId ?? effectiveMetadata.ownerId,
                objectOwnerId: saleMetadata?.groupId
            )
            if let resolved = commerceInventoryStore.paymentOwnerName(for: target), !resolved.isEmpty {
                return resolved
            }
        }
        return effectiveMetadata.ownerName
    }

    var body: some View {
        List {
            Section {
                LabeledContent(L10n.Shell.Common.name.key, value: objectTitle)
                LabeledContent(L10n.Shell.Docked.localId.key, value: "\(object.localId)")
                if let fullId = object.fullId, !fullId.isEmpty {
                    LabeledContent(L10n.Shell.Docked.objectUuid.key, value: fullId)
                }
                LabeledContent(
                    L10n.Shell.Docked.kind.key,
                    value: object.isAvatar
                        ? L10n.Shell.Docked.avatar.localized(in: locale)
                        : (
                            object.isAnimeshRoot
                                ? L10n.Shell.Docked.filterAnimesh.localized(in: locale)
                                : L10n.Shell.Docked.inWorldObject.localized(in: locale)
                        )
                )
                if !resolvedDescriptionText.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.Docked.description.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(resolvedDescriptionText)
                            .linkpointFont(.body)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                }
                if let creator = effectiveMetadata.creatorName, !creator.isEmpty {
                    LabeledContent(L10n.Shell.Docked.creator.key, value: creator)
                }
                if let ownerLabel = resolvedOwnerLabel, !ownerLabel.isEmpty {
                    LabeledContent(L10n.Shell.Docked.owner.key, value: ownerLabel)
                }
                if let saleMetadata {
                    LabeledContent(
                        L10n.Shell.Docked.sale.key,
                        value: saleMetadata.isForSale
                            ? "\(saleMetadata.saleTypeLabel) · \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(saleMetadata.salePrice)))"
                            : saleMetadata.saleTypeLabel
                    )
                } else if effectiveMetadata.isForSale {
                    LabeledContent(
                        L10n.Shell.Docked.forSale.key,
                        value: "\(effectiveMetadata.saleTypeLabel) · \(ObjectBuySheetLogic.priceFormatted(price: effectiveMetadata.salePrice))"
                    )
                } else if let properties = objectProperties {
                    LabeledContent(
                        L10n.Shell.Docked.sale.key,
                        value: "\(properties.saleTypeLabel) · \(ObjectBuySheetLogic.priceFormatted(price: properties.salePrice))"
                    )
                } else if loadingMetadata {
                    LabeledContent(
                        L10n.Shell.Docked.sale.key,
                        value: L10n.Common.loading.localized(in: locale)
                    )
                }
                LabeledContent(
                    L10n.Shell.Docked.yourBalance.key,
                    value: ObjectBuySheetLogic.balanceFormatted(balance: commerceInventoryStore.lindenBalance)
                )
            } header: {
                Text(L10n.Shell.Docked.objectDetails.key)
                    .accessibilityAddTraits(.isHeader)
            }

            if let banner = pendingCapabilityBanner {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(banner)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityIdentifier("object_interaction_capability_banner")
                }
            }

            Section {
                if !object.isAvatar {
                    HStack(spacing: 10) {
                        Button(L10n.Shell.Docked.touch.key) {
                            commerceInventoryStore.touchObject(localId: object.localId)
                            actionFeedback = L10n.Shell.Docked.touchedName.formatted(
                                in: locale,
                                values: ["name": objectTitle]
                            )
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 48)

                        Button(L10n.Shell.Docked.grab.key) {
                            commerceInventoryStore.grabObject(localId: object.localId)
                            actionFeedback = L10n.Shell.Docked.grabbedName.formatted(
                                in: locale,
                                values: ["name": objectTitle]
                            )
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }

                    HStack(spacing: 10) {
                        Button {
                            let accepted = commerceInventoryStore.deRezObjects(
                                localIds: [object.localId],
                                action: .take
                            )
                            actionFeedback = accepted
                                ? "Took \(objectTitle) into inventory."
                                : "Could not take \(objectTitle)."
                        } label: {
                            Label(L10n.Shell.BuildStudio.take.key, systemImage: "tray.and.arrow.down")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("object_interaction_take_button")

                        Button {
                            let accepted = commerceInventoryStore.deRezObjects(
                                localIds: [object.localId],
                                action: .takeCopy
                            )
                            actionFeedback = accepted
                                ? "Took a copy of \(objectTitle) into inventory."
                                : "Could not take a copy of \(objectTitle)."
                        } label: {
                            Label(L10n.Shell.BuildStudio.takeCopy.key, systemImage: "doc.on.doc")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("object_interaction_take_copy_button")
                    }

                    HStack(spacing: 10) {
                        Button {
                            let accepted = commerceInventoryStore.duplicateObjects(localIds: [object.localId])
                            actionFeedback = accepted
                                ? "Duplicated \(objectTitle)."
                                : "Could not duplicate \(objectTitle)."
                        } label: {
                            Label(L10n.Shell.BuildStudio.duplicate.key, systemImage: "plus.square.on.square")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("object_interaction_duplicate_button")

                        Button {
                            let accepted = commerceInventoryStore.delinkObjects(localIds: [object.localId])
                            actionFeedback = accepted
                                ? "Unlinked \(objectTitle)."
                                : "Could not unlink \(objectTitle)."
                        } label: {
                            Label(L10n.Shell.BuildStudio.unlink.key, systemImage: "link.badge.plus")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("object_interaction_unlink_button")
                    }

                    Button(resolvedIsForSale
                        ? "Buy \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(resolvedSalePrice)))…"
                        : L10n.Shell.Docked.purchasePreview.localized(in: locale)) {
                            showingBuySheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canPreviewPurchase)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .accessibilityIdentifier("object_interaction_buy_preview")

                    if let media = resolvedObjectMedia, media.hasMedia {
                        Button {
                            if let onOpenSharedMedia {
                                dismiss()
                                onOpenSharedMedia(media)
                            } else {
                                presentedSharedMedia = media
                            }
                        } label: {
                            Label(
                                L10n.Settings.sharedMedia.localized(in: locale),
                                systemImage: "globe"
                            )
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("object_interaction_open_shared_media")
                    }
                }

                if let uuid = objectUUID {
                    Button(L10n.Shell.Docked.payLindenEllipsis.key) {
                        if object.isAvatar {
                            paymentTarget = .resident(id: uuid, name: objectTitle)
                        } else {
                            paymentTarget = PaymentTarget.objectTarget(
                                id: uuid,
                                name: objectTitle,
                                localId: object.localId,
                                knownOwnerId: saleMetadata?.ownerId ?? effectiveMetadata.ownerId,
                                objectOwnerId: saleMetadata?.groupId
                            )
                        }
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    HStack(spacing: 10) {
                        Button(L10n.Shell.Docked.derenderSession.key) {
                            let entry = AssetBlacklistEntry(
                                id: uuid,
                                name: objectTitle,
                                type: object.isAvatar ? .avatar : .object,
                                regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                                timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                            )
                            let added = socialChatStore.addAssetBlacklistEntry(entry, permanent: false)
                            actionFeedback = added
                                ? "Temporarily derendered \(objectTitle) for this session."
                                : "Could not derender \(objectTitle)."
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)

                        Button(L10n.Shell.Docked.blacklistPermanently.key) {
                            let entry = AssetBlacklistEntry(
                                id: uuid,
                                name: objectTitle,
                                type: object.isAvatar ? .avatar : .object,
                                regionName: teleportStore.minimapSnapshot?.regionName ?? "",
                                timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
                            )
                            let added = socialChatStore.addAssetBlacklistEntry(entry, permanent: true)
                            actionFeedback = added
                                ? "Added \(objectTitle) to permanent Asset Blacklist."
                                : "Could not blacklist \(objectTitle)."
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else if object.isAvatar {
                    Text(L10n.Shell.Docked.payLindenPendingUuid.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }

                let muteType: MuteEntryType = object.isAvatar ? .resident : .object
                let existingMuteEntry = objectUUID.flatMap {
                    socialChatStore.muteEntry(id: $0, type: muteType)
                }
                Button {
                    guard let uuid = objectUUID else { return }
                    muteBusy = true
                    Task {
                        if let existingMuteEntry {
                            let removed = await socialChatStore.removeMuteEntry(existingMuteEntry)
                            actionFeedback = removed
                                ? "Unmuted \(objectTitle)."
                                : (socialChatStore.muteListStatusMessage ?? "Could not unmute \(objectTitle).")
                        } else {
                            let added = await socialChatStore.addMuteEntry(
                                id: uuid,
                                name: objectTitle,
                                type: muteType,
                                flags: MuteFlags.all.rawValue
                            )
                            actionFeedback = added
                                ? "Muted \(objectTitle)."
                                : (socialChatStore.muteListStatusMessage ?? "Could not mute \(objectTitle).")
                        }
                        muteBusy = false
                    }
                } label: {
                    Label(
                        existingMuteEntry == nil ? L10n.Shell.Radar.mute.key : L10n.Shell.Ui.unmute.key,
                        systemImage: existingMuteEntry == nil ? "speaker.slash" : "speaker.wave.2"
                    )
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(muteBusy || objectUUID == nil || !socialChatStore.muteCapabilities.muteListSync)
                .accessibilityIdentifier("object_interaction_mute_button")

                if takeEligibility.canTake || takeEligibility.canTakeCopy {
                    HStack(spacing: 10) {
                        if takeEligibility.canTake {
                            Button {
                                Task {
                                    let taken = await commerceInventoryStore.takeObject(localId: object.localId)
                                    if taken {
                                        actionFeedback = L10n.Shell.Docked.tookName.formatted(
                                            in: locale,
                                            values: ["name": objectTitle]
                                        )
                                        dismiss()
                                    } else {
                                        actionFeedback = L10n.Shell.Docked.couldNotTakeName.formatted(
                                            in: locale,
                                            values: ["name": objectTitle]
                                        )
                                    }
                                }
                            } label: {
                                Label(L10n.Shell.Docked.takeObject.key, systemImage: "tray.and.arrow.down")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("object_interaction_take_button")
                        }

                        if takeEligibility.canTakeCopy {
                            Button {
                                Task {
                                    let copied = await commerceInventoryStore.takeObjectCopy(localId: object.localId)
                                    if copied {
                                        actionFeedback = L10n.Shell.Docked.tookCopyName.formatted(
                                            in: locale,
                                            values: ["name": objectTitle]
                                        )
                                    } else {
                                        actionFeedback = L10n.Shell.Docked.couldNotTakeCopyName.formatted(
                                            in: locale,
                                            values: ["name": objectTitle]
                                        )
                                    }
                                }
                            } label: {
                                Label(L10n.Shell.Docked.takeObjectCopy.key, systemImage: "doc.on.doc")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("object_interaction_take_copy_button")
                        }
                    }
                }

                if !object.isAvatar && capabilities.deleteObject {
                    Button(role: .destructive) {
                        showingDeleteConfirm = true
                    } label: {
                        Label(L10n.Shell.Docked.deleteObject.key, systemImage: "trash")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("object_interaction_delete_button")
                }

                Button(role: .destructive) {
                    let snapshot = teleportStore.minimapSnapshot
                    let objectCoordinates: AbuseReportCoordinates?
                    if let x = object.x, let y = object.y, let z = object.z {
                        objectCoordinates = AbuseReportCoordinates(x: x, y: y, z: z)
                    } else if let pos = snapshot?.selfPosition {
                        objectCoordinates = AbuseReportCoordinates(x: pos.x, y: pos.y, z: pos.z)
                    } else {
                        objectCoordinates = nil
                    }
                    if object.isAvatar {
                        abuseReportPrefill = AbuseReportPrefill(
                            source: .objectInspector,
                            abuserName: objectTitle,
                            abuserId: objectUUID,
                            regionName: snapshot?.regionName ?? "",
                            coordinates: objectCoordinates
                        )
                    } else {
                        abuseReportPrefill = AbuseReportPrefill(
                            source: .objectInspector,
                            abuserName: resolvedOwnerLabel ?? "",
                            abuserId: saleMetadata?.ownerId ?? effectiveMetadata.ownerId,
                            objectName: objectTitle,
                            objectId: objectUUID,
                            regionName: snapshot?.regionName ?? "",
                            coordinates: objectCoordinates
                        )
                    }
                } label: {
                    Label(L10n.Shell.AbuseReport.reportAbuse.key, systemImage: "exclamationmark.shield")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("object_interaction_report_abuse_button")
            } header: {
                Text(L10n.Shell.Docked.actions.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if object.isAvatar {
                    Text(L10n.Shell.Docked.avatarPickFooter.key)
                        .linkpointFont(.footnote)
                } else {
                    Text(L10n.Shell.Docked.objectActionsFooter.key)
                        .linkpointFont(.footnote)
                }
            }

            Section {
                ContentsActionsView(
                    items: capabilities.taskInventory ? (taskItems ?? []) : liveTaskInventoryItems,
                    copyBusy: copyBusy || !canMutateContents,
                    statusMessage: canMutateContents ? contentsStatusMessage : nil,
                    onCopyToInventory: {
                        if capabilities.taskInventory {
                            handleCopyAllToInventory()
                        } else {
                            handleTaskInventoryResult(
                                commerceInventoryStore.copyTaskInventoryToInventory(localId: object.localId)
                            )
                        }
                    },
                    onCopyAndWear: {
                        if capabilities.taskInventory {
                            handleCopyAndWear()
                        } else {
                            handleTaskInventoryResult(
                                commerceInventoryStore.copyTaskInventoryAndWear(localId: object.localId)
                            )
                        }
                    },
                    onCopyItem: { item in
                        if capabilities.taskInventory {
                            handleCopySingleItem(item)
                        } else {
                            handleTaskInventoryResult(
                                commerceInventoryStore.copyTaskInventoryItem(localId: object.localId, item: item)
                            )
                        }
                    },
                    onRemoveItem: { item in
                        if capabilities.taskInventory {
                            pendingRemoveItem = item
                        } else {
                            handleTaskInventoryResult(
                                commerceInventoryStore.removeTaskInventoryItem(localId: object.localId, item: item)
                            )
                        }
                    },
                    canCopyItems: canCopyContents,
                    canAddItems: canInsertContents,
                    canCreateScript: canCreateObjectScript,
                    canRemoveItems: canRemoveContents,
                    capabilityNotice: contentsCapabilityNotice,
                    onAddFromInventory: {
                        showingAddInventoryPicker = true
                    },
                    onNewScript: {
                        handleCreateNewScript()
                    },
                    onOpenItem: { item in
                        handleOpenTaskItem(item)
                    }
                )
                .disabled(!canMutateContents)
            } header: {
                Text(L10n.Shell.Docked.contents.key)
                    .accessibilityAddTraits(.isHeader)
            }

            if let actionFeedback {
                Section {
                    Text(actionFeedback)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(actionFeedback)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.Common.close.key) { dismiss() }
                    .frame(minHeight: 44)
            }
        }
        .task(id: object.localId) {
            await refreshObjectMetadata()
            if commerceInventoryStore.objectPropertiesCapabilityStatus == .available {
                commerceInventoryStore.requestObjectProperties(localId: object.localId)
            }
            if capabilities.objectProperties {
                metadata = await commerceInventoryStore.inspectObject(localId: object.localId)
            }
            if let uuid = objectUUID, !object.isAvatar {
                objectMediaSnapshot = await commerceInventoryStore.fetchObjectMedia(
                    objectId: uuid,
                    localId: object.localId,
                    objectName: objectTitle
                )
            }
            if capabilities.taskInventory {
                taskItems = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? []
                contentsStatusMessage = nil
            } else if commerceInventoryStore.taskInventoryCapabilityStatus == .available {
                commerceInventoryStore.requestTaskInventory(localId: object.localId)
                taskItems = commerceInventoryStore.taskInventoryContents(localId: object.localId) ?? []
                contentsStatusMessage = nil
            } else {
                await refreshTaskContents()
            }
        }
        .alert(
            L10n.Shell.Docked.removeTaskItemTitle.key,
            isPresented: Binding(
                get: { pendingRemoveItem != nil },
                set: { if !$0 { pendingRemoveItem = nil } }
            ),
            presenting: pendingRemoveItem
        ) { item in
            Button(L10n.Shell.Common.remove.key, role: .destructive) {
                handleRemoveItem(item)
                pendingRemoveItem = nil
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingRemoveItem = nil
            }
        } message: { item in
            Text(
                L10n.Shell.Docked.removeTaskItemConfirm.formatted(
                    in: locale,
                    values: ["item": item.name, "object": objectTitle]
                )
            )
        }
        .alert(L10n.Shell.Docked.deleteInWorldObjectTitle.key, isPresented: $showingDeleteConfirm) {
            Button(L10n.Shell.Common.delete.key, role: .destructive) {
                Task {
                    let deleted = await commerceInventoryStore.deleteObject(localId: object.localId)
                    if deleted {
                        actionFeedback = "Deleted \(objectTitle)."
                        dismiss()
                    } else {
                        actionFeedback = "Could not delete \(objectTitle)."
                    }
                }
            }
            Button(L10n.Common.cancel.key, role: .cancel) {}
        } message: {
            Text(
                L10n.Shell.Docked.deleteInWorldObjectConfirm.formatted(
                    in: locale,
                    values: ["object": objectTitle]
                )
            )
        }
        .sheet(item: $presentedSharedMedia) { media in
            SharedMediaSheetView(snapshot: media) {
                presentedSharedMedia = nil
            }
        }
        .sheet(isPresented: $showingBuySheet) {
            ObjectBuySheetView(
                objectName: objectTitle,
                saleType: resolvedSaleType,
                saleTypeLabel: resolvedSaleTypeLabel,
                salePrice: resolvedSalePrice,
                balance: commerceInventoryStore.lindenBalance,
                contents: capabilities.taskInventory
                    ? taskItems
                    : (canMutateContents ? commerceInventoryStore.taskInventoryContents(localId: object.localId) : []),
                buyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString,
                objectId: objectUUID,
                spendGuardrailConfig: spendGuardrailConfig,
                spendGuardrailLedger: commerceInventoryStore.spendGuardrailLedger,
                onOpenSpendGuardrails: {
                    showingSpendGuardrails = true
                },
                onAppearRequest: {
                    reloadSpendGuardrailConfig()
                    commerceInventoryStore.refreshLindenBalance()
                    if canMutateContents {
                        commerceInventoryStore.requestTaskInventory(localId: object.localId)
                    }
                    Task {
                        await refreshObjectMetadata()
                        if capabilities.taskInventory {
                            taskItems = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? []
                        } else {
                            await refreshTaskContents()
                        }
                    }
                },
                onRefreshBalance: {
                    commerceInventoryStore.refreshLindenBalance()
                },
                onConfirmBuy: {
                    if let objectUUID {
                        return await commerceInventoryStore.buyObject(
                            objectId: objectUUID,
                            localId: object.localId,
                            saleType: resolvedSaleType,
                            salePrice: resolvedSalePrice,
                            objectName: objectTitle
                        )
                    }
                    return await commerceInventoryStore.buyObject(
                        localId: object.localId,
                        saleType: resolvedSaleType,
                        salePrice: resolvedSalePrice
                    )
                },
                onPurchased: { message in
                    actionFeedback = message
                },
                onDismiss: {
                    showingBuySheet = false
                }
            )
            .sheet(
                isPresented: $showingSpendGuardrails,
                onDismiss: { reloadSpendGuardrailConfig() },
                content: {
                    LindenSpendGuardrailsSettingsView()
                }
            )
        }
        .sheet(item: $abuseReportPrefill) { prefill in
            AbuseReportSheetView(prefill: prefill) { confirmation in
                actionFeedback = confirmation
            }
        }
        .sheet(item: $paymentTarget) { target in
            LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
        }
        .sheet(item: $editingScriptTarget) { target in
            LSLEditorSheetView(target: target) {
                editingScriptTarget = nil
            }
        }
        .sheet(isPresented: $showingAddInventoryPicker) {
            ContentsInventoryItemPickerSheet(
                objectTitle: objectTitle,
                onSelect: { item in
                    showingAddInventoryPicker = false
                    handleAddInventoryItem(item)
                },
                onDismiss: {
                    showingAddInventoryPicker = false
                }
            )
        }
        .sheet(item: $readingContainedNotecard) { notecardItem in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if containedNotecardLoading {
                        AccessibleLoadingRow("Loading notecard…")
                    } else if let containedNotecardError {
                        Text(containedNotecardError)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.red)
                            .linkpointPoliteStatus(containedNotecardError)
                    } else {
                        Text(containedNotecardBody ?? "")
                            .linkpointFont(.body)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .linkpointSheetChrome(
                title: notecardItem.name,
                dismissLabel: L10n.Common.close,
                dismissPlacement: .cancellationAction,
                onDismiss: { readingContainedNotecard = nil }
            )
        }
        .linkpointSheetChrome(
            verbatimTitle: objectTitle,
            showsDismissButton: false
        )
    }

    private func reloadSpendGuardrailConfig() {
        spendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey
                ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
    }

    @MainActor
    private func refreshObjectMetadata() async {
        commerceInventoryStore.refreshLindenBalance()
        guard !object.isAvatar, let objectUUID else { return }
        loadingMetadata = true
        defer { loadingMetadata = false }
        if let fetched = await commerceInventoryStore.requestObjectProperties(objectId: objectUUID) {
            saleMetadata = fetched
        }
    }

    @MainActor
    private func refreshTaskContents() async {
        guard let objectUUID else {
            taskItems = []
            contentsStatusMessage = "Viewing and editing object contents is not available in this build yet."
            return
        }
        if let items = await commerceInventoryStore.requestTaskInventory(objectId: objectUUID) {
            taskItems = items
            contentsStatusMessage = items.isEmpty ? "No contained items reported for this object." : nil
        } else {
            taskItems = []
            contentsStatusMessage = "Viewing and editing object contents is not available in this build yet."
        }
    }

    private func handleCopyAllToInventory() {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copying object contents to Inventory is not available in this build yet."
            return
        }
        guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
            contentsStatusMessage = "Inventory root folder is not loaded yet."
            return
        }
        let ids = (taskItems ?? []).map(\.itemId)
        guard !ids.isEmpty else {
            contentsStatusMessage = "No task inventory items to copy."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyTaskInventory(
                localId: object.localId,
                destinationFolderId: rootId,
                itemIds: ids
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied \(ids.count) \(ids.count == 1 ? "item" : "items") to Inventory."
                : "Could not copy contents from \(objectTitle)."
        }
    }

    private func handleCopyAndWear() {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copy & Wear is not available in this build yet."
            return
        }
        let ids = (taskItems ?? []).map(\.itemId)
        guard !ids.isEmpty else {
            contentsStatusMessage = "No task inventory items to copy and wear."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyAndWearTaskInventory(
                localId: object.localId,
                objectName: objectTitle,
                itemIds: ids
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied and wore items from \(objectTitle)."
                : "Could not copy and wear items from \(objectTitle)."
        }
    }

    private func handleCopySingleItem(_ item: ShoppingTaskItem) {
        guard capabilities.taskInventory else {
            contentsStatusMessage = "Copying \(item.name) to Inventory is not available in this build yet."
            return
        }
        guard let rootId = commerceInventoryStore.inventorySnapshot.rootId else {
            contentsStatusMessage = "Inventory root folder is not loaded yet."
            return
        }
        copyBusy = true
        Task {
            let ok = await commerceInventoryStore.copyTaskInventory(
                localId: object.localId,
                destinationFolderId: rootId,
                itemIds: [item.itemId]
            )
            copyBusy = false
            contentsStatusMessage = ok
                ? "Copied \"\(item.name)\" to Inventory."
                : "Could not copy \"\(item.name)\"."
        }
    }

    private func handleRemoveItem(_ item: ShoppingTaskItem) {
        guard canRemoveContents else {
            contentsStatusMessage = "Removing \(item.name) from object contents is not available in this build yet."
            return
        }
        copyBusy = true
        Task {
            let removed = await commerceInventoryStore.removeTaskInventoryItem(
                localId: object.localId,
                itemId: item.itemId
            )
            copyBusy = false
            if removed {
                taskItems?.removeAll { $0.itemId == item.itemId }
                contentsStatusMessage = "Removed \"\(item.name)\" from \(objectTitle)."
            } else {
                contentsStatusMessage = "Could not remove \"\(item.name)\"."
            }
        }
    }

    private func handleAddInventoryItem(_ item: InventoryItemInfo) {
        guard canInsertContents else {
            contentsStatusMessage = "Adding items to object contents is not available in this build yet."
            return
        }
        copyBusy = true
        Task {
            let inserted = await commerceInventoryStore.insertTaskInventoryItem(
                localId: object.localId,
                itemId: item.id
            )
            if inserted {
                taskItems = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? taskItems
                contentsStatusMessage = "Added \"\(item.name)\" to \(objectTitle)."
            } else {
                contentsStatusMessage = "Could not add \"\(item.name)\" to \(objectTitle)."
            }
            copyBusy = false
        }
    }

    private func handleCreateNewScript() {
        guard canCreateObjectScript else {
            contentsStatusMessage = "Creating scripts inside object contents is not available in this build yet."
            return
        }
        let existingIds = Set((taskItems ?? []).map(\.itemId))
        copyBusy = true
        Task {
            let created = await commerceInventoryStore.createTaskScript(localId: object.localId)
            if created {
                let refreshed = await commerceInventoryStore.loadTaskInventory(localId: object.localId) ?? []
                taskItems = refreshed
                contentsStatusMessage = "Created a new script in \(objectTitle)."
                if let newScript = refreshed.first(where: { $0.isScript && !existingIds.contains($0.itemId) })
                    ?? refreshed.last(where: \.isScript) {
                    editingScriptTarget = .objectScript(
                        localId: object.localId,
                        objectName: objectTitle,
                        item: newScript
                    )
                }
            } else {
                contentsStatusMessage = "Could not create a new script in \(objectTitle)."
            }
            copyBusy = false
        }
    }

    private func handleOpenTaskItem(_ item: ShoppingTaskItem) {
        if item.isScript {
            editingScriptTarget = .objectScript(
                localId: object.localId,
                objectName: objectTitle,
                item: item
            )
            return
        }
        if item.isNotecard {
            readingContainedNotecard = item
            containedNotecardBody = nil
            containedNotecardError = nil
            guard let assetId = item.assetId else {
                containedNotecardLoading = false
                containedNotecardError = "This contained notecard has no readable asset ID."
                return
            }
            containedNotecardLoading = true
            commerceInventoryStore.fetchNotecardText(assetId: assetId) { body, error in
                Task { @MainActor in
                    containedNotecardLoading = false
                    if let error {
                        containedNotecardError = error.localizedDescription
                    } else {
                        containedNotecardBody = body ?? ""
                    }
                }
            }
        }
    }
}

/// Compact picker sheet for selecting an inventory item to insert into a rezzed object's contents.
private struct ContentsInventoryItemPickerSheet: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    let objectTitle: String
    let onSelect: (InventoryItemInfo) -> Void
    let onDismiss: () -> Void

    @State private var searchQuery = ""

    private var matchingItems: [InventoryItemInfo] {
        let allItems = commerceInventoryStore.inventorySnapshot.items.values.flatMap { $0 }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = trimmed.isEmpty
            ? allItems
            : allItems.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
        return filtered.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            if matchingItems.isEmpty {
                Text(L10n.Shell.Ui.noMatchingInventoryItems.key)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(matchingItems) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: ObjectBuySheetLogic.taskItemSymbol(assetType: item.assetType))
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .linkpointFont(.body)
                                    .lineLimit(1)
                                Text(InventoryActionLogic.assetTypeLabel(item.assetType))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("contents_picker_item")
                }
            }
        }
        .linkpointFormSurface()
        .searchable(text: $searchQuery, prompt: "Search Inventory")
        .linkpointSheetChrome(
            title: L10n.Shell.Ui.addToObject.formatted(in: locale, ["name": objectTitle]),
            dismissLabel: L10n.Common.cancel,
            dismissPlacement: .cancellationAction,
            onDismiss: onDismiss
        )
    }
}

/// Shared host for the `objects` docked panel and `MoreScreen.objects`:
/// lists live nearby objects from `CommerceInventoryStore` with resolved
/// names/sale metadata and launches `ObjectInteractionSheetView`.
struct DockedObjectsPanelHost: View {
    var showCloseButton: Bool = false
    var showsDoneButton: Bool = false
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    @State private var statusMessage: String?

    var body: some View {
        List {
            Section {
                if objects.isEmpty {
                    Text(L10n.Shell.Docked.noNearbyObjectsRefresh.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(objects) { object in
                        let cached = commerceInventoryStore.objectPropertiesByLocalId[object.localId]
                        let displayName = cached?.displayName ?? object.displayName
                        let salePrice = cached?.salePrice ?? object.salePrice
                        let isForSale = (cached?.isForSale ?? (object.saleType > 0))
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(displayName)
                                        .linkpointFont(.body)
                                        .fontWeight(.semibold)
                                    if let owner = cached?.ownerName ?? object.ownerName, !owner.isEmpty {
                                        Text(
                                            L10n.Shell.Docked.ownerWithName.formatted(
                                                in: locale,
                                                values: ["name": owner]
                                            )
                                        )
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if isForSale {
                                    Text(ObjectBuySheetLogic.priceFormatted(price: salePrice))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(Color.accentColor)
                                } else if object.isAvatar {
                                    Text(L10n.Shell.Docked.avatar.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                } else if object.isAnimeshRoot {
                                    Text(L10n.Shell.Docked.filterAnimesh.key)
                                        .linkpointFont(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            HStack(spacing: 8) {
                                Button(L10n.Shell.Docked.touch.key) {
                                    commerceInventoryStore.touchObject(localId: object.localId)
                                    statusMessage = L10n.Shell.Typed.Status.areaSearchTouched.formatted(in: locale, ["name": displayName])
                                }
                                .buttonStyle(.bordered)
                                .frame(minHeight: 44)

                                Button(L10n.Shell.Docked.inspect.key) {
                                    inspectedObject = object
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(minHeight: 44)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text(L10n.Shell.Docked.nearbyObjects.key)
                    .accessibilityAddTraits(.isHeader)
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(statusMessage)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            if showCloseButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            } else if showsDoneButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Common.done.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.Shell.Docked.refresh.key) {
                    objects = commerceInventoryStore.nearbyObjects()
                    commerceInventoryStore.refreshLindenBalance()
                    commerceInventoryStore.startObjectPropertiesPrefetch(for: objects)
                }
                .frame(minHeight: 44)
            }
        }
        .onAppear {
            objects = commerceInventoryStore.nearbyObjects()
            commerceInventoryStore.startObjectPropertiesPrefetch(for: objects)
        }
        .onDisappear {
            commerceInventoryStore.cancelObjectPropertiesPrefetch()
        }
        .sheet(item: $inspectedObject) { object in
            ObjectInteractionSheetView(object: object)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.filterObjects,
            presentationContext: .dockedPanel
        )
        .accessibilityIdentifier("objects_panel_view")
    }
}

// MARK: - Area Search (`area_search`)

/// Shared host for `area_search` docked panel and `MoreScreen.areaSearch`:
/// filters live nearby objects by name, creator, owner, local ID, UUID, or kind,
/// and opens `ObjectInteractionSheetView`.
struct DockedAreaSearchPanelHost: View {
    var showCloseButton: Bool = false
    var showsDoneButton: Bool = false
    @Environment(\.locale) private var locale
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(NavigationCoordinator.self) private var navigationCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var queryText = ""
    @State private var kindFilter: AreaSearchKindFilter = .all
    @State private var rangeFilter: AreaSearchRangeFilter = AreaSearchRangeModel.defaultRangeFilter
    @State private var forSaleOnly = false
    @State private var permissionFilter = AreaSearchPermissionFilter.none
    @State private var minPriceText = ""
    @State private var maxPriceText = ""
    @State private var minDistanceText = ""
    @State private var maxDistanceText = ""
    @State private var sortOption: AreaSearchSortOption = .distance
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    @State private var buyTargetObject: TextModeObject?
    @State private var pendingDeleteObject: TextModeObject?
    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var showingSpendGuardrails = false
    @State private var teleportStatusBanner: String?
    var onClose: (() -> Void)?

    private var selfPosition: (x: Double, y: Double, z: Double)? {
        teleportStore.minimapSnapshot?.selfPosition
    }

    private var currentRegionName: String {
        if let name = teleportStore.minimapSnapshot?.regionName, !name.isEmpty {
            return name
        }
        if case .connected(let session) = lifecycleStore.state,
           let name = session.regionName, !name.isEmpty {
            return name
        }
        return ""
    }

    private var isRlvaTeleportAllowed: Bool {
        !commerceInventoryStore.rlvaRestrictions.isRestricted("tploc")
    }

    private var parsedMinPrice: Int? {
        let trimmed = minPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed), value >= 0 else { return nil }
        return value
    }

    private var parsedMaxPrice: Int? {
        let trimmed = maxPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Int(trimmed), value >= 0 else { return nil }
        return value
    }

    private var parsedDistanceBounds: AreaSearchDistanceBounds {
        let minVal = Double(minDistanceText.trimmingCharacters(in: .whitespacesAndNewlines))
        let maxVal = Double(maxDistanceText.trimmingCharacters(in: .whitespacesAndNewlines))
        return AreaSearchDistanceBounds(
            minMetres: minVal.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil },
            maxMetres: maxVal.flatMap { ($0.isFinite && $0 >= 0) ? $0 : nil }
        )
    }

    private var filteredObjects: [TextModeObject] {
        let origin = selfPosition
        let bounds = parsedDistanceBounds
        let minPrice = parsedMinPrice
        let maxPrice = parsedMaxPrice
        var entries: [AreaSearchSortEntry<TextModeObject>] = []
        entries.reserveCapacity(objects.count)
        for obj in objects {
            let dist = AreaSearchRangeModel.distanceMetres(
                from: origin,
                to: (x: obj.x, y: obj.y, z: obj.z)
            )
            guard AreaSearchRangeModel.matchesDistance(
                dist,
                filter: rangeFilter,
                customBounds: bounds
            ) else {
                continue
            }
            let meta = commerceInventoryStore.objectPropertiesByLocalId[obj.localId] ?? obj.worldMetadata
            guard AreaSearchFilter.matches(
                query: queryText,
                kind: kindFilter,
                forSaleOnly: forSaleOnly,
                permissions: permissionFilter,
                minPrice: minPrice,
                maxPrice: maxPrice,
                localId: obj.localId,
                fullId: obj.fullId,
                isAvatar: obj.isAvatar,
                isAnimeshRoot: obj.isAnimeshRoot,
                metadata: meta
            ) else {
                continue
            }
            let displayName = meta?.displayName ?? obj.displayName
            let isForSale = meta?.isForSale ?? (obj.saleType > 0)
            let salePrice = meta?.salePrice ?? obj.salePrice
            let ownerName = meta?.ownerName ?? obj.ownerName
            entries.append(AreaSearchSortEntry(
                payload: obj,
                localId: obj.localId,
                displayName: displayName,
                distanceMetres: dist,
                isForSale: isForSale,
                salePrice: salePrice,
                ownerName: ownerName
            ))
        }
        return AreaSearchFilter.sort(entries, by: sortOption).map(\.payload)
    }

    var body: some View {
        List {
            if let banner = teleportStatusBanner, !banner.isEmpty {
                Section {
                    Text(banner)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(banner)
                }
            }
            filterSection
            resultsSection
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar { areaSearchToolbar }
        .onAppear {
            objects = commerceInventoryStore.nearbyObjects()
            commerceInventoryStore.startObjectPropertiesPrefetch(for: objects)
            reloadAreaSearchSpendGuardrails()
        }
        .onDisappear {
            commerceInventoryStore.cancelObjectPropertiesPrefetch()
        }
        .sheet(item: $inspectedObject) { object in
            ObjectInteractionSheetView(object: object)
        }
        .sheet(item: $buyTargetObject) { object in
            areaSearchBuySheet(for: object)
        }
        .sheet(
            isPresented: $showingSpendGuardrails,
            onDismiss: { reloadAreaSearchSpendGuardrails() },
            content: { LindenSpendGuardrailsSettingsView() }
        )
        .alert(
            L10n.Shell.Docked.deleteInWorldObjectTitle.key,
            isPresented: Binding(
                get: { pendingDeleteObject != nil },
                set: { if !$0 { pendingDeleteObject = nil } }
            ),
            presenting: pendingDeleteObject
        ) { target in
            Button(L10n.Shell.Common.delete.key, role: .destructive) {
                executeAreaSearchDelete(target)
                pendingDeleteObject = nil
            }
            Button(L10n.Common.cancel.key, role: .cancel) {
                pendingDeleteObject = nil
            }
        } message: { target in
            let title = resolvedDisplayName(for: target)
            Text(
                L10n.Shell.Docked.deleteInWorldObjectConfirm.formatted(
                    in: locale,
                    values: ["object": title]
                )
            )
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.areaSearch,
            presentationContext: .dockedPanel
        )
        .accessibilityIdentifier("area_search_panel_view")
    }

    // s1338: body split into subviews/computed properties — the single
    // expression exceeded the type-checker's reasonable-time budget
    // (Appetize 49656100983, DockedPanelHostViews.swift:1081).
    private var filterFooterText: String {
        commerceInventoryStore.baseCapabilities.objectProperties
            ? "Searches live object names, descriptions, creators, owners, permissions, and prices across the region."
            : L10n.Shell.Docked.areaFilterFooter.localized(in: locale)
    }

    private var filterSection: some View {
        Section {
            AccessibleLabeledTextField(
                "Search",
                text: $queryText,
                prompt: "Search name, creator, owner, ID, or UUID",
                accessibilityIdentifier: "area_search_query_field"
            )
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)

            AreaSearchRangeFilterBar(selection: $rangeFilter)

            Picker(L10n.Shell.Docked.category.key, selection: $kindFilter) {
                ForEach(AreaSearchKindFilter.allCases, id: \.self) { kind in
                    Text(kind.labelKey.key).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)

            Picker(L10n.Shell.Docked.areaSortBy.key, selection: $sortOption) {
                ForEach(AreaSearchSortOption.allCases) { option in
                    Text(option.labelKey.key).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityIdentifier("area_search_sort_picker")

            permissionFilterBar
            boundsFilterRows

            AccessibleSwitchRow(
                title: L10n.Shell.Docked.forSaleOnly.localized(in: locale),
                isOn: $forSaleOnly,
                accessibilityIdentifier: "area_search_for_sale_toggle"
            )
        } header: {
            Text(L10n.Shell.Docked.areaFilter.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(filterFooterText)
                .linkpointFont(.footnote)
        }
    }

    private var permissionFilterBar: some View {
        HStack(spacing: 8) {
            permissionChip(
                labelKey: L10n.Shell.Docked.areaPermCopy,
                isSelected: permissionFilter.requireCopy,
                identifier: "area_search_perm_copy"
            ) {
                permissionFilter.requireCopy.toggle()
            }
            permissionChip(
                labelKey: L10n.Shell.Docked.areaPermModify,
                isSelected: permissionFilter.requireModify,
                identifier: "area_search_perm_modify"
            ) {
                permissionFilter.requireModify.toggle()
            }
            permissionChip(
                labelKey: L10n.Shell.Docked.areaPermTransfer,
                isSelected: permissionFilter.requireTransfer,
                identifier: "area_search_perm_transfer"
            ) {
                permissionFilter.requireTransfer.toggle()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Shell.Docked.areaPermissions.localized(in: locale))
    }

    private func permissionChip(
        labelKey: L10nKey,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(labelKey.key)
                .linkpointFont(.caption)
                .fontWeight(isSelected ? .semibold : .regular)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    isSelected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            isSelected ? Color.accentColor : Color.secondary.opacity(0.30),
                            lineWidth: isSelected ? 1.5 : 1
                        )
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }

    private var boundsFilterRows: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMinPrice.localized(in: locale),
                    text: $minPriceText,
                    prompt: "0",
                    accessibilityIdentifier: "area_search_min_price_field"
                )
                .keyboardType(.numberPad)
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMaxPrice.localized(in: locale),
                    text: $maxPriceText,
                    prompt: "1000",
                    accessibilityIdentifier: "area_search_max_price_field"
                )
                .keyboardType(.numberPad)
            }
            HStack(spacing: 8) {
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMinDistance.localized(in: locale),
                    text: $minDistanceText,
                    prompt: "0",
                    accessibilityIdentifier: "area_search_min_distance_field"
                )
                .keyboardType(.decimalPad)
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMaxDistance.localized(in: locale),
                    text: $maxDistanceText,
                    prompt: "256",
                    accessibilityIdentifier: "area_search_max_distance_field"
                )
                .keyboardType(.decimalPad)
            }
        }
    }

    private var emptyResultsKey: LocalizedStringKey {
        objects.isEmpty
            ? L10n.Shell.Docked.noNearbyObjectsLoaded.key
            : L10n.Shell.Docked.noMatchingObjects.key
    }

    private var matchesHeaderText: String {
        AreaSearchRangeModel.formatAreaSearchSubtitle(
            matchCount: filteredObjects.count,
            rangeFilter: rangeFilter
        )
    }

    private var resultsSection: some View {
        Section {
            if filteredObjects.isEmpty {
                Text(emptyResultsKey)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(filteredObjects) { object in
                    objectRow(object)
                }
            }
        } header: {
            Text(matchesHeaderText)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func kindText(for object: TextModeObject) -> String {
        if object.isAvatar {
            return L10n.Shell.Docked.avatar.localized(in: locale)
        }
        if object.isAnimeshRoot {
            return L10n.Shell.Docked.filterAnimesh.localized(in: locale)
        }
        return L10n.Shell.Docked.objectKindSingle.localized(in: locale)
    }

    private func resolvedDisplayName(for object: TextModeObject) -> String {
        commerceInventoryStore.objectPropertiesByLocalId[object.localId]?.displayName ?? object.displayName
    }

    private func reloadAreaSearchSpendGuardrails() {
        spendGuardrailConfig = LindenSpendGuardrailStore.load(
            gridKey: commerceInventoryStore.activeGridKey ?? lifecycleStore.lastGridKey,
            name: lifecycleStore.signedInDisplayName
        )
    }

    private func handleAreaSearchTeleport(
        object: TextModeObject,
        displayName: String,
        availability: AreaSearchTeleportAvailability
    ) {
        if let reason = availability.blockedReason {
            teleportStatusBanner = reason
            return
        }
        guard let x = object.x, let y = object.y, let z = object.z,
              x.isFinite, y.isFinite, z.isFinite else {
            teleportStatusBanner = AreaSearchRangeModel.evaluateTeleportAvailability(
                isLocalAvatar: false,
                isConnected: true,
                isRlvaTeleportAllowed: true,
                hasCoordinates: false
            ).blockedReason
            return
        }
        let regionName = currentRegionName
        guard !regionName.isEmpty else {
            teleportStatusBanner = AreaSearchRangeModel.missingRegionReason
            return
        }
        let coords = AreaSearchRangeModel.formatAreaSearchCoordinates(x: x, y: y, z: z)
        teleportStatusBanner = AreaSearchRangeModel.teleportStartedStatus(
            for: displayName,
            coordinates: coords
        )
        navigationCoordinator.teleport(
            to: .namedRegion(
                regionName: regionName,
                x: Float(x),
                y: Float(y),
                z: Float(z)
            )
        )
    }

    private func handleAreaSearchRowAction(
        _ action: AreaSearchRowActionKind,
        for object: TextModeObject,
        availability: AreaSearchRowActionAvailability
    ) {
        if let reason = availability.disabledReason(for: action) {
            teleportStatusBanner = reason
            return
        }
        let title = resolvedDisplayName(for: object)
        switch action {
        case .buy:
            reloadAreaSearchSpendGuardrails()
            buyTargetObject = object
        case .take:
            Task {
                let taken = await commerceInventoryStore.takeObject(localId: object.localId)
                if taken {
                    objects = commerceInventoryStore.nearbyObjects()
                    teleportStatusBanner = L10n.Shell.Docked.tookName.formatted(
                        in: locale,
                        values: ["name": title]
                    )
                } else {
                    teleportStatusBanner = L10n.Shell.Docked.couldNotTakeName.formatted(
                        in: locale,
                        values: ["name": title]
                    )
                }
            }
        case .takeCopy:
            Task {
                let copied = await commerceInventoryStore.takeObjectCopy(localId: object.localId)
                if copied {
                    teleportStatusBanner = L10n.Shell.Docked.tookCopyName.formatted(
                        in: locale,
                        values: ["name": title]
                    )
                } else {
                    teleportStatusBanner = L10n.Shell.Docked.couldNotTakeCopyName.formatted(
                        in: locale,
                        values: ["name": title]
                    )
                }
            }
        case .delete:
            pendingDeleteObject = object
        }
    }

    private func executeAreaSearchDelete(_ object: TextModeObject) {
        let title = resolvedDisplayName(for: object)
        Task {
            let deleted = await commerceInventoryStore.deleteObject(localId: object.localId)
            if deleted {
                objects = commerceInventoryStore.nearbyObjects()
                teleportStatusBanner = "Deleted \(title)."
            } else {
                teleportStatusBanner = "Could not delete \(title)."
            }
        }
    }

    private func areaSearchBuySheet(for object: TextModeObject) -> some View {
        let cached = commerceInventoryStore.objectPropertiesByLocalId[object.localId]
        let title = cached?.displayName ?? object.displayName
        let saleType = cached?.saleType ?? object.saleType
        let salePrice = cached?.salePrice ?? object.salePrice
        let objectUUID = object.fullId.flatMap(UUID.init(uuidString:))
        return ObjectBuySheetView(
            objectName: title,
            saleType: saleType,
            saleTypeLabel: ObjectBuySheetLogic.saleTypeLabel(for: saleType),
            salePrice: salePrice,
            balance: commerceInventoryStore.lindenBalance,
            contents: commerceInventoryStore.taskInventoryContents(localId: object.localId) ?? [],
            buyCurrencyURL: commerceInventoryStore.buyCurrencyUrl?.absoluteString,
            objectId: objectUUID,
            spendGuardrailConfig: spendGuardrailConfig,
            spendGuardrailLedger: commerceInventoryStore.spendGuardrailLedger,
            onOpenSpendGuardrails: {
                showingSpendGuardrails = true
            },
            onAppearRequest: {
                reloadAreaSearchSpendGuardrails()
                commerceInventoryStore.refreshLindenBalance()
            },
            onRefreshBalance: {
                commerceInventoryStore.refreshLindenBalance()
            },
            onConfirmBuy: {
                if let objectUUID {
                    return await commerceInventoryStore.buyObject(
                        objectId: objectUUID,
                        localId: object.localId,
                        saleType: saleType,
                        salePrice: salePrice,
                        objectName: title
                    )
                }
                return await commerceInventoryStore.buyObject(
                    localId: object.localId,
                    saleType: saleType,
                    salePrice: salePrice
                )
            },
            onPurchased: { message in
                teleportStatusBanner = message
                buyTargetObject = nil
            },
            onDismiss: {
                buyTargetObject = nil
            }
        )
    }

    private func objectRow(_ object: TextModeObject) -> some View {
        let cached = commerceInventoryStore.objectPropertiesByLocalId[object.localId]
        let displayName = cached?.displayName ?? object.displayName
        let ownerName = cached?.ownerName ?? object.ownerName
        let isForSale = cached?.isForSale ?? (object.saleType > 0)
        let salePrice = cached?.salePrice ?? object.salePrice
        let secondaryText: String? = {
            if let ownerName, !ownerName.isEmpty {
                return L10n.Shell.Docked.ownerWithName.formatted(
                    in: locale,
                    values: ["name": ownerName]
                )
            }
            if let fullId = object.fullId, !fullId.isEmpty {
                return fullId
            }
            return nil
        }()
        let distance = AreaSearchRangeModel.distanceMetres(
            from: selfPosition,
            to: (x: object.x, y: object.y, z: object.z)
        )
        let distanceAndCoordinates = AreaSearchRangeModel.formatDistanceAndCoordinates(
            distanceMetres: distance,
            x: object.x,
            y: object.y,
            z: object.z
        )
        let badgeText = isForSale
            ? ObjectBuySheetLogic.priceFormatted(price: salePrice)
            : kindText(for: object)
        let hasCoords = object.x != nil && object.y != nil && object.z != nil
        let isLocal = AreaSearchRangeModel.isLocalAvatar(
            object: object,
            localAgentId: lifecycleStore.selfId
        )
        let availability = AreaSearchRangeModel.evaluateTeleportAvailability(
            isLocalAvatar: isLocal,
            isConnected: lifecycleStore.hasLiveSession,
            isRlvaTeleportAllowed: isRlvaTeleportAllowed,
            hasCoordinates: hasCoords
        )
        let caps = commerceInventoryStore.baseCapabilities
        let rowActions = AreaSearchRowActionAvailability(
            isConnected: lifecycleStore.hasLiveSession,
            isAvatar: object.isAvatar,
            isForSale: isForSale,
            canBuyCapability: commerceInventoryStore.canPreviewObjectPurchase || caps.buyObject,
            canTakeCapability: caps.takeObject,
            canTakeCopyCapability: caps.takeObjectCopy,
            canDeleteCapability: caps.deleteObject
        )
        return AreaSearchResultRowView(
            displayName: displayName,
            secondaryText: secondaryText,
            distanceAndCoordinates: distanceAndCoordinates,
            badgeText: badgeText,
            isForSale: isForSale,
            teleportAvailability: availability,
            actionAvailability: rowActions,
            onInspect: {
                inspectedObject = object
            },
            onTeleport: {
                handleAreaSearchTeleport(
                    object: object,
                    displayName: displayName,
                    availability: availability
                )
            },
            onBuy: {
                handleAreaSearchRowAction(.buy, for: object, availability: rowActions)
            },
            onTake: {
                handleAreaSearchRowAction(.take, for: object, availability: rowActions)
            },
            onTakeCopy: {
                handleAreaSearchRowAction(.takeCopy, for: object, availability: rowActions)
            },
            onDelete: {
                handleAreaSearchRowAction(.delete, for: object, availability: rowActions)
            }
        )
    }

    // s1345: toolbar split into close/refresh items with the
    // close label/action precomputed — the if/else-if chain of
    // ToolbarItems exceeded the type-checker's reasonable-time
    // budget (Appetize 49679503082, DockedPanelHostViews:1230).
    private var showsAreaSearchClose: Bool {
        onClose != nil || showCloseButton || showsDoneButton
    }

    private var areaSearchCloseLabel: LocalizedStringKey {
        if onClose != nil || showCloseButton {
            return L10n.Common.close.key
        }
        return L10n.Shell.Common.done.key
    }

    private var areaSearchCloseMinHeight: CGFloat {
        onClose != nil ? 48 : 44
    }

    private func performAreaSearchClose() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }

    @ToolbarContentBuilder
    private var areaSearchCloseItem: some ToolbarContent {
        if showsAreaSearchClose {
            ToolbarItem(placement: .cancellationAction) {
                Button(areaSearchCloseLabel) { performAreaSearchClose() }
                    .frame(minHeight: areaSearchCloseMinHeight)
            }
        }
    }

    @ToolbarContentBuilder
    private var areaSearchRefreshItem: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button(L10n.Shell.Docked.refresh.key) {
                objects = commerceInventoryStore.nearbyObjects()
                commerceInventoryStore.startObjectPropertiesPrefetch(for: objects)
            }
            .frame(minHeight: 44)
        }
    }

    @ToolbarContentBuilder
    private var areaSearchToolbar: some ToolbarContent {
        areaSearchCloseItem
        areaSearchRefreshItem
    }
}

// MARK: - Parcel (`parcel`)

/// Docked host for `parcel`: embeds `ParcelInfoView` directly so docked and
/// navigation parcel screens share identical live editing, audio playback,
/// and `ParcelAdminGatingPolicy` controls.
struct DockedParcelPanelHost: View {
    let session: ConnectedSession

    var body: some View {
        ParcelInfoView()
    }
}

// MARK: - Poser (`poser`)

/// Docked host for `poser`: interactive client-side local self-avatar poser
/// with joint selection, Pitch/Yaw/Roll sliders, pose presets, reset controls,
/// live binary `.anim` v1.0 publishing via `NewFileAgentInventoryClient`, and
/// live animation playback/stop via `SessionBridge`.
struct DockedPoserPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.locale) private var locale
    @State private var selectedJoint: SelfPoserJoint = .mHead
    @State private var poseName: String = ""
    @State private var posePriority: Int = 4
    @State private var loopPose: Bool = true
    @State private var showingPublishConfirmSheet: Bool = false
    @State private var statusMessage: String?
    var onClose: (() -> Void)?

    private var minTouchTarget: CGFloat {
        CGFloat(BodyShapeEditorPolicy.minTouchTargetPt)
    }

    private var resolvedPoseName: String {
        let trimmed = poseName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let preset = cameraDirectorStore.activeSelfPoserPreset, preset != .neutral {
            return presetLabel(preset).localized(in: locale)
        }
        return L10n.Shell.Docked.poserPoseNamePlaceholder.localized(in: locale)
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    Image(systemName: "person.crop.circle.badge.checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Docked.poserLivePublishBadge.key)
                        .linkpointFont(.footnote)
                        .fontWeight(.semibold)
                }
                .frame(minHeight: minTouchTarget, alignment: .leading)
                .accessibilityIdentifier("poser_local_preview_badge")
                LabeledContent(
                    L10n.Shell.Docked.skinningDistance.key,
                    value: "\(Int(PoseRiggedUnifyPolicy.avatarSkinDistance)) m"
                )
                LabeledContent(
                    L10n.Shell.Docked.overrideScope.key,
                    value: L10n.Shell.Docked.selfAvatarOnly.localized(in: locale)
                )
                if let activeName = cameraDirectorStore.activePublishedPoseName,
                   cameraDirectorStore.activePublishedPoseAssetId != nil {
                    Text(
                        L10n.Shell.Docked.poserLivePoseActive.formatted(
                            in: locale,
                            ["name": activeName]
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("poser_live_pose_active_status")
                }
            } header: {
                Text(L10n.Shell.Docked.posePipeline.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SelfPoserPreset.allCases) { preset in
                            let isSelected = cameraDirectorStore.activeSelfPoserPreset == preset
                            Button {
                                cameraDirectorStore.applySelfPoserPreset(preset)
                            } label: {
                                Text(presetLabel(preset).key)
                                    .linkpointFont(.subheadline)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .tint(isSelected ? .accentColor : .secondary)
                            .accessibilityIdentifier("poser_preset_\(preset.rawValue)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(L10n.Shell.Docked.poserPresets.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(SelfPoserJoint.allCases) { joint in
                            let isSelected = selectedJoint == joint
                            Button {
                                selectedJoint = joint
                            } label: {
                                Text(jointLabel(joint).key)
                                    .linkpointFont(.subheadline)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: minTouchTarget)
                            }
                            .buttonStyle(.bordered)
                            .tint(isSelected ? .accentColor : .secondary)
                            .accessibilityIdentifier("poser_joint_\(joint.rawValue)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(L10n.Shell.Docked.poserJointSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                poserAxisRow(
                    label: L10n.Shell.Docked.poserPitch,
                    value: pitchBinding(for: selectedJoint),
                    identifier: "poser_slider_pitch"
                )
                poserAxisRow(
                    label: L10n.Shell.Docked.poserYaw,
                    value: yawBinding(for: selectedJoint),
                    identifier: "poser_slider_yaw"
                )
                poserAxisRow(
                    label: L10n.Shell.Docked.poserRoll,
                    value: rollBinding(for: selectedJoint),
                    identifier: "poser_slider_roll"
                )

                HStack(spacing: 12) {
                    Button(L10n.Shell.Docked.poserResetJoint.key) {
                        cameraDirectorStore.resetSelfPoserBone(selectedJoint.rawValue)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    .disabled(cameraDirectorStore.selfPoserAngles(for: selectedJoint.rawValue).isZero)
                    .accessibilityIdentifier("poser_reset_joint_button")

                    Button(L10n.Shell.Docked.poserResetAll.key, role: .destructive) {
                        cameraDirectorStore.resetAllSelfPoserOverrides()
                        statusMessage = L10n.Shell.Docked.poserResetAllDone.localized(in: locale)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    .disabled(!cameraDirectorStore.hasActiveSelfPoserOverrides)
                    .accessibilityIdentifier("poser_reset_all_button")
                }
            } header: {
                Text(L10n.Shell.Docked.poserRotationSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                TextField(
                    L10n.Shell.Docked.poserPoseNamePlaceholder.localized(in: locale),
                    text: $poseName
                )
                .linkpointFont(.body)
                .frame(minHeight: minTouchTarget)
                .accessibilityLabel(L10n.Shell.Docked.poserPoseNameLabel.localized(in: locale))
                .accessibilityIdentifier("poser_pose_name_field")

                Picker(
                    L10n.Shell.Docked.poserPriorityLabel.localized(in: locale),
                    selection: $posePriority
                ) {
                    ForEach(PoserAnimEncoder.minPriority ... PoserAnimEncoder.maxPriority, id: \.self) { level in
                        Text("\(level)").tag(level)
                    }
                }
                .frame(minHeight: minTouchTarget)
                .accessibilityIdentifier("poser_priority_picker")

                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.poserLoopToggle.localized(in: locale),
                    isOn: $loopPose,
                    accessibilityIdentifier: "poser_loop_toggle"
                )

                Button {
                    requestPublishLivePoseQuote()
                } label: {
                    let isBusy = cameraDirectorStore.livePoserPublishPhase.isBusy
                    HStack(spacing: 8) {
                        if isBusy {
                            ProgressView()
                        }
                        Text(
                            cameraDirectorStore.livePoserPublishPhase == .quoting
                                ? L10n.Shell.Docked.poserQuotingFee.localized(in: locale)
                                : L10n.Shell.Docked.poserPublishLiveButton.localized(in: locale)
                        )
                        .linkpointFont(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(
                    !cameraDirectorStore.hasActiveSelfPoserOverrides
                        || cameraDirectorStore.livePoserPublishPhase.isBusy
                )
                .accessibilityIdentifier("poser_publish_live_button")
            } header: {
                Text(L10n.Shell.Docked.poserLivePublishSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if let activeAssetId = cameraDirectorStore.activePublishedPoseAssetId {
                    Button(L10n.Shell.Docked.poserStopLivePose.key, role: .destructive) {
                        commerceInventoryStore.stopAnimation(id: activeAssetId.uuidString)
                        cameraDirectorStore.clearActivePublishedPose()
                        cameraDirectorStore.resetAllSelfPoserOverrides()
                        statusMessage = L10n.Shell.Docked.poserStoppedLivePose.localized(in: locale)
                    }
                    .buttonStyle(.bordered)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    .accessibilityIdentifier("poser_stop_live_pose_button")
                }

                Button(L10n.Shell.Docked.stopAllAnimations.key) {
                    commerceInventoryStore.stopAllAnimations()
                    cameraDirectorStore.clearActivePublishedPose()
                    statusMessage = L10n.Shell.Docked.stoppedAllAnimations.localized(in: locale)
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, minHeight: 48)
                .accessibilityIdentifier("poser_stop_all_animations_button")
            } header: {
                Text(L10n.Shell.Docked.liveControls.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Docked.poserPublishFooter.key)
                    .linkpointFont(.footnote)
                    .accessibilityIdentifier("poser_local_preview_footer")
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(statusMessage)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.poserTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            showsDismissButton: onClose != nil,
            onDismiss: onClose
        )
        .sheet(isPresented: $showingPublishConfirmSheet) {
            if let quote = cameraDirectorStore.pendingLivePoseQuote,
               let payload = cameraDirectorStore.pendingLivePosePayload,
               let stagedName = cameraDirectorStore.pendingLivePoseName {
                PublishLivePoseConfirmationSheet(
                    quote: quote,
                    payload: payload,
                    poseName: stagedName,
                    onPublished: { assetId, publishedName in
                        if let previousId = cameraDirectorStore.activePublishedPoseAssetId,
                           previousId != assetId {
                            commerceInventoryStore.stopAnimation(id: previousId.uuidString)
                        }
                        cameraDirectorStore.markLivePosePublished(assetId: assetId, poseName: publishedName)
                        commerceInventoryStore.startAnimation(id: assetId.uuidString)
                        statusMessage = L10n.Shell.Docked.poserPublishSuccess.formatted(
                            in: locale,
                            ["name": publishedName]
                        )
                        showingPublishConfirmSheet = false
                    },
                    onCancel: {
                        cameraDirectorStore.cancelPendingLivePoseQuote()
                        showingPublishConfirmSheet = false
                    }
                )
            }
        }
    }

    private func requestPublishLivePoseQuote() {
        guard cameraDirectorStore.hasActiveSelfPoserOverrides else {
            statusMessage = L10n.Shell.Docked.poserPublishEmptyError.localized(in: locale)
            return
        }
        let targetName = resolvedPoseName
        let options = PoserAnimOptions(
            priority: posePriority,
            duration: 1.0,
            loop: loopPose,
            easeIn: 0.3,
            easeOut: 0.3
        )
        let encodedBytes: Data
        do {
            encodedBytes = try cameraDirectorStore.encodeCurrentSelfPoserAnim(options: options)
        } catch {
            statusMessage = error.localizedDescription
            cameraDirectorStore.markLivePoseFailed(error.localizedDescription)
            return
        }

        cameraDirectorStore.beginLivePoseQuote()
        statusMessage = L10n.Shell.Docked.poserQuotingFee.localized(in: locale)
        Task {
            do {
                let quote = try await commerceInventoryStore.requestAssetUploadQuote(
                    kind: .animation,
                    name: targetName,
                    description: "Linkpoint live avatar pose",
                    fileName: "\(targetName).anim",
                    rawBytes: encodedBytes
                )
                cameraDirectorStore.stageLivePoseQuote(
                    quote,
                    payload: encodedBytes,
                    poseName: targetName
                )
                showingPublishConfirmSheet = true
            } catch {
                cameraDirectorStore.markLivePoseFailed(error.localizedDescription)
                statusMessage = error.localizedDescription
            }
        }
    }

    private func poserAxisRow(
        label: L10nKey,
        value: Binding<Float>,
        identifier: String
    ) -> some View {
        AccessibleLabeledSlider(
            label: label.localized(in: locale),
            value: value,
            range: -90 ... 90,
            unit: .integer,
            accessibilityIdentifier: identifier,
            formattedValueOverride: "\(Int(value.wrappedValue.rounded()))°"
        )
    }

    private func pitchBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserAngles(for: joint.rawValue).pitchDegrees },
            set: { newValue in
                let current = cameraDirectorStore.selfPoserAngles(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBoneRotation(
                    boneName: joint.rawValue,
                    pitchDegrees: newValue,
                    yawDegrees: current.yawDegrees,
                    rollDegrees: current.rollDegrees
                )
            }
        )
    }

    private func yawBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserAngles(for: joint.rawValue).yawDegrees },
            set: { newValue in
                let current = cameraDirectorStore.selfPoserAngles(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBoneRotation(
                    boneName: joint.rawValue,
                    pitchDegrees: current.pitchDegrees,
                    yawDegrees: newValue,
                    rollDegrees: current.rollDegrees
                )
            }
        )
    }

    private func rollBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserAngles(for: joint.rawValue).rollDegrees },
            set: { newValue in
                let current = cameraDirectorStore.selfPoserAngles(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBoneRotation(
                    boneName: joint.rawValue,
                    pitchDegrees: current.pitchDegrees,
                    yawDegrees: current.yawDegrees,
                    rollDegrees: newValue
                )
            }
        )
    }

    private func presetLabel(_ preset: SelfPoserPreset) -> L10nKey {
        switch preset {
        case .neutral: return L10n.Shell.Docked.poserPresetNeutral
        case .wave: return L10n.Shell.Docked.poserPresetWave
        case .heroic: return L10n.Shell.Docked.poserPresetHeroic
        case .relaxed: return L10n.Shell.Docked.poserPresetRelaxed
        case .portrait: return L10n.Shell.Docked.poserPresetPortrait
        }
    }

    private func jointLabel(_ joint: SelfPoserJoint) -> L10nKey {
        switch joint {
        case .mPelvis: return L10n.Shell.Docked.poserJointPelvis
        case .mChest: return L10n.Shell.Docked.poserJointChest
        case .mHead: return L10n.Shell.Docked.poserJointHead
        case .mShoulderLeft: return L10n.Shell.Docked.poserJointShoulderLeft
        case .mShoulderRight: return L10n.Shell.Docked.poserJointShoulderRight
        case .mHipLeft: return L10n.Shell.Docked.poserJointHipLeft
        case .mHipRight: return L10n.Shell.Docked.poserJointHipRight
        case .mFootLeft: return L10n.Shell.Docked.poserJointFootLeft
        case .mFootRight: return L10n.Shell.Docked.poserJointFootRight
        }
    }
}

/// Commerce-confirmed upload sheet for publishing a custom `.anim` v1.0 pose.
private struct PublishLivePoseConfirmationSheet: View {
    let quote: NewFileAgentInventoryQuote
    let payload: Data
    let poseName: String
    let onPublished: (UUID, String) -> Void
    let onCancel: () -> Void

    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var uploading = false
    @State private var errorMessage: String?

    private var dismissalPolicy: CommerceConfirmationPolicy.Dismissal {
        CommerceConfirmationPolicy.dismissal(
            canDismiss: !uploading,
            submitting: uploading,
            isConfirmation: true
        )
    }

    private var ledgerRows: [CommerceConfirmationPolicy.LedgerRow] {
        CommerceConfirmationPolicy.ledgerRows(
            amount: quote.uploadPrice,
            currentBalance: commerceInventoryStore.lindenBalance
        )
    }

    private var formattedPrice: String {
        CommerceConfirmationPolicy.formatSignedLinden(quote.uploadPrice)
    }

    var body: some View {
        List {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(theme.extra.warn.color)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Docked.poserPublishConfirmWarning.key)
                        .linkpointFont(.footnote)
                }
                .padding(.vertical, 4)

                LabeledContent(
                    L10n.Shell.Docked.poserPoseNameLabel.key,
                    value: poseName
                )
                ForEach(ledgerRows, id: \.kind) { row in
                    LabeledContent(ledgerRowLabel(row.kind).key) {
                        Text(row.formatted)
                            .linkpointFont(.body)
                            .foregroundStyle(row.isError ? theme.scheme.error.color : .primary)
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .linkpointFont(.footnote)
                        .foregroundStyle(theme.scheme.error.color)
                        .linkpointPoliteStatus(errorMessage)
                }
            }

            Section {
                Button {
                    confirmUpload()
                } label: {
                    HStack(spacing: 8) {
                        if uploading {
                            ProgressView()
                        }
                        Text(
                            uploading
                                ? L10n.Shell.Docked.poserUploadingPose.localized(in: locale)
                                : L10n.Shell.Docked.poserPublishConfirmButton.formatted(
                                    in: locale,
                                    ["price": formattedPrice]
                                )
                        )
                        .linkpointFont(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled(uploading)
                .accessibilityIdentifier("poser_publish_confirm_button")

                Button(L10n.Common.cancel.key, role: .cancel) {
                    onCancel()
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(!dismissalPolicy.allowsExplicitDismiss)
                .accessibilityIdentifier("poser_publish_cancel_button")
            }
        }
        .frame(
            maxWidth: horizontalSizeClass == .regular
                ? CommerceConfirmationPolicy.regularMaxWidth
                : nil
        )
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.poserPublishConfirmTitle,
            showsDismissButton: false
        )
        .linkpointCommerceConfirmation(
            canDismiss: !uploading,
            submitting: uploading,
            isConfirmation: true,
            onDismissBlocked: {
                errorMessage = L10n.Shell.Docked.poserPublishDismissBlocked.localized(in: locale)
            }
        )
        .accessibilityIdentifier("poser_publish_confirm_sheet")
    }

    private func ledgerRowLabel(_ kind: CommerceLedgerRowKind) -> L10nKey {
        switch kind {
        case .amount:
            return L10n.Shell.Docked.sale
        case .currentBalance:
            return L10n.Shell.Docked.yourBalance
        case .projectedBalance:
            return L10n.Shell.Docked.purchasePreview
        }
    }

    private func confirmUpload() {
        guard !uploading else { return }
        uploading = true
        errorMessage = nil
        cameraDirectorStore.beginLivePoseUpload()
        Task {
            do {
                let completion = try await commerceInventoryStore.confirmAssetUpload(
                    quote: quote,
                    payload: payload
                )
                uploading = false
                onPublished(completion.assetId, poseName)
            } catch {
                uploading = false
                cameraDirectorStore.markLivePoseFailed(error.localizedDescription)
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Photo Tools (`photo_tools`)

/// Docked host for `photo_tools`: binds live camera and rendering settings,
/// launches the viewport's native EEP Environment Studio and Snapshot Preview,
/// and provides live `CameraView`, `DirectorView`, local EEP sky preview
/// controls (`RenderingSettingsStore.applyEepLocalPreview`), and inline sheets.
struct DockedPhotoToolsPanelHost: View {
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var showingCameraSheet = false
    @State private var showingDirectorSheet = false
    @State private var showingEepSheet = false
    @State private var eepSessionState = EepEditorSessionState(environment: .fallback)
    #if canImport(UIKit)
        @State private var showingSnapshotSheet = false
        @State private var capturedSnapshotImage: UIImage?
        @State private var hideHudBeforeSnapshotCapture = false
    #endif

    private var isSessionConnected: Bool {
        if case .connected = lifecycleStore.state { return true }
        return false
    }

    private var activeRegionName: String? {
        if case .connected(let session) = lifecycleStore.state {
            return session.regionName
        }
        return teleportStore.minimapSnapshot?.regionName
    }

    private func syncDockedEepSessionState() {
        let parcel = teleportStore.currentParcel
        eepSessionState.isConnected = isSessionConnected
        eepSessionState.regionName = activeRegionName
        eepSessionState.parcelLocalId = parcel?.localId
        eepSessionState.parcelName = parcel?.displayName
        eepSessionState.rlvaEnabled = commerceInventoryStore.rlvaRestrictions.enabled
        eepSessionState.rlvaCanSetEnvironment = commerceInventoryStore.rlvaRestrictions.canSetEnvironment()
        eepSessionState.supportsInventoryAssetUpload = renderingSettingsStore.baseCapabilities.eepAssetUpload
        let hasExtEnvCap = isSessionConnected && (
            ExtEnvironmentLlsdCodec.validatedCapabilityURL(
                from: lifecycleStore.sessionCapabilities,
                policy: lifecycleStore.endpointSecurityPolicy
            ) != nil || renderingSettingsStore.baseCapabilities.eepGridApply
        )
        eepSessionState.updateGridApplySupport(
            hasExtEnvironmentCapability: hasExtEnvCap,
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
            estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
            isEstateManager: teleportStore.isCurrentRegionEstateManager,
            isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
        )
    }

    private func applyDockedEepToGrid(scope: EepGridApplyScope, draft: EepDraftState) {
        guard !eepSessionState.isWorking else { return }
        eepSessionState.beginGridApply(scope)

        let parcel = teleportStore.currentParcel
        let parcelLocalId = eepSessionState.parcelLocalId ?? parcel?.localId
        let hasDirectExtEnvCap = ExtEnvironmentLlsdCodec.validatedCapabilityURL(
            from: lifecycleStore.sessionCapabilities,
            policy: lifecycleStore.endpointSecurityPolicy
        ) != nil
        if !hasDirectExtEnvCap && renderingSettingsStore.baseCapabilities.eepGridApply {
            Task { @MainActor in
                let result = await renderingSettingsStore.applyEepToGrid(
                    scope: scope,
                    parcelLocalId: parcelLocalId,
                    draft: draft
                )
                switch result {
                case .success(let updated):
                    renderingSettingsStore.clearEepLocalPreview()
                    eepSessionState.completeGridApply(
                        scope: scope,
                        updatedRegionEnvironment: updated
                    )
                case .failure(let error):
                    eepSessionState.failGridApply(
                        scope: scope,
                        message: error.localizedDescription
                    )
                }
            }
            return
        }

        let authority = ParcelAdminAuthorityContext(
            parcel: parcel?.adminParcel,
            selfId: lifecycleStore.selfId,
            groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
            estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
            isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
        )
        let isEstateManager = teleportStore.isCurrentRegionEstateManager
        let hasSession = isSessionConnected
        let parcelName = eepSessionState.parcelName ?? parcel?.displayName
        let regionName = eepSessionState.regionName ?? activeRegionName
        let gateway = LiveExtEnvironmentGateway(
            capabilitiesProvider: { lifecycleStore.sessionCapabilities },
            endpointPolicyProvider: { lifecycleStore.endpointSecurityPolicy },
            onCapabilityGone: { goneUrl in
                lifecycleStore.forgetGoneCapability(
                    ExtEnvironmentLlsdCodec.capabilityKey,
                    matching: goneUrl
                )
            }
        )

        Task { @MainActor in
            let outcome = await gateway.applyEnvironment(
                draft: draft,
                scope: scope,
                parcelLocalId: parcelLocalId,
                parcelName: parcelName,
                regionName: regionName,
                authority: authority,
                isEstateManager: isEstateManager,
                hasSession: hasSession
            )
            switch outcome {
            case .applied(let updated):
                renderingSettingsStore.clearEepLocalPreview()
                eepSessionState.completeGridApply(
                    scope: scope,
                    updatedRegionEnvironment: updated
                )
            case .capabilityGone(let error):
                syncDockedEepSessionState()
                eepSessionState.failGridApply(
                    scope: scope,
                    message: "ExtEnvironment capability is unavailable on this region (HTTP \(error.status)). Local preview and saved presets remain active."
                )
            case .notAuthorized:
                eepSessionState.failGridApply(scope: scope, message: nil)
            case .unavailable(let message), .failed(let message):
                eepSessionState.failGridApply(scope: scope, message: message)
            }
        }
    }

    private func applyQuickSkyPreview(_ preset: QuickSkyPreset) {
        renderingSettingsStore.applyQuickSkyPreset(preset)
        if preset == .region {
            eepSessionState.revert(to: .fallback)
        }
    }

    #if canImport(UIKit)
        @MainActor
        private func captureActiveWindowImage() -> UIImage? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow)
                ?? scenes.flatMap(\.windows).first
            guard let window = keyWindow,
                  window.bounds.width > 0,
                  window.bounds.height > 0 else {
                return nil
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = window.traitCollection.displayScale > 0
                ? window.traitCollection.displayScale
                : PlatformBridge.displayScale
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: window.bounds.size, format: format)
            return renderer.image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
        }
    #endif

    var body: some View {
        List {
            Section {
                Button {
                    if renderingSettingsStore.viewportPhotoToolsAvailable {
                        dismiss()
                        if !renderingSettingsStore.requestOpenEepEnvironmentStudio() {
                            eepSessionState = makeEepSessionState()
                            syncDockedEepSessionState()
                            showingEepSheet = true
                        }
                    } else {
                        eepSessionState = makeEepSessionState()
                        syncDockedEepSessionState()
                        showingEepSheet = true
                    }
                } label: {
                    Label(L10n.Shell.Docked.openEepEnvironmentStudio.key, systemImage: "sun.horizon")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                .accessibilityIdentifier("photo_tools_open_eep_studio_button")

                Button {
                    if renderingSettingsStore.viewportPhotoToolsAvailable {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(150))
                            if !renderingSettingsStore.requestCaptureViewportSnapshot() {
                                #if canImport(UIKit)
                                    capturedSnapshotImage = captureActiveWindowImage()
                                    if UiSoundEventCuePolicy
                                        .effectForSnapshotCapture(
                                            capturedFrame: capturedSnapshotImage != nil
                                        ) != nil {
                                        UiInteractionCuePlayer.shared
                                            .playEffect(
                                                .snapshotShutter,
                                                settings: voiceStore
                                                    .soundAudioSettings
                                            )
                                    }
                                    showingSnapshotSheet = true
                                #endif
                            }
                        }
                    } else {
                        #if canImport(UIKit)
                            capturedSnapshotImage = captureActiveWindowImage()
                            if UiSoundEventCuePolicy
                                .effectForSnapshotCapture(
                                    capturedFrame: capturedSnapshotImage != nil
                                ) != nil {
                                UiInteractionCuePlayer.shared
                                    .playEffect(
                                        .snapshotShutter,
                                        settings: voiceStore
                                            .soundAudioSettings
                                    )
                            }
                            showingSnapshotSheet = true
                        #endif
                    }
                } label: {
                    Label(L10n.Shell.Docked.captureSnapshot.key, systemImage: "camera")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                .accessibilityIdentifier("photo_tools_capture_snapshot_button")
            } header: {
                Text(L10n.Shell.Docked.environmentAndSnapshotTools.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Docked.photoToolsPendingFooter.key)
                    .linkpointFont(.footnote)
            }

            Section {
                LabeledContent(L10n.Shell.Docked.renderBackend.key, value: renderingSettingsStore.renderBackend.label)
                LabeledContent(
                    L10n.Shell.Docked.customCameraPresets.key,
                    value: "\(cameraDirectorStore.cameraPresetSettings.customs.count)"
                )
                LabeledContent(L10n.Shell.Docked.activePreset.key, value: cameraDirectorStore.cameraPresetSettings.activeName)
                LabeledContent(L10n.Shell.Docked.directorTracks.key, value: "\(cameraDirectorStore.directorTrackNames.count)")
                LabeledContent(
                    L10n.Shell.Docked.localSkyPreview.key,
                    value: renderingSettingsStore.eepLocalPreview?.assetName
                        ?? (renderingSettingsStore.quickPrefsSkyPreset == .region
                            ? "Region Default"
                            : renderingSettingsStore.quickPrefsSkyPreset.label)
                )
            } header: {
                Text(L10n.Shell.Docked.captureLightingContext.key)
                    .accessibilityAddTraits(.isHeader)
            }

            depthOfFieldSection
            studioLightSection

            Section {
                Button {
                    showingCameraSheet = true
                } label: {
                    Label(L10n.Shell.Docked.cameraPresets.key, systemImage: "camera")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("photo_tools_open_camera")

                Button {
                    showingDirectorSheet = true
                } label: {
                    Label(L10n.Shell.Docked.directorTimeline.key, systemImage: "film")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("photo_tools_open_director")
            } header: {
                Text(LocalizedStringKey("docked.creator_tools"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ForEach(QuickSkyPreset.allCases, id: \.self) { preset in
                    Button {
                        applyQuickSkyPreview(preset)
                    } label: {
                        HStack {
                            Text(preset.label)
                                .linkpointFont(.body)
                            Spacer()
                            if renderingSettingsStore.quickPrefsSkyPreset == preset {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("photo_tools_sky_\(preset.rawValue)")
                }
            } header: {
                Text(LocalizedStringKey("docked.local_eep_sky_preview"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(LocalizedStringKey("docked.local_eep_sky_preview_footer"))
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .sheet(isPresented: $showingCameraSheet) {
            CameraView()
        }
        .sheet(isPresented: $showingDirectorSheet) {
            DirectorView()
                .linkpointSheetChrome(
                    title: L10n.Shell.AppShell.director,
                    dismissLabel: L10n.Common.close,
                    dismissPlacement: .cancellationAction,
                    onDismiss: { showingDirectorSheet = false }
                )
        }
        .sheet(isPresented: $showingEepSheet) {
            EepEditorDrawerView(
                sessionState: $eepSessionState,
                worldInput: renderingSettingsStore.worldInputController,
                savedPresets: renderingSettingsStore.eepPresets,
                onPreviewLocal: { payload in
                    renderingSettingsStore.applyEepLocalPreview(payload)
                },
                onRevert: {
                    renderingSettingsStore.clearEepLocalPreview()
                    eepSessionState.revert(
                        to: EepEnvironmentSnapshot(
                            regionName: activeRegionName,
                            parcelLocalId: teleportStore.currentParcel?.localId,
                            parcelName: teleportStore.currentParcel?.displayName
                        )
                    )
                },
                onApplyToGrid: { scope, draft in
                    applyDockedEepToGrid(scope: scope, draft: draft)
                },
                onSaveAsset: { draftSnapshot in
                    eepSessionState.isWorking = true
                    eepSessionState.errorMessage = nil
                    eepSessionState.statusMessage = nil
                    Task { @MainActor in
                        defer { eepSessionState.isWorking = false }
                        let result = await renderingSettingsStore.saveEepInventoryAsset(
                            from: draftSnapshot
                        )
                        switch result {
                        case .success:
                            eepSessionState.errorMessage = nil
                            eepSessionState.statusMessage =
                                "Saved \(draftSnapshot.saveTarget.label) \"\(draftSnapshot.resolvedAssetName)\" to Inventory"
                        case .failure(let error):
                            eepSessionState.statusMessage = nil
                            eepSessionState.errorMessage = error.localizedDescription
                        }
                    }
                },
                onSaveLocalPreset: { draftSnapshot in
                    do {
                        let saved = try renderingSettingsStore.saveEepPreset(from: draftSnapshot)
                        eepSessionState.errorMessage = nil
                        eepSessionState.statusMessage =
                            "Saved \(saved.target.label) preset \"\(saved.name)\" locally"
                    } catch {
                        eepSessionState.statusMessage = nil
                        eepSessionState.errorMessage =
                            "Could not save preset locally: \(error.localizedDescription)"
                    }
                },
                onApplyPreset: { preset in
                    _ = renderingSettingsStore.applyEepPreset(
                        preset,
                        to: &eepSessionState
                    )
                },
                onDeletePreset: { preset in
                    do {
                        let removed = try renderingSettingsStore.deleteEepPreset(id: preset.id)
                        eepSessionState.errorMessage = nil
                        eepSessionState.statusMessage =
                            "Deleted \(removed.target.label) preset \"\(removed.name)\""
                    } catch {
                        eepSessionState.statusMessage = nil
                        eepSessionState.errorMessage =
                            "Could not delete preset: \(error.localizedDescription)"
                    }
                },
                onClose: {
                    showingEepSheet = false
                }
            )
            .onChange(of: renderingSettingsStore.baseCapabilities) { _, _ in
                syncDockedEepSessionState()
            }
            .onChange(of: lifecycleStore.sessionCapabilities) { _, _ in
                syncDockedEepSessionState()
            }
            .onChange(of: teleportStore.currentParcel) { _, _ in
                syncDockedEepSessionState()
            }
            .onChange(of: socialChatStore.groupMemberships) { _, _ in
                syncDockedEepSessionState()
            }
            .onChange(of: teleportStore.isCurrentRegionEstateManager) { _, _ in
                syncDockedEepSessionState()
            }
        }
        #if canImport(UIKit)
        .sheet(isPresented: $showingSnapshotSheet) {
            SnapshotPreviewSheetView(
                capturedImage: $capturedSnapshotImage,
                hideHudBeforeCapture: $hideHudBeforeSnapshotCapture,
                isConnected: isSessionConnected,
                uploadCapabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                onRetake: { _ in
                    let frame = captureActiveWindowImage()
                    if UiSoundEventCuePolicy
                        .effectForSnapshotCapture(
                            capturedFrame: frame != nil
                        ) != nil {
                        UiInteractionCuePlayer.shared
                            .playEffect(
                                .snapshotShutter,
                                settings: voiceStore
                                    .soundAudioSettings
                            )
                    }
                    return frame
                }
            )
        }
        #endif
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.photoToolsTitle,
            presentationContext: .dockedPanel
        )
    }

    private var photoToolsThermalResolution: CinematicLookThermalResolution {
        cameraDirectorStore.resolvedCinematicLook.applyingThermalPolicy(
            tier: ThermalHeadroomPolicy.tier(thermalState: ProcessInfo.processInfo.thermalState),
            batterySaverEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
        )
    }

    private var depthOfFieldSection: some View {
        let lookState = cameraDirectorStore.cinematicLookState
        let thermal = photoToolsThermalResolution
        return Section {
            AccessibleSwitchRow(
                title: L10n.Shell.Docked.photoToolsDofTitle.localized(in: locale),
                isOn: Binding(
                    get: { lookState.depthOfFieldEnabled },
                    set: { next in
                        var updated = cameraDirectorStore.cinematicLookState
                        updated.depthOfFieldEnabled = next
                        cameraDirectorStore.updateCinematicLook(updated)
                    }
                ),
                accessibilityIdentifier: "photo_tools_dof_toggle"
            )
            .frame(minHeight: 44)

            if thermal.depthOfFieldThermalCapped {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Docked.photoToolsDofThermalNotice.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44, alignment: .leading)
                .accessibilityIdentifier("photo_tools_dof_thermal_notice")
            }

            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsDofFocusDistance.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.cinematicLookState.focusDistanceMeters },
                    set: { next in
                        var updated = cameraDirectorStore.cinematicLookState
                        updated.focusDistanceMeters = next
                        cameraDirectorStore.updateCinematicLook(updated)
                    }
                ),
                range: 0.5 ... 120.0,
                unit: .meters,
                enabled: lookState.depthOfFieldEnabled,
                accessibilityIdentifier: "photo_tools_dof_focus_slider"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsDofAperture.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.cinematicLookState.fStop },
                    set: { next in
                        var updated = cameraDirectorStore.cinematicLookState
                        updated.fStop = next
                        cameraDirectorStore.updateCinematicLook(updated)
                    }
                ),
                range: 1.4 ... 16.0,
                enabled: lookState.depthOfFieldEnabled,
                accessibilityIdentifier: "photo_tools_dof_fstop_slider",
                valueFormatter: { value in
                    String(format: "f/%.1f", locale: Locale(identifier: "en_US"), value)
                }
            )
        } header: {
            Text(L10n.Shell.Docked.photoToolsDofTitle.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Docked.photoToolsDofFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var studioLightSection: some View {
        let studioLight = cameraDirectorStore.studioLightState
        return Section {
            AccessibleSwitchRow(
                title: L10n.Shell.Docked.photoToolsStudioLightEnable.localized(in: locale),
                isOn: Binding(
                    get: { studioLight.enabled },
                    set: { next in
                        var updated = cameraDirectorStore.studioLightState
                        updated.enabled = next
                        cameraDirectorStore.updateStudioLight(updated)
                    }
                ),
                summary: L10n.Shell.Docked.photoToolsStudioLightSummary.localized(in: locale),
                accessibilityIdentifier: "photo_tools_studio_light_toggle"
            )
            .frame(minHeight: 44)

            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsStudioLightIntensity.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.studioLightState.intensity },
                    set: { next in
                        var updated = cameraDirectorStore.studioLightState
                        updated.intensity = next
                        cameraDirectorStore.updateStudioLight(updated)
                    }
                ),
                range: StudioLightState.minIntensity ... StudioLightState.maxIntensity,
                unit: .multiplier,
                enabled: studioLight.enabled,
                accessibilityIdentifier: "photo_tools_studio_light_intensity_slider"
            )

            AccessibleLabeledSlider(
                label: L10n.Shell.Docked.photoToolsStudioLightColorTemp.localized(in: locale),
                value: Binding(
                    get: { cameraDirectorStore.studioLightState.colorTemperatureKelvin },
                    set: { next in
                        var updated = cameraDirectorStore.studioLightState
                        updated.colorTemperatureKelvin = next
                        cameraDirectorStore.updateStudioLight(updated)
                    }
                ),
                range: StudioLightState.minTemperatureKelvin ... StudioLightState.maxTemperatureKelvin,
                enabled: studioLight.enabled,
                accessibilityIdentifier: "photo_tools_studio_light_temperature_slider",
                valueFormatter: { value in
                    "\(Int(value.rounded())) K"
                }
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(StudioLightPlacementPreset.allCases) { preset in
                        let isSelected = studioLight.placement == preset
                        Button {
                            var updated = cameraDirectorStore.studioLightState
                            updated.placement = preset
                            cameraDirectorStore.updateStudioLight(updated)
                        } label: {
                            Text(preset.label)
                                .linkpointFont(.subheadline)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(isSelected ? .accentColor : .secondary)
                        .disabled(!studioLight.enabled)
                        .accessibilityIdentifier("photo_tools_studio_light_preset_\(preset.rawValue)")
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(L10n.Shell.Docked.photoToolsStudioLightSection.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Docked.photoToolsStudioLightFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private func makeEepSessionState() -> EepEditorSessionState {
        let parcel = teleportStore.currentParcel
        return EepEditorSessionState(
            environment: EepEnvironmentSnapshot(
                regionName: activeRegionName,
                parcelLocalId: parcel?.localId,
                parcelName: parcel?.displayName
            ),
            isConnected: isSessionConnected,
            supportsInventoryAssetUpload: renderingSettingsStore.baseCapabilities.eepAssetUpload
        )
    }
}

// MARK: - Material Editor (`material_editor`)

/// Docked host for `material_editor`: binds live rendering backend,
/// `MaterialBundlePolicy` catalog, and a nearby object selector that opens
/// `BuildStudioSheetView` for Legacy Texture and glTF PBR material editing.
struct DockedMaterialEditorPanelHost: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore

    @State private var objects: [TextModeObject] = []
    @State private var selectedBuildTarget: BuildStudioTarget?

    var body: some View {
        List {
            Section {
                LabeledContent(L10n.Shell.Docked.renderBackend.key, value: renderingSettingsStore.renderBackend.label)
                LabeledContent(L10n.Shell.Docked.filamentPin.key, value: MaterialBundlePolicy.filamentVersion)
                LabeledContent(L10n.Shell.Docked.compiledMetalMaterials.key, value: "\(MaterialBundlePolicy.catalog.count)")
            } header: {
                Text(L10n.Shell.Docked.materialPipeline.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                Button {
                    selectedBuildTarget = BuildStudioTarget(
                        localId: 0,
                        objectId: nil,
                        label: "New Prim",
                        initialFaceIndex: -1,
                        initialTab: .create
                    )
                } label: {
                    Label(L10n.Shell.BuildStudio.createNewPrim.key, systemImage: "plus.cube.fill")
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("material_editor_create_prim_button")
            } header: {
                Text(L10n.Shell.Common.create.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if objects.isEmpty {
                    Text(LocalizedStringKey("docked.objects.empty"))
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(objects) { object in
                        Button {
                            selectedBuildTarget = BuildStudioTarget(
                                localId: object.localId,
                                objectId: object.fullId.flatMap(UUID.init(uuidString:)),
                                label: object.displayName,
                                initialFaceIndex: -1
                            )
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(object.displayName)
                                        .linkpointFont(.body)
                                        .fontWeight(.semibold)
                                    if let fullId = object.fullId, !fullId.isEmpty {
                                        Text(fullId)
                                            .linkpointFont(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(LocalizedStringKey("docked.edit_materials"))
                                    .linkpointFont(.caption)
                                    .foregroundStyle(Color.accentColor)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("material_editor_select_\(object.localId)")
                    }
                }
            } header: {
                Text(LocalizedStringKey("docked.select_nearby_object"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(LocalizedStringKey("docked.material_editor_footer"))
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(L10n.Shell.Docked.refresh.key) {
                    objects = commerceInventoryStore.nearbyObjects()
                }
                .frame(minHeight: 44)
            }
        }
        .onAppear {
            objects = commerceInventoryStore.nearbyObjects()
        }
        .sheet(item: $selectedBuildTarget) { target in
            BuildStudioSheetView(target: target)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.materialEditorTitle,
            presentationContext: .dockedPanel
        )
    }
}

// MARK: - Grid Console (`grid_console`)

/// Docked host for `grid_console`: binds live session/capabilities telemetry
/// and dispatches console commands via `SocialChatStore.runConsoleCommand`.
struct DockedGridConsolePanelHost: View {
    let session: ConnectedSession
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale

    @State private var commandLine = ""
    @State private var outputLines: [String] = []
    @State private var running = false

    var body: some View {
        List {
            Section {
                LabeledContent(
                    L10n.Shell.Docked.region.key,
                    value: session.regionName ?? L10n.Shell.Docked.unknown.localized(in: locale)
                )
                LabeledContent(L10n.Shell.Docked.agent.key, value: session.displayName)
                LabeledContent(L10n.Shell.Docked.capabilities.key, value: "\(commerceInventoryStore.capabilities.count)")
                LabeledContent(
                    L10n.Shell.Docked.connection.key,
                    value: lifecycleStore.hasLiveSession
                        ? L10n.Shell.Docked.connected.localized(in: locale)
                        : L10n.Shell.Docked.disconnected.localized(in: locale)
                )
            } header: {
                Text(L10n.Shell.Docked.sessionTelemetry.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                HStack(spacing: 8) {
                    TextField(L10n.Shell.Docked.enterConsoleCommand.key, text: $commandLine)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.send)
                        .onSubmit { runCommand() }
                        .frame(minHeight: 44)

                    Button(L10n.Shell.Docked.run.key) {
                        runCommand()
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(minWidth: 48, minHeight: 44)
                    .disabled(running || commandLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text(L10n.Shell.Docked.consoleInput.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                if outputLines.isEmpty {
                    Text(L10n.Shell.Docked.runCommandPrompt.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(outputLines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .linkpointMonospacedFont(.footnote)
                    }
                }
            } header: {
                Text(L10n.Shell.Docked.output.key)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.gridConsoleTitle,
            presentationContext: .dockedPanel
        )
    }

    private func runCommand() {
        let trimmed = commandLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !running else { return }
        running = true
        outputLines.append("> \(trimmed)")
        commandLine = ""
        let currentLocale = locale
        socialChatStore.runConsoleCommand(line: trimmed) { summary in
            running = false
            if !summary.outcomeText.isEmpty {
                outputLines.append(summary.outcomeText)
            }
            outputLines.append(contentsOf: summary.logLines)
            if let error = summary.errorText, !error.isEmpty {
                outputLines.append(
                    L10n.Shell.Docked.consoleError.formatted(in: currentLocale, values: ["error": error])
                )
            }
        }
    }
}

// MARK: - Split Cockpit Header & Tab Chrome (Mirror Cycle 548, G-548-1)

/// Reusable docked split-cockpit tab strip and body-padding helper powered by
/// `SplitCockpitHeaderPolicy` (10-pane routing, unread badges, 48 pt targets,
/// and VOICE/OBJECTS 10 pt body padding).
struct DockedSplitCockpitTabBarView: View {
    @Binding var selectedPane: SplitCockpitHeaderPolicy.Pane
    var chatUnread: Int = 0
    var peopleUnread: Int = 0
    var voiceInputs: SplitCockpitHeaderPolicy.VoiceInputs?
    var onOpenVoiceControls: (() -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SplitCockpitHeaderPolicy.Pane.allCases, id: \.self) { pane in
                    let isSelected = pane == selectedPane
                    let badge = SplitCockpitHeaderPolicy.badgePlan(
                        for: pane,
                        chatUnread: chatUnread,
                        peopleUnread: peopleUnread,
                        isSelected: isSelected
                    )
                    Button {
                        selectedPane = pane
                    } label: {
                        HStack(spacing: 6) {
                            Text(pane.label)
                                .linkpointFont(.subheadline)
                                .fontWeight(isSelected ? .semibold : .regular)
                            if SplitCockpitHeaderPolicy.chipHasTrailingBadge(badge),
                               let badgeLabel = badge.label {
                                Text(badgeLabel)
                                    .linkpointFont(.caption2)
                                    .padding(.horizontal, CGFloat(badge.horizontalPadding))
                                    .padding(.vertical, CGFloat(badge.verticalPadding))
                                    .frame(minWidth: CGFloat(badge.minSize), minHeight: CGFloat(badge.minSize))
                                    .background(.tint.opacity(badge.usesSelectedColors ? 0.25 : 0.15), in: Capsule())
                                    .accessibilityIdentifier(badge.identifier)
                                    .accessibilityHidden(badge.pillHiddenFromAccessibility)
                            }
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(pane.tabIdentifier)
                    .accessibilityValue(badge.accessibilityValue ?? "")
                }

                if let voiceInputs, let onOpenVoiceControls {
                    Button(action: onOpenVoiceControls) {
                        Text(SplitCockpitHeaderPolicy.voiceLabel(voiceInputs))
                            .linkpointFont(.subheadline)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 48)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("split_cockpit_header_voice")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    static func contentPadding(for pane: SplitCockpitHeaderPolicy.Pane) -> CGFloat {
        CGFloat(SplitCockpitHeaderPolicy.bodyPadding(for: pane))
    }

    static func destination(for pane: SplitCockpitHeaderPolicy.Pane) -> SplitCockpitHeaderPolicy.Destination {
        SplitCockpitHeaderPolicy.destination(for: pane)
    }
}
