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

// MARK: - Animation Override (`animation_override`)

/// Docked host for `ClientAoSettingsView`, reading the app-level
/// `ClientAoStore` and `ClientAoSessionAdapter` from the environment
/// so `DockedSessionHost.panelBuilders(session:)` stays static and lazy.
struct DockedClientAoPanelHost: View {
    @EnvironmentObject private var clientAoStore: ClientAoStore
    @EnvironmentObject private var clientAoAdapter: ClientAoSessionAdapter

    var body: some View {
        ClientAoSettingsView(store: clientAoStore, adapter: clientAoAdapter)
    }
}

// MARK: - Resident Profile (`profile`)

/// Docked host for `ResidentProfileSheet`. Shows the active
/// `socialChatStore.profileTarget` when set, otherwise the signed-in
/// resident's own profile target.
struct DockedResidentProfilePanelHost: View {
    let session: ConnectedSession
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore

    private var resolvedTarget: ResidentProfileTarget? {
        if let active = socialChatStore.profileTarget {
            return active
        }
        if let selfId = lifecycleStore.selfId {
            return ResidentProfileTarget(
                id: selfId,
                name: lifecycleStore.signedInDisplayName ?? session.displayName
            )
        }
        if let parsed = UUID(uuidString: session.agentId) {
            return ResidentProfileTarget(id: parsed, name: session.displayName)
        }
        return nil
    }

