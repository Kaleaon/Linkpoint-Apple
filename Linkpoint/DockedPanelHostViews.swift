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

#if canImport(PhotosUI)
    import PhotosUI
#endif
import simd
import SwiftUI
import UniformTypeIdentifiers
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
                        Label(L10n.Shell.Groups.refreshNotices.key, systemImage: LinkpointIcons.Action.refresh.systemName)
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: 44)
                    .disabled(isLoadingNotices || !lifecycleStore.hasLiveSession)
                    .accessibilityIdentifier("docked_notices_refresh_button")

                    if canComposeAnyNotice {
                        Button {
                            showNoticeComposer = true
                        } label: {
                            Label(L10n.Shell.Groups.newNotice.key, systemImage: LinkpointIcons.Action.renameAnnotate.systemName)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                        .disabled(!lifecycleStore.hasLiveSession)
                        .accessibilityIdentifier("docked_notices_new_notice_button")
                    }

                    Spacer(minLength: 0)
                }
                .linkpointPadding(.vertical, .micro)

                if !lifecycleStore.hasLiveSession {
                    // Mirror cycle 1162: ThemedInline
                    // adoption, docked-notices offline
                    // warning (first of two
                    // DockedPanelHostViews sites, one
                    // per slice). Warning keeps its
                    // assertive announcement via the
                    // adoption plan override, no bottom
                    // action; incumbent default font
                    // .footnote made explicit (host
                    // default is .subheadline);
                    // identifier kept.
                    let offlinePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: .warning,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message:
                            L10n.Shell.Docked.disconnected.localized(in: locale),
                        tone: offlinePlan.tone,
                        announcementOverride:
                            offlinePlan
                            .announcementOverride,
                        font: .footnote
                    )
                    .accessibilityIdentifier("docked_notices_offline_banner")
                } else if let status = socialChatStore.globalNoticeStatus {
                    // Session 2090: ThemedInline
                    // adoption, docked global-notice
                    // status (last DockedPanelHostViews
                    // site). Dynamic role: status maps
                    // to neutral polite, error stays
                    // assertive, no bottom action;
                    // incumbent default font .footnote
                    // made explicit (host default is
                    // .subheadline); identifier kept.
                    let noticePlan =
                        ThemedInlineStatusBannerPolicy
                        .adoptionPlan(
                            for: status.isError
                                ? .error : .status,
                            hasBottomAction: false)
                    ThemedInlineStatusBanner(
                        message: status.message,
                        tone: noticePlan.tone,
                        announcementOverride:
                            noticePlan
                            .announcementOverride,
                        font: .footnote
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

enum ObjectInteractionSheetFocus: Equatable {
    case overview
    case contents
}

/// Shared object interaction sheet mounting `ObjectBuySheetView` and
/// `ContentsActionsView`, reachable from the `objects` docked panel,
/// `MoreScreen.objects` / `MoreScreen.areaSearch`, and `TextModeView`.
struct ObjectInteractionSheetView: View {
    let object: TextModeObject
    var initialFocus: ObjectInteractionSheetFocus = .overview
    var onOpenSharedMedia: ((ObjectMediaSnapshot) -> Void)?
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset

    @State private var metadata: WorldObjectMetadata?
    @State private var taskItems: [ShoppingTaskItem]?
    @State private var showingBuySheet = false
    @State private var showingSpendGuardrails = false
    @State private var spendGuardrailConfig = LindenSpendGuardrailConfig()
    @State private var paymentTarget: PaymentTarget?
    @State private var saleMetadata: ObjectSaleMetadata?
    @State private var loadingMetadata = false
    @State private var actionFeedback: String?
    @State private var showingDeleteConfirm = false
    @State private var abuseReportPrefill: AbuseReportPrefill?
    @State private var objectMediaSnapshot: ObjectMediaSnapshot?
    @State private var presentedSharedMedia: ObjectMediaSnapshot?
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

    private var canModifyInspectedObject: Bool {
        if let ownerId = resolvedOwnerId,
           let selfId = commerceInventoryStore.selfId,
           ownerId != selfId {
            return (resolvedEveryoneMask & ObjectBuySheetLogic.permModify) != 0
        }
        if resolvedOwnerMask != 0 {
            return (resolvedOwnerMask & ObjectBuySheetLogic.permModify) != 0
        }
        return true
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
        ObjectSaleTypeLabels.localized(in: locale).label(for: resolvedSaleType)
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

    @ViewBuilder
    private var contentsSection: some View {
        Section {
            ObjectContentsWorkspaceView(
                localId: object.localId,
                objectId: objectUUID,
                objectTitle: objectTitle,
                canModifyObject: canModifyInspectedObject,
                showsCopyAndWear: true,
                showsInlineStatusMessage: true,
                onItemsLoaded: { items in
                    taskItems = items
                }
            )
        } header: {
            Text(L10n.Shell.Docked.contents.key)
                .accessibilityAddTraits(.isHeader)
        }
    }

    var body: some View {
        List {
            if initialFocus == .contents {
                contentsSection
            }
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
                    VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                        Text(L10n.Shell.Docked.description.key)
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                        Text(resolvedDescriptionText)
                            .linkpointFont(.body)
                            .textSelection(.enabled)
                    }
                    .linkpointPadding(.vertical, .micro)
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
                            ? "\(ObjectSaleTypeLabels.localized(in: locale).label(for: saleMetadata.saleType)) · \(ObjectBuySheetLogic.priceFormatted(price: ObjectBuySheetLogic.clampedPrice(saleMetadata.salePrice)))"
                            : ObjectSaleTypeLabels.localized(in: locale).label(for: saleMetadata.saleType)
                    )
                } else if effectiveMetadata.isForSale {
                    LabeledContent(
                        L10n.Shell.Docked.forSale.key,
                        value: "\(ObjectSaleTypeLabels.localized(in: locale).label(for: effectiveMetadata.saleType)) · \(ObjectBuySheetLogic.priceFormatted(price: effectiveMetadata.salePrice))"
                    )
                } else if let properties = objectProperties {
                    LabeledContent(
                        L10n.Shell.Docked.sale.key,
                        value: "\(ObjectSaleTypeLabels.localized(in: locale).label(for: properties.saleType)) · \(ObjectBuySheetLogic.priceFormatted(price: properties.salePrice))"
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
                    HStack(alignment: .top, spacing: theme.spacing(.regular)) {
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
                    HStack(spacing: theme.spacing(.regular)) {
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

                    HStack(spacing: theme.spacing(.regular)) {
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

                    HStack(spacing: theme.spacing(.regular)) {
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
                            Label(L10n.Shell.BuildStudio.unlink.key, systemImage: LinkpointIcons.Action.unlink.systemName)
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
                                systemImage: LinkpointIcons.System.language.systemName
                            )
                            .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("object_interaction_open_shared_media")
                    }
                }

                if object.isAvatar, let uuid = objectUUID {
                    let isSelfAvatar = socialChatStore.signedInAgentId == uuid
                    HStack(spacing: theme.spacing(.regular)) {
                        Button {
                            socialChatStore.openProfile(id: uuid, name: objectTitle)
                            dismiss()
                        } label: {
                            Label(L10n.Screen.profile.key, systemImage: "person.crop.circle")
                                .frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityLabel(
                            L10n.Shell.Radar.viewProfile.localized(in: locale) + " \(objectTitle)"
                        )
                        .accessibilityIdentifier("object_interaction_avatar_profile_button")

                        if !isSelfAvatar {
                            Button {
                                socialChatStore.openIm(partnerId: uuid, partnerName: objectTitle)
                                dismiss()
                            } label: {
                                Label(L10n.Profile.sendIm.key, systemImage: "bubble.left.and.bubble.right.fill")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                            }
                            .buttonStyle(.bordered)
                            .disabled(!socialChatStore.isSessionConnected)
                            .accessibilityLabel(
                                L10n.Profile.sendIm.localized(in: locale) + " \(objectTitle)"
                            )
                            .accessibilityIdentifier("object_interaction_avatar_send_im_button")
                        }
                    }

                    ResidentSocialActionsSection(
                        residentId: uuid,
                        residentName: objectTitle,
                        isSelf: isSelfAvatar
                    )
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
                    if object.isAvatar, uuid != lifecycleStore.selfId {
                        VStack(alignment: .leading, spacing: theme.spacing(.compact)) {
                            Text(L10n.Shell.QuickPrefs.avatarRender.key)
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                            Picker(
                                L10n.Shell.QuickPrefs.avatarRender.localized(in: locale),
                                selection: Binding(
                                    get: { renderingSettingsStore.avatarRenderSetting(for: uuid) },
                                    set: { nextSetting in
                                        let accepted = renderingSettingsStore.setAvatarRenderSetting(
                                            nextSetting,
                                            for: uuid,
                                            name: objectTitle,
                                            selfAvatarId: lifecycleStore.selfId
                                        )
                                        actionFeedback = accepted
                                            ? "Set \(objectTitle) to \(nextSetting.label)."
                                            : "Could not update render setting for \(objectTitle)."
                                    }
                                )
                            ) {
                                ForEach(AvatarRenderSetting.allCases, id: \.self) { setting in
                                    Text(setting.label).tag(setting)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("object_interaction_avatar_render_picker")
                            Text(L10n.Shell.QuickPrefs.avatarRenderJellydollNote.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .linkpointPadding(.vertical, .micro)
                    }
                    HStack(spacing: theme.spacing(.regular)) {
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
                    HStack(spacing: theme.spacing(.regular)) {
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
                        Label(L10n.Shell.Docked.deleteObject.key, systemImage: LinkpointIcons.Action.deleteOutline.systemName)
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

            if initialFocus != .contents {
                contentsSection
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
            } else if commerceInventoryStore.taskInventoryCapabilityStatus == .available {
                commerceInventoryStore.requestTaskInventory(localId: object.localId)
                taskItems = commerceInventoryStore.taskInventoryContents(localId: object.localId) ?? []
            } else {
                await refreshTaskContents()
            }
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
                gridKey: commerceInventoryStore.activeGridKey,
                fetchCurrencyQuote: { amount in
                    await commerceInventoryStore.fetchLindeXQuote(amount: amount)
                },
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
            return
        }
        if let items = await commerceInventoryStore.requestTaskInventory(objectId: objectUUID) {
            taskItems = items
        } else {
            taskItems = []
        }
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
                        .linkpointPadding(.vertical, .micro)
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
    @Environment(\.linkpointTheme) private var theme
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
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
            let displayName = meta.displayName ?? obj.displayName
            let isForSale = meta.isForSale ?? (obj.saleType > 0)
            let salePrice = meta.salePrice ?? obj.salePrice
            let ownerName = meta.ownerName ?? obj.ownerName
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
            // Bevel per-field
            // adoption (s2236): the
            // area search query well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken,
            // rimless), host on the
            // field control, caption
            // label outside the
            // overlay, per field not
            // to the form body.
            // bevelEnabled is true:
            // the area search query
            // field has no disabled
            // gate. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host
            // nil on shipped packs,
            // G-544-1); the overlay
            // is decorative and
            // hit-test-transparent,
            // label, binding, prompt
            // and identifier
            // untouched.
            AccessibleLabeledTextField(
                "Search",
                text: $queryText,
                prompt: "Search name, creator, owner, ID, or UUID",
                accessibilityIdentifier: "area_search_query_field",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()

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
        HStack(spacing: theme.spacing(.cozy)) {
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
                    in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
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
        VStack(spacing: theme.spacing(.cozy)) {
            HStack(spacing: theme.spacing(.cozy)) {
                // Bevel per-field
                // adoption (c1262): the
                // area search min-price
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the area search
                // min-price field has no
                // disabled gate. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and
                // keyboard type
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMinPrice.localized(in: locale),
                    text: $minPriceText,
                    prompt: "0",
                    accessibilityIdentifier: "area_search_min_price_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .keyboardType(.numberPad)
                // Bevel per-field
                // adoption (s2237): the
                // area search max-price
                // well takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the area search
                // max-price field has no
                // disabled gate. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and
                // keyboard type
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMaxPrice.localized(in: locale),
                    text: $maxPriceText,
                    prompt: "1000",
                    accessibilityIdentifier: "area_search_max_price_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .keyboardType(.numberPad)
            }
            HStack(spacing: theme.spacing(.cozy)) {
                // Bevel per-field
                // adoption (s2238): the
                // area search
                // min-distance well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the area search
                // min-distance field has
                // no disabled gate. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and
                // keyboard type
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMinDistance.localized(in: locale),
                    text: $minDistanceText,
                    prompt: "0",
                    accessibilityIdentifier: "area_search_min_distance_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
                )
                .keyboardType(.decimalPad)
                // Bevel per-field
                // adoption (c1263): the
                // area search
                // max-distance well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the area search
                // max-distance field has
                // no disabled gate. The
                // s2063 gate keeps
                // non-skeuomorph packs
                // unchanged (host nil on
                // shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding, prompt,
                // identifier and
                // keyboard type
                // untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.areaMaxDistance.localized(in: locale),
                    text: $maxDistanceText,
                    prompt: "256",
                    accessibilityIdentifier: "area_search_max_distance_field",
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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
        case .touch:
            commerceInventoryStore.touchObject(localId: object.localId)
            teleportStatusBanner = "Touched \(title)."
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
        case .derender:
            let derendered = renderingSettingsStore.onDerenderObject?(
                object.localId,
                title,
                object.isAvatar,
                false
            ) ?? false
            if derendered {
                objects = commerceInventoryStore.nearbyObjects()
                teleportStatusBanner = "Temporarily derendered \(title) for this session."
            } else {
                teleportStatusBanner = "Could not derender \(title)."
            }
        case .derenderBlacklist:
            let blacklisted = renderingSettingsStore.onDerenderObject?(
                object.localId,
                title,
                object.isAvatar,
                true
            ) ?? false
            if blacklisted {
                objects = commerceInventoryStore.nearbyObjects()
                teleportStatusBanner = "Added \(title) to permanent Asset Blacklist."
            } else {
                teleportStatusBanner = "Could not blacklist \(title)."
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
            saleTypeLabel: ObjectSaleTypeLabels.localized(in: locale).label(for: saleType),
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
        let validFocusCoords: (x: Double, y: Double, z: Double)? = {
            guard let x = object.x, let y = object.y, let z = object.z,
                  x.isFinite, y.isFinite, z.isFinite else {
                return nil
            }
            return (x: x, y: y, z: z)
        }()
        let hasCoords = validFocusCoords != nil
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
            isLocalAvatar: isLocal,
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
            onFocus: validFocusCoords.map { coords in
                {
                    _ = renderingSettingsStore.focusCameraOnWorldPoint(
                        x: coords.x,
                        y: coords.y,
                        z: coords.z
                    )
                    let formatted = AreaSearchRangeModel.formatAreaSearchCoordinates(
                        x: coords.x,
                        y: coords.y,
                        z: coords.z
                    )
                    teleportStatusBanner = AreaSearchRangeModel.focusStartedStatus(
                        for: displayName,
                        coordinates: formatted
                    )
                }
            },
            onTeleport: {
                handleAreaSearchTeleport(
                    object: object,
                    displayName: displayName,
                    availability: availability
                )
            },
            onTouch: object.isAvatar ? nil : {
                handleAreaSearchRowAction(.touch, for: object, availability: rowActions)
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
            onDerender: isLocal ? nil : {
                handleAreaSearchRowAction(.derender, for: object, availability: rowActions)
            },
            onDerenderBlacklist: isLocal ? nil : {
                handleAreaSearchRowAction(.derenderBlacklist, for: object, availability: rowActions)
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

// MARK: - Region & Estate (`region_estate`)

/// Docked host for `region_estate`: embeds `RegionEstateView` directly so docked,
/// split cockpit, and More-hub Region & Estate screens share live authority gating,
/// debug flags, estate access lists, Top Objects, and covenant controls.
struct DockedRegionEstatePanelHost: View {
    let session: ConnectedSession

    var body: some View {
        RegionEstateView()
    }
}

// MARK: - Poser (`poser`)

/// `FileDocument` wrapper for exporting a local Second Life binary `.anim` v1.0 asset.
struct PoserAnimDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [UTType(filenameExtension: "anim") ?? .data, .data]
    }

    var data: Data

    init(data: Data = Data()) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Docked host for `poser`: full studio self-avatar poser with 6 grouped body/Bento
/// tabs, rotation and Bento millimeter position sliders, ARKit/Vision Face Capture,
/// L/R symmetry mirroring, undo/redo history, custom local presets, local `.anim`
/// v1.0 file export, and live binary `.anim` publishing via `InventoryCapabilityUploadClient`.
struct DockedPoserPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @State private var selectedGroup: SelfPoserJointGroup = .headSpine
    @State private var selectedJoint: SelfPoserJoint = .mHead
    @State private var poseName: String = ""
    @State private var customPresetName: String = ""
    @State private var posePriority: Int = 4
    @State private var loopPose: Bool = true
    @State private var showingFaceCaptureSheet: Bool = false
    @State private var showingPublishConfirmSheet: Bool = false
    @State private var showingAnimExporter: Bool = false
    @State private var exportAnimDocument = PoserAnimDocument()
    @State private var statusMessage: String?
    @State private var pendingDestructiveAction: PendingDestructiveAction?
    var onClose: (() -> Void)?

    private var minTouchTarget: CGFloat {
        CGFloat(BodyShapeEditorPolicy.minTouchTargetPt)
    }

    private var resolvedPoseName: String {
        let trimmed = poseName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let customId = cameraDirectorStore.activeCustomSelfPoserPresetId,
           let custom = cameraDirectorStore.customSelfPoserPresets.first(where: { $0.id == customId }) {
            return custom.name
        }
        if let preset = cameraDirectorStore.activeSelfPoserPreset, preset != .neutral {
            return presetLabel(preset).localized(in: locale)
        }
        return L10n.Shell.Docked.poserPoseNamePlaceholder.localized(in: locale)
    }

    private var mirrorSymmetryBinding: Binding<Bool> {
        Binding<Bool>(
            get: { cameraDirectorStore.selfPoserMirrorSymmetry },
            set: { cameraDirectorStore.setSelfPoserMirrorSymmetry($0) }
        )
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: theme.spacing(.cozy)) {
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
                Button {
                    showingFaceCaptureSheet = true
                } label: {
                    Label(
                        L10n.Shell.Docked.poserFaceCaptureButton.localized(in: locale),
                        systemImage: "faceid"
                    )
                    .linkpointFont(.headline)
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("poser_face_capture_button")

                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.poserMirrorSymmetryToggle.localized(in: locale),
                    isOn: mirrorSymmetryBinding,
                    accessibilityIdentifier: "poser_mirror_symmetry_toggle"
                )

                HStack(spacing: theme.spacing(.regular)) {
                    Button {
                        cameraDirectorStore.undoSelfPoser()
                    } label: {
                        Label(
                            L10n.Shell.Docked.poserUndo.localized(in: locale),
                            systemImage: LinkpointIcons.Action.undo.systemName
                        )
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!cameraDirectorStore.selfPoserCanUndo)
                    .accessibilityIdentifier("poser_undo_button")

                    Button {
                        cameraDirectorStore.redoSelfPoser()
                    } label: {
                        Label(
                            L10n.Shell.Docked.poserRedo.localized(in: locale),
                            systemImage: LinkpointIcons.Action.redo.systemName
                        )
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!cameraDirectorStore.selfPoserCanRedo)
                    .accessibilityIdentifier("poser_redo_button")
                }
            } header: {
                Text(L10n.Shell.Docked.poserStudioToolsSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        ForEach(SelfPoserPreset.allCases) { preset in
                            AccessibleFilterChip(
                                label: presetLabel(preset).localized(in: locale),
                                isSelected: cameraDirectorStore.activeSelfPoserPreset == preset,
                                minHeight: minTouchTarget
                            ) {
                                cameraDirectorStore.applySelfPoserPreset(preset)
                            }
                            .accessibilityIdentifier("poser_preset_\(preset.rawValue)")
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            } header: {
                Text(L10n.Shell.Docked.poserPresets.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                HStack(spacing: theme.spacing(.cozy)) {
                    // Bevel per-field
                    // adoption (s2239): the
                    // poser custom preset
                    // name well takes the
                    // s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken,
                    // rimless), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not
                    // to the form body.
                    // bevelEnabled is true:
                    // the poser custom
                    // preset name field has
                    // no disabled gate. The
                    // s2063 gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs,
                    // G-544-1); the overlay
                    // is decorative and
                    // hit-test-transparent,
                    // label, binding and
                    // identifier untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Docked.poserCustomPresetNamePlaceholder.localized(in: locale),
                        text: $customPresetName,
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .linkpointFont(.body)
                    .frame(minHeight: minTouchTarget)
                    .accessibilityIdentifier("poser_custom_preset_name_field")

                    Button(L10n.Shell.Docked.poserSaveCustomPresetButton.key) {
                        if cameraDirectorStore.saveCustomSelfPoserPreset(name: customPresetName) != nil {
                            customPresetName = ""
                            statusMessage = L10n.Shell.Docked.poserCustomPresetSaved.localized(in: locale)
                        }
                    }
                    .buttonStyle(.bordered)
                    .frame(minHeight: minTouchTarget)
                    .disabled(
                        !cameraDirectorStore.hasActiveSelfPoserOverrides
                            || customPresetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                    .accessibilityIdentifier("poser_save_custom_preset_button")
                }

                if !cameraDirectorStore.customSelfPoserPresets.isEmpty {
                    ForEach(cameraDirectorStore.customSelfPoserPresets) { preset in
                        let isSelected = cameraDirectorStore.activeCustomSelfPoserPresetId == preset.id
                        HStack(spacing: theme.spacing(.cozy)) {
                            Button {
                                cameraDirectorStore.applyCustomSelfPoserPreset(preset)
                            } label: {
                                HStack {
                                    Text(preset.name)
                                        .linkpointFont(.subheadline)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: LinkpointIcons.Status.confirm.systemName)
                                            .foregroundStyle(.tint)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .frame(minHeight: minTouchTarget)
                            }
                            .buttonStyle(.linkpointFocusable)
                            .accessibilityIdentifier("poser_custom_preset_\(preset.id.uuidString)")

                            Button(role: .destructive) {
                                cameraDirectorStore.deleteCustomSelfPoserPreset(id: preset.id)
                            } label: {
                                Image(systemName: LinkpointIcons.Action.deleteOutline.systemName)
                                    .frame(minWidth: minTouchTarget, minHeight: minTouchTarget)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L10n.Shell.Docked.poserDeleteCustomPreset.localized(in: locale))
                            .accessibilityIdentifier("poser_delete_custom_preset_\(preset.id.uuidString)")
                        }
                    }
                }
            } header: {
                Text(L10n.Shell.Docked.poserCustomPresetsSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        ForEach(SelfPoserJointGroup.allCases) { group in
                            AccessibleFilterChip(
                                label: groupLabel(group).localized(in: locale),
                                isSelected: selectedGroup == group,
                                minHeight: minTouchTarget
                            ) {
                                selectedGroup = group
                                if let first = SelfPoserJoint.joints(in: group).first {
                                    selectedJoint = first
                                }
                            }
                            .accessibilityIdentifier("poser_tab_\(group.rawValue)")
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        ForEach(SelfPoserJoint.joints(in: selectedGroup)) { joint in
                            AccessibleFilterChip(
                                label: jointDisplayTitle(joint),
                                isSelected: selectedJoint == joint,
                                minHeight: minTouchTarget
                            ) {
                                selectedJoint = joint
                            }
                            .accessibilityIdentifier("poser_joint_\(joint.rawValue)")
                        }
                    }
                    .linkpointPadding(.vertical, .micro)
                }
            } header: {
                Text(L10n.Shell.Docked.poserJointSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                poserAxisRow(
                    label: L10n.Shell.Docked.poserPitch,
                    value: pitchBinding(for: selectedJoint),
                    range: selectedJoint.pitchRange,
                    identifier: "poser_slider_pitch"
                )
                poserAxisRow(
                    label: L10n.Shell.Docked.poserYaw,
                    value: yawBinding(for: selectedJoint),
                    range: selectedJoint.yawRollRange,
                    identifier: "poser_slider_yaw"
                )
                poserAxisRow(
                    label: L10n.Shell.Docked.poserRoll,
                    value: rollBinding(for: selectedJoint),
                    range: selectedJoint.yawRollRange,
                    identifier: "poser_slider_roll"
                )

                Button(L10n.Shell.Docked.poserResetJoint.key) {
                    cameraDirectorStore.resetSelfPoserBone(selectedJoint.rawValue)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .disabled(
                    cameraDirectorStore.selfPoserAngles(for: selectedJoint.rawValue).isZero
                        && cameraDirectorStore.selfPoserPosition(for: selectedJoint.rawValue).isZero
                )
                .accessibilityIdentifier("poser_reset_joint_button")
            } header: {
                Text(L10n.Shell.Docked.poserRotationSection.key)
                    .accessibilityAddTraits(.isHeader)
            }

            if selectedJoint.supportsPositionOffset {
                Section {
                    poserMillimeterRow(
                        label: L10n.Shell.Docked.poserOffsetX,
                        value: positionXMillimetersBinding(for: selectedJoint),
                        identifier: "poser_slider_pos_x"
                    )
                    poserMillimeterRow(
                        label: L10n.Shell.Docked.poserOffsetY,
                        value: positionYMillimetersBinding(for: selectedJoint),
                        identifier: "poser_slider_pos_y"
                    )
                    poserMillimeterRow(
                        label: L10n.Shell.Docked.poserOffsetZ,
                        value: positionZMillimetersBinding(for: selectedJoint),
                        identifier: "poser_slider_pos_z"
                    )
                } header: {
                    Text(L10n.Shell.Docked.poserPositionSection.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }

            Section {
                Button(L10n.Shell.Docked.poserResetAll.key, role: .destructive) {
                    pendingDestructiveAction = PendingDestructiveAction.fromPolicy(.resetAllPoserOverrides) {
                        cameraDirectorStore.resetAllSelfPoserOverrides()
                        statusMessage = L10n.Shell.Docked.poserResetAllDone.localized(in: locale)
                    }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                .disabled(!cameraDirectorStore.hasActiveSelfPoserOverrides)
                .accessibilityIdentifier("poser_reset_all_button")
            }

            Section {
                // Bevel per-field
                // adoption (c1264): the
                // poser pose name well
                // takes the s2157
                // AccessibleLabeledTextField
                // opt-in (sunken,
                // rimless), host on the
                // field control, caption
                // label outside the
                // overlay, per field not
                // to the form body.
                // bevelEnabled is true:
                // the poser pose name
                // field has no disabled
                // gate. The s2063 gate
                // keeps non-skeuomorph
                // packs unchanged (host
                // nil on shipped packs,
                // G-544-1); the overlay
                // is decorative and
                // hit-test-transparent,
                // label, binding and
                // identifier untouched.
                AccessibleLabeledTextField(
                    L10n.Shell.Docked.poserPoseNamePlaceholder.localized(in: locale),
                    text: $poseName,
                    bevelEnabled: true,
                    bevelIsRectangular: theme.layout.cornerSmall == 0,
                    bevelCornerSmallPt: theme.layout.cornerSmall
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
                    prepareLocalAnimExport()
                } label: {
                    Label(
                        L10n.Shell.Docked.poserExportAnimButton.localized(in: locale),
                        systemImage: LinkpointIcons.Action.share.systemName
                    )
                    .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                }
                .buttonStyle(.bordered)
                .disabled(!cameraDirectorStore.hasActiveSelfPoserOverrides)
                .accessibilityIdentifier("poser_export_anim_button")

                Button {
                    requestPublishLivePoseQuote()
                } label: {
                    let isBusy = cameraDirectorStore.livePoserPublishPhase.isBusy
                    HStack(spacing: theme.spacing(.cozy)) {
                        if isBusy {
                            ProgressView()
                                .accessibilityHidden(true)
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
        .fileExporter(
            isPresented: $showingAnimExporter,
            document: exportAnimDocument,
            contentType: UTType(filenameExtension: "anim") ?? .data,
            defaultFilename: "\(resolvedPoseName).anim"
        ) { result in
            switch result {
            case .success:
                statusMessage = L10n.Shell.Docked.poserExportAnimSuccess.localized(in: locale)
            case .failure(let error):
                // s1996: save-panel cancel is silent;
                // only a real write failure surfaces.
                guard DocumentPickerFailurePolicy
                    .shouldSurfaceError(
                        for: DocumentPickerFailurePolicy
                            .outcome(for: error)
                    )
                else { break }
                statusMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $showingFaceCaptureSheet) {
            FaceCaptureSheetView(
                onApplied: {
                    selectedGroup = .face
                    selectedJoint = .mFaceJaw
                    statusMessage = L10n.Shell.Docked.poserFaceCaptureApplied.localized(in: locale)
                    showingFaceCaptureSheet = false
                },
                onClose: {
                    showingFaceCaptureSheet = false
                }
            )
        }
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
        .destructiveConfirmation($pendingDestructiveAction)
    }

    private func prepareLocalAnimExport() {
        guard cameraDirectorStore.hasActiveSelfPoserOverrides else {
            statusMessage = L10n.Shell.Docked.poserPublishEmptyError.localized(in: locale)
            return
        }
        let options = PoserAnimOptions(
            priority: posePriority,
            duration: 1.0,
            loop: loopPose,
            easeIn: 0.3,
            easeOut: 0.3
        )
        do {
            let encoded = try cameraDirectorStore.encodeCurrentSelfPoserAnim(options: options)
            exportAnimDocument = PoserAnimDocument(data: encoded)
            showingAnimExporter = true
        } catch {
            statusMessage = error.localizedDescription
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
        range: ClosedRange<Float>,
        identifier: String
    ) -> some View {
        AccessibleLabeledSlider(
            label: label.localized(in: locale),
            value: value,
            range: range,
            unit: .integer,
            accessibilityIdentifier: identifier,
            formattedValueOverride: "\(Int(value.wrappedValue.rounded()))°"
        )
    }

    private func poserMillimeterRow(
        label: L10nKey,
        value: Binding<Float>,
        identifier: String
    ) -> some View {
        let maxMm = PoserPositionOffset.maxFaceOffsetMeters * 1000.0
        return AccessibleLabeledSlider(
            label: label.localized(in: locale),
            value: value,
            range: -maxMm ... maxMm,
            unit: .integer,
            accessibilityIdentifier: identifier,
            formattedValueOverride: String(format: "%.1f mm", value.wrappedValue)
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

    private func positionXMillimetersBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserPosition(for: joint.rawValue).x * 1000.0 },
            set: { newMm in
                let current = cameraDirectorStore.selfPoserPosition(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBonePosition(
                    boneName: joint.rawValue,
                    x: newMm / 1000.0,
                    y: current.y,
                    z: current.z
                )
            }
        )
    }

    private func positionYMillimetersBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserPosition(for: joint.rawValue).y * 1000.0 },
            set: { newMm in
                let current = cameraDirectorStore.selfPoserPosition(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBonePosition(
                    boneName: joint.rawValue,
                    x: current.x,
                    y: newMm / 1000.0,
                    z: current.z
                )
            }
        )
    }

    private func positionZMillimetersBinding(for joint: SelfPoserJoint) -> Binding<Float> {
        Binding<Float>(
            get: { cameraDirectorStore.selfPoserPosition(for: joint.rawValue).z * 1000.0 },
            set: { newMm in
                let current = cameraDirectorStore.selfPoserPosition(for: joint.rawValue)
                cameraDirectorStore.setSelfPoserBonePosition(
                    boneName: joint.rawValue,
                    x: current.x,
                    y: current.y,
                    z: newMm / 1000.0
                )
            }
        )
    }

    private func groupLabel(_ group: SelfPoserJointGroup) -> L10nKey {
        switch group {
        case .headSpine: return L10n.Shell.Docked.poserTabHeadSpine
        case .face: return L10n.Shell.Docked.poserTabFace
        case .leftArm: return L10n.Shell.Docked.poserTabLeftArm
        case .rightArm: return L10n.Shell.Docked.poserTabRightArm
        case .legs: return L10n.Shell.Docked.poserTabLegs
        case .hands: return L10n.Shell.Docked.poserTabHands
        }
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

    private func jointDisplayTitle(_ joint: SelfPoserJoint) -> String {
        switch joint {
        case .mPelvis: return L10n.Shell.Docked.poserJointPelvis.localized(in: locale)
        case .mChest: return L10n.Shell.Docked.poserJointChest.localized(in: locale)
        case .mHead: return L10n.Shell.Docked.poserJointHead.localized(in: locale)
        case .mShoulderLeft: return L10n.Shell.Docked.poserJointShoulderLeft.localized(in: locale)
        case .mShoulderRight: return L10n.Shell.Docked.poserJointShoulderRight.localized(in: locale)
        case .mHipLeft: return L10n.Shell.Docked.poserJointHipLeft.localized(in: locale)
        case .mHipRight: return L10n.Shell.Docked.poserJointHipRight.localized(in: locale)
        case .mFootLeft: return L10n.Shell.Docked.poserJointFootLeft.localized(in: locale)
        case .mFootRight: return L10n.Shell.Docked.poserJointFootRight.localized(in: locale)
        case .mNeck: return "Neck"
        case .mTorso: return "Torso"
        case .mCollarLeft: return "L Collar"
        case .mElbowLeft: return "L Elbow"
        case .mWristLeft: return "L Wrist"
        case .mCollarRight: return "R Collar"
        case .mElbowRight: return "R Elbow"
        case .mWristRight: return "R Wrist"
        case .mKneeLeft: return "L Knee"
        case .mAnkleLeft: return "L Ankle"
        case .mKneeRight: return "R Knee"
        case .mAnkleRight: return "R Ankle"
        case .mFaceJaw: return "Jaw"
        case .mFaceChin: return "Chin"
        case .mFaceLipCornerLeft: return "L Lip Corner"
        case .mFaceLipCornerRight: return "R Lip Corner"
        case .mFaceLipUpperCenter: return "Upper Lip"
        case .mFaceLipUpperLeft: return "L Upper Lip"
        case .mFaceLipUpperRight: return "R Upper Lip"
        case .mFaceLipLowerCenter: return "Lower Lip"
        case .mFaceLipLowerLeft: return "L Lower Lip"
        case .mFaceLipLowerRight: return "R Lower Lip"
        case .mFaceEyeLidUpperLeft: return "L Upper Eyelid"
        case .mFaceEyeLidUpperRight: return "R Upper Eyelid"
        case .mFaceEyeLidLowerLeft: return "L Lower Eyelid"
        case .mFaceEyeLidLowerRight: return "R Lower Eyelid"
        case .mFaceEyeAltLeft: return "L Eye Gaze"
        case .mFaceEyeAltRight: return "R Eye Gaze"
        case .mFaceEyebrowInnerLeft: return "L Inner Brow"
        case .mFaceEyebrowInnerRight: return "R Inner Brow"
        case .mFaceEyebrowCenterLeft: return "L Center Brow"
        case .mFaceEyebrowCenterRight: return "R Center Brow"
        case .mFaceEyebrowOuterLeft: return "L Outer Brow"
        case .mFaceEyebrowOuterRight: return "R Outer Brow"
        case .mFaceForeheadCenter: return "Forehead Center"
        case .mFaceForeheadLeft: return "L Forehead"
        case .mFaceForeheadRight: return "R Forehead"
        case .mFaceCheekUpperLeft: return "L Upper Cheek"
        case .mFaceCheekUpperRight: return "R Upper Cheek"
        case .mFaceCheekLowerLeft: return "L Lower Cheek"
        case .mFaceCheekLowerRight: return "R Lower Cheek"
        case .mFaceNoseLeft: return "L Nose"
        case .mFaceNoseRight: return "R Nose"
        case .mHandThumb1Left: return "L Thumb"
        case .mHandIndex1Left: return "L Index"
        case .mHandMiddle1Left: return "L Middle"
        case .mHandRing1Left: return "L Ring"
        case .mHandPinky1Left: return "L Pinky"
        case .mHandThumb1Right: return "R Thumb"
        case .mHandIndex1Right: return "R Index"
        case .mHandMiddle1Right: return "R Middle"
        case .mHandRing1Right: return "R Ring"
        case .mHandPinky1Right: return "R Pinky"
        }
    }
}

/// Modal sheet for live ARKit TrueDepth facial expression capture and Vision
/// photo-based face capture fallback on non-TrueDepth devices and Simulator.
private struct FaceCaptureSheetView: View {
    let onApplied: () -> Void
    let onClose: () -> Void

    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @State private var bridge = FaceCaptureBridge()
    #if canImport(PhotosUI)
        @State private var selectedPhotoItem: PhotosPickerItem?
    #endif
    @State private var isProcessingPhoto: Bool = false
    @State private var statusText: String?

    private var minTouchTarget: CGFloat {
        CGFloat(BodyShapeEditorPolicy.minTouchTargetPt)
    }

    var body: some View {
        List {
            if bridge.capability == .arKitLive {
                Section {
                    #if os(iOS) && canImport(ARKit) && canImport(SceneKit) && canImport(UIKit)
                        FaceCaptureARPreviewView(session: bridge.activeARSession)
                            .frame(height: 220)
                            .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerMedium))
                            .accessibilityIdentifier("poser_face_capture_ar_preview")
                    #endif

                    LabeledContent(
                        L10n.Shell.Docked.poserFaceCaptureActiveShapes.key,
                        value: "\(bridge.activeBlendshapeCount)"
                    )
                    .accessibilityIdentifier("poser_face_capture_active_count")

                    HStack(spacing: theme.spacing(.regular)) {
                        if bridge.isFrozen {
                            Button(L10n.Shell.Docked.poserFaceCaptureResume.key) {
                                bridge.startARSession()
                            }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                            .accessibilityIdentifier("poser_face_capture_resume_button")
                        }

                        Button(L10n.Shell.Docked.poserFaceCaptureFreeze.key) {
                            bridge.freezeLiveFrame()
                            if let frame = bridge.latestFrame {
                                let result = FaceBlendshapeRetargeter.retarget(
                                    frame: frame,
                                    currentRotations: cameraDirectorStore.selfPoserEulerByBone,
                                    currentPositions: cameraDirectorStore.selfPoserPositionByBone,
                                    options: bridge.retargetOptions(forLiveStream: false)
                                )
                                cameraDirectorStore.applyFaceRetargetResult(result, recordUndo: true)
                            }
                            onApplied()
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                        .disabled(bridge.latestFrame == nil)
                        .accessibilityIdentifier("poser_face_capture_freeze_button")
                    }
                } header: {
                    Text(L10n.Shell.Docked.poserFaceCaptureLiveStatus.key)
                        .accessibilityAddTraits(.isHeader)
                }
            } else {
                Section {
                    Text(
                        bridge.capability == .cameraPermissionDenied
                            ? L10n.Shell.Docked.poserFaceCapturePermissionDenied.key
                            : L10n.Shell.Docked.poserFaceCapturePhotoFallbackHint.key
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("poser_face_capture_fallback_message")
                }
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.poserFaceCaptureMirrorCamera.localized(in: locale),
                    isOn: $bridge.mirrorCamera,
                    accessibilityIdentifier: "poser_face_capture_mirror_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.poserFaceCaptureSmoothing.localized(in: locale),
                    isOn: $bridge.enableSmoothing,
                    accessibilityIdentifier: "poser_face_capture_smoothing_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.poserFaceCaptureIncludeHead.localized(in: locale),
                    isOn: $bridge.includeHeadRotation,
                    accessibilityIdentifier: "poser_face_capture_include_head_toggle"
                )
            }

            #if canImport(PhotosUI)
                Section {
                    PhotosPicker(
                        selection: $selectedPhotoItem,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        HStack(spacing: theme.spacing(.cozy)) {
                            if isProcessingPhoto {
                                ProgressView()
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: LinkpointIcons.Media.photoLibrary.systemName)
                                    .accessibilityHidden(true)
                            }
                            Text(L10n.Shell.Docked.poserFaceCapturePickPhoto.key)
                                .linkpointFont(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: minTouchTarget)
                    }
                    .disabled(isProcessingPhoto)
                    .accessibilityIdentifier("poser_face_capture_pick_photo_button")
                }
            #endif

            if let errorText = statusText ?? bridge.lastErrorMessage {
                Section {
                    Text(errorText)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .linkpointPoliteStatus(errorText)
                }
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(
            title: L10n.Shell.Docked.poserFaceCaptureTitle,
            dismissLabel: L10n.Common.close,
            dismissPlacement: .cancellationAction,
            showsDismissButton: true,
            onDismiss: {
                bridge.stopSession()
                onClose()
            }
        )
        .task {
            bridge.onLiveFrame = { frame in
                let result = FaceBlendshapeRetargeter.retarget(
                    frame: frame,
                    currentRotations: cameraDirectorStore.selfPoserEulerByBone,
                    currentPositions: cameraDirectorStore.selfPoserPositionByBone,
                    options: bridge.retargetOptions(forLiveStream: true)
                )
                cameraDirectorStore.applyFaceRetargetResult(result, recordUndo: false)
            }
            await bridge.startLiveCaptureIfAvailable()
        }
        .onDisappear {
            bridge.stopSession()
        }
        #if canImport(PhotosUI)
        .onChange(of: selectedPhotoItem) { _, nextItem in
            guard let nextItem else { return }
            isProcessingPhoto = true
            statusText = nil
            Task {
                defer { isProcessingPhoto = false }
                do {
                    guard let data = try await nextItem.loadTransferable(type: Data.self) else {
                        statusText = FaceCapturePhotoError.invalidImageData.localizedDescription
                        return
                    }
                    let frame = try await bridge.extractFaceCaptureFrame(from: data)
                    let result = FaceBlendshapeRetargeter.retarget(
                        frame: frame,
                        currentRotations: cameraDirectorStore.selfPoserEulerByBone,
                        currentPositions: cameraDirectorStore.selfPoserPositionByBone,
                        options: bridge.retargetOptions(forLiveStream: false)
                    )
                    cameraDirectorStore.applyFaceRetargetResult(result, recordUndo: true)
                    onApplied()
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
        #endif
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
                HStack(alignment: .top, spacing: theme.spacing(.regular)) {
                    Image(systemName: LinkpointIcons.Status.warning.systemName)
                        .foregroundStyle(theme.extra.warn.color)
                        .accessibilityHidden(true)
                    Text(L10n.Shell.Docked.poserPublishConfirmWarning.key)
                        .linkpointFont(.footnote)
                }
                .linkpointPadding(.vertical, .micro)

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
                    HStack(spacing: theme.spacing(.cozy)) {
                        if uploading {
                            ProgressView()
                                .accessibilityHidden(true)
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
    @Environment(\.locale) private var locale
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(\.dismiss) private var dismiss

    @State private var showingCameraSheet = false
    @State private var showingDirectorSheet = false
    @State private var showingEepSheet = false
    @State private var eepSessionState = EepEditorSessionState(environment: .fallback)
    #if canImport(UIKit)
        @State private var showingSnapshotSheet = false
        @State private var capturedSnapshotImage: UIImage?
        @State private var hideHudBeforeSnapshotCapture = false
        @State private var hideInterfaceBeforeSnapshotCapture = false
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
        EepGridApplyCoordinator.syncSessionState(
            &eepSessionState,
            isConnected: isSessionConnected,
            regionName: activeRegionName,
            parcel: teleportStore.currentParcel,
            rlvaEnabled: commerceInventoryStore.rlvaRestrictions.enabled,
            rlvaCanSetEnvironment: commerceInventoryStore.rlvaRestrictions.canSetEnvironment(),
            supportsInventoryAssetUpload: renderingSettingsStore.baseCapabilities.eepAssetUpload,
            supportsBaseEepGridApply: renderingSettingsStore.baseCapabilities.eepGridApply,
            sessionCapabilities: lifecycleStore.sessionCapabilities,
            endpointSecurityPolicy: lifecycleStore.endpointSecurityPolicy,
            selfId: lifecycleStore.selfId,
            groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
            estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
            isEstateManager: teleportStore.isCurrentRegionEstateManager,
            isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike
        )
    }

    private func applyDockedEepToGrid(scope: EepGridApplyScope, draft: EepDraftState) {
        Task { @MainActor in
            await EepGridApplyCoordinator.applyToGrid(
                scope: scope,
                draft: draft,
                readSession: { eepSessionState },
                updateSession: { mutate in mutate(&eepSessionState) },
                hasSession: isSessionConnected,
                fallbackRegionName: activeRegionName,
                parcel: teleportStore.currentParcel,
                lifecycleStore: lifecycleStore,
                renderingSettingsStore: renderingSettingsStore,
                selfId: lifecycleStore.selfId,
                groups: socialChatStore.groupMemberships.map(\.parcelAdminGroup),
                estateOwnerId: teleportStore.estateOwnerId ?? teleportStore.currentRegionEstateOwnerId,
                isEstateManager: teleportStore.isCurrentRegionEstateManager,
                isGodlike: teleportStore.isGodlike || teleportStore.isCurrentSessionGodlike,
                onCapabilityGoneResync: { syncDockedEepSessionState() }
            )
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
                    Label(L10n.Shell.Docked.captureSnapshot.key, systemImage: LinkpointIcons.Media.camera.systemName)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                .accessibilityIdentifier("photo_tools_capture_snapshot_button")

                Button {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        _ = renderingSettingsStore.requestOpenVisualLens()
                    }
                } label: {
                    Label(L10n.Shell.VisualLens.launchFromPhotoTools.key, systemImage: LinkpointIcons.World.focusCamera.systemName)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable)
                .accessibilityLabel(L10n.Shell.VisualLens.launchFromPhotoTools.key)
                .accessibilityIdentifier("photo_tools_visual_lens_button")

                AccessibleSwitchRow(
                    title: L10n.Shell.Docked.photoToolsFreezeFrameTitle.localized(in: locale),
                    isOn: Binding(
                        get: { cameraDirectorStore.freezeFrameEnabled },
                        set: { next in
                            cameraDirectorStore.setFreezeFrameEnabled(next)
                        }
                    ),
                    summary: L10n.Shell.Docked.photoToolsFreezeFrameSummary.localized(in: locale),
                    accessibilityIdentifier: "photo_tools_freeze_frame_toggle"
                )
                .frame(minHeight: 44)
                .disabled(!renderingSettingsStore.viewportPhotoToolsAvailable || cameraDirectorStore.directorIsRecording)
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
                            : renderingSettingsStore.quickPrefsSkyPreset.localizedLabel(in: locale))
                )
            } header: {
                Text(L10n.Shell.Docked.captureLightingContext.key)
                    .accessibilityAddTraits(.isHeader)
            }

            cameraOpticsSection
            exposureToneMappingSection
            sunPositionSection
            depthOfFieldSection
            studioLightSection

            Section {
                Button {
                    showingCameraSheet = true
                } label: {
                    Label(L10n.Shell.Docked.cameraPresets.key, systemImage: LinkpointIcons.Media.camera.systemName)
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
                            Text(preset.localizedLabel(in: locale))
                                .linkpointFont(.body)
                            Spacer()
                            if renderingSettingsStore.quickPrefsSkyPreset == preset {
                                Image(systemName: LinkpointIcons.Status.confirm.systemName)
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
                hideInterfaceBeforeCapture: $hideInterfaceBeforeSnapshotCapture,
                isConnected: isSessionConnected,
                uploadCapabilityURL: commerceInventoryStore.uploadCapabilityUrl,
                webProfileCapabilityURL: commerceInventoryStore.webProfileUploadCapabilityUrl,
                profileFeedCapabilityURL: commerceInventoryStore.profileFeedCapabilityUrl,
                sendPostcardCapabilityURL: commerceInventoryStore.sendPostcardCapabilityUrl,
                locationMetadata: currentDockedSnapshotLocation(),
                onRetake: { _, _ in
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

    private func currentDockedSnapshotLocation() -> SnapshotPreviewPolicy.ProfileFeedLocation? {
        guard case .connected(let session) = lifecycleStore.state,
              let region = session.regionName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !region.isEmpty
        else {
            return nil
        }
        return SnapshotPreviewPolicy.ProfileFeedLocation(
            regionName: region,
            parcelName: teleportStore.currentParcel?.displayName,
            x: 128,
            y: 128,
            z: 25
        )
    }

    private var cameraOpticsSection: some View {
        Section {
            CameraOpticsControlsContent(
                identifiers: CameraOpticsControlIdentifiers(
                    fovSlider: "photo_tools_fov_slider",
                    resetButton: "photo_tools_fov_reset_button"
                ),
                minTouchTarget: 44
            )
        } header: {
            Text(L10n.Shell.Docked.photoToolsOpticsSection.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Docked.photoToolsOpticsFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var exposureToneMappingSection: some View {
        Section {
            ExposureToneMappingControlsContent(
                identifiers: ExposureToneMappingControlIdentifiers(
                    exposureSlider: "photo_tools_exposure_slider",
                    toneMapperPicker: "photo_tools_tone_mapper_picker",
                    resetButton: "photo_tools_grading_reset_button"
                ),
                minTouchTarget: 44
            )
        } header: {
            Text(L10n.Shell.Docked.photoToolsGradingSection.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Docked.photoToolsGradingFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var sunPositionSection: some View {
        Section {
            SunPositionControlsContent(
                identifiers: SunPositionControlIdentifiers(
                    azimuthSlider: "photo_tools_sun_azimuth_slider",
                    elevationSlider: "photo_tools_sun_elevation_slider",
                    revertButton: "photo_tools_sun_revert_button"
                ),
                minTouchTarget: 44,
                onRevert: {
                    applyQuickSkyPreview(.region)
                }
            )
        } header: {
            Text(L10n.Shell.Docked.photoToolsSunSection.key)
                .accessibilityAddTraits(.isHeader)
        } footer: {
            Text(L10n.Shell.Docked.photoToolsSunFooter.key)
                .linkpointFont(.footnote)
        }
    }

    private var depthOfFieldSection: some View {
        Section {
            DepthOfFieldControlsContent(
                identifiers: DepthOfFieldControlIdentifiers(
                    toggle: "photo_tools_dof_toggle",
                    thermalNotice: "photo_tools_dof_thermal_notice",
                    focusModePrefix: "photo_tools_dof_mode_",
                    focusLockButton: "photo_tools_dof_focus_lock_button",
                    liveFocusReadout: "photo_tools_dof_live_focus_readout",
                    focusSlider: "photo_tools_dof_focus_slider",
                    fStopSlider: "photo_tools_dof_fstop_slider"
                ),
                minTouchTarget: 44,
                thermalNoticeFont: .footnote,
                thermalNoticeMinHeight: 44,
                showThermalNotice: true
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
        Section {
            StudioLightControlsContent(
                identifiers: StudioLightControlIdentifiers(
                    toggle: "photo_tools_studio_light_toggle",
                    intensitySlider: "photo_tools_studio_light_intensity_slider",
                    temperatureSlider: "photo_tools_studio_light_temperature_slider",
                    presetPrefix: "photo_tools_studio_light_preset_"
                ),
                studioLightToggleTitle: L10n.Shell.Docked.photoToolsStudioLightEnable,
                studioLightToggleSummary: L10n.Shell.Docked.photoToolsStudioLightSummary,
                minTouchTarget: 44,
                showStudioLightDetails: true
            )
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
                        .autocorrectionDisabled()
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

// MARK: - Desktop floaters host (mirror cycle 929)

//
// SwiftUI host consuming DesktopFloaterCompositionPolicy
// (s1778/s1779 seams, Android DesktopFloatersHost.kt
// @79ed6e15): visible floaters at their resolved rects in
// composition (z) order, minimised restore tray, and
// focus/minimise/close/shade/drag/resize callbacks to the
// caller, which owns layout state. Content is a builder
// keyed by entry; routing/title localisation stay with
// the caller via DesktopFloaterCompositionPolicy
// .contentRoute/.titleLabelKey. iOS parameters: single
// window, touch-first -- 44pt title-bar targets, drag on
// the title bar, resize from the bottom-trailing handle,
// rects committed through enforceFloaterRect against the
// post-safe-area viewport the caller passes. Modal
// overlay + menu-bar/taskbar views still owed.
// UNVERIFIED-ON-APPLE (no Xcode here).

struct DesktopFloatersHostView<Content: View>: View {
    let composition: DesktopFloaterComposition
    let viewport: LpViewport
    var titleForPanel:
        (DesktopFloaterHostEntry) -> String = {
            $0.panelDef.title
        }

    var onFocus: (String) -> Void = { _ in }
    var onMinimise: (String) -> Void = { _ in }
    var onClose: (String) -> Void = { _ in }
    var onToggleShade: (String) -> Void = { _ in }
    var onRestore: (String) -> Void = { _ in }
    var onRectChange: (String, LpRect) -> Void = { _, _ in }
    @ViewBuilder var content:
        (DesktopFloaterHostEntry) -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(
                composition.visible, id: \.panelDef.id
            ) { entry in
                if let rect = entry.rect {
                    DesktopFloaterWindowView(
                        entry: entry,
                        rect: rect,
                        viewport: viewport,
                        title: titleForPanel(entry),
                        onFocus: onFocus,
                        onMinimise: onMinimise,
                        onClose: onClose,
                        onToggleShade: onToggleShade,
                        onRectChange: onRectChange,
                        content: content
                    )
                }
            }
            if composition.showsMinimisedTray {
                minimisedTray
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity,
                        alignment: .bottom
                    )
            }
        }
        .accessibilityIdentifier(
            DesktopFloaterCompositionPolicy
                .hostIdentifier
        )
    }

    private var minimisedTray: some View {
        HStack(spacing: 8) {
            ForEach(
                composition.minimised, id: \.panelDef.id
            ) { entry in
                Button {
                    onRestore(entry.panelDef.id)
                } label: {
                    Text(titleForPanel(entry))
                        .lineLimit(1)
                        .frame(
                            minWidth: CGFloat(
                                DesktopFloaterCompositionPolicy
                                    .restoreChipMinSizeDp
                            ),
                            minHeight: CGFloat(
                                DesktopFloaterCompositionPolicy
                                    .restoreChipMinSizeDp
                            )
                        )
                }
                .accessibilityIdentifier(
                    DesktopFloaterCompositionPolicy
                        .restoreIdentifier(
                            panelId: entry.panelDef.id
                        )
                )
            }
        }
        .padding(
            .horizontal,
            CGFloat(
                DesktopFloaterCompositionPolicy
                    .trayHorizontalPaddingDp
            )
        )
        .padding(
            .vertical,
            CGFloat(
                DesktopFloaterCompositionPolicy
                    .trayVerticalPaddingDp
            )
        )
        .background(.regularMaterial)
        .accessibilityIdentifier(
            DesktopFloaterCompositionPolicy
                .minimisedTrayIdentifier
        )
    }
}

private struct DesktopFloaterWindowView<Content: View>:
    View {
    let entry: DesktopFloaterHostEntry
    let rect: LpRect
    let viewport: LpViewport
    let title: String
    var onFocus: (String) -> Void
    var onMinimise: (String) -> Void
    var onClose: (String) -> Void
    var onToggleShade: (String) -> Void
    var onRectChange: (String, LpRect) -> Void
    @ViewBuilder var content:
        (DesktopFloaterHostEntry) -> Content

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @State private var dragOffset: CGSize = .zero
    @State private var resizeDelta: CGSize = .zero

    private var panelId: String { entry.panelDef.id }
    private var width: CGFloat {
        max(CGFloat(rect.widthDp) + resizeDelta.width, 1)
    }

    private var height: CGFloat {
        entry.shaded
            ? 44
            : max(
                CGFloat(rect.heightDp)
                    + resizeDelta.height, 44
            )
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            if !entry.shaded {
                content(entry)
                    .frame(
                        maxWidth: .infinity,
                        maxHeight: .infinity
                    )
                    .clipped()
            }
        }
        .frame(width: width, height: height)
        .background(.regularMaterial)
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
                .stroke(
                    Color.primary.opacity(
                        entry.isFocused ? 0.45 : 0.18
                    ),
                    lineWidth: entry.isFocused ? 2 : 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerSmall))
        .overlay(alignment: .bottomTrailing) {
            if !entry.shaded {
                resizeHandle
            }
        }
        .offset(
            x: CGFloat(rect.xDp) + dragOffset.width,
            y: CGFloat(rect.yDp) + dragOffset.height
        )
        .simultaneousGesture(
            TapGesture().onEnded { onFocus(panelId) }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var titleBar: some View {
        HStack(spacing: 0) {
            Text(title)
                .fontWeight(
                    entry.isFocused ? .semibold : .regular
                )
                .lineLimit(1)
                .frame(
                    maxWidth: .infinity,
                    alignment: .leading
                )
                .contentShape(Rectangle())
                .gesture(dragGesture)
            titleButton(
                systemName: entry.shaded
                    ? "chevron.down" : "chevron.up",
                label: entry.shaded
                    ? "Unshade \(title)" : "Shade \(title)"
            ) { onToggleShade(panelId) }
            titleButton(
                systemName: "minus",
                label: "Minimise \(title)"
            ) { onMinimise(panelId) }
            titleButton(
                systemName: "xmark",
                label: "Close \(title)"
            ) { onClose(panelId) }
        }
        .frame(height: 44)
        .linkpointPadding(.leading, .regular)
    }

    private func titleButton(
        systemName: String, label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                dragOffset = value.translation
            }
            .onEnded { value in
                let moved = LpRect(
                    xDp: rect.xDp
                        + Int(value.translation.width
                            .rounded()),
                    yDp: rect.yDp
                        + Int(value.translation.height
                            .rounded()),
                    widthDp: rect.widthDp,
                    heightDp: rect.heightDp
                )
                dragOffset = .zero
                onRectChange(
                    panelId,
                    DesktopFloaterHostPolicy
                        .enforceFloaterRect(
                            moved, viewport: viewport,
                            shaded: entry.shaded
                        )
                )
            }
    }

    private var resizeHandle: some View {
        Image(systemName: LinkpointIcons.Layout.fullscreen.systemName)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(
                L10n.Shell.Desktop.resizeFloaterA11y.formatted(
                    in: locale,
                    values: ["title": title]
                )
            )
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        resizeDelta = value.translation
                    }
                    .onEnded { value in
                        let resized = LpRect(
                            xDp: rect.xDp,
                            yDp: rect.yDp,
                            widthDp: rect.widthDp
                                + Int(value.translation
                                    .width.rounded()),
                            heightDp: rect.heightDp
                                + Int(value.translation
                                    .height.rounded())
                        )
                        resizeDelta = .zero
                        onRectChange(
                            panelId,
                            DesktopFloaterHostPolicy
                                .enforceFloaterRect(
                                    resized,
                                    viewport: viewport
                                )
                        )
                    }
            )
    }
}

// MARK: - Desktop modal overlay (session 1780)

//
// SwiftUI modal surfaces consuming the s1778/s1779
// composition policy metrics/identifiers (Android
// DesktopFloatersHost.kt:280-354 @8618db36): the
// overlay dialog renders only when title, dismiss
// handler, and content are ALL present
// (shouldShowModal); the login container is the
// centred >=1440dp overlay surface. iOS parameters:
// single window, touch-first -- 44pt close target,
// scrim tap dismisses, card capped by the policy
// metrics inside the caller's safe area. Close label
// is caller-localised (policy key
// desktop_floater_modal_close_cd). Root wiring +
// menu-bar/taskbar views still owed.
// UNVERIFIED-ON-APPLE (no Xcode here).

struct DesktopModalOverlayView<Content: View>: View {
    @Environment(\.linkpointTheme) private var theme
    let title: String?
    var onDismiss: (() -> Void)?
    var closeLabel: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        if DesktopFloaterCompositionPolicy.shouldShowModal(
            hasTitle: title != nil,
            hasDismissHandler: onDismiss != nil,
            hasContent: true
        ), let title, let onDismiss {
            ZStack {
                theme.scheme.scrim.color.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }
                    .accessibilityHidden(true)
                VStack(spacing: theme.spacing(.none)) {
                    HStack(spacing: theme.spacing(.none)) {
                        Text(title)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .frame(
                                maxWidth: .infinity,
                                alignment: .leading
                            )
                        Button {
                            onDismiss()
                        } label: {
                            Image(systemName: LinkpointIcons.Action.close.systemName)
                                .frame(
                                    width: 44, height: 44
                                )
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(closeLabel)
                    }
                    .frame(height: 44)
                    .linkpointPadding(.leading, .regular)
                    content()
                        .frame(
                            maxWidth: .infinity,
                            maxHeight: CGFloat(
                                DesktopFloaterCompositionPolicy
                                    .modalContentMaxHeightDp
                            )
                        )
                        .accessibilityIdentifier(
                            DesktopFloaterCompositionPolicy
                                .modalContentIdentifier
                        )
                }
                .frame(
                    maxWidth: CGFloat(
                        DesktopFloaterCompositionPolicy
                            .modalMaxWidthDp
                    )
                )
                .background(.regularMaterial)
                .clipShape(
                    RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                )
                .linkpointPadding(.spacious)
            }
            .accessibilityIdentifier(
                DesktopFloaterCompositionPolicy
                    .modalIdentifier
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }
}

struct DesktopLoginModalContainerView<Content: View>:
    View {
    @Environment(\.linkpointTheme) private var theme
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            theme.scheme.scrim.color.opacity(0.45)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            content()
                .frame(
                    minWidth: CGFloat(
                        DesktopFloaterCompositionPolicy
                            .loginModalMinWidthDp
                    ),
                    maxWidth: CGFloat(
                        DesktopFloaterCompositionPolicy
                            .loginModalMaxWidthDp
                    ),
                    maxHeight: CGFloat(
                        DesktopFloaterCompositionPolicy
                            .loginModalMaxHeightDp
                    )
                )
                .background(.regularMaterial)
                .clipShape(
                    RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                )
                .accessibilityIdentifier(
                    DesktopFloaterCompositionPolicy
                        .loginModalContainerIdentifier
                )
        }
        .padding(
            CGFloat(
                DesktopFloaterCompositionPolicy
                    .loginModalPaddingDp
            )
        )
        .accessibilityIdentifier(
            DesktopFloaterCompositionPolicy
                .loginModalBackdropIdentifier
        )
    }
}

// MARK: - Desktop menu bar (session 1781)

//
// SwiftUI DesktopMenuBar consuming the s1777
// DesktopChromePresentation seam + s1776
// DesktopChromeLabels + s1775 chrome model,
// translated from Android DesktopChrome.kt
// @b49dea25 (DesktopMenuBar :109-138, menu buttons
// row :146-347, telemetry strip :350-427). The host
// renders this iff DesktopChromeState.enabled
// (DesktopModeGate, Android Root.kt:1330); the view
// does not re-gate. Bar height/padding/spacing and
// identifiers are the seam's verbatim Android
// dp-as-points / testTags -- 32pt chrome height is
// the desktop contract, not a touch-target claim.
// Caller owns state, telemetry, labels, and every
// dispatch target; no navigation invented here.
// Taskbar view + Root wiring still owed.
// UNVERIFIED-ON-APPLE.
struct DesktopMenuBarView: View {
    let state: DesktopChromeState
    let telemetry: DesktopTelemetryPresentation
    var labels: DesktopChromeLabels = .english
    var onMenuAction: (DesktopMenuAction) -> Void = { _ in }
    var onToggleFloater: (String) -> Void = { _ in }
    var onOpenBalance: () -> Void = {}
    var onOpenAppearance: () -> Void = {}
    var onOpenParcelInfo: () -> Void = {}
    var onCopySlurl: (String) -> Void = { _ in }

    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.accessibilityDifferentiateWithoutColor)
    private var differentiateWithoutColor
    @State private var selectedRestriction: ParcelRestrictionBadge?
    @State private var copiedConfirmationActive = false
    @State private var copiedResetTask: Task<Void, Never>?

    /// Android dispatchAction (:163-168):
    /// ToggleFloater routes to the floater toggle,
    /// every other action to the menu handler.
    static func dispatch(
        _ action: DesktopMenuAction,
        onMenuAction: (DesktopMenuAction) -> Void,
        onToggleFloater: (String) -> Void
    ) {
        if case .toggleFloater(let floaterId) = action {
            onToggleFloater(floaterId)
        } else {
            onMenuAction(action)
        }
    }

    var body: some View {
        HStack(
            spacing: CGFloat(
                DesktopChromePresentation.chromeSpacingPt
            )
        ) {
            menuButtonsRow
            telemetryStrip
        }
        .padding(
            .horizontal,
            CGFloat(
                DesktopChromePresentation
                    .menuBarHorizontalPaddingPt
            )
        )
        .frame(
            maxWidth: .infinity,
            minHeight: CGFloat(
                DesktopChromePresentation.menuBarHeightPt
            ),
            maxHeight: CGFloat(
                DesktopChromePresentation.menuBarHeightPt
            )
        )
        .background(.regularMaterial)
        .accessibilityIdentifier(
            DesktopChromePresentation.menuBarIdentifier
        )
    }

    private var menuButtonsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: theme.spacing(.micro)) {
                ForEach(
                    DesktopMenuId.allCases, id: \.self
                ) { menu in
                    Menu {
                        ForEach(
                            DesktopChromeModel.menuItems(
                                for: menu,
                                floaters: state.floaters
                            ),
                            id: \.id
                        ) { item in
                            menuItem(item)
                        }
                    } label: {
                        Text(menu.labelKey.key)
                            .lineLimit(1)
                            .linkpointPadding(.horizontal, .cozy)
                            .frame(
                                minHeight: CGFloat(
                                    DesktopChromePresentation
                                        .menuBarHeightPt
                                )
                            )
                    }
                    .accessibilityIdentifier(
                        DesktopChromePresentation
                            .menuHeaderIdentifier(menu)
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier(
            DesktopChromePresentation
                .menuButtonsRowIdentifier
        )
    }

    @ViewBuilder
    private func menuItem(
        _ item: DesktopMenuItemSpec
    ) -> some View {
        if item.isSeparator {
            Divider()
        } else {
            Button {
                if let action = item.action {
                    Self.dispatch(
                        action,
                        onMenuAction: onMenuAction,
                        onToggleFloater: onToggleFloater
                    )
                }
            } label: {
                HStack(spacing: theme.spacing(.cozy)) {
                    if item.checked != nil {
                        if item.checked == true {
                            Image(systemName: LinkpointIcons.Status.confirm.systemName)
                                .accessibilityLabel(
                                    labels.floaterOpen
                                )
                        } else {
                            Image(systemName: LinkpointIcons.Status.confirm.systemName)
                                .opacity(0)
                                .accessibilityHidden(true)
                        }
                    }
                    Text(item.labelKey?.key
                        ?? LocalizedStringKey(item.label))
                        .lineLimit(1)
                    if let shortcut = item.shortcutLabel,
                       !shortcut.trimmingCharacters(
                           in: .whitespacesAndNewlines
                       )
                       .isEmpty {
                        Spacer()
                        Text(shortcut)
                            .font(
                                .system(
                                    size: 10,
                                    design: .monospaced
                                )
                            )
                            .lineLimit(1)
                    }
                }
                .frame(
                    minWidth: CGFloat(
                        DesktopChromePresentation
                            .dropdownMinWidthPt
                    ),
                    minHeight: CGFloat(
                        DesktopChromePresentation
                            .dropdownItemMinHeightPt
                    ),
                    alignment: .leading
                )
            }
            .disabled(!item.isInteractive)
            .accessibilityIdentifier(
                DesktopChromePresentation
                    .menuItemIdentifier(item)
            )
        }
    }

    private var telemetryStrip: some View {
        HStack(
            spacing: CGFloat(
                DesktopChromePresentation.chromeSpacingPt
            )
        ) {
            Button(action: onOpenBalance) {
                Text(telemetry.balanceText)
                    .font(
                        .system(
                            size: 11, weight: .semibold,
                            design: .monospaced
                        )
                    )
                    .lineLimit(1)
                    .linkpointPadding(.horizontal, .micro)
                    .linkpointPadding(.vertical, .micro)
            }
            .accessibilityIdentifier(
                DesktopChromePresentation.balanceIdentifier
            )
            if let parcelStatus = telemetry.parcelStatus {
                desktopParcelStrip(parcelStatus)
            } else {
                Text(telemetry.regionText)
                    .linkpointFont(.caption2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(
                        maxWidth: CGFloat(
                            DesktopChromePresentation
                                .regionMaxWidthPt
                        ),
                        alignment: .leading
                    )
                    .accessibilityIdentifier(
                        DesktopChromePresentation.regionIdentifier
                    )
            }
            Text(telemetry.fpsText)
                .font(
                    .system(
                        size: 11, design: .monospaced
                    )
                )
                .lineLimit(1)
                .accessibilityIdentifier(
                    DesktopChromePresentation.fpsIdentifier
                )
            Text(telemetry.clockText)
                .font(
                    .system(
                        size: 11, design: .monospaced
                    )
                )
                .lineLimit(1)
                .accessibilityIdentifier(
                    DesktopChromePresentation.clockIdentifier
                )
            Button(action: onOpenAppearance) {
                Image(systemName: "paintpalette")
                    .accessibilityLabel(
                        telemetry.themeStudioLabel
                    )
                    .linkpointPadding(.horizontal, .micro)
                    .linkpointPadding(.vertical, .micro)
            }
            .accessibilityIdentifier(
                DesktopChromePresentation
                    .themeTriggerIdentifier
            )
        }
        .accessibilityIdentifier(
            DesktopChromePresentation.statusStripIdentifier
        )
        .onDisappear {
            copiedResetTask?.cancel()
            copiedResetTask = nil
        }
    }

    @ViewBuilder
    private func desktopParcelStrip(
        _ parcelStatus: ParcelStatusBarPresentation
    ) -> some View {
        HStack(spacing: theme.spacing(.micro)) {
            Button {
                guard parcelStatus.canOpenParcelInfo,
                      !parcelStatus.isLocationHidden else { return }
                onOpenParcelInfo()
            } label: {
                HStack(spacing: theme.spacing(.micro)) {
                    if parcelStatus.isLocationHidden {
                        Image(systemName: "lock.shield")
                            .linkpointFont(.caption2, weight: .semibold)
                            .foregroundStyle(theme.statusColor(.warning))
                            .accessibilityHidden(true)
                    }
                    Text(parcelStatus.desktopLocationText)
                        .linkpointFont(.caption2, weight: .medium)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(
                            maxWidth: CGFloat(
                                DesktopChromePresentation.regionMaxWidthPt
                            ),
                            alignment: .leading
                        )
                }
                .linkpointPadding(.horizontal, .micro)
                .linkpointPadding(.vertical, .micro)
            }
            .buttonStyle(.linkpointFocusable)
            .disabled(
                !parcelStatus.canOpenParcelInfo
                    || parcelStatus.isLocationHidden
            )
            .accessibilityLabel(parcelStatus.accessibilitySummary)
            .accessibilityHint(
                parcelStatus.isLocationHidden
                    ? L10n.Parcel.statusBarLocationHiddenHint
                        .localized(in: locale)
                    : L10n.Parcel.statusBarOpenInfoHint
                        .localized(in: locale)
            )
            .accessibilityIdentifier(
                DesktopChromePresentation.regionIdentifier
            )

            if !parcelStatus.restrictions.isEmpty {
                HStack(spacing: theme.spacing(.micro)) {
                    ForEach(parcelStatus.restrictions) { badge in
                        Button {
                            selectedRestriction = badge
                        } label: {
                            HStack(spacing: theme.spacing(.micro)) {
                                Image(systemName: badge.systemImage)
                                    .linkpointFont(
                                        .caption2, weight: .semibold
                                    )
                                    .foregroundStyle(
                                        theme.statusColor(badge.statusRole)
                                    )
                                if differentiateWithoutColor {
                                    Text(badge.shortLabel)
                                        .linkpointFont(.caption2)
                                        .lineLimit(1)
                                }
                            }
                            .linkpointPadding(.horizontal, .micro)
                            .linkpointPadding(.vertical, .micro)
                        }
                        .buttonStyle(.linkpointFocusable)
                        .accessibilityLabel(badge.accessibilityLabel)
                        .accessibilityIdentifier(
                            ParcelStatusBarPolicy
                                .desktopRestrictionBadgeIdentifier(badge.kind)
                        )
                        .popover(
                            isPresented: Binding(
                                get: { selectedRestriction?.id == badge.id },
                                set: { isPresented in
                                    if !isPresented,
                                       selectedRestriction?.id == badge.id {
                                        selectedRestriction = nil
                                    }
                                }
                            )
                        ) {
                            ParcelRestrictionPopoverContent(
                                focusedBadge: badge,
                                allBadges: parcelStatus.restrictions
                            )
                        }
                    }
                }
            }

            if parcelStatus.canCopySlurl, !parcelStatus.isLocationHidden {
                Menu {
                    if let schemeSlurl = parcelStatus.schemeSlurl {
                        Button {
                            triggerDesktopCopy(
                                schemeSlurl,
                                isLocationHidden: parcelStatus.isLocationHidden
                            )
                        } label: {
                            Label(
                                L10n.Parcel.statusBarCopySlurl.key,
                                systemImage: "doc.on.doc"
                            )
                        }
                    }
                    if let httpsMapSlurl = parcelStatus.httpsMapSlurl {
                        Button {
                            triggerDesktopCopy(
                                httpsMapSlurl,
                                isLocationHidden: parcelStatus.isLocationHidden
                            )
                        } label: {
                            Label(
                                L10n.Parcel.statusBarCopyWebSlurl.key,
                                systemImage: "safari"
                            )
                        }
                    }
                } label: {
                    Image(
                        systemName: copiedConfirmationActive
                            ? "checkmark" : "link"
                    )
                    .linkpointFont(.caption2, weight: .semibold)
                    .foregroundStyle(
                        copiedConfirmationActive
                            ? theme.statusColor(.positive)
                            : theme.scheme.primary.color
                    )
                    .linkpointPadding(.horizontal, .micro)
                    .linkpointPadding(.vertical, .micro)
                } primaryAction: {
                    if let primary = parcelStatus.primaryCopySlurl {
                        triggerDesktopCopy(
                            primary,
                            isLocationHidden: parcelStatus.isLocationHidden
                        )
                    }
                }
                .accessibilityLabel(
                    copiedConfirmationActive
                        ? L10n.Parcel.statusBarSlurlCopied
                            .localized(in: locale)
                        : L10n.Parcel.statusBarCopySlurlA11y
                            .localized(in: locale)
                )
                .accessibilityIdentifier(
                    ParcelStatusBarPolicy.desktopCopySlurlIdentifier
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            ParcelStatusBarPolicy.desktopParcelButtonIdentifier
        )
    }

    private func triggerDesktopCopy(
        _ slurl: String,
        isLocationHidden: Bool
    ) {
        guard !isLocationHidden else { return }
        onCopySlurl(slurl)
        copiedConfirmationActive = true
        #if canImport(UIKit)
            let announcement = L10n.Parcel.statusBarSlurlCopiedAnnouncement
                .localized(in: locale)
            UIAccessibility.post(
                notification: .announcement,
                argument: announcement
            )
        #endif
        copiedResetTask?.cancel()
        copiedResetTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled {
                copiedConfirmationActive = false
            }
        }
    }
}

// MARK: - Desktop taskbar (mirror cycle 930)

//
// SwiftUI DesktopTaskbar consuming the s1777
// DesktopChromePresentation + DesktopFloaterPill-
// Presentation seams and s1776 DesktopChromeLabels,
// translated from Android DesktopChrome.kt
// @b49dea25 (DesktopTaskbar :430-692). The host
// renders this iff DesktopChromeState.enabled
// (DesktopModeGate, wide iPad-class width only);
// the view does not re-gate. iOS parameters:
// single window, touch-first -- the 26pt visual
// pill/button height is the desktop contract, but
// every control's hit frame expands to the full
// 40pt bar height; the host owns safe-area /
// keyboard avoidance (Root safeAreaInset, owed),
// this view only reports chat focus so world
// input can stand down (Android :448-452,
// :518-520). Caller owns state and every dispatch
// target; no navigation or protocol invented here.
// Root wiring still owed. UNVERIFIED-ON-APPLE.
struct DesktopTaskbarView: View {
    let state: DesktopChromeState
    var labels: DesktopChromeLabels = .english
    var onSendNearbyChat: (String) -> Void = { _ in }
    var onFloaterPillClick: (String) -> Void = { _ in }
    var onToggleCamHud: () -> Void = {}
    var onDockButtonClick:
        (DesktopDockButtonId) -> Void = { _ in }
    var onTextInputFocusChanged: (Bool) -> Void = { _ in }

    @Environment(\.linkpointTheme) private var theme
    @State private var chatDraft: String = ""
    @FocusState private var chatFocused: Bool

    /// Android submitNearbyChat (:454-460): trims,
    /// sends only non-empty, clears the draft only
    /// on a send. Returns the sent text, if any.
    @discardableResult
    static func submitNearbyChat(
        draft: inout String,
        onSendNearbyChat: (String) -> Void
    ) -> String? {
        guard let submission = DesktopChromePresentation
            .nearbyChatSubmission(draft: draft)
        else { return nil }
        onSendNearbyChat(submission)
        draft = ""
        return submission
    }

    var body: some View {
        HStack(
            spacing: CGFloat(
                DesktopChromePresentation.chromeSpacingPt
            )
        ) {
            chatForm
            floaterPills
            camHudToggle
            dockButtons
        }
        .padding(
            .horizontal,
            CGFloat(
                DesktopChromePresentation
                    .taskbarHorizontalPaddingPt
            )
        )
        .frame(
            maxWidth: .infinity,
            minHeight: CGFloat(
                DesktopChromePresentation.taskbarHeightPt
            ),
            maxHeight: CGFloat(
                DesktopChromePresentation.taskbarHeightPt
            )
        )
        .background(.regularMaterial)
        .accessibilityIdentifier(
            DesktopChromePresentation.taskbarIdentifier
        )
        .onChange(of: chatFocused) { _, focused in
            onTextInputFocusChanged(focused)
        }
        .onDisappear {
            // Android DisposableEffect (:448-452):
            // leaving the tree clears text focus.
            onTextInputFocusChanged(false)
        }
    }

    private var chatForm: some View {
        HStack(spacing: theme.spacing(.none)) {
            ZStack(alignment: .leading) {
                if DesktopChromePresentation
                    .showsNearbyChatPlaceholder(
                        draft: chatDraft
                    ) {
                    Text(labels.nearbyChatPlaceholder)
                        .linkpointFont(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                TextField("", text: $chatDraft)
                    .linkpointFont(.caption2)
                    .textFieldStyle(.plain)
                    .submitLabel(.send)
                    .focused($chatFocused)
                    .onSubmit { submitChat() }
                    .accessibilityLabel(
                        labels.nearbyChatPlaceholder
                    )
                    .accessibilityIdentifier(
                        DesktopChromePresentation
                            .chatInputIdentifier
                    )
            }
            .linkpointPadding(.horizontal, .cozy)
            Button(action: submitChat) {
                Text(labels.sayButton)
                    .font(
                        .system(size: 11, weight: .bold)
                    )
                    .lineLimit(1)
                    .linkpointPadding(.horizontal, .regular)
                    .frame(
                        maxHeight: .infinity
                    )
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityIdentifier(
                DesktopChromePresentation.chatSayIdentifier
            )
        }
        .frame(
            minWidth: CGFloat(
                DesktopChromePresentation
                    .chatInputMinWidthPt
            ),
            maxWidth: CGFloat(
                DesktopChromePresentation
                    .chatInputMaxWidthPt
            ),
            minHeight: CGFloat(
                DesktopChromePresentation
                    .chatInputHeightPt
            ),
            maxHeight: CGFloat(
                DesktopChromePresentation
                    .chatInputHeightPt
            )
        )
        .background(
            Color.secondary.opacity(0.12),
            in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
        )
        .accessibilityIdentifier(
            DesktopChromePresentation.chatFormIdentifier
        )
    }

    private func submitChat() {
        Self.submitNearbyChat(
            draft: &chatDraft,
            onSendNearbyChat: onSendNearbyChat
        )
    }

    private var floaterPills: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(
                spacing: CGFloat(
                    DesktopChromePresentation.pillSpacingPt
                )
            ) {
                ForEach(
                    DesktopFloaterPillPresentation.pills(
                        from: state.floaters
                    ),
                    id: \.identifier
                ) { pill in
                    Button {
                        onFloaterPillClick(pill.floaterId)
                    } label: {
                        Text(pill.title)
                            .font(
                                .system(
                                    size: 11,
                                    weight: pill.isSemibold
                                        ? .semibold
                                        : .regular
                                )
                            )
                            .italic(pill.isItalic)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .linkpointPadding(.horizontal, .cozy)
                            .frame(
                                minHeight: CGFloat(
                                    DesktopChromePresentation
                                        .floaterPillHeightPt
                                )
                            )
                            .background(
                                pillBackground(pill),
                                in: RoundedRectangle(
                                    cornerRadius: 4
                                )
                            )
                    }
                    .buttonStyle(.linkpointFocusable)
                    .frame(
                        minHeight: CGFloat(
                            DesktopChromePresentation
                                .taskbarHeightPt
                        )
                    )
                    .contentShape(Rectangle())
                    .accessibilityIdentifier(pill.identifier)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier(
            DesktopChromePresentation.floaterPillsIdentifier
        )
    }

    private func pillBackground(
        _ pill: DesktopFloaterPillPresentation
    ) -> Color {
        switch pill.stateKey {
        case "active":
            return Color.accentColor.opacity(0.35)
        case "minimized":
            return Color.secondary.opacity(0.08)
        default:
            return Color.secondary.opacity(0.18)
        }
    }

    private var camHudToggle: some View {
        Button(action: onToggleCamHud) {
            HStack(
                spacing: CGFloat(
                    DesktopChromePresentation.pillSpacingPt
                )
            ) {
                Image(systemName: LinkpointIcons.Media.video.systemName)
                    .linkpointFont(.subheadline)
                    .accessibilityHidden(true)
                Text(labels.camHud)
                    .linkpointFont(.caption2, weight: .semibold)
                    .lineLimit(1)
            }
            .linkpointPadding(.horizontal, .cozy)
            .frame(
                minHeight: CGFloat(
                    DesktopChromePresentation.camHudHeightPt
                )
            )
            .background(
                state.camHudActive
                    ? Color.accentColor.opacity(0.35)
                    : Color.secondary.opacity(0.18),
                in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
            )
            // Session 2065: taskbar-toggle bevel
            // (raised when inactive, sunken when
            // active; no-op off skeuomorph).
            .desktopTaskbarToggleBevelHost(
                active: state.camHudActive,
                enabled: true)
        }
        .buttonStyle(.linkpointFocusable)
        .frame(
            minHeight: CGFloat(
                DesktopChromePresentation.taskbarHeightPt
            )
        )
        .contentShape(Rectangle())
        .accessibilityIdentifier(
            DesktopChromePresentation.camHudIdentifier
        )
        .accessibilityAddTraits(
            state.camHudActive ? [.isSelected] : []
        )
    }

    private var dockButtons: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(
                spacing: CGFloat(
                    DesktopChromePresentation.pillSpacingPt
                )
            ) {
                ForEach(state.dockButtons, id: \.id) { btn in
                    Button {
                        onDockButtonClick(btn.id)
                    } label: {
                        Text(btn.id.labelKey.key)
                            .font(
                                .system(
                                    size: 10,
                                    weight: btn.active
                                        ? .bold : .medium,
                                    design: .monospaced
                                )
                            )
                            .lineLimit(1)
                            .linkpointPadding(.horizontal, .cozy)
                            .frame(
                                minHeight: CGFloat(
                                    DesktopChromePresentation
                                        .dockButtonHeightPt
                                )
                            )
                            .background(
                                btn.active
                                    ? Color.accentColor
                                    .opacity(0.35)
                                    : Color.secondary
                                    .opacity(0.18),
                                in: RoundedRectangle(
                                    cornerRadius: 4
                                )
                            )
                            // Session 2065: taskbar-
                            // toggle bevel, enabled
                            // forwarded (disabled
                            // alpha 0.38).
                            .desktopTaskbarToggleBevelHost(
                                active: btn.active,
                                enabled: btn.enabled)
                    }
                    .buttonStyle(.linkpointFocusable)
                    .disabled(!btn.enabled)
                    .frame(
                        minHeight: CGFloat(
                            DesktopChromePresentation
                                .taskbarHeightPt
                        )
                    )
                    .contentShape(Rectangle())
                    .accessibilityLabel(
                        btn.id.contentDescriptionKey.key
                    )
                    .accessibilityIdentifier(
                        DesktopChromePresentation
                            .dockButtonIdentifier(btn)
                    )
                    .accessibilityAddTraits(
                        btn.active ? [.isSelected] : []
                    )
                }
            }
        }
        .accessibilityIdentifier(
            DesktopChromePresentation.dockButtonsIdentifier
        )
    }
}

// MARK: - Desktop chrome host (session 1782)

//
// Root wiring seam for the s1781 menu bar + c930
// taskbar + s1780 modal overlay, translated from
// Android Root.kt @ca0d54d3: desktopModeEnabled =
// isWide && desktopFloatersEnabled (:1330, iOS gate
// is DesktopModeGate, caller sets state.enabled);
// the shell renders menu bar above and taskbar
// below the destination body only while enabled,
// content keeps the remaining space. iOS form:
// safeAreaInset top/bottom so the single-window
// content (world viewport included) shrinks
// instead of being covered, keyboard avoidance
// stays with SwiftUI, and disabled chrome adds no
// inset at all. Dock clicks route through the
// verbatim Root.kt:1385-1398 dock-to-menu-action
// table into the same dispatch as menu items
// (ToggleFloater to the floater toggle) unless
// the caller overrides onDockButtonClick. Nearby
// chat is passed through; the caller enforces
// the connected-only send (Root.kt:1371-1376).
// Caller owns state/telemetry/labels and every
// dispatch target; no navigation invented here.
// UNVERIFIED-ON-APPLE.
struct DesktopChromeHostView<
    Content: View, ModalContent: View
>: View {
    let state: DesktopChromeState
    let telemetry: DesktopTelemetryPresentation
    var labels: DesktopChromeLabels = .english
    var modalTitle: String?
    var modalCloseLabel: String = "Close"
    var onModalDismiss: (() -> Void)?
    var onMenuAction: (DesktopMenuAction) -> Void = { _ in }
    var onToggleFloater: (String) -> Void = { _ in }
    var onOpenBalance: () -> Void = {}
    var onOpenAppearance: () -> Void = {}
    var onOpenParcelInfo: () -> Void = {}
    var onCopySlurl: (String) -> Void = { _ in }
    var onSendNearbyChat: (String) -> Void = { _ in }
    var onFloaterPillClick: (String) -> Void = { _ in }
    var onToggleCamHud: () -> Void = {}
    var onDockButtonClick:
        ((DesktopDockButtonId) -> Void)?
    var onTextInputFocusChanged: (Bool) -> Void = { _ in }
    @ViewBuilder var content: () -> Content
    @ViewBuilder var modalContent: () -> ModalContent

    /// Android Root.kt:1385-1398 dock table, verbatim.
    static func dockMenuAction(
        for id: DesktopDockButtonId
    ) -> DesktopMenuAction {
        switch id {
        case .fly: return .toggleFly
        case .sit: return .toggleSit
        case .snap: return .takeSnapshot
        case .mini: return .toggleMiniMap
        case .inv: return .toggleFloater("inventory")
        case .home: return .teleportHome
        case .ao: return .openAo
        case .sun: return .openEnvironment
        case .build: return .toggleBuildTools
        case .map: return .toggleWorldMap
        case .radar: return .toggleFloater("radar")
        case .voice: return .openPreferences
        }
    }

    /// Chrome insets: 32pt menu + 40pt taskbar while
    /// enabled, zero (no inset) while disabled.
    static func chromeInsets(
        enabled: Bool
    ) -> (top: Double, bottom: Double) {
        enabled
            ? (DesktopChromePresentation.menuBarHeightPt,
               DesktopChromePresentation.taskbarHeightPt)
            : (0, 0)
    }

    /// Modal shows only with chrome enabled and a
    /// title + dismiss handler (s1780 policy).
    static func showsModal(
        enabled: Bool, hasTitle: Bool,
        hasDismissHandler: Bool
    ) -> Bool {
        enabled && DesktopFloaterCompositionPolicy
            .shouldShowModal(
                hasTitle: hasTitle,
                hasDismissHandler: hasDismissHandler,
                hasContent: true
            )
    }

    private func handleDockButtonClick(
        _ id: DesktopDockButtonId
    ) {
        if let onDockButtonClick {
            onDockButtonClick(id)
            return
        }
        DesktopMenuBarView.dispatch(
            Self.dockMenuAction(for: id),
            onMenuAction: onMenuAction,
            onToggleFloater: onToggleFloater
        )
    }

    var body: some View {
        content()
            .safeAreaInset(edge: .top, spacing: 0) {
                if state.enabled {
                    DesktopMenuBarView(
                        state: state,
                        telemetry: telemetry,
                        labels: labels,
                        onMenuAction: onMenuAction,
                        onToggleFloater: onToggleFloater,
                        onOpenBalance: onOpenBalance,
                        onOpenAppearance: onOpenAppearance,
                        onOpenParcelInfo: onOpenParcelInfo,
                        onCopySlurl: onCopySlurl
                    )
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if state.enabled {
                    DesktopTaskbarView(
                        state: state,
                        labels: labels,
                        onSendNearbyChat: onSendNearbyChat,
                        onFloaterPillClick: onFloaterPillClick,
                        onToggleCamHud: onToggleCamHud,
                        onDockButtonClick: handleDockButtonClick,
                        onTextInputFocusChanged: onTextInputFocusChanged
                    )
                }
            }
            .overlay {
                if Self.showsModal(
                    enabled: state.enabled,
                    hasTitle: modalTitle != nil,
                    hasDismissHandler: onModalDismiss != nil
                ) {
                    DesktopModalOverlayView(
                        title: modalTitle,
                        onDismiss: onModalDismiss,
                        closeLabel: modalCloseLabel,
                        content: modalContent
                    )
                }
            }
            .accessibilityIdentifier("desktop_chrome_host")
    }
}

extension DesktopChromeHostView
    where ModalContent == EmptyView {
    init(
        state: DesktopChromeState,
        telemetry: DesktopTelemetryPresentation,
        labels: DesktopChromeLabels = .english,
        onMenuAction: @escaping (DesktopMenuAction) -> Void = { _ in },
        onToggleFloater: @escaping (String) -> Void = { _ in },
        onOpenBalance: @escaping () -> Void = {},
        onOpenAppearance: @escaping () -> Void = {},
        onOpenParcelInfo: @escaping () -> Void = {},
        onCopySlurl: @escaping (String) -> Void = { _ in },
        onSendNearbyChat: @escaping (String) -> Void = { _ in },
        onFloaterPillClick: @escaping (String) -> Void = { _ in },
        onToggleCamHud: @escaping () -> Void = {},
        onDockButtonClick: ((DesktopDockButtonId) -> Void)? = nil,
        onTextInputFocusChanged: @escaping (Bool) -> Void = { _ in },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            state: state, telemetry: telemetry,
            labels: labels,
            onMenuAction: onMenuAction,
            onToggleFloater: onToggleFloater,
            onOpenBalance: onOpenBalance,
            onOpenAppearance: onOpenAppearance,
            onOpenParcelInfo: onOpenParcelInfo,
            onCopySlurl: onCopySlurl,
            onSendNearbyChat: onSendNearbyChat,
            onFloaterPillClick: onFloaterPillClick,
            onToggleCamHud: onToggleCamHud,
            onDockButtonClick: onDockButtonClick,
            onTextInputFocusChanged: onTextInputFocusChanged,
            content: content,
            modalContent: { EmptyView() }
        )
    }
}

// MARK: - Rez studio plan wizard sheet (mirror cycle 931)

/// Studio-plan wizard sheet, translated from Android
/// RezStudioPlanWizardDialog.kt @91fa27ef into iOS
/// parameters: single-window sheet (not a dialog),
/// touch targets >= 44pt, `.fileImporter` document
/// picker with security-scoped access (Android
/// OpenDocument `*/*`; `.pfs` has no registered UTType,
/// so data/json are accepted and the codec validates),
/// `interactiveDismissDisabled` while a rez runs.
/// Gating is the c924 `StudioPlanWizardPolicy` /
/// `StudioPlanPickerPolicy` seam verbatim — this view
/// invents no gate of its own. Caller owns preflight
/// snapshots, the texture quote, and the rez itself
/// (coordinator/session wiring still owed); Cancel
/// asks the caller to cancel, and the `.cancelled`
/// outcome returns through `onRez`. UNVERIFIED-ON-APPLE.
struct RezStudioPlanWizardSheetView: View {
    var labels: StudioPlanWizardLabels = .english
    var failureLabels: StudioPlanFailureLabels = .english
    let isConnected: Bool
    var preflightForPlan:
        (StudioPlan) -> StudioPlanPreflightResult?
    var onQuote: (StudioPlan) async throws
        -> StudioPlanTextureQuoteSummary
    var onRez: (
        StudioPlan, Bool, StudioPlanTextureQuoteSummary?,
        @escaping (StudioPlanRezProgress) -> Void
    ) async -> StudioPlanRezOutcome
    var onCancelRez: () -> Void = {}
    var onDismiss: () -> Void = {}
    var onStatus: (String, Bool) -> Void = { _, _ in }

    @Environment(\.linkpointTheme) private var theme
    @State private var plan: StudioPlan?
    @State private var loadError: String?
    @State private var uploadLocalTextures = true
    @State private var isQuoting = false
    @State private var quoteSummary:
        StudioPlanTextureQuoteSummary?
    @State private var quoteError: String?
    @State private var isRunning = false
    @State private var progress: StudioPlanRezProgress?
    @State private var outcome: StudioPlanRezOutcome?
    @State private var showPicker = false

    init(
        labels: StudioPlanWizardLabels = .english,
        failureLabels: StudioPlanFailureLabels = .english,
        isConnected: Bool,
        initialPlan: StudioPlan? = nil,
        preflightForPlan: @escaping (StudioPlan)
            -> StudioPlanPreflightResult?,
        onQuote: @escaping (StudioPlan) async throws
            -> StudioPlanTextureQuoteSummary,
        onRez: @escaping (
            StudioPlan, Bool,
            StudioPlanTextureQuoteSummary?,
            @escaping (StudioPlanRezProgress) -> Void
        ) async -> StudioPlanRezOutcome,
        onCancelRez: @escaping () -> Void = {},
        onDismiss: @escaping () -> Void = {},
        onStatus: @escaping (String, Bool) -> Void
            = { _, _ in }
    ) {
        self.labels = labels
        self.failureLabels = failureLabels
        self.isConnected = isConnected
        self.preflightForPlan = preflightForPlan
        self.onQuote = onQuote
        self.onRez = onRez
        self.onCancelRez = onCancelRez
        self.onDismiss = onDismiss
        self.onStatus = onStatus
        _plan = State(initialValue: initialPlan)
    }

    private var preflight: StudioPlanPreflightResult? {
        plan.flatMap(preflightForPlan)
    }

    private var wizardState: StudioPlanWizardState {
        StudioPlanWizardState(
            hasPlan: plan != nil,
            preflight: preflight,
            isRunning: isRunning,
            hasProgress: progress != nil,
            hasOutcome: outcome != nil,
            isQuoting: isQuoting,
            isConnected: isConnected,
            referencedLocalTextureCount: plan?.referencedLocalTextureIds().count
                ?? 0
        )
    }

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading, spacing: 16
            ) {
                Text(labels.subtitle)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(.secondary)
                if StudioPlanWizardPolicy
                    .pickerVisible(wizardState) {
                    pickerSection
                }
                switch StudioPlanWizardPolicy
                    .section(wizardState) {
                case .progress:
                    if let progress {
                        progressSection(progress)
                    }
                case .outcome:
                    if let outcome {
                        outcomeSection(outcome)
                    }
                case .preflight:
                    if let preflight {
                        preflightSection(preflight)
                        if StudioPlanWizardPolicy
                            .texturesVisible(
                                wizardState
                            ) {
                            texturesSection
                        }
                    }
                case .none:
                    EmptyView()
                }
            }
            .padding()
            .frame(maxWidth: .infinity,
                   alignment: .leading)
        }
        .toolbar {
            ToolbarItem(
                placement: .cancellationAction
            ) {
                if StudioPlanWizardPolicy
                    .showsCancelButton(wizardState) {
                    Button(labels.cancelButton) {
                        onCancelRez()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(
                        "rez_studio_plan_cancel_button"
                    )
                } else {
                    Button(labels.closeButton) {
                        onDismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(
                        "rez_studio_plan_dismiss_button"
                    )
                }
            }
            if StudioPlanWizardPolicy
                .showsRezButton(wizardState) {
                ToolbarItem(
                    placement: .confirmationAction
                ) {
                    Button(labels.rezButton) {
                        startRez()
                    }
                    .disabled(!StudioPlanWizardPolicy
                        .rezEnabled(wizardState))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(
                        "rez_studio_plan_rez_button"
                    )
                }
            }
        }
        .linkpointSheetChrome(
            verbatimTitle: labels.title,
            showsDismissButton: false
        )
        .interactiveDismissDisabled(isRunning)
        // Session 1851: a rez in flight guards swipe;
        // feed it so a forced disappearance mid-rez
        // is not attributed to the user (c983).
        .linkpointSheetCanDismiss(!isRunning)
        .fileImporter(
            isPresented: $showPicker,
            allowedContentTypes: [.data, .json]
        ) { result in
            handlePicker(result)
        }
        .accessibilityIdentifier(
            "rez_studio_plan_wizard_dialog"
        )
    }

    private var pickerSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Text(labels.sectionPlan)
                .linkpointFont(.headline)
            if let plan {
                Text(plan.name)
                    .linkpointFont(.title3, weight: .semibold)
                    .accessibilityIdentifier(
                        "rez_studio_plan_name"
                    )
                Text(labels.primCount(plan.prims.count))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "rez_studio_plan_prim_count"
                    )
            } else {
                Text(labels.emptyHint)
                    .foregroundStyle(.secondary)
            }
            Button {
                showPicker = true
            } label: {
                Label(
                    plan == nil
                        ? labels.pickFile
                        : labels.changeFile,
                    systemImage: LinkpointIcons.Inventory.folderOpen.systemName
                )
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
            .accessibilityIdentifier(
                "rez_studio_plan_pick_file_button"
            )
            if let loadError {
                banner(loadError, tone: theme.statusColor(.error))
                    .accessibilityIdentifier(
                        "rez_studio_plan_load_error"
                    )
            }
        }
    }

    private func preflightSection(
        _ preflight: StudioPlanPreflightResult
    ) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Divider()
            Text(labels.sectionPreflight)
                .linkpointFont(.headline)
            Text(labels.parcelMessage(
                name: preflight.parcelName
            ))
            .accessibilityIdentifier(
                "rez_studio_plan_parcel_name"
            )
            Text(preflight.canCreateObjects
                ? labels.permissionAllowed
                : labels.permissionDenied)
                .foregroundStyle(
                    preflight.canCreateObjects
                        ? theme.scheme.onSurface.color
                        : theme.statusColor(.error)
                )
                .accessibilityIdentifier(
                    "rez_studio_plan_permission_status"
                )
            Text(labels.capacityMessage(
                required: preflight.requiredPrims,
                remaining: preflight.remainingPrims
            ))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier(
                "rez_studio_plan_capacity_status"
            )
            ForEach(
                Array(preflight.blockers.enumerated()),
                id: \.offset
            ) { index, blocker in
                banner(labels.blockerMessage(blocker),
                       tone: theme.statusColor(.error))
                    .accessibilityIdentifier(
                        "rez_studio_plan_blocker_\(index)"
                    )
            }
        }
    }

    private var texturesSection: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            Divider()
            Text(labels.sectionTextures)
                .linkpointFont(.headline)
            Text(labels.localTextureCount(
                wizardState
                    .referencedLocalTextureCount
            ))
            AccessibleSwitchRow(
                title: labels.uploadToggle,
                isOn: $uploadLocalTextures,
                summary: labels.uploadToggleSummary,
                accessibilityIdentifier: "rez_studio_plan_upload_textures_toggle"
            )
            if uploadLocalTextures {
                HStack(spacing: theme.spacing(.regular)) {
                    Button(labels.quoteButton) {
                        requestQuote()
                    }
                    .buttonStyle(.bordered)
                    .disabled(!StudioPlanWizardPolicy
                        .canQuote(wizardState))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier(
                        "rez_studio_plan_quote_button"
                    )
                    if isQuoting {
                        ProgressView()
                        Text(labels.quoting)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let quoteSummary {
                        Text(labels.quoteTotalMessage(
                            price: quoteSummary
                                .totalUploadPrice
                        ))
                        .fontWeight(.medium)
                        .accessibilityIdentifier(
                            "rez_studio_plan_quote_total"
                        )
                    }
                }
            }
            if let quoteError {
                banner(quoteError, tone: theme.statusColor(.warning))
                    .accessibilityIdentifier(
                        "rez_studio_plan_quote_error"
                    )
            }
        }
    }

    private func progressSection(
        _ progress: StudioPlanRezProgress
    ) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            HStack(spacing: theme.spacing(.regular)) {
                ProgressView()
                Text(labels.phaseMessage(progress))
                    .fontWeight(.medium)
                    .accessibilityIdentifier(
                        "rez_studio_plan_phase_text"
                    )
            }
            ProgressView(
                value: StudioPlanWizardPolicy
                    .progressFraction(progress)
            )
            Text(labels.progressStepMessage(progress))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier(
            "rez_studio_plan_progress_card"
        )
    }

    private func outcomeSection(
        _ outcome: StudioPlanRezOutcome
    ) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing(.regular)) {
            ForEach(
                Array(labels.outcomeMessages(
                    outcome,
                    failureLabels: failureLabels
                )
                .enumerated()),
                id: \.offset
            ) { _, line in
                banner(line, tone: outcomeTone(outcome))
            }
        }
        .accessibilityIdentifier(
            "rez_studio_plan_outcome_section"
        )
    }

    private func outcomeTone(
        _ outcome: StudioPlanRezOutcome
    ) -> Color {
        switch outcome {
        case .completed:
            return theme.statusColor(.positive)
        case .cancelled:
            return theme.statusColor(.warning)
        case .interrupted, .blocked, .failed:
            return theme.statusColor(.error)
        }
    }

    private func banner(
        _ message: String, tone: Color
    ) -> some View {
        Text(message)
            .linkpointPadding(.regular)
            .frame(maxWidth: .infinity,
                   alignment: .leading)
            .background(
                tone.opacity(0.15),
                in: RoundedRectangle(cornerRadius: theme.layout.cornerSmall)
            )
    }

    private func apply(
        _ effects: StudioPlanPickerEffects
    ) {
        if effects.clearsLoadError {
            loadError = nil
        }
        if effects.clearsOutcome {
            outcome = nil
        }
        if effects.clearsPlan {
            plan = nil
        }
        if effects.resetsQuote {
            quoteSummary = nil
            quoteError = nil
        }
    }

    /// Picker callback (kt:147-182). A user cancel is
    /// Android's null-uri cancel: strict no-op, previous
    /// plan/outcome/error survive. A non-cancel picker
    /// failure is Android 33abd6b1's safeLaunch arm:
    /// surface the load-failed status, plan survives.
    private func handlePicker(
        _ result: Result<URL, Error>
    ) {
        if case .failure(let error) = result {
            apply(StudioPlanPickerPolicy
                .effects(for: .cancelled))
            if DocumentPickerFailurePolicy
                .shouldSurfaceError(
                    for: DocumentPickerFailurePolicy
                        .outcome(for: error)
                )
            {
                loadError = labels.loadErrorMessage(
                    detail: error.localizedDescription
                )
            }
            return
        }
        guard case .success(let url) = result else {
            return
        }
        apply(StudioPlanPickerPolicy
            .effects(for: .loadStarted))
        let scoped = url
            .startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let raw = try? String(
            contentsOf: url, encoding: .utf8
        ) else {
            apply(StudioPlanPickerPolicy
                .effects(for: .loadFailed))
            loadError = labels.loadErrorMessage(
                detail: labels.errorOpenFile
            )
            return
        }
        switch StudioPlanCodec.parse(raw) {
        case .success(let parsed):
            apply(StudioPlanPickerPolicy
                .effects(for: .loaded))
            plan = parsed
        case .failure(let failure):
            apply(StudioPlanPickerPolicy
                .effects(for: .loadFailed))
            loadError = labels.loadErrorMessage(
                detail: failureLabels.message(
                    for: failure
                )
            )
        }
    }

    private func requestQuote() {
        guard let plan else { return }
        isQuoting = true
        quoteError = nil
        Task { @MainActor in
            do {
                quoteSummary = try await onQuote(plan)
            } catch {
                quoteError = labels.quoteErrorMessage(
                    detail: error.localizedDescription
                )
            }
            isQuoting = false
        }
    }

    /// Android `startRez` (kt:188-232): weaker guard
    /// than the button gate, initial progress snapshot
    /// first, completed summary posted via onStatus,
    /// progress cleared whatever the outcome.
    private func startRez() {
        guard let plan,
              StudioPlanWizardPolicy
                  .canStartRez(wizardState)
        else { return }
        isRunning = true
        outcome = nil
        progress = StudioPlanWizardPolicy
            .initialProgress(
                planName: plan.name,
                primCount: plan.prims.count
            )
        let upload = uploadLocalTextures
        let prequoted = quoteSummary
        Task { @MainActor in
            let result = await onRez(
                plan, upload, prequoted
            ) { snapshot in
                Task { @MainActor in
                    progress = snapshot
                }
            }
            outcome = result
            if case .completed(
                let count, let linked, _, _
            ) = result {
                onStatus(
                    labels.completedMessage(
                        rezzedCount: count,
                        linked: linked
                    ),
                    false
                )
            }
            progress = nil
            isRunning = false
        }
    }
}

// MARK: - Desktop chrome root adoption (session 1783)

/// Width feed for the chrome gate: background
/// GeometryReader + preference, so adoption never
/// forces a GeometryReader layout pass on content.
private struct DesktopChromeWidthPreferenceKey:
    PreferenceKey {
    static var defaultValue: Double = 0
    static func reduce(
        value: inout Double,
        nextValue: () -> Double
    ) {
        value = nextValue()
    }
}

/// App-root adoption of DesktopChromeHostView
/// (s1782): owns the desktop_floaters_enabled
/// preference (Android Prefs.kt key verbatim,
/// opt-in default off on iOS -- no desktop-class
/// environment detection invented), the
/// DesktopModeGate width verdict, the 30s clock
/// refresh that runs only while desktop mode is
/// enabled (Android Root.kt:1334-1340), telemetry
/// derivation, and menu/dock dispatch into
/// ShellCommandRouter via
/// DesktopMenuActionRoutingPolicy. Nearby chat
/// forwards only while connected (Root.kt:
/// 1371-1376). Balance/fps telemetry is fed live
/// (s1784). Sitting state for toggleSit,
/// balance/cam-HUD taps and unmapped menu actions
/// stay unrouted until a live source exists --
/// disclosed, not faked.
/// UNVERIFIED-ON-APPLE.
struct DesktopChromeRootView<Content: View>: View {
    var isConnected: Bool = false
    var regionName: String?
    /// Live parcel snapshot (`TeleportStore.currentParcel`); nil while
    /// disconnected or before first parcel update.
    var currentParcel: ParcelSnapshot?
    /// Live self coordinates (`TeleportStore.minimapSnapshot?.selfPosition`)
    /// for Copy SLURL actions; nil when unavailable.
    var selfPosition: (x: Double, y: Double, z: Double)?
    /// Live L$ balance (CommerceInventoryStore.
    /// lindenBalance); nil until first fetch.
    var balanceLinden: Int?
    /// Live client fps (SceneDiagnosticsSnapshot.fps
    /// via RenderingSettingsStore.sceneDiagnostics);
    /// nil until the first frame publishes.
    var fps: Int?
    /// Privacy Shield masking (Android
    /// PrivacyShield.formatBalance): fed live at
    /// the app root (s1785) from PrivacyShieldState
    /// -- persisted manual toggle OR live screen
    /// capture.
    var isPrivacyShieldActive: Bool = false
    /// Session 1790: effective hide-location gate
    /// (Android rememberShellTelemetrySummary
    /// hideLocation: RLVa @showloc OR Privacy Shield,
    /// resolved at the app root via
    /// RlvaUiGateDecision.applyingPrivacyShield).
    /// While true the telemetry strip shows neither
    /// the region name nor its maturity letter;
    /// session/minimap state keeps the real values.
    var hideLocation: Bool = false
    /// Region maturity letter (Android G/M/A from
    /// region access 13/21/42). No honest iOS feed
    /// yet: the seeded current-region map block
    /// defaults access to 13 when unknown, so
    /// deriving G from it would fabricate a rating.
    /// Stays nil until region access carries
    /// provenance; the gate below already covers it.
    var regionMaturity: String?
    var onSendNearbyChat: (String) -> Void = { _ in }
    @ViewBuilder var content: () -> Content

    @Environment(ShellCommandRouter.self)
    private var shellCommandRouter
    @Environment(\.locale) private var locale
    @AppStorage("desktop_floaters_enabled")
    private var desktopFloatersEnabled = false
    @State private var widthPt: Double = 0
    @State private var clockText: String = "—"
    @State private var showingShortcutSheet = false

    static func isEnabled(
        widthPt: Double,
        desktopFloatersEnabled: Bool
    ) -> Bool {
        DesktopModeGate.isDesktopMode(
            widthPt: widthPt,
            desktopFloatersEnabled: desktopFloatersEnabled
        )
    }

    /// Android PrivacyShield.formatBalance shape:
    /// masked label from the catalog
    /// (privacy_shield_masked_balance, bullet form
    /// in every locale), else grouped
    /// "L$ 4,250", nil "L$ \u{2014}". Bidi-isolated
    /// like ObjectBuySheetLogic.balanceFormatted,
    /// whose no-space shape is the buy-sheet form,
    /// not top chrome.
    static func balanceText(
        balanceLinden: Int?,
        isPrivacyShieldActive: Bool,
        locale: Locale = .current
    ) -> String {
        if isPrivacyShieldActive {
            return BidiIsolationPolicy.isolateLtr(
                PrivacyShieldMaskedBalanceLabels.label(
                    in: locale
                ),
                locale: locale
            )
        }
        guard let balanceLinden else {
            return BidiIsolationPolicy.isolateLtr(
                "L$ \u{2014}", locale: locale
            )
        }
        return BidiIsolationPolicy.isolateLtr(
            "L$ \(ObjectBuySheetLogic.formatLinden(balanceLinden))",
            locale: locale
        )
    }

    /// Android ShellChromePrimitives region pair:
    /// hideLocation -> (null, null), else the name
    /// and maturity pass through (blank-trimming is
    /// DesktopTelemetryPresentation's job, as on
    /// Android the strip trims at render).
    static func regionTelemetry(
        regionName: String?,
        regionMaturity: String?,
        hideLocation: Bool
    ) -> (name: String?, maturity: String?) {
        guard !hideLocation else { return (nil, nil) }
        return (regionName, regionMaturity)
    }

    static func shouldForwardNearbyChat(
        isConnected: Bool
    ) -> Bool {
        isConnected
    }

    static func clockText(
        date: Date,
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale =
            Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private var enabled: Bool {
        Self.isEnabled(
            widthPt: widthPt,
            desktopFloatersEnabled: desktopFloatersEnabled
        )
    }

    private func route(_ action: DesktopMenuAction) {
        if DesktopShortcutSheetPolicy.presentsSheet(
            for: action
        ) {
            showingShortcutSheet = true
            return
        }
        if let command =
            DesktopMenuActionRoutingPolicy.command(
                for: action
            ) {
            shellCommandRouter.send(command)
        }
    }

    var body: some View {
        DesktopChromeHostView(
            state: DesktopChromeState(
                enabled: enabled,
                clockText: clockText
            ),
            telemetry: DesktopTelemetryPresentation(
                balance: Self.balanceText(
                    balanceLinden: balanceLinden,
                    isPrivacyShieldActive: isPrivacyShieldActive
                ),
                isConnected: isConnected,
                regionName: Self.regionTelemetry(
                    regionName: regionName,
                    regionMaturity: regionMaturity,
                    hideLocation: hideLocation
                ).name,
                regionMaturity: Self.regionTelemetry(
                    regionName: regionName,
                    regionMaturity: regionMaturity,
                    hideLocation: hideLocation
                ).maturity,
                fps: fps,
                clockText: clockText,
                labels: .english,
                parcelStatus: isConnected
                    ? ParcelStatusBarPolicy.presentation(
                        parcel: currentParcel,
                        regionName: regionName,
                        regionMaturity: regionMaturity,
                        selfPosition: selfPosition,
                        hideLocation: hideLocation,
                        locale: locale
                    )
                    : nil
            ),
            onMenuAction: route,
            onToggleFloater: { id in
                if let command =
                    DesktopMenuActionRoutingPolicy
                        .command(forFloaterId: id) {
                    shellCommandRouter.send(command)
                }
            },
            onOpenAppearance: {
                shellCommandRouter.send(.openAppearance)
            },
            onOpenParcelInfo: {
                guard !hideLocation else { return }
                shellCommandRouter.send(.openParcelInfo)
            },
            onCopySlurl: { slurl in
                guard !hideLocation else { return }
                PlatformBridge.copyToClipboard(slurl)
            },
            onSendNearbyChat: { line in
                if Self.shouldForwardNearbyChat(
                    isConnected: isConnected
                ) {
                    onSendNearbyChat(line)
                }
            },
            content: content
        )
        .background {
            GeometryReader { geo in
                Color.clear.preference(
                    key: DesktopChromeWidthPreferenceKey
                        .self,
                    value: Double(geo.size.width)
                )
            }
        }
        .onPreferenceChange(
            DesktopChromeWidthPreferenceKey.self
        ) { widthPt = $0 }
        .task(id: enabled) {
            guard DesktopModeGate.shouldRunClock(
                isDesktopMode: enabled
            ) else {
                return
            }
            while !Task.isCancelled {
                clockText = Self.clockText(
                    date: Date()
                )
                try? await Task.sleep(
                    nanoseconds: UInt64(
                        DesktopModeGate
                            .clockRefreshSeconds
                            * 1_000_000_000
                    )
                )
            }
        }
        .sheet(isPresented: $showingShortcutSheet) {
            DesktopShortcutSheetView(
                onClose: {
                    showingShortcutSheet = false
                }
            )
        }
    }
}

// Mirror cycle 933 (iOS): studio-plan wizard app-root
// adoption seam, staged in c932 under the s1784 lock and
// landed here appended to this file (pbxproj-registered)
// rather than as a new file. UNVERIFIED-ON-APPLE.

/// Presentation gate for the studio-plan wizard at the
/// app root, in iOS parameters: single-window sheet,
/// touch entry point, safe areas left to the sheet's
/// own NavigationStack. The wizard may be presented
/// only from the Build surface while connected — the
/// same connected-only rule the c931 sheet's preflight
/// assumes. Disconnected or off-Build presentation is
/// refused, never approximated.
enum RezStudioPlanWizardRootPolicy {
    static func canPresent(
        isConnected: Bool,
        isBuildSurfaceActive: Bool
    ) -> Bool {
        isConnected && isBuildSurfaceActive
    }

    /// iOS lifecycle: backgrounding mid-rez must not
    /// silently cancel or fake completion. The root
    /// surfaces a status line and leaves the rez task
    /// to the coordinator closure that owns it; the
    /// sheet already blocks interactive dismissal
    /// while running.
    static func shouldWarnOnBackground(
        isWizardPresented: Bool
    ) -> Bool {
        isWizardPresented
    }
}

/// App-root adoption seam for `RezStudioPlanWizardSheetView`
/// (c931). Caller (Build surface / app root) supplies the
/// live closures the sheet already requires — preflight
/// snapshot, texture quote, rez, cancel — so this wrapper
/// invents no coordinator and no protocol behaviour.
/// Entry is a >=44pt touch target; presentation is a
/// sheet (single-window iOS), not a macOS window/panel.
struct RezStudioPlanWizardRootView: View {
    var labels: StudioPlanWizardLabels = .english
    var failureLabels: StudioPlanFailureLabels = .english
    let isConnected: Bool
    let isBuildSurfaceActive: Bool
    var preflightForPlan:
        (StudioPlan) -> StudioPlanPreflightResult?
    var onQuote: (StudioPlan) async throws
        -> StudioPlanTextureQuoteSummary
    var onRez: (
        StudioPlan, Bool, StudioPlanTextureQuoteSummary?,
        @escaping (StudioPlanRezProgress) -> Void
    ) async -> StudioPlanRezOutcome
    var onCancelRez: () -> Void = {}
    var onStatus: (String, Bool) -> Void = { _, _ in }

    @State private var isPresented = false
    @Environment(\.scenePhase) private var scenePhase

    private var canPresent: Bool {
        RezStudioPlanWizardRootPolicy.canPresent(
            isConnected: isConnected,
            isBuildSurfaceActive: isBuildSurfaceActive
        )
    }

    var body: some View {
        Button {
            if canPresent {
                isPresented = true
            }
        } label: {
            Label(labels.title, systemImage: "hammer")
                .frame(minHeight: 44)
        }
        .disabled(!canPresent)
        .accessibilityIdentifier(
            "rez-studio-plan-wizard-entry"
        )
        .sheet(isPresented: $isPresented) {
            RezStudioPlanWizardSheetView(
                labels: labels,
                failureLabels: failureLabels,
                isConnected: isConnected,
                preflightForPlan: preflightForPlan,
                onQuote: onQuote,
                onRez: onRez,
                onCancelRez: onCancelRez,
                onDismiss: { isPresented = false },
                onStatus: onStatus
            )
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background,
               RezStudioPlanWizardRootPolicy
                   .shouldWarnOnBackground(
                       isWizardPresented: isPresented
                   ) {
                onStatus(
                    "Studio plan wizard backgrounded; "
                        + "rez state is owned by the "
                        + "coordinator and was not "
                        + "cancelled.",
                    false
                )
            }
        }
    }
}

/// Session 1787: top-bar Privacy Shield pill (Android
/// PrivacyShieldHeaderPill): visible only while active,
/// 48pt target, tap outcome resolved by
/// PrivacyShieldNoticePolicy at the app root.
struct PrivacyShieldHeaderPillView: View {
    let state: PrivacyShieldState
    let onTap: () -> Void
    @Environment(\.locale) private var locale

    var body: some View {
        if state.isActive {
            Button(action: onTap) {
                HStack(spacing: 4) {
                    Image(systemName: LinkpointIcons.System.permissionsShield.systemName)
                        .accessibilityHidden(true)
                    Text(
                        PrivacyShieldBannerLabels
                            .pillLabel(in: locale)
                    )
                    .linkpointFont(.subheadline, weight: .semibold)
                    .lineLimit(1)
                }
                .linkpointPadding(.horizontal, .regular)
                .frame(minWidth: 48, minHeight: 48)
                .background(
                    Capsule().fill(
                        Color.accentColor.opacity(0.18)
                    )
                )
                .overlay(
                    Capsule().stroke(
                        Color.accentColor, lineWidth: 1
                    )
                )
            }
            .buttonStyle(.linkpointFocusableCapsule)
            .accessibilityLabel(
                PrivacyShieldBannerLabels
                    .pillContentDescription(in: locale)
            )
            .accessibilityValue(
                PrivacyShieldBannerLabels
                    .pillStateDescription(
                        state, in: locale
                    )
            )
            .accessibilityHint(
                PrivacyShieldBannerLabels
                    .pillActionLabel(state, in: locale)
            )
            .accessibilityIdentifier(
                "topbar_privacy_shield_pill"
            )
        }
    }
}

/// Session 1787: screenshot-detected banner (Android
/// PrivacyShieldScreenshotBanner): non-blocking, Enable
/// writes the manual toggle, dismiss clears the notice.
struct PrivacyShieldScreenshotBannerView: View {
    let onEnable: () -> Void
    let onDismiss: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: theme.spacing(.regular)) {
            Image(systemName: LinkpointIcons.System.permissionsShield.systemName)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                Text(
                    PrivacyShieldBannerLabels
                        .screenshotTitle(in: locale)
                )
                .linkpointFont(.subheadline, weight: .semibold)
                Text(
                    PrivacyShieldBannerLabels
                        .screenshotBody(in: locale)
                )
                .linkpointFont(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(
                PrivacyShieldBannerLabels
                    .screenshotEnable(in: locale),
                action: onEnable
            )
            .linkpointFont(.subheadline, weight: .semibold)
            .frame(minHeight: 48)
            .accessibilityIdentifier(
                "privacy_shield_screenshot_banner_enable"
            )
            Button(action: onDismiss) {
                Image(systemName: LinkpointIcons.Action.close.systemName)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                PrivacyShieldBannerLabels
                    .dismiss(in: locale)
            )
            .accessibilityIdentifier(
                "privacy_shield_screenshot_banner_dismiss"
            )
        }
        .linkpointPadding(.horizontal, .comfortable)
        .linkpointPadding(.vertical, .regular)
        .frame(maxWidth: 460)
        .background(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .stroke(
                    Color.accentColor.opacity(0.65),
                    lineWidth: 1
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            "privacy_shield_screenshot_banner"
        )
    }
}

/// Session 1787: recording-locked notice (Android
/// privacy_shield_topbar_recording_locked_snackbar),
/// shown when the pill is tapped while capture forces
/// the shield on; dismiss only, manual pref untouched.
struct PrivacyShieldRecordingLockedView: View {
    let onDismiss: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        HStack(alignment: .center, spacing: theme.spacing(.regular)) {
            Image(systemName: LinkpointIcons.System.permissionsShield.systemName)
                .accessibilityHidden(true)
            Text(
                PrivacyShieldBannerLabels
                    .recordingLocked(in: locale)
            )
            .linkpointFont(.caption)
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: LinkpointIcons.Action.close.systemName)
                    .frame(minWidth: 48, minHeight: 48)
            }
            .buttonStyle(.linkpointFocusable)
            .accessibilityLabel(
                PrivacyShieldBannerLabels
                    .dismiss(in: locale)
            )
            .accessibilityIdentifier(
                "topbar_privacy_shield_recording_locked_dismiss"
            )
        }
        .linkpointPadding(.horizontal, .comfortable)
        .linkpointPadding(.vertical, .regular)
        .frame(maxWidth: 460)
        .background(
            RoundedRectangle(cornerRadius: theme.layout.cornerMedium)
                .fill(.regularMaterial)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(
            "topbar_privacy_shield_recording_locked"
        )
    }
}

/// Session 1802 (c943 stage): coordinator closures for
/// the studio-plan wizard root (c933), assembled in one
/// place so the Build surface / app root does not
/// hand-wire four closures at the call site. The quote
/// closure is the live seam already on the session
/// store (`quoteStudioPlanLocalTextures`,
/// CommerceInventoryStore.swift, over
/// StudioPlanQuotePolicy s1774); preflight / rez /
/// cancel stay caller-owned because no iOS rez session
/// exists yet -- this adapter invents no coordinator
/// and no protocol behaviour (Android passes its live
/// session into RezStudioPlanWizardDialog,
/// BuildStudioSheet.kt:1587-1593; iOS has no
/// equivalent session object to pass, so closures are
/// the translation). iOS parameters only: single-
/// window sheet via the c933 root view, >=44pt entry,
/// safe areas left to the sheet; no macOS window/menu
/// assumptions. UNVERIFIED-ON-APPLE.
/// Session 1819: live preflight supplier for the
/// studio-plan wizard -- the `preflightForPlan` half of
/// the s1802 closures, built from the same live snapshots
/// the app already holds (teleport store parcel, commerce
/// store self/connection, social store groups), mirroring
/// Android passing its live session into
/// RezStudioPlanWizardDialog (BuildStudioSheet.kt:545
/// `rlvaAllowsRez`, dialog:173 session AND). The rez /
/// cancel half still has no iOS session, so this supplier
/// alone does not enable the s1816 entry; it removes the
/// hand-rolled preflight a rez session would otherwise
/// need. A parcel whose flags the grid has not reported
/// (`flags == nil`) maps to no parcel -- preflight then
/// reports `.parcelUnavailable` instead of fabricating a
/// create/capacity verdict from zeroed flags. Group
/// powers keep their raw bit pattern (`UInt64` ->
/// `Int64(bitPattern:)`), as `StudioPlanPreflightGroup`
/// documents. `rlvaAllowsRez` is an input: iOS has no
/// `session.rlva.canRez()` equivalent yet, so no
/// restriction name is invented here. UNVERIFIED-ON-APPLE.
struct StudioPlanPreflightSupplier {
    var isConnected: Bool
    var parcel: ParcelSnapshot?
    var selfId: UUID?
    var activeGroupId: UUID?
    var groups: [GroupMembership] = []
    var rlvaAllowsRez: Bool
    var isGodlike: Bool = false

    var preflightParcel: StudioPlanPreflightParcel? {
        guard let parcel, let flags = parcel.flags else {
            return nil
        }
        return StudioPlanPreflightParcel(
            localId: parcel.localId,
            name: parcel.name,
            ownerId: parcel.ownerId,
            groupId: parcel.groupId,
            isGroupOwned: parcel.isGroupOwned,
            parcelFlags: Int64(flags),
            maxPrims: parcel.maxPrims,
            totalPrims: parcel.totalPrims
        )
    }

    func preflight(
        for plan: StudioPlan
    ) -> StudioPlanPreflightResult {
        StudioPlanPreflightPolicy.evaluate(
            isConnected: isConnected,
            parcel: preflightParcel,
            selfId: selfId,
            activeGroupId: activeGroupId,
            groups: groups.map {
                StudioPlanPreflightGroup(
                    id: $0.id,
                    powers: Int64(bitPattern: $0.powers)
                )
            },
            rlvaAllowsRez: rlvaAllowsRez,
            requiredPrims: plan.prims.count,
            isGodlike: isGodlike
        )
    }

    /// Closure in the exact s1802 shape, capturing this
    /// snapshot; rebuild the supplier per presentation so
    /// parcel/group state is never stale across sheets.
    var preflightClosure:
        (StudioPlan) -> StudioPlanPreflightResult? {
        { plan in preflight(for: plan) }
    }
}

/// Session 1820: rez-session supplier -- the `onRez` /
/// `onCancelRez` half of the s1802 closures, mirroring
/// Android `StudioPlanRezzer.rezPlan` phase order
/// (StudioPlanRezzer.kt:932-1156 @cc4aaae1): preflight
/// gate, sequential prim dispatch with progress, await
/// each prim's ObjectUpdate, root-first link for
/// multi-prim plans, typed cancelled / interrupted /
/// failed outcomes. iOS seams are injected closures over
/// verbs that already exist (CommerceInventoryStore
/// createPrim / linkObjects, scene root localIds), so no
/// protocol behaviour is invented. Disclosed gaps versus
/// Android, entry stays unwired until they land: shape /
/// transform /
/// name / flags / texture application is the caller's
/// `applyPrim` hook (no-op default), and new-prim
/// matching is first-new-root-localId because the iOS
/// candidate seam carries no position / owner / shape
/// for Android's radius+owner+curve match. Await timeout
/// is Android's 10s default. Session 1824 adds the
/// deselect seam: Android deselects a matched prim after
/// applying it when the match was create-selected or
/// inspected during matching (kt:1741-1743, kt:2072-2079
/// @24f901a1); iOS has no deselect verb and its candidate
/// seam carries no create-selected flag yet, so the
/// signal and verb are injected closures defaulting to
/// false / no-op -- the scene adapter supplies both when
/// it lands, nothing is deselected unwired. Session 1841
/// wires local-texture upload: when upload is requested
/// and the plan references local textures, the c975
/// promotion sequencer runs first (upload -> promote per
/// id), the plan's texture refs are rewritten through
/// the mapping, and only then do prims rez; a failed
/// upload or a missing upload closure fails closed with
/// zero prims rezzed, exactly as before. The scene
/// adapter supplies the store upload/promote verbs.
/// UNVERIFIED-ON-APPLE.
@MainActor
final class StudioPlanRezSessionSupplier {
    var anchor: SIMD3<Float>
    var isConnected: () -> Bool
    var preflight:
        ((StudioPlan) -> StudioPlanPreflightResult?)?
    var createPrim: (
        PrimCreationPreset, SIMD3<Float>, SIMD3<Float>
    ) -> Bool
    /// Root (parentless, non-avatar) localIds currently
    /// in the scene; caller filters its candidate seam.
    var rootLocalIds: () -> [Int64]
    var applyPrim: (
        (Int64, StudioPlanPrimBody, SIMD3<Float>) -> Void
    )?
    /// Matched-prim deselect signal (Android
    /// `MatchedRezzedPrim.needsDeselect`): true when the
    /// match was create-selected or inspected while
    /// matching. Defaults false; the scene adapter feeds
    /// the real signal once its candidate seam carries
    /// update flags.
    var needsDeselect: (Int64) -> Bool
    /// Deselect verb (Android `deselectObject`); no iOS
    /// bridge verb exists yet, defaults to no-op.
    var deselectObject: (Int64) -> Void
    /// Local-texture upload verb: confirmed server asset
    /// id for one referenced local id, nil on failure
    /// (missing payload, transport, quote). Nil closure
    /// keeps the pre-s1841 fail-closed behaviour.
    var uploadLocalTexture:
        (@MainActor (StudioPlan, UUID) async -> UUID?)?
    /// Session 1844: referenced ids whose bundled
    /// payload cannot resolve (embedded or registry).
    /// Checked before any upload so a missing payload
    /// spends no upload fee on earlier ids (Android
    /// 47573f03); nil keeps the prequoted-only check.
    var missingLocalTexturePayloads:
        ((StudioPlan, [UUID]) -> [UUID])?
    /// Promotion verb, called once per successful upload
    /// before the next (store `promoteLocalTexture`).
    var promoteLocalTexture:
        @MainActor (UUID, UUID) -> Void
    var linkObjects: ([Int64]) -> Bool
    var pollIntervalMs: Int
    var timeoutMs: Int
    var sleepMs: (Int) async -> Void
    private(set) var cancelRequested = false

    init(
        anchor: SIMD3<Float>,
        isConnected: @escaping () -> Bool,
        preflight: ((StudioPlan)
            -> StudioPlanPreflightResult?)? = nil,
        createPrim: @escaping (
            PrimCreationPreset, SIMD3<Float>,
            SIMD3<Float>
        ) -> Bool,
        rootLocalIds: @escaping () -> [Int64],
        applyPrim: ((Int64, StudioPlanPrimBody,
                     SIMD3<Float>) -> Void)? = nil,
        needsDeselect: @escaping (Int64) -> Bool = {
            _ in false
        },
        deselectObject: @escaping (Int64) -> Void = {
            _ in
        },
        uploadLocalTexture: (@MainActor
            (StudioPlan, UUID) async -> UUID?)? = nil,
        missingLocalTexturePayloads:
            ((StudioPlan, [UUID]) -> [UUID])? = nil,
        promoteLocalTexture: @escaping @MainActor
            (UUID, UUID) -> Void = { _, _ in },
        linkObjects: @escaping ([Int64]) -> Bool,
        pollIntervalMs: Int = 250,
        timeoutMs: Int = 10_000,
        sleepMs: @escaping (Int) async -> Void = { ms in
            try? await Task.sleep(
                for: .milliseconds(ms)
            )
        }
    ) {
        self.anchor = anchor
        self.isConnected = isConnected
        self.preflight = preflight
        self.createPrim = createPrim
        self.rootLocalIds = rootLocalIds
        self.applyPrim = applyPrim
        self.needsDeselect = needsDeselect
        self.deselectObject = deselectObject
        self.uploadLocalTexture = uploadLocalTexture
        self.missingLocalTexturePayloads =
            missingLocalTexturePayloads
        self.promoteLocalTexture = promoteLocalTexture
        self.linkObjects = linkObjects
        self.pollIntervalMs = pollIntervalMs
        self.timeoutMs = timeoutMs
        self.sleepMs = sleepMs
    }

    func cancel() { cancelRequested = true }

    static func creationPreset(
        for preset: StudioPlanPrimPreset
    ) -> PrimCreationPreset {
        switch preset {
        case .box: return .box
        case .cylinder: return .cylinder
        case .prism: return .prism
        case .sphere: return .sphere
        case .torus: return .torus
        case .tube: return .tube
        case .ring: return .ring
        }
    }

    /// Android target clamp (kt:1076-1080): region XY
    /// 0...256, Z 0...4096, anchor + prim offset.
    static func targetPosition(
        anchor: SIMD3<Float>, offset: StudioPlanVec3
    ) -> SIMD3<Float> {
        SIMD3<Float>(
            min(max(anchor.x + offset.x, 0), 256),
            min(max(anchor.y + offset.y, 0), 256),
            min(max(anchor.z + offset.z, 0), 4096)
        )
    }

    static func rootFirst(
        _ localIds: [Int64], rootIndex: Int
    ) -> [Int64] {
        guard !localIds.isEmpty else { return [] }
        let root = min(
            max(rootIndex, 0), localIds.count - 1
        )
        return [localIds[root]] + localIds.enumerated()
            .filter { $0.offset != root }
            .map(\.element)
    }

    func rez(
        plan: StudioPlan,
        uploadLocalTextures: Bool,
        prequoted: StudioPlanTextureQuoteSummary?,
        onProgress: @escaping
        (StudioPlanRezProgress) -> Void = { _ in }
    ) async -> StudioPlanRezOutcome {
        if let preflight,
           let result = preflight(plan), !result.canRez {
            return .blocked(preflight: result)
        }
        var plan = plan
        var uploadedTexturesCount = 0
        let referenced = plan.referencedLocalTextureIds()
        if uploadLocalTextures, !referenced.isEmpty {
            // s1841: upload + promote every referenced
            // local texture before any prim rezzes; a
            // missing verb or a failed upload fails
            // closed (zero prims), never rezzes a plan
            // still pointing at synthetic local ids.
            // Session 1844: resolve every payload first
            // (prequoted missing ids plus the adapter
            // check) -- a missing payload fails typed
            // before any upload fee or prim, never
            // after earlier ids already uploaded.
            var missingSet = Set(
                prequoted?.missingPayloadIds ?? []
            )
            if let missingLocalTexturePayloads {
                missingSet.formUnion(
                    missingLocalTexturePayloads(
                        plan, referenced
                    )
                )
            }
            let missingIds = referenced.filter {
                missingSet.contains($0)
            }
            if !missingIds.isEmpty {
                return .failed(
                    rezzedCount: 0, localIds: [],
                    failure: .missingBundledAssetPayload(
                        missingTextureIds: missingIds
                    )
                )
            }
            guard let uploadLocalTexture else {
                return .failed(
                    rezzedCount: 0, localIds: [],
                    failure: .unexpectedError
                )
            }
            if cancelRequested || Task.isCancelled {
                return .cancelled(
                    rezzedCount: 0, localIds: []
                )
            }
            onProgress(StudioPlanRezProgress(
                phase: .uploadingTextures,
                currentStep: 0,
                totalSteps: plan.prims.count
                    + (plan.prims.count >= 2 ? 1 : 0),
                rezzedPrimsCount: 0,
                totalPrimsCount: plan.prims.count,
                uploadedTexturesCount: 0,
                totalTexturesCount: referenced.count,
                activeLabel: plan.name
            ))
            let promotion = await StudioPlanLocalTexturePromotion
                .run(
                    referenced: referenced,
                    upload: { localId in
                        await uploadLocalTexture(plan, localId)
                    },
                    promote: promoteLocalTexture
                )
            switch promotion {
            case .notNeeded:
                break
            case .promoted(let mappings):
                uploadedTexturesCount = mappings.count
                plan = StudioPlanLocalTexturePromotion
                    .rewrittenPlan(plan, mappings: mappings)
            case .failed:
                return .failed(
                    rezzedCount: 0, localIds: [],
                    failure: .unexpectedError
                )
            }
        }
        let totalSteps = plan.prims.count
            + (plan.prims.count >= 2 ? 1 : 0)
        var rezzed: [Int64] = []
        for (index, prim) in plan.prims.enumerated() {
            if cancelRequested || Task.isCancelled {
                return .cancelled(
                    rezzedCount: rezzed.count,
                    localIds: rezzed
                )
            }
            if !isConnected() {
                return .interrupted(
                    rezzedCount: rezzed.count,
                    localIds: rezzed,
                    interruption: .disconnectedAfterRezzingPrims(
                        rezzedCount: rezzed.count,
                        totalPrims: plan.prims.count
                    )
                )
            }
            onProgress(StudioPlanRezProgress(
                phase: .rezzingPrims,
                currentStep: index + 1,
                totalSteps: totalSteps,
                rezzedPrimsCount: rezzed.count,
                totalPrimsCount: plan.prims.count,
                activeLabel: prim.name
            ))
            let known = Set(rootLocalIds())
            let target = Self.targetPosition(
                anchor: anchor,
                offset: prim.positionOffset
            )
            guard createPrim(
                Self.creationPreset(for: prim.preset),
                target,
                SIMD3<Float>(
                    prim.scale.x, prim.scale.y,
                    prim.scale.z
                )
            )
            else {
                return .failed(
                    rezzedCount: rezzed.count,
                    localIds: rezzed,
                    failure: .rezBlockedBySession(
                        primName: prim.name
                    )
                )
            }
            var matched: Int64?
            var elapsedMs = 0
            while matched == nil {
                matched = rootLocalIds().first {
                    $0 > 0 && !known.contains($0)
                        && !rezzed.contains($0)
                }
                if matched != nil { break }
                if cancelRequested || Task.isCancelled {
                    return .cancelled(
                        rezzedCount: rezzed.count,
                        localIds: rezzed
                    )
                }
                if !isConnected() {
                    return .interrupted(
                        rezzedCount: rezzed.count,
                        localIds: rezzed,
                        interruption: .disconnectedAwaitingObjectUpdate(
                            primName: prim.name
                        )
                    )
                }
                if elapsedMs >= timeoutMs { break }
                let stepMs = max(1, pollIntervalMs)
                await sleepMs(stepMs)
                elapsedMs += stepMs
            }
            guard let matched else {
                return .failed(
                    rezzedCount: rezzed.count,
                    localIds: rezzed,
                    failure: .objectUpdateTimedOut(
                        primName: prim.name
                    )
                )
            }
            rezzed.append(matched)
            applyPrim?(matched, prim, target)
            // Android kt:1741-1743: deselect after apply,
            // only when the match needs it.
            if needsDeselect(matched) {
                deselectObject(matched)
            }
        }
        var linked = false
        if rezzed.count >= 2 {
            if cancelRequested || Task.isCancelled {
                return .cancelled(
                    rezzedCount: rezzed.count,
                    localIds: rezzed
                )
            }
            if !isConnected() {
                return .interrupted(
                    rezzedCount: rezzed.count,
                    localIds: rezzed,
                    interruption: .disconnectedBeforeLinking(
                        rezzedCount: rezzed.count
                    )
                )
            }
            onProgress(StudioPlanRezProgress(
                phase: .linking,
                currentStep: totalSteps,
                totalSteps: totalSteps,
                rezzedPrimsCount: rezzed.count,
                totalPrimsCount: plan.prims.count,
                activeLabel: plan.name
            ))
            linked = linkObjects(Self.rootFirst(
                rezzed, rootIndex: plan.rootIndex
            ))
        }
        return .completed(
            rezzedCount: rezzed.count, linked: linked,
            uploadedTexturesCount: uploadedTexturesCount,
            localIds: rezzed
        )
    }

    /// Closures in the exact s1802 shape.
    var onRezClosure: (
        StudioPlan, Bool, StudioPlanTextureQuoteSummary?,
        @escaping (StudioPlanRezProgress) -> Void
    ) async -> StudioPlanRezOutcome {
        { plan, upload, quote, progress in
            await self.rez(
                plan: plan, uploadLocalTextures: upload,
                prequoted: quote, onProgress: progress
            )
        }
    }

    var onCancelClosure: () -> Void {
        { self.cancel() }
    }
}

/// Session 1821: `applyPrim` implementation for the
/// s1820 rez-session supplier, over the commerce verbs
/// that already exist. Dispatch order mirrors Android
/// `StudioPlanRezzer.rezPlan` @b3d1901a (kt:1074-1094):
/// shape, transform, name, description (Android's one
/// renameObject carries both; iOS has separate verbs),
/// flags. Every verb is dispatched even when an earlier
/// one reports false, as Android's void calls are; the
/// result is the conjunction. Shape mapping is the
/// existing `BuildStudioPrimShapeDraft.init(from:)`
/// PrimParams mapping (twist turns -> degrees,
/// pathScale -> hole size) applied to the plan params,
/// whose fields mirror PrimParams. Session 1822 adds
/// the light / lightImage / flexible extra-params in
/// Android order (kt:1095-1107 @13c99ecc): a section
/// dispatches only when present, lightImage only when
/// spotlight (texture non-nil; local-texture promotion
/// still owed with the upload seam, so a synthetic
/// local UUID would go as-is -- the supplier already
/// fails closed on upload-requested local textures).
/// Per-section `ObjectExtraParams` via the store verb,
/// NOT `applyObjectFeatures`, which would also stomp
/// animesh/probe/material/physics with draft defaults
/// Android never sends here. Session 1823 adds the
/// texture entry in Android order (kt:1884-1888
/// @ed66fcb3, after flexible): present section only,
/// plan faces mapped onto the wire `TextureEntry`;
/// the bridge sanitizes synthetic local UUIDs before
/// `ObjectImage` (Android sanitizes in the rezzer,
/// same guard). `materialId` / `mediaReservedFlags`
/// have no wire-TextureEntry field and are dropped
/// (PBR material apply still owed). Still owed,
/// wizard entry stays unwired: deselect (Android
/// kt:1741-1743, needs the matched-prim signal the
/// iOS supplier does not carry yet) and the
/// scene-adapter caller that builds supplier + applier
/// from live store/scene. UNVERIFIED-ON-APPLE.
@MainActor
struct StudioPlanPrimApplier {
    var updateShape:
        (Int64, BuildStudioPrimShapeDraft) -> Bool
    var updateTransform:
        (Int64, BuildStudioObjectTransform) -> Bool
    var setName: (Int64, String) -> Bool
    var setDescription: (Int64, String) -> Bool
    var updateFlags:
        (Int64, BuildStudioObjectFlags) -> Bool
    /// Per-section extra-params verb; defaults to
    /// fail-closed false so a present light/flexible
    /// section never reports applied unwired.
    var updateExtraParams:
        (Int64, Int, Bool, [UInt8]) -> Bool
    /// Texture-entry verb; defaults to fail-closed
    /// false so a present textures section never
    /// reports applied unwired.
    var updateTextureEntry:
        (Int64, TextureEntry) -> Bool

    init(
        updateShape: @escaping
        (Int64, BuildStudioPrimShapeDraft) -> Bool,
        updateTransform: @escaping
        (Int64, BuildStudioObjectTransform) -> Bool,
        setName: @escaping (Int64, String) -> Bool,
        setDescription: @escaping
        (Int64, String) -> Bool,
        updateFlags: @escaping
        (Int64, BuildStudioObjectFlags) -> Bool,
        updateExtraParams: @escaping
        (Int64, Int, Bool, [UInt8]) -> Bool = {
            _, _, _, _ in false
        },
        updateTextureEntry: @escaping
        (Int64, TextureEntry) -> Bool = { _, _ in false }
    ) {
        self.updateShape = updateShape
        self.updateTransform = updateTransform
        self.setName = setName
        self.setDescription = setDescription
        self.updateFlags = updateFlags
        self.updateExtraParams = updateExtraParams
        self.updateTextureEntry = updateTextureEntry
    }

    init(store: CommerceInventoryStore) {
        self.init(
            updateShape: { [weak store] localId, shape in
                store?.updateObjectShape(
                    localId: localId, shape: shape
                )
                    ?? false
            },
            updateTransform: {
                [weak store] localId, transform in
                store?.updateObjectTransform(
                    localId: localId,
                    transform: transform
                ) ?? false
            },
            setName: { [weak store] localId, name in
                store?.setObjectName(
                    localId: localId, name: name
                )
                    ?? false
            },
            setDescription: {
                [weak store] localId, description in
                store?.setObjectDescription(
                    localId: localId,
                    description: description
                ) ?? false
            },
            updateFlags: { [weak store] localId, flags in
                store?.updateObjectFlags(
                    localId: localId, flags: flags
                )
                    ?? false
            },
            updateExtraParams: {
                [weak store] localId, paramType,
                inUse, data in
                store?.updateObjectExtraParams(
                    localId: localId,
                    paramType: paramType,
                    inUse: inUse, data: data
                ) ?? false
            },
            updateTextureEntry: {
                [weak store] localId, entry in
                // Whole-entry apply: the bridge ignores
                // faceIndex and sanitizes local UUIDs.
                store?.applyLegacyObjectTexture(
                    localId: localId, faceIndex: -1,
                    textureEntry: entry
                ) ?? false
            }
        )
    }

    static func shapeDraft(
        for prim: StudioPlanPrimBody
    ) -> BuildStudioPrimShapeDraft {
        let params = prim.params
        return BuildStudioPrimShapeDraft(
            pathCurve: params.pathCurve,
            profileCurve: params.profileCurve,
            pathBegin: params.pathBegin,
            pathEnd: params.pathEnd,
            profileHollow: params.profileHollow,
            twistBeginDegrees: params.twistBegin * 180,
            twistEndDegrees: params.twist * 180,
            taperX: params.taperX,
            taperY: params.taperY,
            shearX: params.shearX,
            shearY: params.shearY,
            revolutions: params.revolutions,
            skew: params.skew,
            radiusOffset: params.radiusOffset,
            profileBegin: params.profileBegin,
            profileEnd: params.profileEnd,
            holeSizeX: params.pathScaleX,
            holeSizeY: params.pathScaleY
        )
    }

    static func objectFlags(
        for prim: StudioPlanPrimBody
    ) -> BuildStudioObjectFlags {
        BuildStudioObjectFlags(
            locked: false,
            physical: prim.flags.usePhysics,
            temporary: prim.flags.isTemporary,
            phantom: prim.flags.isPhantom,
            castsShadows: prim.flags.castShadows
        )
    }

    static func transform(
        for prim: StudioPlanPrimBody,
        target: SIMD3<Float>
    ) -> BuildStudioObjectTransform {
        let rotation = prim.rotation
        let lengthSquared = rotation.x * rotation.x
            + rotation.y * rotation.y
            + rotation.z * rotation.z
            + rotation.w * rotation.w
        let quaternion: simd_quatf
        if lengthSquared.isFinite, lengthSquared > 0 {
            let inverse = 1 / sqrt(lengthSquared)
            quaternion = simd_quatf(
                ix: rotation.x * inverse,
                iy: rotation.y * inverse,
                iz: rotation.z * inverse,
                r: rotation.w * inverse
            )
        } else {
            quaternion = simd_quatf(
                ix: 0, iy: 0, iz: 0, r: 1
            )
        }
        return BuildStudioObjectTransform(
            position: target,
            rotation: quaternion,
            scale: SIMD3<Float>(
                prim.scale.x, prim.scale.y,
                prim.scale.z
            )
        )
    }

    static func lightParams(
        for light: StudioPlanLight
    ) -> LightParams {
        LightParams(
            colorR: Double(light.colorR),
            colorG: Double(light.colorG),
            colorB: Double(light.colorB),
            intensity: Double(light.intensity),
            radius: Double(light.radius),
            falloff: Double(light.falloff),
            cutoff: Double(light.cutoff)
        )
    }

    static func lightImageParams(
        for image: StudioPlanLightImage
    ) -> LightImageParams {
        LightImageParams(
            texture: image.texture,
            fov: Double(image.fov),
            focus: Double(image.focus),
            ambiance: Double(image.ambiance)
        )
    }

    static func flexibleParams(
        for flexible: StudioPlanFlexible
    ) -> FlexibleParams {
        FlexibleParams(
            softness: flexible.softness,
            gravity: flexible.gravity,
            drag: flexible.drag,
            wind: flexible.wind,
            tension: flexible.tension,
            force: CameraVec3(
                x: flexible.force.x,
                y: flexible.force.y,
                z: flexible.force.z
            )
        )
    }

    static func faceAppearance(
        for face: StudioPlanFaceAppearance
    ) -> FaceAppearance {
        FaceAppearance(
            textureId: face.textureId,
            color: face.color,
            repeatU: face.repeatU,
            repeatV: face.repeatV,
            glow: face.glow,
            offsetU: face.offsetU,
            offsetV: face.offsetV,
            rotation: face.rotation,
            fullbright: face.fullbright,
            bump: face.bumpiness,
            shiny: face.shininess,
            hasMedia: face.hasMedia,
            texGen: face.texGen
        )
    }

    static func textureEntry(
        for textures: StudioPlanTextureEntry
    ) -> TextureEntry {
        TextureEntry(
            defaultFace: faceAppearance(
                for: textures.defaultFace
            ),
            faces: textures.faces.mapValues {
                faceAppearance(for: $0)
            }
        )
    }

    @discardableResult
    func apply(
        localId: Int64,
        prim: StudioPlanPrimBody,
        target: SIMD3<Float>
    ) -> Bool {
        let shapeOk = updateShape(
            localId, Self.shapeDraft(for: prim)
        )
        let transformOk = updateTransform(
            localId,
            Self.transform(for: prim, target: target)
        )
        let nameOk = setName(localId, prim.name)
        let descriptionOk = setDescription(
            localId, prim.description
        )
        let flagsOk = updateFlags(
            localId, Self.objectFlags(for: prim)
        )
        // Android kt:1095-1107: light, spotlight-only
        // lightImage, flexible -- each only when the
        // plan section is present, all dispatched.
        var featuresOk = true
        if let light = prim.light {
            let ok = updateExtraParams(
                localId,
                BuildStudioExtraParamType.light, true,
                BuildStudioFeaturesDraft(
                    lightEnabled: true,
                    light: Self.lightParams(for: light)
                )
                .encodedLightBytes()
            )
            featuresOk = ok && featuresOk
        }
        if let image = prim.lightImage,
           image.isSpotlight {
            let ok = updateExtraParams(
                localId,
                BuildStudioExtraParamType.lightImage,
                true,
                BuildStudioFeaturesDraft(
                    lightImage: Self.lightImageParams(
                        for: image
                    )
                )
                .encodedLightImageBytes()
            )
            featuresOk = ok && featuresOk
        }
        if let flexible = prim.flexible {
            let ok = updateExtraParams(
                localId,
                BuildStudioExtraParamType.flexible,
                true,
                BuildStudioFeaturesDraft(
                    flexibleEnabled: true,
                    flexible: Self.flexibleParams(
                        for: flexible
                    )
                )
                .encodedFlexibleBytes()
            )
            featuresOk = ok && featuresOk
        }
        // Android kt:1884-1888: texture entry after
        // flexible, only when the section is present.
        var texturesOk = true
        if let textures = prim.textures {
            texturesOk = updateTextureEntry(
                localId,
                Self.textureEntry(for: textures)
            )
        }
        return shapeOk && transformOk && nameOk
            && descriptionOk && flagsOk && featuresOk
            && texturesOk
    }

    /// Closure in the s1820 supplier's `applyPrim` shape.
    var applyClosure: (
        Int64, StudioPlanPrimBody, SIMD3<Float>
    ) -> Void {
        { localId, prim, target in
            _ = self.apply(
                localId: localId, prim: prim,
                target: target
            )
        }
    }
}

struct RezStudioPlanWizardClosures {
    var preflightForPlan:
        (StudioPlan) -> StudioPlanPreflightResult?
    var onQuote: (StudioPlan) async throws
        -> StudioPlanTextureQuoteSummary
    var onRez: (
        StudioPlan, Bool, StudioPlanTextureQuoteSummary?,
        @escaping (StudioPlanRezProgress) -> Void
    ) async -> StudioPlanRezOutcome
    var onCancelRez: () -> Void = {}

    /// Mirror cycle 961: closures assembly -- the one
    /// place the s1819 preflight supplier, s1820 rez
    /// session, and s1821/s1822 prim applier are wired
    /// into the s1802 wizard closures, so a scene-adapter
    /// caller builds the three suppliers from live
    /// store/scene and hands BuildStudioSheetView a
    /// finished `wizardClosures` instead of hand-rolling
    /// the wiring (entry was nil at every call site).
    /// The rez session's preflight gate and applyPrim
    /// hook are filled from the same suppliers only when
    /// the caller left them nil; a caller-set hook is
    /// never overwritten. Quote stays caller-owned (the
    /// s1816 placement replaces it with the live
    /// commerce-store seam). Textures landed s1823 and
    /// the deselect seam s1824; the scene-adapter caller
    /// itself (live suppliers, deselect signal + verb)
    /// remains owed; entry stays unwired until then.
    /// UNVERIFIED-ON-APPLE.
    @MainActor
    init(
        preflight: StudioPlanPreflightSupplier,
        rez: StudioPlanRezSessionSupplier,
        applier: StudioPlanPrimApplier,
        onQuote: @escaping (StudioPlan) async throws
            -> StudioPlanTextureQuoteSummary
    ) {
        if rez.preflight == nil {
            rez.preflight = preflight.preflightClosure
        }
        if rez.applyPrim == nil {
            rez.applyPrim = applier.applyClosure
        }
        self.preflightForPlan = preflight.preflightClosure
        self.onQuote = onQuote
        self.onRez = rez.onRezClosure
        self.onCancelRez = rez.onCancelClosure
    }

    /// Build the c933 root view with these closures.
    /// Presentation gating stays
    /// RezStudioPlanWizardRootPolicy (connected + Build
    /// surface); background warning stays in the root
    /// view. Nothing is re-gated here.
    func rootView(
        labels: StudioPlanWizardLabels = .english,
        failureLabels: StudioPlanFailureLabels = .english,
        isConnected: Bool,
        isBuildSurfaceActive: Bool,
        onStatus: @escaping (String, Bool) -> Void = { _, _ in }
    ) -> RezStudioPlanWizardRootView {
        RezStudioPlanWizardRootView(
            labels: labels,
            failureLabels: failureLabels,
            isConnected: isConnected,
            isBuildSurfaceActive: isBuildSurfaceActive,
            preflightForPlan: preflightForPlan,
            onQuote: onQuote,
            onRez: onRez,
            onCancelRez: onCancelRez,
            onStatus: onStatus
        )
    }
}

/// Mirror cycle 962: scene-adapter caller factory --
/// the owed builder that turns live store/scene seams
/// into finished wizard closures, so the World host
/// only supplies anchor + parcel/group snapshot +
/// scene prims at sheet presentation instead of
/// hand-rolling supplier wiring. Preflight is a
/// snapshot (rebuild per presentation, s1819); rez
/// verbs read the store live through weak captures
/// and fail closed when it is gone; applier is the
/// s1821-s1823 store applier; quote is the live
/// commerce-store seam (s1816 placement substitutes
/// the same seam). Deselect signal/verb stay injected
/// with s1824 defaults (no iOS bridge verb yet).
/// Session 1825 flips the World host live through
/// `closuresIfAnchored`: no engine anchor, no closures
/// (entry stays hidden instead of rezzing from a
/// fabricated position); on-device proof still owed.
/// UNVERIFIED-ON-APPLE.
enum RezStudioPlanWizardSceneAdapter {
    /// Root candidates for the s1820 first-new-root
    /// match: parentless, non-avatar, unattached,
    /// positive localIds, first occurrence wins.
    static func rootLocalIds(
        from prims: [WorldRenderPrim]
    ) -> [Int64] {
        var seen: Set<Int64> = []
        return prims.compactMap { prim in
            guard prim.localId > 0,
                  prim.parentId == 0,
                  !prim.isAvatar,
                  prim.attachmentPoint == 0,
                  seen.insert(prim.localId).inserted
            else { return nil }
            return prim.localId
        }
    }

    @MainActor
    static func closures(
        store: CommerceInventoryStore,
        anchor: SIMD3<Float>,
        parcel: ParcelSnapshot?,
        selfId: UUID?,
        activeGroupId: UUID?,
        groups: [GroupMembership] = [],
        rlvaAllowsRez: Bool,
        isGodlike: Bool = false,
        scenePrims: @escaping () -> [WorldRenderPrim],
        needsDeselect: @escaping (Int64) -> Bool = {
            _ in false
        },
        deselectObject: @escaping (Int64) -> Void = {
            _ in
        }
    ) -> RezStudioPlanWizardClosures {
        let preflight = StudioPlanPreflightSupplier(
            isConnected: store.isConnected,
            parcel: parcel,
            selfId: selfId,
            activeGroupId: activeGroupId,
            groups: groups,
            rlvaAllowsRez: rlvaAllowsRez,
            isGodlike: isGodlike
        )
        let rez = StudioPlanRezSessionSupplier(
            anchor: anchor,
            isConnected: { [weak store] in
                store?.isConnected ?? false
            },
            createPrim: { [weak store] preset, pos, scale in
                store?.createPrim(
                    preset: preset, at: pos,
                    scale: scale
                ) ?? false
            },
            rootLocalIds: {
                rootLocalIds(from: scenePrims())
            },
            needsDeselect: needsDeselect,
            deselectObject: deselectObject,
            missingLocalTexturePayloads: {
                [weak store] plan, referenced in
                // s1844: same embedded > registry
                // resolution as the upload closure,
                // for every referenced id up front.
                var sessionEntries:
                    [UUID: StudioPlanSessionTextureEntry] = [:]
                if let store {
                    for localId in referenced {
                        if let entry = store
                            .localTextureRegistry
                            .entry(for: localId) {
                            sessionEntries[localId] =
                                StudioPlanSessionTextureEntry(
                                    displayName: entry
                                        .displayName,
                                    pngBytes: entry.pngBytes
                                )
                        }
                    }
                }
                return StudioPlanQuotePolicy
                    .missingPayloadIds(
                        plan: plan,
                        sessionEntries: sessionEntries
                    )
            },
            uploadLocalTexture: { [weak store] plan, localId in
                // s1841: payload resolution mirrors the
                // quoter (embedded wins, session registry
                // fallback); a missing payload fails the
                // upload, which fails the rez closed.
                guard let store else { return nil }
                var embeddedById:
                    [UUID: StudioPlanLocalTexture] = [:]
                for texture in plan.localTextures {
                    embeddedById[texture.localTextureId] =
                        texture
                }
                var sessionEntries:
                    [UUID: StudioPlanSessionTextureEntry] = [:]
                if let entry = store.localTextureRegistry
                    .entry(for: localId) {
                    sessionEntries[localId] =
                        StudioPlanSessionTextureEntry(
                            displayName: entry.displayName,
                            pngBytes: entry.pngBytes
                        )
                }
                guard let payload = StudioPlanQuotePolicy
                    .resolvePayload(
                        localTextureId: localId,
                        embeddedById: embeddedById,
                        sessionEntries: sessionEntries
                    )
                else { return nil }
                return try? await store.uploadAsset(
                    kind: .image,
                    name: payload.name,
                    description: "Uploaded from \(plan.name)",
                    bytes: payload.imageBytes
                )
            },
            promoteLocalTexture: { [weak store] localId, serverId in
                _ = store?.promoteLocalTexture(
                    localId, toServerAssetId: serverId
                )
            },
            linkObjects: { [weak store] localIds in
                store?.linkObjects(localIds: localIds)
                    ?? false
            }
        )
        return RezStudioPlanWizardClosures(
            preflight: preflight,
            rez: rez,
            applier: StudioPlanPrimApplier(store: store),
            onQuote: { [weak store] plan in
                guard let store else {
                    throw CancellationError()
                }
                return try await store
                    .quoteStudioPlanLocalTextures(
                        plan: plan
                    )
            }
        )
    }

    /// Session 1825: host entry point -- nil anchor
    /// (no render engine yet) yields nil closures so
    /// the wizard entry stays hidden; a present anchor
    /// builds the full c962 closures unchanged.
    @MainActor
    static func closuresIfAnchored(
        store: CommerceInventoryStore,
        anchor: SIMD3<Float>?,
        parcel: ParcelSnapshot?,
        selfId: UUID?,
        activeGroupId: UUID?,
        groups: [GroupMembership] = [],
        rlvaAllowsRez: Bool,
        isGodlike: Bool = false,
        scenePrims: @escaping () -> [WorldRenderPrim]
    ) -> RezStudioPlanWizardClosures? {
        guard let anchor else { return nil }
        return closures(
            store: store,
            anchor: anchor,
            parcel: parcel,
            selfId: selfId,
            activeGroupId: activeGroupId,
            groups: groups,
            rlvaAllowsRez: rlvaAllowsRez,
            isGodlike: isGodlike,
            scenePrims: scenePrims
        )
    }
}

// MARK: - Desktop shortcut sheet (c948)

/// Presentation constants for the shortcut sheet,
/// kept testable without a view host.
enum DesktopShortcutSheetPolicy {
    static let rowMinHeight: Double = 44
    static let sheetIdentifier =
        "desktop_shortcut_sheet"
    static let closeIdentifier =
        "desktop_shortcut_sheet_close"
    static func rowIdentifier(_ id: String) -> String {
        "desktop_shortcut_" + id
    }

    static func sectionIdentifier(
        _ group: DesktopShortcutSheetGroup
    ) -> String {
        "desktop_shortcut_group_" + group.rawValue
    }

    /// Session 1805: the one menu action this sheet
    /// answers. Help > Keyboard Shortcuts
    /// (.showKeyboardShortcuts, Meta+/) has no
    /// ShellCommandRouter command (routing returns
    /// nil, disclosed there); the chrome root
    /// presents this sheet for it instead of
    /// dropping the action. Every other action
    /// keeps its existing route untouched.
    static func presentsSheet(
        for action: DesktopMenuAction
    ) -> Bool {
        action == .showKeyboardShortcuts
    }
}

/// Keyboard-shortcut sheet consumer (queued after
/// c947 group titles + s1804 item labels; Android
/// resolves the same catalog in its system Meta+/
/// sheet, MainActivity.buildDesktopKeyboardShortcutGroups).
/// iOS translation: a single-window SwiftUI sheet
/// (safe areas honoured by List/NavigationStack),
/// touch rows at the 44pt floor, localized group
/// and item labels via labelKey, chord display
/// monospaced. Read-only: rows dispatch nothing;
/// presentation/dismissal stay the caller's.
struct DesktopShortcutSheetView: View {
    var items: [DesktopShortcutSheetItem] =
        DesktopShortcutSheetItem.all
    var onClose: () -> Void = {}

    var body: some View {
        List {
            ForEach(
                DesktopShortcutSheetItem.sections(
                    items: items
                ),
                id: \.group
            ) { section in
                Section {
                    ForEach(section.items, id: \.id) { item in
                        HStack(spacing: 12) {
                            Text(item.labelKey.key)
                            Spacer(minLength: 12)
                            Text(item.chordDisplay)
                                .font(.system(
                                    .body,
                                    design: .monospaced
                                ))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: DesktopShortcutSheetPolicy.rowMinHeight)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier(
                            DesktopShortcutSheetPolicy.rowIdentifier(item.id)
                        )
                    }
                } header: {
                    Text(section.group.labelKey.key)
                        .accessibilityIdentifier(
                            DesktopShortcutSheetPolicy.sectionIdentifier(section.group)
                        )
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    onClose()
                } label: {
                    Text(L10n.Common.close.key)
                        .frame(
                            minWidth: DesktopShortcutSheetPolicy.rowMinHeight,
                            minHeight: DesktopShortcutSheetPolicy.rowMinHeight
                        )
                }
                .accessibilityIdentifier(
                    DesktopShortcutSheetPolicy.closeIdentifier
                )
            }
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Desktop.menuItemHelpShortcuts,
            showsDismissButton: false
        )
        .accessibilityIdentifier(
            DesktopShortcutSheetPolicy.sheetIdentifier
        )
    }
}

/// Mirror cycle 975 (iOS; staged c974 under s1839 lock,
/// landed once s1839/s1840 cleared):
/// local-texture promotion sequencing for a studio-plan
/// rez. Session 1841 wired it into
/// `StudioPlanRezSessionSupplier.rez` (upload requested
/// + referenced local textures -> sequence, rewrite,
/// then rez; failure fails closed), using every piece
/// around it: `StudioPlan.referencedLocalTextureIds()`
/// (first-reference order), the quote seam
/// (`quoteStudioPlanLocalTextures`), the upload verb
/// (`uploadAsset`), and promotion
/// (`CommerceInventoryStore.promoteLocalTexture`, which
/// rebinds bound faces and evicts the local GPU entry).
/// This policy is only the sequencing between them, in
/// iOS parameters: single-window sheet caller, injected
/// closures, no protocol behaviour invented. The caller
/// uploads each referenced local texture (quote first,
/// as the wizard already does), promotes it the moment
/// its server asset id is confirmed, and only rezzes
/// when every referenced id has a server mapping --
/// a synthetic local UUID must never reach the grid
/// (`LocalTextureRegistry.sanitizeForSimulator` is the
/// last line of defence, not the plan).
/// UNVERIFIED-ON-APPLE.
enum StudioPlanLocalTexturePromotion {
    struct Mapping: Equatable {
        var localId: UUID
        var serverAssetId: UUID
    }

    enum Outcome: Equatable {
        /// Plan references no local textures; rez as-is.
        case notNeeded
        /// Every referenced id uploaded and promoted, in
        /// first-reference order. Caller rewrites plan
        /// texture refs through this mapping, then rezzes.
        case promoted([Mapping])
        /// Upload/promotion stopped at `localId`; the
        /// caller must NOT rez. Mappings completed before
        /// the failure stay promoted (the server assets
        /// exist and bound faces already point at them),
        /// so a retry only needs the unmapped remainder.
        case failed(localId: UUID, completed: [Mapping])

        var mayRez: Bool {
            switch self {
            case .notNeeded, .promoted: return true
            case .failed: return false
            }
        }

        /// Referenced ids still needing upload on a retry.
        func remaining(referenced: [UUID]) -> [UUID] {
            switch self {
            case .notNeeded, .promoted:
                return []
            case .failed(_, let completed):
                let done = Set(completed.map(\.localId))
                return referenced.filter { !done.contains($0) }
            }
        }
    }

    /// Sequential, first-reference order (the quote
    /// policy's order, so quoted and uploaded sets line
    /// up). Duplicate referenced ids upload once.
    /// `upload` returns the confirmed server asset id, or
    /// nil on failure; a returned id that is still in
    /// the synthetic local namespace (or equals the local
    /// id) is a failure, never promoted -- mirroring
    /// `LocalTextureRegistry.promoteTexture`'s own guard.
    /// `promote` is the store verb, called exactly once
    /// per successful upload, before the next upload.
    static func run(
        referenced: [UUID],
        upload: (UUID) async -> UUID?,
        promote: (UUID, UUID) -> Void
    ) async -> Outcome {
        var seen = Set<UUID>()
        let ordered = referenced.filter { seen.insert($0).inserted }
        guard !ordered.isEmpty else { return .notNeeded }
        var completed: [Mapping] = []
        for localId in ordered {
            guard let serverAssetId = await upload(localId),
                  serverAssetId != localId,
                  !LocalTextureRegistry.isLocalTextureId(serverAssetId)
            else {
                return .failed(localId: localId, completed: completed)
            }
            promote(localId, serverAssetId)
            completed.append(
                Mapping(localId: localId, serverAssetId: serverAssetId)
            )
        }
        return .promoted(completed)
    }

    /// Session 1841: plan copy with every mapped local
    /// texture ref (default face, explicit faces,
    /// spotlight) rewritten to its server asset id.
    /// Unmapped and server refs pass through untouched;
    /// appearance params are preserved (only the id
    /// swaps). The rewritten plan references no mapped
    /// local id, so `applyPrim` never sees a synthetic
    /// UUID for an uploaded texture.
    static func rewrittenPlan(
        _ plan: StudioPlan, mappings: [Mapping]
    ) -> StudioPlan {
        guard !mappings.isEmpty else { return plan }
        let byLocalId = Dictionary(
            mappings.map { ($0.localId, $0.serverAssetId) },
            uniquingKeysWith: { first, _ in first }
        )
        func swap(_ id: UUID) -> UUID {
            byLocalId[id] ?? id
        }
        let prims = plan.prims.map { prim in
            var textures = prim.textures
            if var entry = textures {
                entry.defaultFace.textureId =
                    swap(entry.defaultFace.textureId)
                for faceIndex in Array(entry.faces.keys) {
                    if var face = entry.faces[faceIndex] {
                        face.textureId = swap(face.textureId)
                        entry.faces[faceIndex] = face
                    }
                }
                textures = entry
            }
            var lightImage = prim.lightImage
            if var image = lightImage,
               let texture = image.texture {
                image.texture = swap(texture)
                lightImage = image
            }
            return StudioPlanPrimBody(
                name: prim.name,
                description: prim.description,
                preset: prim.preset,
                params: prim.params,
                positionOffset: prim.positionOffset,
                rotation: prim.rotation,
                scale: prim.scale,
                flags: prim.flags,
                light: prim.light,
                lightImage: lightImage,
                flexible: prim.flexible,
                textures: textures
            )
        }
        return StudioPlan(
            name: plan.name, prims: prims,
            rootIndex: plan.rootIndex,
            localTextures: plan.localTextures
        )
    }
}

// MARK: - Hop itinerary HUD pill (mirror cycle 992 stage, landed s1861)
//
// Mirrors Android `HopItineraryHudPill.kt` @ b0a7facc (blob
// c3d9fc95) over the cycle-991 `HopItineraryUiState` /
// `HopItineraryController` slice 1 (Apple a7e58c0e). iOS
// parameters: single-window touch shell, safe-area top-center
// placement owned by the host, 44pt minimum touch targets (the
// iOS translation of Android's 48dp floor), system Reduce Motion
// honoured, no menu-bar/taskbar/desktop surface. Teleport
// dispatch itself is the s1860 slice (52598411); every action here is a
// caller closure, so no protocol behaviour is invented.

/// Localised copy for the hop HUD, English verbatim from Android
/// `strings.xml` @ b0a7facc; catalog keys carried for the
/// xcstrings landing so the host can resolve per-locale.
struct HopHudLabels: Equatable, Sendable {
    var completed = "Tour complete"
    var empty = "No stops yet"
    var retryDeferredFormat = "Retry: %1$s"
    var pausedBadge = "Paused"
    var nextStop = "Next Stop"
    var retryAction = "Retry"
    var skip = "Skip"
    var pause = "Pause"
    var resume = "Resume"
    var exit = "Exit"
    var expandCd = "Expand hop tour HUD"
    var collapseCd = "Collapse hop tour HUD"
    var collapsedState = "Collapsed"
    var expandedState = "Expanded"
    var deferredSummaryFormat = "Deferred to retry: %1$d"
    var crossGridTitle = "Cross-Grid Stop Warning"
    var crossGridBodyFormat =
        "%1$s targets %2$s, which differs from your active grid (%3$s). Teleport anyway?"
    var crossGridConfirm = "Teleport Anyway"
    var cancel = "Cancel"

    /// Dotted catalog keys in field order (s1862): the 16
    /// hop_itinerary.* keys + common.state_* + common.cancel
    /// (Android action_cancel, already catalogued verbatim).
    static let catalogKeys = [
        "hop_itinerary.hud_completed", "hop_itinerary.hud_empty",
        "hop_itinerary.hud_retry_deferred",
        "hop_itinerary.hud_paused_badge",
        "hop_itinerary.hud_next_stop", "hop_itinerary.hud_retry_action",
        "hop_itinerary.hud_skip", "hop_itinerary.hud_pause",
        "hop_itinerary.hud_resume", "hop_itinerary.hud_exit",
        "hop_itinerary.hud_expand_cd", "hop_itinerary.hud_collapse_cd",
        "common.state_collapsed", "common.state_expanded",
        "hop_itinerary.hud_deferred_summary",
        "hop_itinerary.cross_grid_title", "hop_itinerary.cross_grid_body",
        "hop_itinerary.cross_grid_confirm", "common.cancel",
    ]
}

/// Pure presentation decisions for the hop HUD pill, mirroring
/// Android `HopItineraryHudPill` branch-for-branch.
struct HopHudPresentation: Equatable, Sendable {
    let progressLabel: String
    let itineraryName: String
    let showsPausedBadge: Bool
    let stopHeadline: String
    let isDeferredRetry: Bool
    let nextActionLabel: String
    let isNextEnabled: Bool
    let isSkipEnabled: Bool
    let pauseActionLabel: String
    let showsDeferredSummary: Bool
    let deferredSummary: String?
    let collapseLabel: String
    let collapseStateDescription: String

    static let maxWidth: Double = 440
    static let horizontalPadding: Double = 10
    static let verticalPadding: Double = 6
    static let minTouchTarget: Double = 44
    static let iconSize: Double = 16
    static let actionSpacing: Double = 6

    static let pillIdentifier = "hop_itinerary_hud_pill"
    static let collapseToggleIdentifier = "hop_hud_collapse_toggle"
    static let progressIdentifier = "hop_hud_progress_count"
    static let pausedBadgeIdentifier = "hop_hud_paused_badge"
    static let currentStopIdentifier = "hop_hud_current_stop"
    static let nextStopIdentifier = "hop_hud_next_stop"
    static let deferredSummaryIdentifier = "hop_hud_deferred_summary"
    static let skipIdentifier = "hop_hud_skip"
    static let pauseIdentifier = "hop_hud_pause"
    static let exitIdentifier = "hop_hud_exit"
    static let crossGridDialogIdentifier = "hop_itinerary_cross_grid_dialog"
    static let crossGridConfirmIdentifier = "hop_itinerary_cross_grid_confirm"
    static let crossGridCancelIdentifier = "hop_itinerary_cross_grid_cancel"

    init(
        itinerary: HopItinerary,
        paused: Bool,
        collapsed: Bool,
        labels: HopHudLabels = HopHudLabels()
    ) {
        let nextStop = itinerary.nextActionableStop
        let deferredRetry = nextStop?.status == .deferred
        progressLabel = "\(itinerary.visitedCount)/\(itinerary.stops.count)"
        itineraryName = itinerary.name
        showsPausedBadge = paused
        if itinerary.isCompleted {
            stopHeadline = labels.completed
        } else if let nextStop {
            stopHeadline = deferredRetry
                ? labels.retryDeferredFormat
                    .replacingOccurrences(of: "%1$s", with: nextStop.title)
                    .replacingOccurrences(of: "{title}", with: nextStop.title)
                : nextStop.title
        } else {
            stopHeadline = labels.empty
        }
        isDeferredRetry = deferredRetry
        nextActionLabel = deferredRetry ? labels.retryAction : labels.nextStop
        isNextEnabled = nextStop != nil
        // Android: skip only while a pending stop remains, so a
        // deferred-retry head cannot be skipped past itself.
        isSkipEnabled = nextStop != nil && itinerary.pendingCount > 0
        pauseActionLabel = paused ? labels.resume : labels.pause
        showsDeferredSummary = !collapsed && itinerary.deferredCount > 0
        deferredSummary = showsDeferredSummary
            ? labels.deferredSummaryFormat.replacingOccurrences(
                of: "%1$d", with: "\(itinerary.deferredCount)")
                .replacingOccurrences(
                    of: "{count}", with: "\(itinerary.deferredCount)")
            : nil
        collapseLabel = collapsed ? labels.expandCd : labels.collapseCd
        collapseStateDescription = collapsed
            ? labels.collapsedState : labels.expandedState
    }

    /// Cross-grid confirmation body, Android argument order:
    /// stop title, stop grid scope, active grid scope.
    static func crossGridBody(
        prompt: CrossGridHopStopPrompt,
        labels: HopHudLabels = HopHudLabels()
    ) -> String {
        labels.crossGridBodyFormat
            .replacingOccurrences(of: "%1$s", with: prompt.stop.title)
            .replacingOccurrences(of: "%2$s", with: prompt.stopGridScope)
            .replacingOccurrences(of: "%3$s", with: prompt.activeGridScope)
            .replacingOccurrences(of: "{title}", with: prompt.stop.title)
            .replacingOccurrences(of: "{targetGrid}", with: prompt.stopGridScope)
            .replacingOccurrences(of: "{activeGrid}", with: prompt.activeGridScope)
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// Collapsible hop-tour HUD pill for the world screen's
/// top-center safe-area slot. The host owns placement, state,
/// and every action (next/skip/pause/exit dispatch); this view
/// only renders `HopHudPresentation` and reports taps.
struct HopItineraryHudPillView: View {
    let presentation: HopHudPresentation
    let paused: Bool
    let collapsed: Bool
    let labels: HopHudLabels
    let onToggleCollapsed: () -> Void
    let onNextStop: () -> Void
    let onSkipStop: () -> Void
    let onTogglePause: () -> Void
    let onExit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.linkpointTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
            HStack(spacing: theme.spacing(.cozy)) {
                Button(action: onToggleCollapsed) {
                    Image(systemName: collapsed
                        ? "chevron.down" : "chevron.up")
                        .frame(
                            minWidth: HopHudPresentation.minTouchTarget,
                            minHeight: HopHudPresentation.minTouchTarget)
                }
                .accessibilityLabel(presentation.collapseLabel)
                .accessibilityValue(
                    presentation.collapseStateDescription)
                .accessibilityIdentifier(
                    HopHudPresentation.collapseToggleIdentifier)

                VStack(alignment: .leading, spacing: theme.spacing(.micro)) {
                    HStack(spacing: theme.spacing(.cozy)) {
                        Text(presentation.progressLabel)
                            .linkpointFont(.caption, weight: .bold)
                            .accessibilityIdentifier(
                                HopHudPresentation.progressIdentifier)
                        Text(presentation.itineraryName)
                            .linkpointFont(.caption2)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if presentation.showsPausedBadge {
                            Text(labels.pausedBadge)
                                .linkpointFont(.caption2, weight: .semibold)
                                .accessibilityIdentifier(
                                    HopHudPresentation.pausedBadgeIdentifier)
                        }
                    }
                    Text(presentation.stopHeadline)
                        .linkpointFont(.subheadline, weight: .semibold)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .accessibilityIdentifier(
                            HopHudPresentation.currentStopIdentifier)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: onNextStop) {
                    HStack(spacing: theme.spacing(.micro)) {
                        Image(systemName: "safari")
                            .linkpointFont(CGFloat(HopHudPresentation.iconSize))
                        Text(presentation.nextActionLabel)
                            .linkpointFont(.caption)
                            .lineLimit(1)
                    }
                    .frame(
                        minWidth: HopHudPresentation.minTouchTarget,
                        minHeight: HopHudPresentation.minTouchTarget)
                }
                .disabled(!presentation.isNextEnabled)
                .accessibilityIdentifier(
                    HopHudPresentation.nextStopIdentifier)
            }

            if !collapsed {
                if let summary = presentation.deferredSummary {
                    Text(summary)
                        .linkpointFont(.caption2)
                        .linkpointPadding(.horizontal, .compact)
                        .accessibilityIdentifier(
                            HopHudPresentation.deferredSummaryIdentifier)
                }
                HStack(spacing: HopHudPresentation.actionSpacing) {
                    Button(action: onSkipStop) {
                        Label(labels.skip, systemImage: "forward.end")
                            .linkpointFont(.caption)
                            .frame(
                                minHeight:
                                    HopHudPresentation.minTouchTarget)
                    }
                    .disabled(!presentation.isSkipEnabled)
                    .accessibilityIdentifier(
                        HopHudPresentation.skipIdentifier)
                    Button(action: onTogglePause) {
                        Label(
                            presentation.pauseActionLabel,
                            systemImage: paused ? "play" : "pause")
                            .linkpointFont(.caption)
                            .frame(
                                minHeight:
                                    HopHudPresentation.minTouchTarget)
                    }
                    .accessibilityIdentifier(
                        HopHudPresentation.pauseIdentifier)
                    Button(action: onExit) {
                        Label(labels.exit, systemImage: LinkpointIcons.Action.close.systemName)
                            .linkpointFont(.caption)
                            .frame(
                                minHeight:
                                    HopHudPresentation.minTouchTarget)
                    }
                    .accessibilityIdentifier(
                        HopHudPresentation.exitIdentifier)
                }
            }
        }
        .padding(.horizontal, HopHudPresentation.horizontalPadding)
        .padding(.vertical, HopHudPresentation.verticalPadding)
        .frame(maxWidth: HopHudPresentation.maxWidth)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: theme.layout.cornerLarge))
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: collapsed)
        .accessibilityIdentifier(HopHudPresentation.pillIdentifier)
    }
}
#endif

// MARK: - Hop HUD host wiring (s1863)

extension HopHudLabels {
    /// Per-locale labels from the s1862 catalog: every field
    /// resolves through its typed `L10n` key in `locale`, and
    /// a bundle miss (resolved value still the raw key, or
    /// empty) keeps the English default, matching the
    /// inventory undo banner's fallback (s1858). Placeholder
    /// formats keep their `{title}`/`{count}`/`{targetGrid}`
    /// forms; `HopHudPresentation` substitutes both those and
    /// the Android `%` forms in the English defaults.
    static func localized(
        in locale: Locale,
        bundle: Bundle = .main,
        resolve: ((L10nKey) -> String)? = nil
    ) -> HopHudLabels {
        let fields: [(WritableKeyPath<HopHudLabels, String>, L10nKey)] = [
            (\.completed, L10n.HopItinerary.hudCompleted),
            (\.empty, L10n.HopItinerary.hudEmpty),
            (\.retryDeferredFormat, L10n.HopItinerary.hudRetryDeferred),
            (\.pausedBadge, L10n.HopItinerary.hudPausedBadge),
            (\.nextStop, L10n.HopItinerary.hudNextStop),
            (\.retryAction, L10n.HopItinerary.hudRetryAction),
            (\.skip, L10n.HopItinerary.hudSkip),
            (\.pause, L10n.HopItinerary.hudPause),
            (\.resume, L10n.HopItinerary.hudResume),
            (\.exit, L10n.HopItinerary.hudExit),
            (\.expandCd, L10n.HopItinerary.hudExpandCd),
            (\.collapseCd, L10n.HopItinerary.hudCollapseCd),
            (\.collapsedState, L10n.Common.stateCollapsed),
            (\.expandedState, L10n.Common.stateExpanded),
            (\.deferredSummaryFormat, L10n.HopItinerary.hudDeferredSummary),
            (\.crossGridTitle, L10n.HopItinerary.crossGridTitle),
            (\.crossGridBodyFormat, L10n.HopItinerary.crossGridBody),
            (\.crossGridConfirm, L10n.HopItinerary.crossGridConfirm),
            (\.cancel, L10n.Common.cancel),
        ]
        var labels = HopHudLabels()
        for (field, key) in fields {
            let value = resolve?(key)
                ?? key.localized(in: locale, bundle: bundle)
            if value != key.rawValue && !value.isEmpty {
                labels[keyPath: field] = value
            }
        }
        return labels
    }
}

/// Host-side derivation + action dispatch for the hop HUD:
/// `HopItineraryUiState` in, pill presentation and cross-grid
/// prompt out, taps routed to the s1860 controller verbs.
/// Pure value type so the wiring is testable without SwiftUI;
/// `HopHudHostView` below is the thin SwiftUI shell. iOS
/// parameters: single-window touch shell, the pill sits in
/// the world screen's top-center safe-area slot (host owns
/// placement), cross-grid confirmation is a system alert.
struct HopHudHostModel: Equatable, Sendable {
    let presentation: HopHudPresentation?
    let paused: Bool
    let collapsed: Bool
    let labels: HopHudLabels
    let crossGridPrompt: CrossGridHopStopPrompt?

    init(
        state: HopItineraryUiState,
        labels: HopHudLabels = HopHudLabels()
    ) {
        paused = state.activePaused
        collapsed = state.hudCollapsed
        self.labels = labels
        crossGridPrompt = state.pendingCrossGridStop
        presentation = state.activeItinerary.map { itinerary in
            HopHudPresentation(
                itinerary: itinerary,
                paused: state.activePaused,
                collapsed: state.hudCollapsed,
                labels: labels)
        }
    }

    var isVisible: Bool { presentation != nil }

    var crossGridBody: String? {
        crossGridPrompt.map { prompt in
            HopHudPresentation.crossGridBody(
                prompt: prompt, labels: labels)
        }
    }

    enum Action: Equatable, Sendable {
        case toggleCollapsed
        case nextStop
        case skipStop
        case togglePause
        case exit
        case confirmCrossGrid
        case dismissCrossGrid
    }

    /// Routes one HUD tap to the controller. Pause toggles on
    /// the model's snapshot (the state the pill rendered),
    /// never a re-read, so a double-tap cannot invert twice
    /// off a stale read. Cross-grid dismiss is idempotent in
    /// the controller, so the alert's own dismissal after a
    /// confirm tap is harmless.
    func perform(
        _ action: Action, on controller: HopItineraryController
    ) {
        switch action {
        case .toggleCollapsed:
            controller.toggleHudCollapsed()
        case .nextStop:
            _ = controller.teleportToNextStop()
        case .skipStop:
            _ = controller.skipCurrentStop()
        case .togglePause:
            if paused {
                controller.resumeActiveItinerary()
            } else {
                controller.pauseActiveItinerary()
            }
        case .exit:
            controller.exitActiveItinerary()
        case .confirmCrossGrid:
            controller.confirmCrossGridStopTeleport()
        case .dismissCrossGrid:
            controller.dismissCrossGridStopTeleport()
        }
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// SwiftUI host for the hop HUD pill + cross-grid alert.
/// Owns the controller's single `onStateChange` slot while
/// mounted (exactly one host may mount at a time; mounting
/// is the world screen's job, owed with controller ownership
/// and the launch/cancel seam binding). State republishes
/// are hopped to the main queue before touching `@State`.
struct HopHudHostView: View {
    let controller: HopItineraryController

    @Environment(\.locale) private var locale
    @State private var uiState: HopItineraryUiState

    init(controller: HopItineraryController) {
        self.controller = controller
        _uiState = State(initialValue: controller.currentState())
    }

    var body: some View {
        let labels = HopHudLabels.localized(in: locale)
        let model = HopHudHostModel(state: uiState, labels: labels)
        Group {
            if let presentation = model.presentation {
                HopItineraryHudPillView(
                    presentation: presentation,
                    paused: model.paused,
                    collapsed: model.collapsed,
                    labels: labels,
                    onToggleCollapsed: {
                        model.perform(.toggleCollapsed, on: controller)
                    },
                    onNextStop: {
                        model.perform(.nextStop, on: controller)
                    },
                    onSkipStop: {
                        model.perform(.skipStop, on: controller)
                    },
                    onTogglePause: {
                        model.perform(.togglePause, on: controller)
                    },
                    onExit: {
                        model.perform(.exit, on: controller)
                    })
            }
        }
        .alert(
            labels.crossGridTitle,
            isPresented: Binding(
                get: { model.crossGridPrompt != nil },
                set: { presented in
                    if !presented {
                        model.perform(
                            .dismissCrossGrid, on: controller)
                    }
                })
        ) {
            Button(labels.crossGridConfirm) {
                model.perform(.confirmCrossGrid, on: controller)
            }
            .accessibilityIdentifier(
                HopHudPresentation.crossGridConfirmIdentifier)
            Button(labels.cancel, role: .cancel) {
                model.perform(.dismissCrossGrid, on: controller)
            }
            .accessibilityIdentifier(
                HopHudPresentation.crossGridCancelIdentifier)
        } message: {
            Text(model.crossGridBody ?? "")
        }
        .onAppear {
            uiState = controller.currentState()
            controller.onStateChange = { next in
                DispatchQueue.main.async { uiState = next }
            }
        }
        .onDisappear {
            controller.onStateChange = nil
        }
    }
}
#endif

// MARK: - Hop itinerary panel presentation (mirror cycles 994-995)
//
// iOS parity after the s1861 hop HUD + s1862 hop HUD
// xcstrings (Apple e3622892): the Places-sheet hop panel list.
// Pure presentation over the landed `HopItineraryUiState` /
// `HopItinerary` / `HopItineraryStop` values (SlurlParser.swift);
// no controller verb, teleport, persistence, or protocol
// behaviour is claimed or invented here — the host sheet owns
// dispatch through caller closures, exactly as the HUD pill
// does. iOS parameters: single-window touch sheet, 44pt minimum
// row/action targets (iOS translation of Android's 48dp floor),
// safe-area placement owned by the host, VoiceOver value carries
// progress + status, no menu-bar/taskbar/desktop surface, no
// macOS parameters. Copy is host-supplied via `HopPanelLabels`
// so per-locale resolution (s1862 catalog) stays with the host;
// English defaults below are placeholders for that resolution,
// not new catalog keys.

/// Host-resolved copy for the hop panel. The host fills these
/// from the s1862 xcstrings catalog per locale; defaults keep
/// previews/tests deterministic.
struct HopPanelLabels: Equatable, Sendable {
    var emptyItineraries = "No hop tours yet"
    var emptyStops = "No stops yet"
    var pausedBadge = "Paused"
    var completedBadge = "Tour complete"
    var activeBadge = "Active"
    var pendingStatus = "Pending"
    var visitedStatus = "Visited"
    var deferredStatus = "Deferred"

    func statusLabel(_ status: HopStopStatus) -> String {
        switch status {
        case .pending: return pendingStatus
        case .visited: return visitedStatus
        case .deferred: return deferredStatus
        }
    }
}

/// One itinerary row in the Places-sheet hop panel.
struct HopPanelItineraryRow: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let progressLabel: String
    let stopCount: Int
    let isActive: Bool
    let showsPausedBadge: Bool
    let showsCompletedBadge: Bool
    let showsActiveBadge: Bool
    let nextStopTitle: String?
    let accessibilityValue: String

    static let minRowHeight: Double = 44
    static let identifierPrefix = "hop_panel_itinerary_"
    var identifier: String { Self.identifierPrefix + id }
}

/// One stop row under the selected/active itinerary.
struct HopPanelStopRow: Equatable, Sendable, Identifiable {
    let id: String
    let index: Int
    let title: String
    let subtitle: String
    let status: HopStopStatus
    let statusLabel: String
    let isNextActionable: Bool
    let isActiveTarget: Bool
    let accessibilityValue: String

    static let minRowHeight: Double = 44
    static let identifierPrefix = "hop_panel_stop_"
    var identifier: String { Self.identifierPrefix + id }
}

/// Pure panel decisions: itinerary rows in stored order, stop
/// rows for the active itinerary (or an explicitly selected
/// one), empty states, and badge precedence. Paused shows only
/// on the active itinerary; completed outranks active/paused
/// badges; next-actionable follows the landed pending-then-
/// deferred rule via `HopItinerary.nextActionableStop`.
struct HopPanelPresentation: Equatable, Sendable {
    let itineraryRows: [HopPanelItineraryRow]
    let stopRows: [HopPanelStopRow]
    let showsEmptyItineraries: Bool
    let showsEmptyStops: Bool
    let emptyItinerariesLabel: String
    let emptyStopsLabel: String
    let selectedItineraryId: String?

    static let panelIdentifier = "hop_itinerary_panel"
    static let emptyItinerariesIdentifier = "hop_panel_empty_tours"
    static let emptyStopsIdentifier = "hop_panel_empty_stops"

    init(
        state: HopItineraryUiState,
        selectedItineraryId: String? = nil,
        labels: HopPanelLabels = HopPanelLabels()
    ) {
        let selected = selectedItineraryId.flatMap { id in
            state.itineraries.first { $0.id == id }
        } ?? state.activeItinerary
        self.selectedItineraryId = selected?.id
        itineraryRows = state.itineraries.map { itinerary in
            let isActive = itinerary.id == state.activeItineraryId
            let completed = itinerary.isCompleted
            let progress =
                "\(itinerary.visitedCount)/\(itinerary.stops.count)"
            var valueParts = [progress]
            if completed {
                valueParts.append(labels.completedBadge)
            } else if isActive && state.activePaused {
                valueParts.append(labels.pausedBadge)
            } else if isActive {
                valueParts.append(labels.activeBadge)
            }
            return HopPanelItineraryRow(
                id: itinerary.id,
                name: itinerary.name,
                progressLabel: progress,
                stopCount: itinerary.stops.count,
                isActive: isActive,
                showsPausedBadge:
                    isActive && state.activePaused && !completed,
                showsCompletedBadge: completed,
                showsActiveBadge: isActive && !completed
                    && !state.activePaused,
                nextStopTitle: itinerary.nextActionableStop?.title,
                accessibilityValue: valueParts.joined(separator: ", ")
            )
        }
        let nextId = selected?.nextActionableStop?.id
        stopRows = (selected?.stops ?? []).enumerated().map {
            index, stop in
            let statusLabel = labels.statusLabel(stop.status)
            return HopPanelStopRow(
                id: stop.id,
                index: index,
                title: stop.title,
                subtitle:
                    "\(stop.regionName) \(stop.x), \(stop.y), \(stop.z)",
                status: stop.status,
                statusLabel: statusLabel,
                isNextActionable: stop.id == nextId,
                isActiveTarget: stop.id == state.activeTargetStopId,
                accessibilityValue: statusLabel
            )
        }
        showsEmptyItineraries = state.itineraries.isEmpty
        showsEmptyStops = selected != nil && stopRows.isEmpty
        emptyItinerariesLabel = labels.emptyItineraries
        emptyStopsLabel = labels.emptyStops
    }
}

// MARK: - Hop itinerary panel sheet (mirror cycle 995)
//
// SwiftUI shell over `HopPanelPresentation` for the Places
// sheet. State is host-supplied (the world screen / Places
// host owns the controller and its single `onStateChange`
// slot, already claimed by `HopHudHostView` while mounted),
// so this view never steals that slot; row taps dispatch
// through host closures to controller verbs. iOS parameters:
// single-window touch sheet, 44pt row floor, host-owned safe
// areas, VoiceOver value = progress + badge/status. No
// macOS menu-bar/window surface.
#if canImport(SwiftUI)
import SwiftUI

struct HopPanelSheetView: View {
    let state: HopItineraryUiState
    var labels: HopPanelLabels = HopPanelLabels()
    var onSelectItinerary: (String) -> Void = { _ in }
    var onSelectStop: (String) -> Void = { _ in }

    @State private var selectedItineraryId: String?

    var body: some View {
        let panel = HopPanelPresentation(
            state: state,
            selectedItineraryId: selectedItineraryId,
            labels: labels)
        List {
            if panel.showsEmptyItineraries {
                Text(panel.emptyItinerariesLabel)
                    .accessibilityIdentifier(
                        HopPanelPresentation
                            .emptyItinerariesIdentifier)
            }
            ForEach(panel.itineraryRows) { row in
                Button {
                    selectedItineraryId = row.id
                    onSelectItinerary(row.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(row.name)
                            if let next = row.nextStopTitle {
                                Text(next)
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Text(row.progressLabel)
                            .foregroundStyle(.secondary)
                        if row.showsCompletedBadge {
                            Text(labels.completedBadge)
                        } else if row.showsPausedBadge {
                            Text(labels.pausedBadge)
                        } else if row.showsActiveBadge {
                            Text(labels.activeBadge)
                        }
                    }
                    .frame(
                        minHeight: CGFloat(
                            HopPanelItineraryRow.minRowHeight))
                }
                .accessibilityIdentifier(row.identifier)
                .accessibilityValue(row.accessibilityValue)
            }
            if panel.showsEmptyStops {
                Text(panel.emptyStopsLabel)
                    .accessibilityIdentifier(
                        HopPanelPresentation
                            .emptyStopsIdentifier)
            }
            ForEach(panel.stopRows) { row in
                Button {
                    onSelectStop(row.id)
                } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(row.title)
                            Text(row.subtitle)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(row.statusLabel)
                            .foregroundStyle(.secondary)
                    }
                    .frame(
                        minHeight: CGFloat(
                            HopPanelStopRow.minRowHeight))
                }
                .accessibilityIdentifier(row.identifier)
                .accessibilityValue(row.accessibilityValue)
            }
        }
        .accessibilityIdentifier(
            HopPanelPresentation.panelIdentifier)
    }
}
#endif

// MARK: - Hop panel host wiring (session 1866)
//
// Android PlacesDrawer wires HopItineraryPanel straight to
// the controller: onStartItinerary, onExitItinerary,
// onToggleStopVisited, and onTeleportToStop (dismissing the
// drawer only when the teleport launched). iOS parity: this
// pure host model is that wiring for HopPanelSheetView. It
// never claims the controller single onStateChange slot
// (HopHudHostView owns it while mounted); the world/Places
// host supplies the live state snapshot, exactly as the
// sheet already requires. Selecting a tour starts it
// (active, unpaused, HUD expanded by the controller), so
// the sheet local selection and the model selected
// itinerary agree on the stop rows that follow.
struct HopPanelHostModel: Equatable, Sendable {
    let presentation: HopPanelPresentation

    init(
        state: HopItineraryUiState,
        selectedItineraryId: String? = nil,
        labels: HopPanelLabels = HopPanelLabels()
    ) {
        presentation = HopPanelPresentation(
            state: state,
            selectedItineraryId: selectedItineraryId,
            labels: labels)
    }

    enum Action: Equatable, Sendable {
        case startItinerary(String)
        case exitItinerary
        case toggleStopVisited(itineraryId: String, stopId: String)
        case teleportToStop(itineraryId: String, stopId: String)
        /// Stop-row tap in the sheet: teleports within the
        /// model selected (or active) itinerary.
        case selectStop(String)
    }

    /// Routes one panel tap to the controller. Returns true
    /// when the verb applied; for teleport actions that is
    /// the controller launched verdict, which is what the
    /// host uses to dismiss the sheet (Android parity:
    /// dismiss only when launched).
    @discardableResult
    func perform(
        _ action: Action, on controller: HopItineraryController
    ) -> Bool {
        switch action {
        case .startItinerary(let itineraryId):
            guard controller.currentState().itineraries
                .contains(where: { $0.id == itineraryId })
            else { return false }
            controller.startItinerary(itineraryId: itineraryId)
            return controller.currentState()
                .activeItineraryId == itineraryId
        case .exitItinerary:
            controller.exitActiveItinerary()
            return controller.currentState()
                .activeItineraryId == nil
        case .toggleStopVisited(let itineraryId, let stopId):
            guard let itinerary = controller.currentState()
                .itineraries.first(where: { $0.id == itineraryId }),
                itinerary.stops.contains(where: { $0.id == stopId })
            else { return false }
            controller.toggleStopVisited(
                itineraryId: itineraryId, stopId: stopId)
            return true
        case .teleportToStop(let itineraryId, let stopId):
            return controller.teleportToStop(
                itineraryId: itineraryId, stopId: stopId)
        case .selectStop(let stopId):
            guard let itineraryId = presentation
                .selectedItineraryId else { return false }
            return controller.teleportToStop(
                itineraryId: itineraryId, stopId: stopId)
        }
    }
}

#if canImport(SwiftUI)
import SwiftUI

/// SwiftUI host for the Places-sheet hop panel. State is
/// supplied by the world/Places host that owns the
/// controller (and its onStateChange slot via
/// HopHudHostView); this view only dispatches sheet taps
/// through HopPanelHostModel and reports a launched
/// teleport so the host can dismiss the sheet.
struct HopPanelHostView: View {
    let controller: HopItineraryController
    let state: HopItineraryUiState
    /// Nil resolves per-locale labels from the catalog
    /// (s1867); a host may still inject explicit labels.
    var labels: HopPanelLabels? = nil
    var onTeleportLaunched: () -> Void = {}

    @Environment(\.locale) private var locale

    var body: some View {
        let labels = labels
            ?? HopPanelLabels.localized(in: locale)
        let model = HopPanelHostModel(state: state, labels: labels)
        HopPanelSheetView(
            state: state,
            labels: labels,
            onSelectItinerary: { itineraryId in
                model.perform(
                    .startItinerary(itineraryId), on: controller)
            },
            onSelectStop: { stopId in
                if model.perform(
                    .selectStop(stopId), on: controller) {
                    onTeleportLaunched()
                }
            })
    }
}
#endif

extension HopPanelLabels {
    /// Dotted catalog keys in field order (s1867): only the
    /// three panel fields with a verbatim Android hop string
    /// already catalogued in s1862. The other five fields
    /// (emptyItineraries, activeBadge, pendingStatus,
    /// visitedStatus, deferredStatus) have no Android
    /// hop-panel string to mirror: Android's empty_hint and
    /// no_stops_hint are different sentences, and Active /
    /// Pending / Visited / Deferred never stand alone there
    /// (deferred exists only as the stop tag). They keep
    /// their English defaults rather than invented
    /// translations; extend this list when Android adds
    /// panel keys.
    static let catalogKeys = [
        "hop_itinerary.hud_empty",
        "hop_itinerary.hud_paused_badge",
        "hop_itinerary.hud_completed",
    ]

    /// Per-locale labels for the catalogued fields, mirroring
    /// `HopHudLabels.localized`: each resolves through its
    /// typed `L10n` key in `locale`, and a bundle miss
    /// (resolved value still the raw key, or empty) keeps
    /// the English default.
    static func localized(
        in locale: Locale,
        bundle: Bundle = .main,
        resolve: ((L10nKey) -> String)? = nil
    ) -> HopPanelLabels {
        let fields: [(WritableKeyPath<HopPanelLabels, String>, L10nKey)] = [
            (\.emptyStops, L10n.HopItinerary.hudEmpty),
            (\.pausedBadge, L10n.HopItinerary.hudPausedBadge),
            (\.completedBadge, L10n.HopItinerary.hudCompleted),
        ]
        var labels = HopPanelLabels()
        for (field, key) in fields {
            let value = resolve?(key)
                ?? key.localized(in: locale, bundle: bundle)
            if value != key.rawValue && !value.isEmpty {
                labels[keyPath: field] = value
            }
        }
        return labels
    }
}

// MARK: - Shell tab badged icon host (mirror cycle 1128)

/// SwiftUI host for the c1127 badge clearance + s2021 badge
/// surface, composed by ShellTabBadgeHostLayoutPolicy.
/// The caller supplies the calibrated badge fill/content
/// pair (never a glass/gloss treatment: fill renders at
/// the policy's opaque alpha) and may override the
/// accessibility label with the tab's own name. Clearance
/// padding is trailing-edge, so it flips with layout
/// direction together with the policy's signed icon shift.
/// The key never shrinks below 44 pt; safe-area placement
/// stays with the tab strip that mounts this view.
/// UNVERIFIED-ON-APPLE.
struct ShellTabBadgedIconView: View {
    let systemImage: String
    var iconSizePt: Double = 20
    let badgeCount: Int
    let badgeFill: Color
    let badgeContent: Color
    var microSpacingPt: Double = 4
    var fontScale: Double = 1
    var configuredStartOffsetPt: Double =
        ShellTabBadgeClearancePolicy
            .defaultBadgedIconStartOffsetPt

    @Environment(\.layoutDirection)
    private var layoutDirection

    var body: some View {
        let layout = ShellTabBadgeHostLayoutPolicy.layout(
            badgeCount: badgeCount,
            iconSizePt: iconSizePt,
            fontScale: fontScale,
            microSpacingPt: microSpacingPt,
            configuredStartOffsetPt:
                configuredStartOffsetPt,
            isRightToLeft: layoutDirection == .rightToLeft)
        ZStack(alignment: .topTrailing) {
            Image(systemName: systemImage)
                .linkpointFont(CGFloat(iconSizePt))
                .offset(x: layout.iconXOffsetPt)
            if layout.isBadgeVisible,
               let badgeText = layout.badgeText {
                Text(badgeText)
                    .linkpointFont(.caption2, weight: .bold)
                    .foregroundStyle(badgeContent)
                    .padding(
                        .horizontal,
                        layout.badgeHorizontalPaddingPt)
                    .padding(
                        .vertical,
                        layout.badgeVerticalPaddingPt)
                    .frame(
                        minWidth: layout.badgeMinWidthPt,
                        minHeight: layout.badgeMinHeightPt)
                    .background(
                        Capsule().fill(
                            badgeFill.opacity(
                                layout.fillAlpha)))
            }
        }
        .padding(.top, layout.topClearancePt)
        .padding(.trailing, layout.endClearancePt)
        .frame(
            minWidth: layout.minTouchTargetPt,
            minHeight: layout.minTouchTargetPt)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            layout.badgeText.map { "\($0) unread" }
                ?? "No unread")
    }
}