    var body: some View {
        if let target = resolvedTarget {
            ResidentProfileSheet(target: target)
        } else {
            NavigationStack {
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
                .navigationTitle(L10n.Shell.Docked.profileTitle.key)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

// MARK: - Notices (`notices`)

/// Docked host for `ViewerNoticeBannerView` and live group notices.
struct DockedNoticesPanelHost: View {
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(SocialChatStore.self) private var socialChatStore
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if lifecycleStore.viewerNotices.isEmpty {
                        Text(L10n.Shell.Docked.noViewerAlerts.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ViewerNoticeBannerView()
                    }
                } header: {
                    Text(L10n.Shell.Docked.viewerNotices.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    if socialChatStore.groupNotices.isEmpty {
                        Text(L10n.Shell.Docked.noGroupNoticesYet.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(socialChatStore.groupNotices) { notice in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(
                                    notice.subject.isEmpty
                                        ? L10n.Shell.Docked.groupNotice.localized(in: locale)
                                        : notice.subject
                                )
                                .linkpointFont(.subheadline)
                                .fontWeight(.semibold)
                                Text("\(notice.groupName) · \(notice.fromName)")
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                if !notice.body.isEmpty {
                                    Text(notice.body)
                                        .linkpointFont(.body)
                                }
                                if notice.hasAttachment {
                                    HStack(spacing: 8) {
                                        Button(L10n.Shell.Docked.acceptAttachment.key) {
                                            socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .frame(minHeight: 44)
                                        Button(L10n.Shell.Docked.decline.key) {
                                            socialChatStore.answerGroupNoticeAttachment(notice: notice, accept: false)
                                        }
                                        .buttonStyle(.bordered)
                                        .frame(minHeight: 44)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text(L10n.Shell.Docked.groupNotices.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Docked.noticesTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Teleport (`teleport`)

/// Docked host for `TeleportProgressView` and quick teleport controls.
struct DockedTeleportPanelHost: View {
    let session: ConnectedSession
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @EnvironmentObject private var navigationCoordinator: NavigationCoordinator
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
            NavigationStack {
                List {
                    Section {
                        LabeledContent(
                            L10n.Shell.Docked.currentRegion.key,
                            value: teleportStore.minimapSnapshot?.regionName
                                ?? session.regionName
                                ?? L10n.Shell.Docked.unknown.localized(in: locale)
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
                .navigationTitle(L10n.Shell.Docked.teleport.key)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

// MARK: - Objects (`objects`) & Shared Object Interaction Sheet

/// Shared object interaction sheet mounting `ObjectBuySheetView` and
/// `ContentsActionsView`, reachable from both the `objects` docked panel
/// and `TextModeView`.
struct ObjectInteractionSheetView: View {
    let object: TextModeObject
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    @State private var showingBuySheet = false
    @State private var paymentTarget: PaymentTarget?
    @State private var contentsStatusMessage: String?
    @State private var actionFeedback: String?

    private var objectTitle: String {
        L10n.Shell.Docked.objectWithId.formatted(in: locale, values: ["id": "\(object.localId)"])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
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
                    LabeledContent(
                        L10n.Shell.Docked.yourBalance.key,
                        value: ObjectBuySheetLogic.balanceFormatted(balance: commerceInventoryStore.lindenBalance)
                    )
                } header: {
                    Text(L10n.Shell.Docked.objectDetails.key)
                        .accessibilityAddTraits(.isHeader)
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

                        Button(L10n.Shell.Docked.purchasePreview.key) {
                            showingBuySheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .accessibilityIdentifier("object_interaction_buy_preview")
                    }

                    if let fullId = object.fullId, let uuid = UUID(uuidString: fullId) {
                        Button(L10n.Shell.Docked.payLindenEllipsis.key) {
                            paymentTarget = object.isAvatar
                                ? .resident(id: uuid, name: "")
                                : .inWorldObject(id: uuid, name: "", localId: object.localId, ownerId: nil)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity, minHeight: 48)
                    } else if object.isAvatar {
                        Text(L10n.Shell.Docked.payLindenPendingUuid.key)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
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
                        items: [],
                        copyBusy: false,
                        statusMessage: contentsStatusMessage
                            ?? L10n.Shell.Docked.taskInventoryUnavailable.localized(in: locale),
                        onCopyToInventory: {
                            contentsStatusMessage = L10n.Shell.Docked.copyToInventoryUnavailable.localized(in: locale)
                        },
                        onCopyAndWear: {
                            contentsStatusMessage = L10n.Shell.Docked.copyAndWearUnavailable.localized(in: locale)
                        },
                        onCopyItem: { item in
                            contentsStatusMessage = L10n.Shell.Docked.copyItemUnavailable.formatted(
                                in: locale,
                                values: ["name": item.name]
                            )
                        },
                        onRemoveItem: { item in
                            contentsStatusMessage = L10n.Shell.Docked.removeItemUnavailable.formatted(
                                in: locale,
                                values: ["name": item.name]
                            )
                        }
                    )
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
            .navigationTitle(objectTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Common.close.key) { dismiss() }
                        .frame(minHeight: 44)
                }
            }
            .onAppear {
                commerceInventoryStore.refreshLindenBalance()
            }
            .sheet(isPresented: $showingBuySheet) {
                ObjectBuySheetView(
                    objectName: objectTitle,
                    saleType: 2,
                    saleTypeLabel: L10n.Shell.Docked.saleTypeCopy.localized(in: locale),
                    salePrice: 0,
                    balance: commerceInventoryStore.lindenBalance,
                    contents: [],
                    onAppearRequest: {
                        commerceInventoryStore.refreshLindenBalance()
                    },
                    onConfirmBuy: {
                        .invalidSale(reason: L10n.Shell.Docked.buyObjectUnavailable.localized(in: locale))
                    },
                    onPurchased: { message in
                        actionFeedback = message
                    },
                    onDismiss: {
                        showingBuySheet = false
                    }
                )
            }
            .sheet(item: $paymentTarget) { target in
                LindenPaymentView(target: target, onDismiss: { paymentTarget = nil })
            }
        }
    }
}

/// Docked host for the `objects` panel: lists live nearby objects from
/// `CommerceInventoryStore` and launches `ObjectInteractionSheetView`
/// (which mounts `ObjectBuySheetView` and `ContentsActionsView`).
struct DockedObjectsPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if objects.isEmpty {
                        Text(L10n.Shell.Docked.noNearbyObjectsRefresh.key)
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(objects) { object in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(
                                        L10n.Shell.Docked.objectWithId.formatted(
                                            in: locale,
                                            values: ["id": "\(object.localId)"]
                                        )
                                    )
                                    .linkpointFont(.body)
                                    .fontWeight(.semibold)
                                    Spacer()
                                    if object.isAvatar {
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
                                        statusMessage = L10n.Shell.Docked.touchedObject.formatted(
                                            in: locale,
                                            values: ["id": "\(object.localId)"]
                                        )
                                    }
                                    .buttonStyle(.bordered)
                                    .frame(minHeight: 44)

                                    Button(L10n.Shell.Docked.inspectAndBuy.key) {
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
            .navigationTitle(L10n.Shell.Docked.filterObjects.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button(L10n.Shell.Docked.refresh.key) {
                        objects = commerceInventoryStore.nearbyObjects()
                        commerceInventoryStore.refreshLindenBalance()
                    }
                    .frame(minHeight: 44)
                }
            }
            .onAppear {
                objects = commerceInventoryStore.nearbyObjects()
            }
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(object: object)
            }
        }
    }
}

// MARK: - Area Search (`area_search`)

/// Docked host for `area_search`: filters live nearby objects by local ID
/// or kind, and opens `ObjectInteractionSheetView`.
struct DockedAreaSearchPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @State private var queryText = ""
    @State private var objects: [TextModeObject] = []
    @State private var inspectedObject: TextModeObject?
    var onClose: (() -> Void)?

    private var filteredObjects: [TextModeObject] {
        let trimmed = queryText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return objects }
        return objects.filter { obj in
            String(obj.localId).contains(trimmed)
                || (obj.fullId?.lowercased().contains(trimmed) ?? false)
                || (obj.isAvatar && "avatar".contains(trimmed))
                || (obj.isAnimeshRoot && "animesh".contains(trimmed))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField(L10n.Shell.Docked.areaFilterPlaceholder.key, text: $queryText)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .frame(minHeight: 44)
                } header: {
                    Text(L10n.Shell.Docked.areaFilter.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(L10n.Shell.Docked.areaFilterFooter.key)
                        .linkpointFont(.footnote)
                }

                Section {
                    if filteredObjects.isEmpty {
                        Text(
                            objects.isEmpty
                                ? L10n.Shell.Docked.noNearbyObjectsLoaded.key
                                : L10n.Shell.Docked.noMatchingObjects.key
                        )
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                    } else {
                        ForEach(filteredObjects) { object in
                            Button {
                                inspectedObject = object
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(
                                            L10n.Shell.Docked.objectWithId.formatted(
                                                in: locale,
                                                values: ["id": "\(object.localId)"]
                                            )
                                        )
                                        .linkpointFont(.body)
                                        if let fullId = object.fullId, !fullId.isEmpty {
                                            Text(fullId)
                                                .linkpointFont(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                    Text(
                                        object.isAvatar
                                            ? L10n.Shell.Docked.avatar.key
                                            : (
                                                object.isAnimeshRoot
                                                    ? L10n.Shell.Docked.filterAnimesh.key
                                                    : L10n.Shell.Docked.objectKindSingle.key
                                            )
                                    )
                                    .linkpointFont(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                } header: {
                    Text(
                        L10n.Shell.Docked.matchesCount.formatted(
                            in: locale,
                            values: ["count": "\(filteredObjects.count)"]
                        )
                    )
                    .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Docked.areaSearch.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) {
                            onClose()
                        }
                        .frame(minHeight: 48)
                    }
                }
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
            .sheet(item: $inspectedObject) { object in
                ObjectInteractionSheetView(object: object)
            }
        }
    }
}

// MARK: - Parcel (`parcel`)

/// Docked host for `parcel`: binds live region/voice context and shows
/// `ParcelAdminGatingPolicy` read-only capability status.
struct DockedParcelPanelHost: View {
    let session: ConnectedSession
    @Environment(TeleportStore.self) private var teleportStore
    @Environment(VoiceStore.self) private var voiceStore
    @Environment(SessionLifecycleStore.self) private var lifecycleStore
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(
                        L10n.Shell.Docked.region.key,
                        value: teleportStore.minimapSnapshot?.regionName
                            ?? session.regionName
                            ?? L10n.Shell.Docked.unknown.localized(in: locale)
                    )
                    LabeledContent(
                        L10n.Shell.Docked.session.key,
                        value: lifecycleStore.hasLiveSession
                            ? L10n.Shell.Docked.connected.localized(in: locale)
                            : L10n.Shell.Docked.disconnected.localized(in: locale)
                    )
                    LabeledContent(L10n.Shell.Docked.voiceChannel.key, value: voiceStore.voiceChannelLabel)
                    LabeledContent(
                        L10n.Shell.Docked.voiceModerator.key,
                        value: voiceStore.isVoiceModerator
                            ? L10n.Shell.Docked.yes.localized(in: locale)
                            : L10n.Shell.Docked.no.localized(in: locale)
                    )
                } header: {
                    Text(L10n.Shell.Docked.currentParcelContext.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text(L10n.Shell.Docked.parcelAdminReadOnly.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Docked.parcelAdministration.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Docked.parcelTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Poser (`poser`)

/// Docked host for `poser`: displays live animation-stop and
/// `PoseRiggedUnifyPolicy` status with honest capability gating.
struct DockedPoserPanelHost: View {
    @Environment(CommerceInventoryStore.self) private var commerceInventoryStore
    @Environment(\.locale) private var locale
    @State private var statusMessage: String?
    var onClose: (() -> Void)?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(
                        L10n.Shell.Docked.skinningDistance.key,
                        value: "\(Int(PoseRiggedUnifyPolicy.avatarSkinDistance)) m"
                    )
                    LabeledContent(
                        L10n.Shell.Docked.overrideScope.key,
                        value: L10n.Shell.Docked.selfAvatarOnly.localized(in: locale)
                    )
                } header: {
                    Text(L10n.Shell.Docked.posePipeline.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Button(L10n.Shell.Docked.stopAllAnimations.key) {
                        commerceInventoryStore.stopAllAnimations()
                        statusMessage = L10n.Shell.Docked.stoppedAllAnimations.localized(in: locale)
                    }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, minHeight: 48)
                } header: {
                    Text(L10n.Shell.Docked.liveControls.key)
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text(L10n.Shell.Docked.poserUnavailableFooter.key)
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
            .navigationTitle(L10n.Shell.Docked.poserTitle.key)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let onClose {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(L10n.Common.close.key) {
                            onClose()
                        }
                        .frame(minHeight: 48)
                    }
                }
            }
        }
    }
}

// MARK: - Photo Tools (`photo_tools`)

/// Docked host for `photo_tools`: binds live camera and rendering settings
/// with an honest capability-gated notice for pending environment verbs.
struct DockedPhotoToolsPanelHost: View {
    @Environment(CameraDirectorStore.self) private var cameraDirectorStore
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent(L10n.Shell.Docked.renderBackend.key, value: renderingSettingsStore.renderBackend.label)
                    LabeledContent(
                        L10n.Shell.Docked.customCameraPresets.key,
                        value: "\(cameraDirectorStore.cameraPresetSettings.customs.count)"
                    )
                    LabeledContent(L10n.Shell.Docked.activePreset.key, value: cameraDirectorStore.cameraPresetSettings.activeName)
                    LabeledContent(L10n.Shell.Docked.directorTracks.key, value: "\(cameraDirectorStore.directorTrackNames.count)")
                } header: {
                    Text(L10n.Shell.Docked.captureLightingContext.key)
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    Text(L10n.Shell.Docked.photoToolsUnavailable.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Docked.photoToolsAvailability.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Docked.photoToolsTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Material Editor (`material_editor`)

/// Docked host for `material_editor`: binds live rendering backend and
/// `MaterialBundlePolicy` catalog with an honest capability-gated notice.
struct DockedMaterialEditorPanelHost: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        NavigationStack {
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
                    Text(L10n.Shell.Docked.materialEditorUnavailable.key)
                        .linkpointFont(.subheadline)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Docked.editorAvailability.key)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Docked.materialEditorTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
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
        NavigationStack {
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
            .navigationTitle(L10n.Shell.Docked.gridConsoleTitle.key)
            .navigationBarTitleDisplayMode(.inline)
        }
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
